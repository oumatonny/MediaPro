package com.mediapro.mediapro

import android.content.Context
import android.os.Build
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.security.keystore.StrongBoxUnavailableException
import android.util.Base64
import java.security.KeyStore
import java.security.MessageDigest
import java.security.SecureRandom
import javax.crypto.KeyGenerator
import javax.crypto.Mac
import javax.crypto.SecretKey
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.PBEKeySpec
import javax.crypto.spec.SecretKeySpec

/**
 * PIN lock and key management for the Private Vault.
 *
 * The PIN is never stored. From it we derive
 *
 *   P        = PBKDF2-HMAC-SHA256(PIN, salt, ITERATIONS)
 *   verifier = HMAC-SHA256(K_keystore, P)
 *   KEK      = HMAC-SHA256(K_keystore, "mediapro-vault-kek-v1" | P)
 *
 * K_keystore is a non-exportable HMAC key in the Android Keystore (StrongBox
 * when available), so every PIN guess needs this phone's Keystore: copying
 * the app's data elsewhere is not enough to brute-force it offline. On the
 * phone, guesses are throttled with growing lockouts.
 *
 * The vault's data key (DEK, 256-bit random) encrypts the files (see
 * [VaultCrypto]). It is stored only wrapped: with the KEK (PIN unlock) and,
 * optionally, with a biometric-bound Keystore key ([VaultBiometric]). The
 * unwrapped DEK lives only in memory ([VaultSession]) while unlocked.
 *
 * See docs/vault-threat-model.md.
 */
class VaultLock(context: Context) {
    private val prefs =
        context.getSharedPreferences("mediapro_vault_lock", Context.MODE_PRIVATE)

    fun hasPin(): Boolean = prefs.contains(KEY_VERIFIER)

    /**
     * Sets a new PIN. On first setup a new data key is created; when
     * changing the PIN the vault must be unlocked, and the same data key is
     * re-wrapped (files are not re-encrypted).
     */
    fun setPin(pin: String) {
        require(pin.length in MIN_PIN..MAX_PIN && pin.all { it.isDigit() }) {
            "PIN must be $MIN_PIN-$MAX_PIN digits"
        }
        val existing = VaultSession.dek()
        if (existing == null && prefs.contains(KEY_WRAPPED_DEK)) {
            throw IllegalStateException("Unlock the vault before changing the PIN")
        }
        val dek = existing ?: ByteArray(32).also { SecureRandom().nextBytes(it) }
        val salt = ByteArray(16).also { SecureRandom().nextBytes(it) }
        val keys = derive(pin, salt, ITERATIONS, checkNotNull(pepperKey(create = true)))
        val wrapped = VaultCrypto.wrap(keys.second, dek, DEK_LABEL)
        prefs.edit()
            .putString(KEY_SALT, b64(salt))
            .putString(KEY_VERIFIER, b64(keys.first))
            .putString(KEY_WRAPPED_DEK, b64(wrapped))
            .putInt(KEY_ITERATIONS, ITERATIONS)
            .putInt(KEY_FAILED, 0)
            .putLong(KEY_LOCKOUT_UNTIL, 0)
            .commit()
        VaultSession.unlock(dek)
    }

    fun wrappedDekExists(): Boolean = prefs.contains(KEY_WRAPPED_DEK)

    fun bioBlob(): ByteArray? = prefs.getString(KEY_BIO_BLOB, null)?.let(::unb64)

    fun setBioBlob(blob: ByteArray?) {
        prefs.edit().apply {
            if (blob == null) remove(KEY_BIO_BLOB) else putString(KEY_BIO_BLOB, b64(blob))
        }.commit()
    }

