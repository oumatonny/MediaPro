# Private Vault: threat model and design

Status: **implemented and self-reviewed; it has not had an independent review yet.** Store listings and marketing must not call the vault "secure" until that review has taken place (todo.md, Phase 7).

## Assets

1. Contents of files the user imports into the vault.
2. Vault metadata: original file names, types, sizes, folders, timestamps.
3. Key material: the data-encryption key (DEK), its wrapped copies, the PIN verifier.
4. The user's vault PIN and fingerprint unlock.

## In scope

| Threat | Mitigation (implemented) |
|---|---|
| Someone with brief access to an **unlocked phone** opens the gallery, a file manager or MediaPro | Vault content is encrypted at rest. MediaPro asks for the PIN or fingerprint before listing anything. The vault locks when the app goes to the background, when the user leaves the Private tab, and after a configurable idle timeout (30 s to 10 min, default 2 min). |
| Another **ordinary app** reads shared storage or the MediaStore index | Vault files live in `Context.noBackupFilesDir/vault`, never in shared storage, so MediaStore never indexes them. File names on disk are random ids. Thumbnails are decoded into memory only and dropped when the vault locks. |
| **Copying the vault files** off the device (USB, backup, device transfer) | Every file and the index are AES-256-GCM encrypted. The key that unlocks the DEK depends on a non-exportable Android Keystore key. `allowBackup="false"` and `data_extraction_rules.xml` exclude all app data from cloud backup and device transfer. |
| **Tampering** with, swapping or truncating encrypted files | Each 64 KiB chunk has its own GCM tag. The header, chunk index and last-chunk flag are bound as additional authenticated data, so reordering, truncation, splicing and header edits are detected (`VaultCryptoTest`). |
| **Guessing the PIN** offline from copied data | No plaintext PIN and no fast hash is stored. The PIN goes through PBKDF2-HMAC-SHA256 (310,000 iterations, random 16-byte salt), then through an HMAC keyed by a Keystore key (StrongBox when available). PIN guesses cannot be checked against copied data without the device's Keystore. |
| **Guessing the PIN** on the device | 5 free attempts, then a 30 s lockout that doubles after each failure, capped at 1 h. |
| **Leaks** through logs, search, notifications, crash reports | `AppLogger` never receives vault data and redacts paths and content URIs. Native errors reach Dart as fixed codes without details. There is no analytics and no crash reporting. Global search never includes the vault. Vault audio and video play in the in-app player only, never through the media notification or lock screen. `FLAG_SECURE` blocks screenshots and the Recents preview while the vault is unlocked. |
| **Plaintext left on disk** | Import encrypts while streaming into a `.part` file, which is renamed once complete. Orphaned `.part` files are removed at the next unlock. Playback streams decrypted bytes through an in-process `ContentProvider` pipe (`openProxyFileDescriptor`), and no plaintext file is written. Export writes plaintext only to a folder the user explicitly picks. |

## Out of scope (stated to users)

- **Rooted or compromised devices**, malware with root or accessibility abuse, or a compromised OS. These can read memory or the screen while the vault is unlocked.
- **Forensic access** by well-resourced attackers with physical possession, especially on devices without hardware-backed Keystore.
- **Shoulder surfing** while the vault is open, and coercion of the user.
- **Metadata visible from outside**: app storage usage reveals roughly how much is stored.

## Key hierarchy

```
PIN ──PBKDF2-HMAC-SHA256(salt, 310k)──► P
verifier = HMAC(Keystore pepper key, P)                               (stored)
KEK      = HMAC(Keystore pepper key, "mediapro-vault-kek-v1" ‖ P)     (never stored)

DEK: 32 random bytes (SecureRandom), created once per vault
wrappedDek    = AES-256-GCM(KEK, random 96-bit nonce, DEK, aad = "mediapro-vault-dek-v1")
bioWrappedDek = AES-256-GCM(Keystore biometric key, DEK)              (optional)
```

