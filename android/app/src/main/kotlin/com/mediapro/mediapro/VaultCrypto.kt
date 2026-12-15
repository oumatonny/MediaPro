package com.mediapro.mediapro

import java.io.EOFException
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.security.SecureRandom
import javax.crypto.AEADBadTagException
import javax.crypto.Cipher
import javax.crypto.Mac
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

/**
 * Private Vault file format (version 1). Pure JVM code: unit-tested in
 * `src/test` without a device.
 *
 * ```
 * header  = "MPV1" | version (1 byte) | chunkSize (int32 BE) | salt (16 bytes)
 * chunk_i = AES-256-GCM(fileKey, nonce_i, plaintext_i, aad_i) (ciphertext + 16-byte tag)
 *
 * fileKey = HMAC-SHA256(DEK, "mediapro-vault-file-v1" | salt)   (one key per file)
 * nonce_i = 0x00000000 | i (int64 BE)                            (unique per key)
 * aad_i   = header | i (int64 BE) | final (1 byte: 1 on the last chunk)
 * ```
 *
 * - Every chunk authenticates the header, its own position and whether it is
 *   the last one, so modified, reordered, truncated or extended files fail
 *   to decrypt instead of returning altered data.
 * - Chunks allow random access, which video seeking needs, without ever
 *   writing plaintext to disk.
 * - Nonces never repeat: each file has its own random salt, and so its own
 *   key, and a counter numbers the chunks.
 */
object VaultCrypto {
    private val MAGIC = byteArrayOf('M'.code.toByte(), 'P'.code.toByte(), 'V'.code.toByte(), '1'.code.toByte())
    const val VERSION: Byte = 1
    const val HEADER_SIZE = 4 + 1 + 4 + 16
    const val TAG_SIZE = 16
    const val DEFAULT_CHUNK = 64 * 1024
    private const val MAX_CHUNK = 4 * 1024 * 1024
    private val FILE_KEY_LABEL = "mediapro-vault-file-v1".toByteArray()

    class Header(val chunkSize: Int, val salt: ByteArray) {
        fun bytes(): ByteArray = ByteBuffer.allocate(HEADER_SIZE)
            .put(MAGIC).put(VERSION).putInt(chunkSize).put(salt).array()

        companion object {
            fun parse(bytes: ByteArray): Header {
                if (bytes.size < HEADER_SIZE) throw IOException("Not a vault file")
                val buf = ByteBuffer.wrap(bytes)
                val magic = ByteArray(4).also { buf.get(it) }
                if (!magic.contentEquals(MAGIC)) throw IOException("Not a vault file")
                val version = buf.get()
                if (version != VERSION) throw IOException("Unsupported vault file version")
                val chunk = buf.int
                if (chunk <= 0 || chunk > MAX_CHUNK) throw IOException("Corrupt vault header")
                val salt = ByteArray(16).also { buf.get(it) }
                return Header(chunk, salt)
            }
        }
    }

    fun fileKey(dek: ByteArray, salt: ByteArray): SecretKeySpec {
        val mac = Mac.getInstance("HmacSHA256").apply { init(SecretKeySpec(dek, "HmacSHA256")) }
        mac.update(FILE_KEY_LABEL)
        val key = mac.doFinal(salt)
        return SecretKeySpec(key, "AES").also { key.fill(0) }
    }

    private fun nonce(index: Long): ByteArray =
        ByteBuffer.allocate(12).putInt(0).putLong(index).array()

    private fun aad(header: ByteArray, index: Long, last: Boolean): ByteArray =
        ByteBuffer.allocate(header.size + 9).put(header).putLong(index)
            .put(if (last) 1 else 0).array()

    /**
     * Encrypts [input] to [output]. Returns the number of plaintext bytes.
     * [onChunk] reports progress and may throw to cancel.
     */
    fun encrypt(
        dek: ByteArray,
        input: InputStream,
        output: OutputStream,
        chunkSize: Int = DEFAULT_CHUNK,
        random: SecureRandom = SecureRandom(),
        onChunk: (Long) -> Unit = {},
    ): Long {
        val salt = ByteArray(16).also { random.nextBytes(it) }
        val header = Header(chunkSize, salt).bytes()
        val key = fileKey(dek, salt)
        output.write(header)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        var current = readFully(input, chunkSize)
        var index = 0L
        var total = 0L
        while (true) {
            // Read ahead one chunk to know whether this one is the last.
            val next = if (current.size == chunkSize) readFully(input, chunkSize) else ByteArray(0)
            val last = next.isEmpty()
            cipher.init(Cipher.ENCRYPT_MODE, key, GCMParameterSpec(TAG_SIZE * 8, nonce(index)))
            cipher.updateAAD(aad(header, index, last))
            output.write(cipher.doFinal(current))
            total += current.size
            onChunk(total)
            current.fill(0)
            if (last) break
            current = next
            index++
        }
        return total
    }

