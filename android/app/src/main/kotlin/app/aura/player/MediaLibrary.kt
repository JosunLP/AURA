package app.aura.player

import android.Manifest
import android.app.Activity
import android.app.RecoverableSecurityException
import android.content.ContentUris
import android.content.IntentSender
import android.content.pm.PackageManager
import android.database.Cursor
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.MediaStore.Audio.Media
import android.util.Size
import androidx.annotation.RequiresApi
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.IOException
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/** Reads the system's media index for Dart's `MediaStoreSource`. */
class MediaLibrary(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "app.aura/media")
    private val resolver = activity.applicationContext.contentResolver

    /** Separate threads, so that covers keep appearing while a large library is being scanned. */
    private val scanner = Executors.newSingleThreadExecutor()
    private val artwork = Executors.newFixedThreadPool(2)
    private val main = Handler(Looper.getMainLooper())
    private var pendingRequest: MethodChannel.Result? = null
    private var pendingEdit: Pair<MethodChannel.Result, List<Uri>>? = null

    private val permission =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) Manifest.permission.READ_MEDIA_AUDIO
        else Manifest.permission.READ_EXTERNAL_STORAGE

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "hasAccess" -> result.success(hasAccess())
                "requestAccess" -> requestAccess(result)
                "scan" -> scanner.execute { answer(result) { scan() } }
                "artwork" -> artwork.execute { answer(result) { artwork(Uri.parse(call.arguments as String)) } }
                "requestEdit" -> requestEdit(result, call.arguments<List<String>>()!!.map(Uri::parse))
                "copyOut" -> scanner.execute {
                    answer(result) {
                        copyOut(Uri.parse(call.argument("uri")!!), File(call.argument<String>("target")!!))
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

    fun close() {
        channel.setMethodCallHandler(null)
        scanner.shutdown()
        artwork.shutdown()
    }

    private fun answer(result: MethodChannel.Result, action: () -> Any?) {
        val outcome = runCatching(action)
        main.post {
            outcome.fold(result::success) { result.error("failed", it.javaClass.simpleName, null) }
        }
    }

    private fun hasAccess() = activity.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    private fun requestAccess(result: MethodChannel.Result) {
        if (hasAccess()) return result.success(true)
        pendingRequest?.success(false)
        pendingRequest = result
        activity.requestPermissions(arrayOf(permission), REQUEST_CODE)
    }

    fun onPermissionResult(requestCode: Int) {
        if (requestCode == EDIT_REQUEST_CODE) return finishEditRequest(mayWriteStorage())
        if (requestCode != REQUEST_CODE) return
        pendingRequest?.success(hasAccess())
        pendingRequest = null
    }

    // ---- Changing files. Every system version has its own way of asking the user.

    private fun mayWriteStorage() =
        activity.checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED

    private fun requestEdit(result: MethodChannel.Result, uris: List<Uri>) {
        finishEditRequest(false)
        pendingEdit = result to uris
        try {
            when {
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.R ->
                    ask(MediaStore.createWriteRequest(resolver, uris).intentSender)
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q -> requestNextEdit(uris)
                mayWriteStorage() -> finishEditRequest(true)
                else -> activity.requestPermissions(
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
        activity.startIntentSenderForResult(sender, EDIT_REQUEST_CODE, null, 0, 0, 0)

    fun onActivityResult(requestCode: Int, resultCode: Int) {
        if (requestCode != EDIT_REQUEST_CODE) return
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
    }

    private fun finishEditRequest(granted: Boolean) {
        pendingEdit?.first?.success(granted)
        pendingEdit = null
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
        val indexed = CountDownLatch(1)
        MediaScannerConnection.scanFile(activity.applicationContext, arrayOf(path), null) { _, _ ->
            indexed.countDown()
        }
        indexed.await(10, TimeUnit.SECONDS)
        return null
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

    private fun Cursor.text(column: String): String? =
        getString(getColumnIndexOrThrow(column))?.trim()?.takeUnless { it.isEmpty() || it == UNKNOWN }

    private fun Cursor.number(column: String): Long? =
        getColumnIndexOrThrow(column).let { if (isNull(it)) null else getLong(it) }

    /** `null` if there is no cover; that is common and not an error. */
    private fun artwork(uri: Uri): ByteArray? = try {
        // Files opened from other apps are not in the index, which makes the thumbnails.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && uri.authority == MediaStore.AUTHORITY) {
            val bitmap = resolver.loadThumbnail(uri, Size(ARTWORK_PIXELS, ARTWORK_PIXELS), null)
            ByteArrayOutputStream().also { bitmap.compress(Bitmap.CompressFormat.JPEG, 88, it) }.toByteArray()
        } else {
            val retriever = MediaMetadataRetriever()
            try {
                retriever.setDataSource(activity.applicationContext, uri)
                retriever.embeddedPicture
            } finally {
                retriever.release()
            }
        }
    } catch (_: Exception) {
        null
    }

    private companion object {
        const val REQUEST_CODE = 0x4155
        const val EDIT_REQUEST_CODE = 0x4156
        const val ARTWORK_PIXELS = 800
        const val UNKNOWN = "<unknown>"
    }
}
