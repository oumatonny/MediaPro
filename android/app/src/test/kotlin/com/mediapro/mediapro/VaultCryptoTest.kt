package com.mediapro.mediapro

import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.io.RandomAccessFile
import java.security.SecureRandom
import javax.crypto.AEADBadTagException
import javax.crypto.spec.SecretKeySpec
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Test

class VaultCryptoTest {
    private val random = SecureRandom()
    private val dek = ByteArray(32).also { random.nextBytes(it) }

    private fun encryptToFile(plain: ByteArray, chunk: Int = 1024): File {
        val file = File.createTempFile("vault", ".mpv").apply { deleteOnExit() }
        file.outputStream().use { VaultCrypto.encrypt(dek, plain.inputStream(), it, chunk) }
        return file
    }

    private fun decrypt(file: File, key: ByteArray = dek): ByteArray =
        VaultCrypto.Reader(file, key).use { r ->
            ByteArrayOutputStream().also { r.copyTo(it) }.toByteArray()
        }

    @Test
    fun roundTripsVariousSizes() {
        for (size in listOf(0, 1, 1023, 1024, 1025, 4096, 10_000)) {
            val plain = ByteArray(size).also { random.nextBytes(it) }
            val file = encryptToFile(plain)
            assertArrayEquals("size $size", plain, decrypt(file))
            VaultCrypto.Reader(file, dek).use { assertEquals(size.toLong(), it.size) }
        }
    }

    @Test
    fun ciphertextDoesNotContainPlaintext() {
        val plain = "secret holiday photo ".repeat(200).toByteArray()
        val bytes = encryptToFile(plain).readBytes()
        assertFalse(String(bytes, Charsets.ISO_8859_1).contains("secret holiday"))
    }

    @Test
    fun randomAccessReadsMatch() {
        val plain = ByteArray(5000).also { random.nextBytes(it) }
        val file = encryptToFile(plain, chunk = 700)
        VaultCrypto.Reader(file, dek).use { r ->
            for (offset in listOf(0L, 699L, 700L, 1399L, 4990L)) {
                val buf = ByteArray(50)
                val n = r.read(offset, buf, 0, buf.size)
                val expected = plain.copyOfRange(offset.toInt(), minOf(plain.size, offset.toInt() + 50))
                assertEquals(expected.size, n)
                assertArrayEquals(expected, buf.copyOf(n))
            }
            assertEquals(0, r.read(5000, ByteArray(10), 0, 10))
        }
    }

    @Test
    fun flippedBitIsDetected() {
        val file = encryptToFile(ByteArray(3000).also { random.nextBytes(it) })
        RandomAccessFile(file, "rw").use { raf ->
            raf.seek(VaultCrypto.HEADER_SIZE + 10L)
            val b = raf.read()
            raf.seek(VaultCrypto.HEADER_SIZE + 10L)
            raf.write(b xor 1)
        }
        assertThrows(IOException::class.java) { decrypt(file) }
    }

    @Test
    fun truncationIsDetected() {
        val file = encryptToFile(ByteArray(3000).also { random.nextBytes(it) })
        // Drop the last chunk entirely: the new last chunk was not sealed as final.
        RandomAccessFile(file, "rw").use { it.setLength(VaultCrypto.HEADER_SIZE + 2L * (1024 + 16)) }
        assertThrows(IOException::class.java) { decrypt(file) }
    }

    @Test
    fun headerTamperingIsDetected() {
        val file = encryptToFile(ByteArray(100).also { random.nextBytes(it) })
        RandomAccessFile(file, "rw").use { raf ->
            raf.seek(10)
            val b = raf.read()
            raf.seek(10)
            raf.write(b xor 0x80) // salt byte
        }
        assertThrows(IOException::class.java) { decrypt(file) }
    }

    @Test
    fun wrongKeyFails() {
        val file = encryptToFile(ByteArray(100))
        val other = ByteArray(32).also { random.nextBytes(it) }
        assertThrows(IOException::class.java) { decrypt(file, other) }
    }

    @Test
    fun keyWrapRoundTripAndWrongKek() {
        val kek = SecretKeySpec(ByteArray(32).also { random.nextBytes(it) }, "AES")
        val blob = VaultCrypto.wrap(kek, dek, "label")
        assertArrayEquals(dek, VaultCrypto.unwrap(kek, blob, "label"))
        val wrong = SecretKeySpec(ByteArray(32).also { random.nextBytes(it) }, "AES")
        assertThrows(AEADBadTagException::class.java) { VaultCrypto.unwrap(wrong, blob, "label") }
        assertThrows(AEADBadTagException::class.java) { VaultCrypto.unwrap(kek, blob, "other") }
    }

    @Test
    fun sameContentEncryptsDifferently() {
        val plain = ByteArray(500)
        assertFalse(encryptToFile(plain).readBytes().contentEquals(encryptToFile(plain).readBytes()))
    }
}
