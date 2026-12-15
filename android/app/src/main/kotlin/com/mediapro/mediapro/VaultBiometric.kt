package com.mediapro.mediapro

import android.os.Build
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.security.keystore.KeyProperties
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricManager.Authenticators.BIOMETRIC_STRONG
import androidx.biometric.BiometricPrompt
import androidx.core.content.ContextCompat
import androidx.fragment.app.FragmentActivity
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Fingerprint unlock that is cryptographically bound to the vault key: a
 * second copy of the data key is wrapped with an AES key in the Android
 * Keystore that can only be used right after a strong biometric match
 * (BiometricPrompt + CryptoObject). Enrolling a new fingerprint invalidates
 * that key, and the user must unlock with the PIN and turn it on again.
 */
class VaultBiometric(private val activity: FragmentActivity, private val lock: VaultLock) {

    fun available(): Boolean = BiometricManager.from(activity)
        .canAuthenticate(BIOMETRIC_STRONG) == BiometricManager.BIOMETRIC_SUCCESS

    fun enabled(): Boolean = lock.bioBlob() != null && keyStore().containsAlias(ALIAS)

    /** Requires an unlocked vault. Calls back with true when enabled. */
    fun enable(done: (Boolean, String?) -> Unit) {
        val dek = VaultSession.dek() ?: return done(false, "locked")
        val cipher = try {
            Cipher.getInstance(TRANSFORM).apply { init(Cipher.ENCRYPT_MODE, createKey()) }
        } catch (e: Exception) {
            return done(false, "unavailable")
        }
        prompt(cipher, "Use fingerprint for the vault", "Confirm your fingerprint") { c, error ->
            if (c == null) return@prompt done(false, error)
            try {
                val sealed = c.doFinal(dek)
                lock.setBioBlob(c.iv + sealed)
                done(true, null)
            } catch (e: Exception) {
                done(false, "failed")
            }
        }
    }

    /** Unlocks the vault with a fingerprint. Calls back with (ok, error code). */
    fun unlock(done: (Boolean, String?) -> Unit) {
        val blob = lock.bioBlob()
        val key = keyStore().getKey(ALIAS, null) as? SecretKey
        if (blob == null || key == null || blob.size < 12 + 16) return done(false, "notEnabled")
        val cipher = try {
            Cipher.getInstance(TRANSFORM).apply {
                init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, blob, 0, 12))
            }
        } catch (e: KeyPermanentlyInvalidatedException) {
            disable()
            return done(false, "invalidated")
        } catch (e: Exception) {
            return done(false, "unavailable")
        }
        prompt(cipher, "Unlock Private Vault", "Use your fingerprint") { c, error ->
            if (c == null) return@prompt done(false, error)
            try {
                VaultSession.unlock(c.doFinal(blob, 12, blob.size - 12))
                done(true, null)
            } catch (e: Exception) {
                done(false, "failed")
            }
        }
    }

    fun disable() {
        lock.setBioBlob(null)
        runCatching { keyStore().deleteEntry(ALIAS) }
    }

    private fun prompt(
        cipher: Cipher,
        title: String,
        subtitle: String,
        result: (Cipher?, String?) -> Unit,
    ) {
        val callback = object : BiometricPrompt.AuthenticationCallback() {
            override fun onAuthenticationSucceeded(r: BiometricPrompt.AuthenticationResult) {
                result(r.cryptoObject?.cipher, if (r.cryptoObject?.cipher == null) "failed" else null)
            }

            override fun onAuthenticationError(code: Int, message: CharSequence) {
                val cancelled = code == BiometricPrompt.ERROR_USER_CANCELED ||
                    code == BiometricPrompt.ERROR_NEGATIVE_BUTTON ||
                    code == BiometricPrompt.ERROR_CANCELED
                result(null, if (cancelled) "cancelled" else if (code == BiometricPrompt.ERROR_LOCKOUT ||
                    code == BiometricPrompt.ERROR_LOCKOUT_PERMANENT) "lockout" else "error")
            }
        }
        val info = BiometricPrompt.PromptInfo.Builder()
            .setTitle(title)
            .setSubtitle(subtitle)
            .setNegativeButtonText("Use PIN")
            .setAllowedAuthenticators(BIOMETRIC_STRONG)
            .build()
        BiometricPrompt(activity, ContextCompat.getMainExecutor(activity), callback)
            .authenticate(info, BiometricPrompt.CryptoObject(cipher))
    }

    private fun createKey(): SecretKey {
        runCatching { keyStore().deleteEntry(ALIAS) }
        val spec = KeyGenParameterSpec.Builder(
            ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .setUserAuthenticationRequired(true)
            .setInvalidatedByBiometricEnrollment(true)
            .apply {
                if (Build.VERSION.SDK_INT >= 30) {
                    setUserAuthenticationParameters(0, KeyProperties.AUTH_BIOMETRIC_STRONG)
                } else {
                    @Suppress("DEPRECATION")
                    setUserAuthenticationValidityDurationSeconds(-1)
                }
            }
            .build()
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
            .apply { init(spec) }
            .generateKey()
    }

    private fun keyStore() = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    companion object {
        private const val ALIAS = "mediapro_vault_biometric"
        private const val TRANSFORM = "AES/GCM/NoPadding"
    }
}