    private fun readFully(input: InputStream, size: Int): ByteArray {
        val buf = ByteArray(size)
        var read = 0
        while (read < size) {
            val n = input.read(buf, read, size - read)
            if (n < 0) break
            read += n
        }
        return if (read == size) buf else buf.copyOf(read).also { buf.fill(0) }
    }

    /** Plaintext size from the ciphertext file size, or -1 if malformed. */
    fun plainSize(fileSize: Long, chunkSize: Int): Long {
        val body = fileSize - HEADER_SIZE
        if (body < TAG_SIZE) return -1
        val full = chunkSize + TAG_SIZE
        val chunks = (body + full - 1) / full
        val plain = body - chunks * TAG_SIZE
        return if (plain < 0) -1 else plain
    }

    /** Random-access decryption of one vault file. Not thread-safe. */
    class Reader(file: File, dek: ByteArray) : AutoCloseable {
        private val raf = RandomAccessFile(file, "r")
        private val header: ByteArray
        private val chunkSize: Int
        private val key: SecretKeySpec
        private val chunkCount: Long
        val size: Long
        private val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        private var cachedIndex = -1L
        private var cached = ByteArray(0)

        init {
            try {
                header = ByteArray(HEADER_SIZE)
                raf.seek(0)
                raf.readFully(header)
                val parsed = Header.parse(header)
                chunkSize = parsed.chunkSize
                key = fileKey(dek, parsed.salt)
                size = plainSize(raf.length(), chunkSize)
                if (size < 0) throw IOException("Corrupt vault file")
                val full = chunkSize + TAG_SIZE
                chunkCount = maxOf(1L, (raf.length() - HEADER_SIZE + full - 1) / full)
            } catch (e: EOFException) {
                raf.close()
                throw IOException("Corrupt vault file")
            } catch (e: IOException) {
                raf.close()
                throw e
            }
        }

        private fun chunk(index: Long): ByteArray {
            if (index == cachedIndex) return cached
            val full = (chunkSize + TAG_SIZE).toLong()
            val start = HEADER_SIZE + index * full
            val length = minOf(full, raf.length() - start).toInt()
            val data = ByteArray(length)
            raf.seek(start)
            raf.readFully(data)
            val last = index == chunkCount - 1
            cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(TAG_SIZE * 8, nonce(index)))
            cipher.updateAAD(aad(header, index, last))
            val plain = try {
                cipher.doFinal(data)
            } catch (e: AEADBadTagException) {
                throw IOException("Vault file failed authentication", e)
            }
            cached.fill(0)
            cached = plain
            cachedIndex = index
            return plain
        }

        /** Reads up to [length] bytes at [offset] into [dest]. Returns bytes read (0 at end). */
        fun read(offset: Long, dest: ByteArray, destOffset: Int, length: Int): Int {
            if (offset >= size || length <= 0) return 0
            var copied = 0
            var pos = offset
            while (copied < length && pos < size) {
                val index = pos / chunkSize
                val within = (pos % chunkSize).toInt()
                val plain = chunk(index)
                val n = minOf(plain.size - within, length - copied)
                if (n <= 0) break
                System.arraycopy(plain, within, dest, destOffset + copied, n)
                copied += n
                pos += n
            }
            return copied
        }

        /** Streams the whole plaintext to [out], verifying every chunk. */
        fun copyTo(out: OutputStream, onProgress: (Long) -> Unit = {}) {
            var pos = 0L
            val buf = ByteArray(chunkSize)
            if (size == 0L) chunk(0) // still authenticate an empty file
            while (pos < size) {
                val n = read(pos, buf, 0, buf.size)
                if (n <= 0) break
                out.write(buf, 0, n)
                pos += n
                onProgress(pos)
            }
            buf.fill(0)
        }

        override fun close() {
            cached.fill(0)
            raf.close()
        }
    }

    /** Encrypts a small blob (the index) in one call; same format. */
    fun sealBytes(dek: ByteArray, plain: ByteArray, out: OutputStream) {
        encrypt(dek, plain.inputStream(), out)
    }

    fun openBytes(dek: ByteArray, file: File): ByteArray = Reader(file, dek).use { r ->
        val out = java.io.ByteArrayOutputStream(r.size.toInt())
        r.copyTo(out)
        out.toByteArray()
    }

    /** AES-GCM wrap of a key: returns nonce (12) | ciphertext+tag. */
    fun wrap(kek: SecretKeySpec, key: ByteArray, label: String): ByteArray {
        val iv = ByteArray(12).also { SecureRandom().nextBytes(it) }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, kek, GCMParameterSpec(128, iv))
        cipher.updateAAD(label.toByteArray())
        return iv + cipher.doFinal(key)
    }

    /** Inverse of [wrap]; throws [AEADBadTagException] for a wrong key. */
    fun unwrap(kek: SecretKeySpec, blob: ByteArray, label: String): ByteArray {
        if (blob.size < 12 + TAG_SIZE) throw IOException("Corrupt key blob")
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, kek, GCMParameterSpec(128, blob, 0, 12))
        cipher.updateAAD(label.toByteArray())
        return cipher.doFinal(blob, 12, blob.size - 12)
    }
}
