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

/**
 * PIN verification for the Private Vault lock.
 *
 * The PIN is never stored. What is stored is:
 *
 *   verifier = HMAC-SHA256(K_keystore, PBKDF2-HMAC-SHA256(PIN, salt, ITERATIONS))
 *
 * K_keystore is a non-exportable HMAC key in the Android Keystore (StrongBox
 * when available). Copying the app's data off the phone is therefore not
 * enough to brute-force the PIN offline: every guess needs this device's
 * Keystore. On the device, guesses are throttled with growing lockouts.
 *
 * See docs/vault-threat-model.md. This protects the lock; encrypting vault
 * file contents is a separate step (Phase 7).
 */
class VaultLock(context: Context) {
    private val prefs =
        context.getSharedPreferences("mediapro_vault_lock", Context.MODE_PRIVATE)

    fun hasPin(): Boolean = prefs.contains(KEY_VERIFIER)

    fun setPin(pin: String) {
        require(pin.length in MIN_PIN..MAX_PIN && pin.all { it.isDigit() }) {
            "PIN must be $MIN_PIN-$MAX_PIN digits"
        }
        val salt = ByteArray(16).also { SecureRandom().nextBytes(it) }
        val verifier = verifier(pin, salt, ITERATIONS, checkNotNull(pepperKey(create = true)))
        prefs.edit()
            .putString(KEY_SALT, b64(salt))
            .putString(KEY_VERIFIER, b64(verifier))
            .putInt(KEY_ITERATIONS, ITERATIONS)
            .putInt(KEY_FAILED, 0)
            .putLong(KEY_LOCKOUT_UNTIL, 0)
            .commit()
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
        val candidate = verifier(pin, salt, iterations, key)
        if (MessageDigest.isEqual(candidate, stored)) {
            prefs.edit().putInt(KEY_FAILED, 0).putLong(KEY_LOCKOUT_UNTIL, 0).commit()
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

    /** Erases the PIN verifier and the Keystore key. */
    fun reset() {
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

    private fun verifier(pin: String, salt: ByteArray, iterations: Int, key: SecretKey): ByteArray {
        val chars = pin.toCharArray()
        val spec = PBEKeySpec(chars, salt, iterations, 256)
        try {
            val derived = SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256")
                .generateSecret(spec).encoded
            val mac = Mac.getInstance("HmacSHA256").apply { init(key) }
            return mac.doFinal(derived).also { derived.fill(0) }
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
    }
}
