package app.aura.player

import android.content.ContentResolver
import android.content.ContentUris
import android.content.Context
import android.content.Intent
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.provider.MediaStore.Audio.Media
import android.provider.OpenableColumns
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * Hands files that other apps want to have played to Dart. Everything about them is untrusted: only content URIs
 * are accepted, so that no other app can point AURA at its own private files or at a web address.
 */
class OpenedFiles(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "app.aura/opened")
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var waiting: Uri? = null

    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method != "take") return@setMethodCallHandler result.notImplemented()
            val uri = waiting ?: return@setMethodCallHandler result.success(null)
            waiting = null
            worker.execute {
                val description = describe(uri)
                main.post { result.success(description) }
            }
        }
    }

    fun close() {
        channel.setMethodCallHandler(null)
        worker.shutdown()
    }

    fun offer(intent: Intent?) {
        if (intent?.action != Intent.ACTION_VIEW) return
        // Returning from the list of recent apps repeats the last intent, whose permission is long gone.
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return
        waiting = intent.data?.takeIf { it.scheme == ContentResolver.SCHEME_CONTENT } ?: return
        channel.invokeMethod("arrived", null)
    }

    private fun describe(uri: Uri): Map<String, Any?> {
        val tags = tags(uri)
        return tags + mapOf(
            "uri" to uri.toString(),
            "name" to attempt { displayName(uri) },
            "mime" to attempt { context.contentResolver.getType(uri) },
            "libraryUri" to attempt { libraryUri(uri) },
            "libraryPath" to attempt { libraryPath(uri) },
        )
    }

    private fun tags(uri: Uri): Map<String, Any?> {
        val retriever = MediaMetadataRetriever()
        return try {
            retriever.setDataSource(context, uri)
            fun text(key: Int) = retriever.extractMetadata(key)?.trim()?.ifEmpty { null }
            mapOf(
                "title" to text(MediaMetadataRetriever.METADATA_KEY_TITLE),
                "artist" to text(MediaMetadataRetriever.METADATA_KEY_ARTIST),
                "album" to text(MediaMetadataRetriever.METADATA_KEY_ALBUM),
                "duration" to text(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull(),
            )
        } catch (_: Exception) {
            emptyMap()
        } finally {
            attempt { retriever.release() }
        }
    }

    private fun displayName(uri: Uri): String? =
        context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
            if (it.moveToFirst()) it.getString(0) else null
        }

    /** The media index as such, and the "Audio" section of the system's file picker, both name the index entry. */
    private fun libraryUri(uri: Uri): String? {
        val id = when (uri.authority) {
            MediaStore.AUTHORITY -> ContentUris.parseId(uri)
            MEDIA_DOCUMENTS -> {
                val (type, number) = DocumentsContract.getDocumentId(uri).split(':', limit = 2)
                if (type == "audio") number.toLong() else return null
            }
            else -> return null
        }
        return ContentUris.withAppendedId(Media.EXTERNAL_CONTENT_URI, id).toString()
    }

    private fun libraryPath(uri: Uri): String? {
        if (uri.authority != STORAGE_DOCUMENTS) return null
        val (volume, path) = DocumentsContract.getDocumentId(uri).split(':', limit = 2)
        return if (volume == "primary") "/storage/emulated/0/$path" else "/storage/$volume/$path"
    }

    /** Senders answer such questions with whatever they like, or with an exception. */
    private fun <T> attempt(action: () -> T?): T? = try {
        action()
    } catch (_: Exception) {
        null
    }

    private companion object {
        const val MEDIA_DOCUMENTS = "com.android.providers.media.documents"
        const val STORAGE_DOCUMENTS = "com.android.externalstorage.documents"
    }
}
