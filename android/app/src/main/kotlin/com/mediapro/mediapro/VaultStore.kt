package com.mediapro.mediapro

import android.content.ContentResolver
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.StatFs
import android.provider.OpenableColumns
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.security.SecureRandom
import java.util.concurrent.ConcurrentHashMap
import org.json.JSONArray
import org.json.JSONObject

/**
 * The unlocked state: the data key and the short-lived playback tokens.
 * Memory only; [lock] wipes it.
 */
object VaultSession {
    @Volatile private var key: ByteArray? = null

    /** token -> (item id, MIME type); valid until the vault locks. */
    val tokens = ConcurrentHashMap<String, Pair<String, String>>()

    fun dek(): ByteArray? = key

    fun unlock(dek: ByteArray) {
        key?.let { if (it !== dek) it.fill(0) }
        key = dek
    }

    fun lock() {
        tokens.clear()
        key?.fill(0)
        key = null
    }

    fun requireDek(): ByteArray = key ?: throw VaultLockedException()
}

class VaultLockedException : IllegalStateException("Vault is locked")

/** Not enough free space to import safely. */
class LowStorageException : IOException("Not enough storage")

/**
 * Encrypted files and their encrypted index, in `noBackupFilesDir/vault`:
 * app-private (no other app or the media scanner can read it) and excluded
 * from Android backups. File names on disk are random ids; real names,
 * types and folders exist only inside the encrypted index.
 */
class VaultStore(private val context: Context) {
    private val dir = File(context.noBackupFilesDir, "vault").apply { mkdirs() }
    private val indexFile = File(dir, "index.mpv")
    private val resolver: ContentResolver get() = context.contentResolver
    private val random = SecureRandom()

    private fun itemFile(id: String) = File(dir, "$id.mpv")

    private fun newId(): String {
        val b = ByteArray(16).also { random.nextBytes(it) }
        return b.joinToString("") { "%02x".format(it) }
    }

    // ---- index -----------------------------------------------------------

    @Synchronized
    fun readIndex(): JSONObject {
        val dek = VaultSession.requireDek()
        if (!indexFile.exists()) return emptyIndex()
        val bytes = VaultCrypto.openBytes(dek, indexFile)
        return try {
            JSONObject(String(bytes, Charsets.UTF_8))
        } finally {
            bytes.fill(0)
        }
    }

    private fun emptyIndex() = JSONObject()
        .put("version", 1)
        .put("folders", JSONArray())
        .put("items", JSONArray())

    @Synchronized
    private fun writeIndex(index: JSONObject) {
        val dek = VaultSession.requireDek()
        val tmp = File(dir, "index.tmp")
        val plain = index.toString().toByteArray(Charsets.UTF_8)
        try {
            tmp.outputStream().use { out ->
                VaultCrypto.sealBytes(dek, plain, out)
                out.fd.sync()
            }
        } finally {
            plain.fill(0)
        }
        if (!tmp.renameTo(indexFile)) {
            indexFile.delete()
            if (!tmp.renameTo(indexFile)) throw IOException("Could not save vault index")
        }
    }

    @Synchronized
    private fun update(block: (JSONObject) -> Unit): JSONObject {
        val index = readIndex()
        block(index)
        writeIndex(index)
        return index
    }

    /**
     * Removes leftovers of interrupted imports and files missing from the
     * index (e.g. the app was killed between writing a file and saving the
     * index). Runs after each unlock.
     */
    @Synchronized
    fun cleanup() {
        val ids = mutableSetOf<String>()
        val items = readIndex().getJSONArray("items")
        for (i in 0 until items.length()) ids += items.getJSONObject(i).getString("id")
        dir.listFiles()?.forEach { f ->
            val orphan = f.name.endsWith(".part") || f.name == "index.tmp" ||
                (f.name.endsWith(".mpv") && f != indexFile && f.name.removeSuffix(".mpv") !in ids)
            if (orphan) f.delete()
        }
    }

