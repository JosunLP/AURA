package app.aura.player

import android.Manifest
import android.app.Activity
import android.app.RecoverableSecurityException
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.IntentSender
import android.content.pm.PackageManager
import android.database.Cursor
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.MediaStore.Audio.Media
import android.provider.MediaStore.Video.Media as Video
import android.util.Size
import androidx.annotation.RequiresApi
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.IOException
import java.util.concurrent.CountDownLatch
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/**
 * Reads the system's media index for Dart's `MediaStoreSource`. Works without an activity, too, as when a car starts
 * the app; only what has to be asked of the user needs one.
 */
class MediaLibrary : FlutterPlugin, ActivityAware {
    private lateinit var context: Context
    private lateinit var channel: MethodChannel
    private lateinit var widget: MethodChannel
    private val resolver get() = context.contentResolver
    private var activity: ActivityPluginBinding? = null

    /** Separate threads, so that covers keep appearing while a large library is being scanned. */
    private lateinit var scanner: ExecutorService
    private lateinit var artwork: ExecutorService
    private val main = Handler(Looper.getMainLooper())
    private var pendingRequest: Pair<MethodChannel.Result, String>? = null
    private var pendingEdit: Pair<MethodChannel.Result, List<Uri>>? = null

    /** What to delete once [pendingEdit] is allowed. */
    private var pendingDeletion = emptyList<Uri>()

