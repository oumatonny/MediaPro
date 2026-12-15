package com.mediapro.mediapro

import android.content.ContentProvider
import android.content.ContentValues
import android.database.Cursor
import android.net.Uri
import android.os.Handler
import android.os.HandlerThread
import android.os.ParcelFileDescriptor
import android.os.ProxyFileDescriptorCallback
import android.os.storage.StorageManager
import android.system.ErrnoException
import android.system.OsConstants
import java.io.FileNotFoundException

/**
 * Streams decrypted vault items to the app's own player, without writing
 * plaintext anywhere: reads are decrypted chunk by chunk on demand through a
 * seekable proxy file descriptor.
 *
 * Not exported, and URIs carry a random token that only works while the
 * vault is unlocked ([VaultSession.tokens] is cleared on lock).
 */
class VaultProvider : ContentProvider() {
    private val thread by lazy { HandlerThread("vault-io").apply { start() } }
    private val handler by lazy { Handler(thread.looper) }

    override fun onCreate(): Boolean = true

    private fun entry(uri: Uri): Pair<String, String> {
        val token = uri.lastPathSegment ?: throw FileNotFoundException()
        return VaultSession.tokens[token] ?: throw FileNotFoundException()
    }

    override fun getType(uri: Uri): String? = runCatching { entry(uri).second }.getOrNull()

    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor {
        if (mode != "r") throw SecurityException("Read only")
        val (id, _) = entry(uri)
        val dek = VaultSession.dek() ?: throw FileNotFoundException()
        val context = context ?: throw FileNotFoundException()
        val reader = try {
            VaultCrypto.Reader(VaultStore(context).fileFor(id), dek)
        } catch (e: Exception) {
            throw FileNotFoundException()
        }
        val storage = context.getSystemService(StorageManager::class.java)
        return storage.openProxyFileDescriptor(
            ParcelFileDescriptor.MODE_READ_ONLY,
            object : ProxyFileDescriptorCallback() {
                override fun onGetSize(): Long = reader.size

                override fun onRead(offset: Long, size: Int, data: ByteArray): Int {
                    // Locking mid-playback cuts the stream off.
                    if (VaultSession.dek() == null) throw ErrnoException("onRead", OsConstants.EACCES)
                    return try {
                        synchronized(reader) { reader.read(offset, data, 0, size) }
                    } catch (e: Exception) {
                        throw ErrnoException("onRead", OsConstants.EIO)
                    }
                }

                override fun onRelease() {
                    synchronized(reader) { reader.close() }
                }
            },
            handler,
        )
    }

    override fun query(
        uri: Uri,
        projection: Array<out String>?,
        selection: String?,
        selectionArgs: Array<out String>?,
        sortOrder: String?,
    ): Cursor? = null

    override fun insert(uri: Uri, values: ContentValues?): Uri? = null

    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?): Int = 0

    override fun update(
        uri: Uri,
        values: ContentValues?,
        selection: String?,
        selectionArgs: Array<out String>?,
    ): Int = 0
}