    fun list(): Map<String, Any?> {
        val index = readIndex()
        return mapOf(
            "folders" to jsonList(index.getJSONArray("folders")),
            "items" to jsonList(index.getJSONArray("items")),
        )
    }

    private fun jsonList(array: JSONArray): List<Map<String, Any?>> =
        (0 until array.length()).map { i ->
            val o = array.getJSONObject(i)
            o.keys().asSequence().associateWith { k -> if (o.isNull(k)) null else o.get(k) }
        }

    // ---- folders ---------------------------------------------------------

    fun createFolder(name: String): String {
        val id = newId()
        update { it.getJSONArray("folders").put(JSONObject().put("id", id).put("name", name)) }
        return id
    }

    fun renameFolder(id: String, name: String) {
        update { index ->
            val folders = index.getJSONArray("folders")
            for (i in 0 until folders.length()) {
                val f = folders.getJSONObject(i)
                if (f.getString("id") == id) f.put("name", name)
            }
        }
    }

    /** Deletes the folder; its items move to the top level (not deleted). */
    fun deleteFolder(id: String) {
        update { index ->
            index.put("folders", filter(index.getJSONArray("folders")) { it.getString("id") != id })
            val items = index.getJSONArray("items")
            for (i in 0 until items.length()) {
                val item = items.getJSONObject(i)
                if (item.optString("folder") == id) item.put("folder", JSONObject.NULL)
            }
        }
    }

    fun moveItems(ids: List<String>, folder: String?) {
        update { index ->
            val items = index.getJSONArray("items")
            for (i in 0 until items.length()) {
                val item = items.getJSONObject(i)
                if (item.getString("id") in ids) item.put("folder", folder ?: JSONObject.NULL)
            }
        }
    }

    fun renameItem(id: String, name: String) {
        update { index ->
            val items = index.getJSONArray("items")
            for (i in 0 until items.length()) {
                val item = items.getJSONObject(i)
                if (item.getString("id") == id) item.put("name", name)
            }
        }
    }

    private fun filter(array: JSONArray, keep: (JSONObject) -> Boolean): JSONArray {
        val out = JSONArray()
        for (i in 0 until array.length()) {
            val o = array.getJSONObject(i)
            if (keep(o)) out.put(o)
        }
        return out
    }

    // ---- import / export -------------------------------------------------