- **Keystore pepper key**: HMAC-SHA256, non-exportable, StrongBox-backed when the device has StrongBox, otherwise TEE.
- **Biometric key**: AES-256-GCM Keystore key with `setUserAuthenticationRequired(true)`, `AUTH_BIOMETRIC_STRONG` for every use, and `setInvalidatedByBiometricEnrollment(true)`. Only `BiometricPrompt` with a `CryptoObject` can release it, so the fingerprint really decrypts the DEK instead of only gating the UI. Enrolling a new fingerprint destroys the key; MediaPro then asks for the PIN and turns fingerprint unlock off.
- **Changing the PIN** re-wraps the same DEK, so files are not re-encrypted.
- While unlocked, the DEK exists only in process memory (`VaultSession`). Locking clears it along with all playback tokens.

## File format (MPV1)

```
header  = "MPV1" (4) ‖ version (1) ‖ chunkSize (4, BE) ‖ salt (16, random)
fileKey = HMAC-SHA256(DEK, "mediapro-vault-file-v1" ‖ salt)
nonce_i = 0x00000000 ‖ i (int64 BE)
aad_i   = header ‖ i (int64 BE) ‖ isLast (1)
chunk_i = AES-256-GCM(fileKey, nonce_i, plaintext_i, aad_i)   (64 KiB plaintext + 16-byte tag)
```

- **Nonce uniqueness**: each file has its own random salt and therefore its own key, and the chunk counter never repeats within a file. Encrypting the same content twice gives different ciphertext.
- **Random access**: any byte range is decrypted by reading only the chunks that hold it. Seeking during playback relies on this.
- **Index** (`index.mpv`): names, MIME types, sizes, dates and folders, sealed in the same format and written atomically (temp file, then rename).

The implementation is `VaultCrypto.kt`. It uses javax.crypto `AES/GCM/NoPadding` and `HmacSHA256` from the Android platform, with no third-party crypto. Unit tests cover:

- round trips at many sizes;
- random-access reads;
- bit flips, truncation and header tampering;
- the wrong key;
- the key-wrap round trip;
- non-deterministic encryption.

## Operations

| Operation | Behaviour |
|---|---|
| Import | Uses the system picker, or "Move to Private Vault" from the library. Free space is checked first: MediaPro refuses unless there is room for the file plus a margin. Shows progress and a Cancel button. Afterwards MediaPro offers to delete the originals; files from the media library need Android's own delete confirmation. |
| Preview / playback | Photos are decoded in memory. Video and audio play in the in-app player through a one-time `content://…vault/<token>` URI. It works only while the vault is unlocked and is not exported to other apps. |
| Export | Decrypts into a folder the user picks through the Storage Access Framework. If export fails, the partly written file is deleted. |
| Delete | Removes the ciphertext and the index entry. Flash storage does not guarantee overwriting, so deleted files are protected by the encryption, not by overwriting. |
| Reset ("Forgot PIN?") | After a destructive confirmation, removes the biometric key, the PIN verifier, the wrapped DEK and every vault file. |
| Fail-closed | If the lock state cannot be read, the vault shows the locked screen, never PIN creation. If the Keystore key is missing, the PIN cannot be verified and the user is offered a reset. |

## Recovery limitations (shown in the app and README)

- There is **no cloud recovery** and no reset that keeps data. If the PIN is forgotten, vault content is **unrecoverable**.
- Uninstalling MediaPro or clearing its storage deletes the vault and its keys.
- The vault does not move to a new phone. Export files first.
- Enrolling a new fingerprint turns fingerprint unlock off; the PIN still works.

## Known limitations and open review items

- The lockout timer uses the wall clock, so changing the device clock can shorten it. The Keystore pepper still prevents offline guessing.
- PBKDF2 was chosen over Argon2id to avoid a native dependency, and it is not memory-hard. The Keystore pepper is the main defence against offline guessing.
- Photos larger than 80 MB are not decoded in memory; they must be exported to view.
- Not yet tested on a physical device: interrupted import, low storage, process death during import, device restart, and StrongBox versus non-StrongBox devices.
- **No independent security review has been done.**
