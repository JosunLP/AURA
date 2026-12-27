package app.aura.player

import android.content.ContentProvider
import android.content.ContentUris
import android.content.ContentValues
import android.database.Cursor
import android.net.Uri
import android.os.Binder
import android.os.ParcelFileDescriptor
import android.provider.MediaStore.Audio.Media
import java.io.File
import java.io.FileNotFoundException

/**
 * Covers for the lists in a car, which fetches them itself. The last part of an address is the id of the file in the
 * system's media index. Whoever may not see the library does not get its covers either.
 */
class Covers : ContentProvider() {
    override fun onCreate() = true

    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor {
        val context = requireNotNull(context)
        if (!context.mayBrowse(callingPackage.orEmpty(), Binder.getCallingUid())) throw SecurityException("Not allowed")
        val id = uri.lastPathSegment?.toLongOrNull()
        if (mode != "r" || id == null) throw FileNotFoundException()
        val image = artworkOf(context, ContentUris.withAppendedId(Media.EXTERNAL_CONTENT_URI, id), PIXELS)
            ?: throw FileNotFoundException()
        val file = File.createTempFile("cover", null, context.cacheDir)
        try {
            file.writeBytes(image)
            return ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
        } finally {
            // What has been opened stays readable until it is closed.
            file.delete()
        }
    }

    override fun getType(uri: Uri) = "image/*"

    override fun query(
        uri: Uri,
        projection: Array<String>?,
        selection: String?,
        selectionArgs: Array<String>?,
        sortOrder: String?,
    ): Cursor? = null

    override fun insert(uri: Uri, values: ContentValues?): Uri? = null

    override fun update(uri: Uri, values: ContentValues?, selection: String?, selectionArgs: Array<String>?) = 0

    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<String>?) = 0

    private companion object {
        /** Lists show nothing larger. */
        const val PIXELS = 400
    }
}