    private val permission =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) Manifest.permission.READ_MEDIA_AUDIO
        else Manifest.permission.READ_EXTERNAL_STORAGE

    /** Before Android 13 there was only one for everything. */
    private val videoPermission =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) Manifest.permission.READ_MEDIA_VIDEO
        else Manifest.permission.READ_EXTERNAL_STORAGE

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        scanner = Executors.newSingleThreadExecutor()
        artwork = Executors.newFixedThreadPool(2)
        widget = MethodChannel(binding.binaryMessenger, "app.aura/widget")
        widget.setMethodCallHandler { call, result ->
            PlayerWidget.show(context, call)
            result.success(null)
        }
        channel = MethodChannel(binding.binaryMessenger, "app.aura/media")
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "hasAccess" -> result.success(hasAccess())
                "requestAccess" -> requestAccess(result, permission)
                "hasVideoAccess" -> result.success(has(videoPermission))
                "requestVideoAccess" -> requestAccess(result, videoPermission)
                "scan" -> scanner.execute { answer(result) { scan() + if (has(videoPermission)) scanVideos() else emptyList() } }
                "artwork" -> artwork.execute {
                    answer(result) { artworkOf(context, Uri.parse(call.arguments as String)) }
                }
                "requestEdit" -> requestEdit(result, call.arguments<List<String>>()!!.map(Uri::parse))
                "delete" -> requestDeletion(result, call.arguments<List<String>>()!!.map(Uri::parse))
                "copyOut" -> scanner.execute {
                    answer(result) {
                        copyOut(Uri.parse(call.argument("uri")!!), File(call.argument<String>("target")!!))
                    }
                }
                "requestAdd" ->
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) result.success(true)
                    else requestEdit(result, emptyList())
                "add" -> scanner.execute {
                    answer(result) {
                        add(
                            File(call.argument<String>("path")!!),
                            call.argument<String>("name")!!,
                            call.argument<String>("mime")!!,
                        )
                    }
                }
                "replace" -> scanner.execute {
                    answer(result) {
                        replace(
                            Uri.parse(call.argument("uri")!!),
                            call.argument<String>("path")!!,
                            File(call.argument<String>("content")!!),
                        )
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        widget.setMethodCallHandler(null)
        scanner.shutdown()
        artwork.shutdown()
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding
        binding.addRequestPermissionsResultListener(::onPermissionResult)
        binding.addActivityResultListener(::onActivityResult)
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) = onAttachedToActivity(binding)

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    /** Nobody is left to answer. */
    override fun onDetachedFromActivity() {
        activity = null
        finishAccessRequest()
        finishEditRequest(false)
    }

    private fun answer(result: MethodChannel.Result, action: () -> Any?) {
        val outcome = runCatching(action)
        main.post {
            outcome.fold(result::success) { result.error("failed", it.javaClass.simpleName, null) }
        }
    }

    private fun has(permission: String) =
        context.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    private fun hasAccess() = has(permission)

    private fun requestAccess(result: MethodChannel.Result, permission: String) {
        if (has(permission)) return result.success(true)
        val activity = activity?.activity ?: return result.success(false)
        finishAccessRequest()
        pendingRequest = result to permission
        activity.requestPermissions(arrayOf(permission), REQUEST_CODE)
    }

    private fun finishAccessRequest() {
        pendingRequest?.let { (result, permission) -> result.success(has(permission)) }
        pendingRequest = null
    }

    @Suppress("UNUSED_PARAMETER") // The system can say it more simply.
    private fun onPermissionResult(requestCode: Int, permissions: Array<String>, results: IntArray): Boolean {
        when (requestCode) {
            EDIT_REQUEST_CODE -> finishEditRequest(mayWriteStorage())
            REQUEST_CODE -> finishAccessRequest()
            else -> return false
        }
        return true
    }

    // ---- Changing files. Every system version has its own way of asking the user.

    private fun mayWriteStorage() =
        context.checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED

    private fun requestEdit(result: MethodChannel.Result, uris: List<Uri>, deletion: Boolean = false) {
        if (!deletion) finishEditRequest(false)
        pendingEdit = result to uris
        try {
            when {
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.R ->
                    ask(MediaStore.createWriteRequest(resolver, uris).intentSender)
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q -> requestNextEdit(uris)
                mayWriteStorage() -> finishEditRequest(true)
                else -> requireActivity().requestPermissions(
                    arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE),
                    EDIT_REQUEST_CODE,
                )
            }
        } catch (_: Exception) {
            finishEditRequest(false)
        }
    }

    /** Android 10 asks for each file, and only once it has refused access to it. */
    @RequiresApi(Build.VERSION_CODES.Q)
    private fun requestNextEdit(uris: List<Uri>) {
        for ((index, uri) in uris.withIndex()) {
            try {
                resolver.openFileDescriptor(uri, "rw")?.close()
            } catch (refusal: RecoverableSecurityException) {
                pendingEdit = pendingEdit?.copy(second = uris.drop(index))
                return ask(refusal.userAction.actionIntent.intentSender)
            }
        }
        finishEditRequest(true)
    }

    private fun ask(sender: IntentSender) =
        requireActivity().startIntentSenderForResult(sender, EDIT_REQUEST_CODE, null, 0, 0, 0)

    private fun requireActivity() = checkNotNull(activity).activity

    @Suppress("UNUSED_PARAMETER") // There is no data.
    private fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != EDIT_REQUEST_CODE) return false
        val granted = resultCode == Activity.RESULT_OK
        val uris = pendingEdit?.second
        if (granted && uris != null && Build.VERSION.SDK_INT == Build.VERSION_CODES.Q) {
            try {
                requestNextEdit(uris)
            } catch (_: Exception) {
                finishEditRequest(false)
            }
        } else {
            finishEditRequest(granted)
        }
        return true
    }

    private fun finishEditRequest(granted: Boolean) {
        val result = pendingEdit?.first
        val deletion = pendingDeletion
        pendingEdit = null
        pendingDeletion = emptyList()
        if (granted && deletion.isNotEmpty()) {
            scanner.execute { result?.let { answer(it) { deletion.all { uri -> resolver.delete(uri, null, null) > 0 } } } }
        } else {
            result?.success(granted)
        }
    }

    /** Since Android 11 the system asks and deletes in one step; before, it takes permission to change the files. */
    private fun requestDeletion(result: MethodChannel.Result, uris: List<Uri>) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            finishEditRequest(false)
            pendingEdit = result to uris
            try {
                ask(MediaStore.createDeleteRequest(resolver, uris).intentSender)
            } catch (_: Exception) {
                finishEditRequest(false)
            }
        } else {
            finishEditRequest(false)
            pendingDeletion = uris
            requestEdit(result, uris, deletion = true)
        }
    }

    private fun copyOut(uri: Uri, target: File): Any? {
        val input = resolver.openInputStream(uri) ?: throw IOException("The file cannot be read")
        input.use { from ->
            FileOutputStream(target).use { to ->
                from.copyTo(to)
                to.fd.sync()
            }
        }
        return null
    }

    /** Overwrites the file and waits until the media index knows its new tags. */
    private fun replace(uri: Uri, path: String, content: File): Any? {
        val descriptor = resolver.openFileDescriptor(uri, "rwt") ?: throw IOException("The file cannot be written")
        descriptor.use {
            FileOutputStream(it.fileDescriptor).use { output ->
                FileInputStream(content).use { input -> input.copyTo(output) }
                output.fd.sync()
            }
        }
        index(path)
        return null
    }

    /** Copies a file to where other apps find it as well, and waits until the media index knows it. */
    private fun add(file: File, name: String, mime: String): Any? {
        val isVideo = mime.startsWith("video/")
        val folder = if (isVideo) Environment.DIRECTORY_MOVIES else Environment.DIRECTORY_MUSIC
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return addDirectly(file, folder, name)
        val index = if (isVideo) Video.EXTERNAL_CONTENT_URI else Media.EXTERNAL_CONTENT_URI
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.MIME_TYPE, mime)
            put(MediaStore.MediaColumns.RELATIVE_PATH, "$folder/AURA")
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val uri = resolver.insert(index, values) ?: throw IOException("The file cannot be created")
        try {
            val output = resolver.openOutputStream(uri) ?: throw IOException("The file cannot be written")
            output.use { to -> FileInputStream(file).use { it.copyTo(to) } }
            resolver.update(uri, ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }, null, null)
        } catch (failure: Exception) {
            resolver.delete(uri, null, null)
            throw failure
        }
        return null
    }

    @Suppress("DEPRECATION") // The only way there was then.
    private fun addDirectly(file: File, folder: String, name: String): Any? {
        val target = File(Environment.getExternalStoragePublicDirectory(folder), "AURA")
        target.mkdirs()
        val stem = name.substringBeforeLast('.')
        val extension = name.substringAfterLast('.')
        val copy = generateSequence(1) { it + 1 }
            .map { File(target, if (it == 1) name else "$stem ($it).$extension") }
            .first { !it.exists() }
        try {
            file.copyTo(copy)
        } catch (failure: IOException) {
            copy.delete()
            throw failure
        }
        index(copy.path)
        return null
    }

    private fun index(path: String) {
        val indexed = CountDownLatch(1)
        MediaScannerConnection.scanFile(context, arrayOf(path), null) { _, _ ->
            indexed.countDown()
        }
        indexed.await(10, TimeUnit.SECONDS)
    }

    @Suppress("DEPRECATION") // DATA is the only column that identifies a file across re-indexing.
    private fun scan(): List<Map<String, Any?>> {
        val hasKinds = Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q
        val hasExtendedTags = Build.VERSION.SDK_INT >= Build.VERSION_CODES.R
        val columns = buildList {
            addAll(
                listOf(
                    Media._ID, Media.DATA, Media.TITLE, Media.ARTIST, Media.ALBUM, Media.COMPOSER, Media.YEAR,
                    Media.TRACK, Media.DURATION, Media.SIZE, Media.DATE_MODIFIED, Media.MIME_TYPE, Media.IS_PODCAST,
                ),
            )
            if (hasKinds) add(Media.IS_AUDIOBOOK)
            if (hasExtendedTags) addAll(listOf(Media.ALBUM_ARTIST, Media.GENRE))
        }
        // Ringtones, alarms and voice messages are not part of a music library.
        val selection = buildList {
            add("${Media.IS_MUSIC} != 0")
            add("${Media.IS_PODCAST} != 0")
            if (hasKinds) add("${Media.IS_AUDIOBOOK} != 0")
        }.joinToString(" OR ")

        val cursor = checkNotNull(
            resolver.query(Media.EXTERNAL_CONTENT_URI, columns.toTypedArray(), selection, null, null),
        ) { "The media index is unavailable" }
        return cursor.use {
            val files = ArrayList<Map<String, Any?>>(it.count)
            while (it.moveToNext()) {
                val path = it.text(Media.DATA) ?: continue
                // MediaStore packs disc and track as DTTT.
                val track = it.number(Media.TRACK)?.toInt() ?: 0
                files += mapOf(
                    "path" to path,
                    "uri" to ContentUris.withAppendedId(Media.EXTERNAL_CONTENT_URI, it.number(Media._ID)!!).toString(),
                    "title" to (it.text(Media.TITLE) ?: path.substringAfterLast('/').substringBeforeLast('.')),
                    "artist" to it.text(Media.ARTIST),
                    "album" to it.text(Media.ALBUM),
                    "albumArtist" to if (hasExtendedTags) it.text(Media.ALBUM_ARTIST) else null,
                    "genre" to if (hasExtendedTags) it.text(Media.GENRE) else null,
                    "composer" to it.text(Media.COMPOSER),
                    "year" to it.number(Media.YEAR)?.takeIf { year -> year > 0 },
                    "track" to (track % 1000).takeIf { number -> number > 0 },
                    "disc" to (track / 1000).takeIf { number -> number > 0 },
                    "duration" to (it.number(Media.DURATION) ?: 0),
                    "size" to (it.number(Media.SIZE) ?: 0),
                    "modified" to (it.number(Media.DATE_MODIFIED) ?: 0) * 1000,
                    "mime" to (it.text(Media.MIME_TYPE) ?: ""),
                    "kind" to when {
                        hasKinds && it.number(Media.IS_AUDIOBOOK) == 1L -> "audiobook"
                        it.number(Media.IS_PODCAST) == 1L -> "podcast"
                        else -> "music"
                    },
                )
            }
            files
        }
    }

    @Suppress("DEPRECATION") // As above.
    private fun scanVideos(): List<Map<String, Any?>> {
        val columns = arrayOf(
            Video._ID, Video.DATA, Video.TITLE, Video.DURATION, Video.SIZE, Video.DATE_MODIFIED, Video.MIME_TYPE,
        )
        val cursor = resolver.query(Video.EXTERNAL_CONTENT_URI, columns, null, null, null) ?: return emptyList()
        return cursor.use {
            buildList {
                while (it.moveToNext()) {
                    val path = it.text(Video.DATA) ?: continue
                    val uri = ContentUris.withAppendedId(Video.EXTERNAL_CONTENT_URI, it.number(Video._ID)!!)
                    add(
                        mapOf(
                            "path" to path,
                            "uri" to uri.toString(),
                            "title" to (it.text(Video.TITLE) ?: path.substringAfterLast('/').substringBeforeLast('.')),
                            "duration" to (it.number(Video.DURATION) ?: 0),
                            "size" to (it.number(Video.SIZE) ?: 0),
                            "modified" to (it.number(Video.DATE_MODIFIED) ?: 0) * 1000,
                            "mime" to (it.text(Video.MIME_TYPE) ?: ""),
                            "kind" to "video",
                        ),
                    )
                }
            }
        }
    }

    private fun Cursor.text(column: String): String? =
        getString(getColumnIndexOrThrow(column))?.trim()?.takeUnless { it.isEmpty() || it == UNKNOWN }

    private fun Cursor.number(column: String): Long? =
        getColumnIndexOrThrow(column).let { if (isNull(it)) null else getLong(it) }

    private companion object {
        const val REQUEST_CODE = 0x4155
        const val EDIT_REQUEST_CODE = 0x4156
        const val UNKNOWN = "<unknown>"
    }
}

/** `null` if there is no cover; that is common and not an error. */
fun artworkOf(context: Context, uri: Uri, pixels: Int = 800): ByteArray? = try {
    // Files opened from other apps are not in the index, which makes the thumbnails.
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && uri.authority == MediaStore.AUTHORITY) {
        val bitmap = context.contentResolver.loadThumbnail(uri, Size(pixels, pixels), null)
        ByteArrayOutputStream().also { bitmap.compress(Bitmap.CompressFormat.JPEG, 88, it) }.toByteArray()
    } else {
        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(context, uri)
            retriever.embeddedPicture
        } finally {
            retriever.release()
        }
    }
} catch (_: Exception) {
    null
}