    /** Returns the outcome; throttles after repeated failures. */
    fun verifyPin(pin: String): Map<String, Any> {
        val now = System.currentTimeMillis()
        val lockoutUntil = prefs.getLong(KEY_LOCKOUT_UNTIL, 0)
        if (lockoutUntil > now) return result(false, lockoutUntil - now)

        val salt = prefs.getString(KEY_SALT, null)?.let(::unb64)
        val stored = prefs.getString(KEY_VERIFIER, null)?.let(::unb64)
        val key = pepperKey(create = false)
        if (salt == null || stored == null || key == null) {
            // Missing Keystore key (e.g. data restored to another device):
            // the PIN cannot be checked. The user must reset the vault.
            return result(false, 0, keyLost = true)
        }

        val iterations = prefs.getInt(KEY_ITERATIONS, ITERATIONS)
        val keys = derive(pin, salt, iterations, key)
        if (MessageDigest.isEqual(keys.first, stored)) {
            prefs.edit().putInt(KEY_FAILED, 0).putLong(KEY_LOCKOUT_UNTIL, 0).commit()
            val wrapped = prefs.getString(KEY_WRAPPED_DEK, null)?.let(::unb64)
            if (wrapped == null) {
                // PIN created by an older version (lock only): create the
                // data key now and wrap it with this PIN.
                val dek = ByteArray(32).also { SecureRandom().nextBytes(it) }
                prefs.edit()
                    .putString(KEY_WRAPPED_DEK, b64(VaultCrypto.wrap(keys.second, dek, DEK_LABEL)))
                    .commit()
                VaultSession.unlock(dek)
            } else {
                VaultSession.unlock(VaultCrypto.unwrap(keys.second, wrapped, DEK_LABEL))
            }
            return result(true, 0)
        }

        val failed = prefs.getInt(KEY_FAILED, 0) + 1
        var lockoutMs = 0L
        if (failed >= FREE_ATTEMPTS) {
            // 30 s after 5 failures, doubling each time, capped at 1 hour.
            val exponent = (failed - FREE_ATTEMPTS).coerceAtMost(7)
            lockoutMs = (30_000L shl exponent).coerceAtMost(3_600_000L)
        }
        prefs.edit()
            .putInt(KEY_FAILED, failed)
            .putLong(KEY_LOCKOUT_UNTIL, if (lockoutMs > 0) now + lockoutMs else 0)
            .commit()
        return result(false, lockoutMs, failed = failed)
    }

    fun lockoutRemainingMs(): Long =
        (prefs.getLong(KEY_LOCKOUT_UNTIL, 0) - System.currentTimeMillis()).coerceAtLeast(0)

    /** Erases the PIN, the wrapped data keys and the Keystore key. */
    fun reset() {
        VaultSession.lock()
        prefs.edit().clear().commit()
        runCatching { keyStore().deleteEntry(KEY_ALIAS) }
    }

    private fun result(ok: Boolean, lockoutMs: Long, failed: Int? = null, keyLost: Boolean = false) =
        mapOf(
            "ok" to ok,
            "lockoutMs" to lockoutMs,
            "failedAttempts" to (failed ?: prefs.getInt(KEY_FAILED, 0)),
            "keyLost" to keyLost,
        )

    /** Returns (verifier, KEK) for [pin]. */
    private fun derive(
        pin: String,
        salt: ByteArray,
        iterations: Int,
        key: SecretKey,
    ): Pair<ByteArray, SecretKeySpec> {
        val chars = pin.toCharArray()
        val spec = PBEKeySpec(chars, salt, iterations, 256)
        try {
            val derived = SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256")
                .generateSecret(spec).encoded
            val verifier = Mac.getInstance("HmacSHA256").apply { init(key) }.doFinal(derived)
            val kekMac = Mac.getInstance("HmacSHA256").apply { init(key) }
            kekMac.update(KEK_LABEL.toByteArray())
            val kekBytes = kekMac.doFinal(derived)
            derived.fill(0)
            return verifier to SecretKeySpec(kekBytes, "AES").also { kekBytes.fill(0) }
        } finally {
            spec.clearPassword()
            chars.fill('\u0000')
        }
    }

    private fun keyStore() = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    private fun pepperKey(create: Boolean): SecretKey? {
        val ks = keyStore()
        (ks.getKey(KEY_ALIAS, null) as? SecretKey)?.let { return it }
        if (!create) return null
        fun generate(strongBox: Boolean): SecretKey {
            val builder = KeyGenParameterSpec.Builder(KEY_ALIAS, KeyProperties.PURPOSE_SIGN)
            if (strongBox && Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                builder.setIsStrongBoxBacked(true)
            }
            return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_HMAC_SHA256, "AndroidKeyStore")
                .apply { init(builder.build()) }
                .generateKey()
        }
        return try {
            generate(strongBox = true)
        } catch (e: StrongBoxUnavailableException) {
            generate(strongBox = false)
        }
    }

    private fun b64(bytes: ByteArray) = Base64.encodeToString(bytes, Base64.NO_WRAP)
    private fun unb64(s: String) = Base64.decode(s, Base64.NO_WRAP)

    companion object {
        const val MIN_PIN = 4
        const val MAX_PIN = 12
        private const val ITERATIONS = 310_000
        private const val FREE_ATTEMPTS = 5
        private const val KEY_ALIAS = "mediapro_vault_pin_pepper"
        private const val KEY_SALT = "salt"
        private const val KEY_VERIFIER = "verifier"
        private const val KEY_ITERATIONS = "iterations"
        private const val KEY_FAILED = "failedAttempts"
        private const val KEY_LOCKOUT_UNTIL = "lockoutUntil"
        private const val KEY_WRAPPED_DEK = "wrappedDek"
        private const val KEY_BIO_BLOB = "bioWrappedDek"
        private const val DEK_LABEL = "mediapro-vault-dek-v1"
        private const val KEK_LABEL = "mediapro-vault-kek-v1"
    }
}
