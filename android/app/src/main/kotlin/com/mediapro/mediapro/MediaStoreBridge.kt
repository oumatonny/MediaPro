package com.mediapro.mediapro

import android.content.ContentResolver
import android.content.ContentUris
import android.content.Context
import android.database.Cursor
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageDecoder
import android.graphics.Matrix
import android.media.ExifInterface
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import android.util.Size
import java.io.ByteArrayOutputStream
import java.io.File

/**
 * Read-only access to Android's shared media index (MediaStore).
 *
 * Only what the granted media permissions expose is returned: no file-system
 * walking, no other apps' private storage. Items in folders containing a
 * `.nomedia` file are not indexed by Android and so never appear here.
 */
class MediaStoreBridge(private val context: Context) {
    private val resolver: ContentResolver get() = context.contentResolver

    /** Internal storage plus any mounted SD cards (Android 10+). */
    private fun volumes(): List<String> =
        if (Build.VERSION.SDK_INT >= 29) {
            MediaStore.getExternalVolumeNames(context).toList()
        } else {
            listOf("external")
        }

    private fun collection(kind: String, volume: String): Uri = when (kind) {
        "video" -> MediaStore.Video.Media.getContentUri(volume)
        "audio" -> MediaStore.Audio.Media.getContentUri(volume)
        "image" -> MediaStore.Images.Media.getContentUri(volume)
        else -> throw IllegalArgumentException("Unknown kind")
    }

    /** Running scans, so the user can cancel one. */
    val scans = java.util.concurrent.ConcurrentHashMap<String, android.os.CancellationSignal>()

    fun query(kind: String, scanId: String? = null): List<Map<String, Any?>> {
        val signal = android.os.CancellationSignal()
        if (scanId != null) scans[scanId] = signal
        try {
            return queryInner(kind, signal)
        } finally {
            if (scanId != null) scans.remove(scanId)
        }
    }

    private fun queryInner(kind: String, signal: android.os.CancellationSignal): List<Map<String, Any?>> {
        val modern = Build.VERSION.SDK_INT >= 29
        val columns = mutableListOf(
            MediaStore.MediaColumns._ID,
            MediaStore.MediaColumns.DISPLAY_NAME,
            MediaStore.MediaColumns.TITLE,
            MediaStore.MediaColumns.SIZE,
            MediaStore.MediaColumns.DATE_ADDED,
            MediaStore.MediaColumns.DATE_MODIFIED,
            MediaStore.MediaColumns.MIME_TYPE,
        )
        if (modern) {
            columns += MediaStore.MediaColumns.RELATIVE_PATH
        } else {
            @Suppress("DEPRECATION")
            columns += MediaStore.MediaColumns.DATA
        }
        if (kind != "audio") {
            columns += MediaStore.MediaColumns.WIDTH
            columns += MediaStore.MediaColumns.HEIGHT
        }
        if (kind != "image") columns += "duration"
        var selection: String? = null
        if (kind == "audio") {
            columns += MediaStore.Audio.AudioColumns.ARTIST
            columns += MediaStore.Audio.AudioColumns.ALBUM
            // Ringtones, alarms and notification sounds are not music.
            selection = "${MediaStore.Audio.AudioColumns.IS_RINGTONE} = 0 AND " +
                "${MediaStore.Audio.AudioColumns.IS_NOTIFICATION} = 0 AND " +
                "${MediaStore.Audio.AudioColumns.IS_ALARM} = 0"
        }

        val out = ArrayList<Map<String, Any?>>()
        for (volume in volumes()) {
            val base = collection(kind, volume)
            val cursor = try {
                resolver.query(
                    base,
                    columns.toTypedArray(),
                    selection,
                    null,
                    "${MediaStore.MediaColumns.DATE_ADDED} DESC",
                    signal,
                )
            } catch (e: IllegalArgumentException) {
                null // Volume went away (SD card removed) between listing and query.
            } ?: continue
            cursor.use { c ->
                val id = c.getColumnIndexOrThrow(MediaStore.MediaColumns._ID)
                while (c.moveToNext()) {
                    val itemId = c.getLong(id)
                    val folder = if (modern) {
                        c.str(MediaStore.MediaColumns.RELATIVE_PATH)?.trimEnd('/') ?: ""
                    } else {
                        @Suppress("DEPRECATION")
                        legacyFolder(c.str(MediaStore.MediaColumns.DATA))
                    }
                    out += mapOf(
                        "uri" to ContentUris.withAppendedId(base, itemId).toString(),
                        "name" to (c.str(MediaStore.MediaColumns.DISPLAY_NAME) ?: ""),
                        "title" to c.str(MediaStore.MediaColumns.TITLE),
                        "size" to c.long(MediaStore.MediaColumns.SIZE),
                        "dateAdded" to c.long(MediaStore.MediaColumns.DATE_ADDED),
                        "dateModified" to c.long(MediaStore.MediaColumns.DATE_MODIFIED),
                        "mime" to c.str(MediaStore.MediaColumns.MIME_TYPE),
                        "folder" to folder,
                        "volume" to volume,
                        "width" to c.long(MediaStore.MediaColumns.WIDTH),
                        "height" to c.long(MediaStore.MediaColumns.HEIGHT),
                        "duration" to c.long("duration"),
                        "artist" to c.str(MediaStore.Audio.AudioColumns.ARTIST),
                        "album" to c.str(MediaStore.Audio.AudioColumns.ALBUM),
                    )
                }
            }
        }
        return out
    }

