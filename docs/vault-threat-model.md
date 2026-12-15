# Private Vault — Threat Model (draft)

Status: **draft for review**. The lock (PIN/fingerprint) is implemented; file encryption is not yet. It must be completed and reviewed in Phase 7. The vault must not be described as "secure" until an independent review has taken place.

## Assets

1. Contents of files the user imports into the vault.
2. Vault metadata: original file names, types, sizes, folder structure, timestamps.
3. Key material: data-encryption keys, key-wrapping keys, credential verifier.
4. The user's vault credential (PIN/password) and biometric unlock.

## What the vault protects against (in scope)

| Threat | Mitigation (planned) |
|---|---|
| Someone with brief access to an **unlocked phone** opens the gallery, a file manager or MediaPro | Vault content is encrypted at rest in app-private storage. MediaPro requires vault authentication before listing anything. Auto-lock on timeout and when the app goes to the background. |
| Another **ordinary app** reads shared storage or the MediaStore index | Vault files live in app-internal storage (`Context.filesDir`), never in shared storage, so MediaStore never indexes them. No thumbnails are written to shared caches. |
| **Copying the vault files** off the device (USB, backup, device transfer) | Files are AES-256-GCM encrypted. Keys are wrapped by an Android Keystore key that cannot be exported. `allowBackup=false` / data-extraction rules exclude the vault. |
| **Tampering** with or swapping encrypted files | GCM authentication tag per chunk. Metadata (file id, chunk index, final-chunk flag) is bound as additional authenticated data, so reordering, truncation and splicing are detected. |
| **Guessing the PIN** offline from copied data | No plaintext PIN and no fast hash is stored. The credential gates a Keystore key with user-authentication requirements, plus a memory-hard KDF (Argon2id or scrypt; choice in Phase 7) for the PIN path. Attempt throttling with increasing delays. |
| **Leaks through logs, search, crash reports** | `AppLogger` never receives vault data and redacts paths. There is no analytics or crash reporting. The search index excludes the vault. |

## Out of scope (stated to users)

- **Rooted or compromised devices**, malware with root or accessibility abuse, or a compromised OS. These can read memory or the screen while the vault is unlocked.
- **Forensic access** by well-resourced attackers with physical possession, especially on devices without a hardware-backed Keystore or StrongBox.
- **Shoulder surfing** or screen recording while the vault is open.
- Coercion of the user.

## Design sketch (to validate in the Phase 0 Keystore prototype)

1. **Data key (DEK)**: random 256-bit AES key per vault, generated with `SecureRandom`.
2. **Key wrapping**: the DEK is encrypted with a non-exportable Android Keystore AES-GCM key (StrongBox when available, otherwise TEE). Biometric unlock uses `BiometricPrompt` with a `CryptoObject` bound to a Keystore key that requires authentication.
3. **PIN path**: PIN → Argon2id/scrypt with a random salt → key that also wraps the DEK. The PIN-derived wrap is what makes the vault usable when biometrics change; the Keystore wrap is what makes copied files useless off-device.
4. **File format**: header (magic, version, random file id, chunk size), then 64 KiB chunks. Each chunk is AES-GCM with a fresh 96-bit random nonce and AAD = file id ‖ chunk index ‖ is-last. Chunking enables streaming playback without a plaintext temp file.
5. **Metadata**: names and folder structure are stored in an encrypted index, so file names on disk are random ids.
6. **Playback**: decrypt-on-read through a custom data source or local stream; plaintext is held in memory only. If a temp file is ever unavoidable, it goes in `noBackupFilesDir` and is deleted on lock.
7. **Delete**: remove the ciphertext and index entry. Deleting the DEK makes the whole vault unrecoverable ("crypto-shred"). Flash storage does not guarantee overwrite of individual files, so per-file deletion relies on the encryption, not on overwriting.

## Recovery limitations (must be shown to users)

- There is **no cloud recovery** and no "forgot PIN" reset that keeps data. If the PIN is forgotten and biometrics are unavailable, vault content is **unrecoverable**.
- Uninstalling MediaPro or clearing its data deletes the vault and its keys.
- Moving to a new phone does not carry the vault over. Users must export (decrypt) files first.
- Factory reset or some Keystore invalidations (for example, changes to the device lock screen) can invalidate the biometric key. The PIN path remains, which is why it exists.

## Open questions for Phase 7 review

- Argon2id (needs a library or native code; check APK size) vs scrypt vs Keystore-only with a device-credential fallback.
- Whether to bind the vault key to the device lock screen (`setUserAuthenticationRequired`) or to MediaPro's own PIN only.
- Nonce strategy: random 96-bit per chunk vs a deterministic counter with a per-file key. Assess collision bounds for large vaults.

## Implemented so far: the vault lock

| Element | Implementation |
|---|---|
| PIN storage | Never stored. `verifier = HMAC-SHA256(K, PBKDF2-HMAC-SHA256(PIN, 16-byte random salt, 310,000 iterations))`, where K is a non-exportable Android Keystore HMAC key (StrongBox when available). Constant-time comparison. Stored in app-private SharedPreferences (`mediapro_vault_lock`), excluded from backup. |
| PIN rules | 4-12 digits, entered twice at setup. The current PIN is needed to change it. |
| Throttling | 5 free attempts, then a 30 s lockout that doubles with each failure, capped at 1 h. Uses the wall clock, so a user who changes the clock can shorten it; the Keystore pepper still prevents offline guessing. |
| Fingerprint | `local_auth` / `BiometricPrompt`, biometric-only (the PIN is the fallback). Turning it on requires a successful scan. **Limitation:** this is a UI gate. It is not yet bound to a Keystore key via `CryptoObject`. That binding comes with file encryption, where the biometric must release the wrapped data key. |
| Auto-lock | On app background (`onHide`), on leaving the Private tab, and after 2 minutes without interaction. |
| Screen privacy | `FLAG_SECURE` while unlocked: no screenshots, blank Recents preview. |
| Lost key | If the Keystore key is gone (for example, data moved to another device), the PIN cannot be verified and the user is offered a reset. |
| Reset | "Forgot PIN?" → explicit destructive confirmation → erases the verifier and Keystore key. |
| Fail-closed | If the lock state cannot be read, the vault shows the locked screen, never PIN creation. |

Not yet done: encrypted import/storage, `CryptoObject`-bound biometric key release, configurable timeout, independent review.