    /** Encrypts the document at [uri] into the vault. Returns the new item. */
    fun import(
        uri: Uri,
        folder: String?,
        onProgress: (Long, Long) -> Unit,
        cancelled: () -> Boolean,
    ): Map<String, Any?> {
        val dek = VaultSession.requireDek()
        var name = "Untitled"
        var size = -1L
        resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE), null, null, null)
            ?.use { c ->
                if (c.moveToFirst()) {
                    c.getString(0)?.let { name = it }
                    if (!c.isNull(1)) size = c.getLong(1)
                }
            }
        val mime = resolver.getType(uri) ?: "application/octet-stream"
        // Ciphertext is slightly larger than the plaintext; keep a margin.
        val free = StatFs(dir.path).availableBytes
        if (size >= 0 && free < size + size / 50 + MIN_FREE) throw LowStorageException()

        val id = newId()
        val part = File(dir, "$id.part")
        try {
            val input = resolver.openInputStream(uri) ?: throw IOException("Cannot open file")
            val written = input.use { inp ->
                part.outputStream().use { out ->
                    val total = VaultCrypto.encrypt(dek, inp, out) { done ->
                        if (cancelled()) throw ImportCancelled()
                        onProgress(done, size)
                    }
                    out.fd.sync()
                    total
                }
            }
            if (!part.renameTo(itemFile(id))) throw IOException("Could not save file")
            val item = JSONObject()
                .put("id", id)
                .put("name", name)
                .put("mime", mime)
                .put("size", written)
                .put("folder", folder ?: JSONObject.NULL)
                .put("added", System.currentTimeMillis())
            update { it.getJSONArray("items").put(item) }
            return item.keys().asSequence().associateWith { k -> if (item.isNull(k)) null else item.get(k) }
        } catch (e: Exception) {
            part.delete()
            itemFile(id).delete()
            throw e
        }
    }

    /** Decrypts an item into a document the user created (SAF). */
    fun export(id: String, target: Uri, onProgress: (Long) -> Unit) {
        val dek = VaultSession.requireDek()
        val out = resolver.openOutputStream(target, "w") ?: throw IOException("Cannot write")
        try {
            out.use { o -> VaultCrypto.Reader(itemFile(id), dek).use { it.copyTo(o, onProgress) } }
        } catch (e: Exception) {
            // Never leave a partly decrypted copy behind.
            runCatching { android.provider.DocumentsContract.deleteDocument(resolver, target) }
            throw e
        }
    }

    fun item(id: String): JSONObject? {
        val items = readIndex().getJSONArray("items")
        for (i in 0 until items.length()) {
            val o = items.getJSONObject(i)
            if (o.getString("id") == id) return o
        }
        return null
    }

    /** Permanently deletes items: ciphertext and index entries. */
    fun delete(ids: List<String>) {
        update { index ->
            index.put("items", filter(index.getJSONArray("items")) { it.getString("id") !in ids })
        }
        ids.forEach { itemFile(it).delete() }
    }

    /** Whole plaintext in memory (photos, documents); capped. */
    fun readBytes(id: String, max: Long = 80L * 1024 * 1024): ByteArray {
        val dek = VaultSession.requireDek()
        return VaultCrypto.Reader(itemFile(id), dek).use { r ->
            if (r.size > max) throw IOException("Too large to preview")
            val out = ByteArrayOutputStream(r.size.toInt())
            r.copyTo(out)
            out.toByteArray()
        }
    }

    /** In-memory JPEG preview. Nothing is cached on disk. */
    fun thumbnail(id: String, mime: String, size: Int): ByteArray? {
        val bitmap: Bitmap? = when {
            mime.startsWith("image/") -> {
                val bytes = readBytes(id)
                try {
                    val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                    BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
                    var sample = 1
                    while (maxOf(bounds.outWidth, bounds.outHeight) / (sample * 2) >= size) sample *= 2
                    BitmapFactory.decodeByteArray(
                        bytes, 0, bytes.size, BitmapFactory.Options().apply { inSampleSize = sample },
                    )
                } finally {
                    bytes.fill(0)
                }
            }
            mime.startsWith("video/") -> {
                val retriever = MediaMetadataRetriever()
                try {
                    retriever.setDataSource(context, playbackUri(id, mime))
                    retriever.getFrameAtTime(1_000_000)?.let { frame ->
                        val scale = size.toFloat() / maxOf(frame.width, frame.height)
                        if (scale < 1f) {
                            Bitmap.createScaledBitmap(
                                frame, (frame.width * scale).toInt().coerceAtLeast(1),
                                (frame.height * scale).toInt().coerceAtLeast(1), true,
                            ).also { if (it != frame) frame.recycle() }
                        } else {
                            frame
                        }
                    }
                } catch (e: Exception) {
                    null
                } finally {
                    retriever.release()
                }
            }
            else -> null
        }
        bitmap ?: return null
        val out = ByteArrayOutputStream()
        bitmap.compress(Bitmap.CompressFormat.JPEG, 80, out)
        bitmap.recycle()
        return out.toByteArray()
    }

    /** A content URI that streams the decrypted item while unlocked. */
    fun playbackUri(id: String, mime: String): Uri {
        VaultSession.requireDek()
        val token = newId()
        VaultSession.tokens[token] = id to mime
        return Uri.parse("content://${context.packageName}.vault/$token")
    }

    fun fileFor(id: String): File = itemFile(id)

    /** Deletes every vault file. */
    @Synchronized
    fun wipe() {
        dir.listFiles()?.forEach { it.delete() }
    }

    fun usage(): Long = dir.listFiles()?.sumOf { it.length() } ?: 0L

    class ImportCancelled : IOException("Cancelled")

    companion object {
        private const val MIN_FREE = 50L * 1024 * 1024
    }
}