    /** False when the file behind [uriString] was deleted or moved away. */
    fun exists(uriString: String): Boolean = try {
        resolver.query(Uri.parse(uriString), arrayOf(android.provider.OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { it.moveToFirst() } ?: false
    } catch (e: Exception) {
        false
    }

    /** Small text files (subtitles) chosen by the user; capped at 4 MB. */
    fun readText(uriString: String): String {
        val input = resolver.openInputStream(Uri.parse(uriString)) ?: throw java.io.IOException("Cannot open")
        input.use {
            val bytes = it.readBytes()
            if (bytes.size > 4 * 1024 * 1024) throw java.io.IOException("Too large")
            // Strip a UTF-8 byte-order mark.
            val start = if (bytes.size >= 3 && bytes[0] == 0xEF.toByte() &&
                bytes[1] == 0xBB.toByte() && bytes[2] == 0xBF.toByte()) 3 else 0
            return String(bytes, start, bytes.size - start, Charsets.UTF_8)
        }
    }

    /**
     * Content fingerprint for duplicate detection: SHA-256 over the size and
     * the first and last 1 MB. Computed on the phone; nothing leaves it.
     */
    fun fingerprint(uriString: String): String? = try {
        val uri = Uri.parse(uriString)
        val digest = java.security.MessageDigest.getInstance("SHA-256")
        resolver.openFileDescriptor(uri, "r")?.use { pfd ->
            java.io.FileInputStream(pfd.fileDescriptor).channel.use { ch ->
                val size = ch.size()
                digest.update(java.nio.ByteBuffer.allocate(8).putLong(size).array())
                val window = 1024 * 1024
                val buf = java.nio.ByteBuffer.allocate(window)
                ch.position(0); ch.read(buf); buf.flip(); digest.update(buf)
                if (size > window) {
                    buf.clear(); ch.position(maxOf(window.toLong(), size - window)); ch.read(buf); buf.flip()
                    digest.update(buf)
                }
            }
        }
        digest.digest().joinToString("") { "%02x".format(it) }
    } catch (e: Exception) {
        null
    }

    /**
     * Android 11+: a system dialog where the user confirms deleting the
     * given media. Returns null on older versions (not supported).
     */
    fun deleteRequest(uris: List<String>): android.app.PendingIntent? =
        if (Build.VERSION.SDK_INT >= 30) {
            MediaStore.createDeleteRequest(resolver, uris.map { Uri.parse(it) })
        } else {
            null
        }

    /** "/storage/emulated/0/DCIM/Camera/x.jpg" -> "DCIM/Camera". */
    private fun legacyFolder(path: String?): String {
        val parent = path?.let { File(it).parent } ?: return ""
        val match = Regex("^/storage/(emulated/\\d+|[^/]+)/?").find(parent)
        return if (match != null) parent.substring(match.range.last + 1) else parent.trimStart('/')
    }

    /** Small preview as JPEG, or null when the item has none (e.g. a song without artwork). */
    fun thumbnail(uriString: String, kind: String, size: Int): ByteArray? {
        val uri = Uri.parse(uriString)
        val bitmap = try {
            if (Build.VERSION.SDK_INT >= 29) {
                resolver.loadThumbnail(uri, Size(size, size), null)
            } else {
                legacyThumbnail(uri, kind, size)
            }
        } catch (e: Exception) {
            null
        } ?: return null
        return bitmap.toJpeg(85)
    }

    /** A photo decoded to at most [maxSide] pixels, upright, as JPEG. */
    fun image(uriString: String, maxSide: Int): ByteArray? {
        val bitmap = try {
            decodeImage(Uri.parse(uriString), maxSide)
        } catch (e: Exception) {
            null
        } ?: return null
        return bitmap.toJpeg(90)
    }

    @Suppress("DEPRECATION")
    private fun legacyThumbnail(uri: Uri, kind: String, size: Int): Bitmap? = when (kind) {
        "video" -> MediaStore.Video.Thumbnails.getThumbnail(
            resolver, ContentUris.parseId(uri), MediaStore.Video.Thumbnails.MINI_KIND, null,
        )
        "image" -> decodeImage(uri, size)
        "audio" -> {
            val retriever = MediaMetadataRetriever()
            try {
                retriever.setDataSource(context, uri)
                retriever.embeddedPicture?.let { decodeSampled(it, size) }
            } finally {
                retriever.release()
            }
        }
        else -> null
    }

    private fun decodeImage(uri: Uri, maxSide: Int): Bitmap? {
        if (Build.VERSION.SDK_INT >= 28) {
            // ImageDecoder handles HEIC and applies EXIF rotation.
            val source = ImageDecoder.createSource(resolver, uri)
            return ImageDecoder.decodeBitmap(source) { decoder, info, _ ->
                val w = info.size.width
                val h = info.size.height
                val scale = maxSide.toFloat() / maxOf(w, h)
                if (scale < 1f) {
                    decoder.setTargetSize(maxOf(1, (w * scale).toInt()), maxOf(1, (h * scale).toInt()))
                }
                decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
            }
        }
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        resolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, bounds) }
        val options = BitmapFactory.Options().apply {
            inSampleSize = sampleSize(bounds.outWidth, bounds.outHeight, maxSide)
        }
        val bitmap = resolver.openInputStream(uri)?.use {
            BitmapFactory.decodeStream(it, null, options)
        } ?: return null
        val orientation = resolver.openInputStream(uri)?.use {
            ExifInterface(it).getAttributeInt(
                ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL,
            )
        } ?: ExifInterface.ORIENTATION_NORMAL
        val degrees = when (orientation) {
            ExifInterface.ORIENTATION_ROTATE_90 -> 90f
            ExifInterface.ORIENTATION_ROTATE_180 -> 180f
            ExifInterface.ORIENTATION_ROTATE_270 -> 270f
            else -> 0f
        }
        if (degrees == 0f) return bitmap
        val rotated = Bitmap.createBitmap(
            bitmap, 0, 0, bitmap.width, bitmap.height,
            Matrix().apply { postRotate(degrees) }, true,
        )
        if (rotated != bitmap) bitmap.recycle()
        return rotated
    }

    private fun decodeSampled(bytes: ByteArray, maxSide: Int): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        val options = BitmapFactory.Options().apply {
            inSampleSize = sampleSize(bounds.outWidth, bounds.outHeight, maxSide)
        }
        return BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
    }

    private fun sampleSize(width: Int, height: Int, maxSide: Int): Int {
        var sample = 1
        while (maxOf(width, height) / (sample * 2) >= maxSide) sample *= 2
        return sample
    }

    private fun Bitmap.toJpeg(quality: Int): ByteArray {
        val out = ByteArrayOutputStream()
        compress(Bitmap.CompressFormat.JPEG, quality, out)
        recycle()
        return out.toByteArray()
    }

    private fun Cursor.str(column: String): String? {
        val i = getColumnIndex(column)
        return if (i < 0 || isNull(i)) null else getString(i)
    }

    private fun Cursor.long(column: String): Long {
        val i = getColumnIndex(column)
        return if (i < 0 || isNull(i)) 0L else getLong(i)
    }
}
