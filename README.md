# MediaPro

**Play. Manage. Secure.** An Android-first, offline-first media player and file manager with an encrypted Private Vault, built with Flutter.

> Status: **feature-complete in code, not yet tested on a phone.** Implemented:
> - **Video player**: gestures, subtitles, audio tracks, PiP, resume, HTTPS streams.
> - **Music**: library and playlists, background playback with notification and lock-screen controls, sleep timer, equalizer.
> - **Files**: a file manager for folders you choose (copy, move, rename, delete, zip, unzip), search, storage analyzer and duplicate finder.
> - **Private Vault**: files encrypted with AES-256-GCM and unlocked with your PIN or fingerprint.
> - **Themes and settings.**
>
> Testing on a real phone, an independent security review of the vault and Play Store publishing are still to do. See [`todo.md`](todo.md).

**Install:** copy [`MediaPro.apk`](MediaPro.apk) to an Android 8.0+ phone and open it. Allow "Install unknown apps" for your file manager or browser if asked. The APK is built locally into the project root and is not committed.

**Upgrading from a build before 15 December 2026:** older builds were signed with a debug key, and this one is signed with MediaPro's release key. Android refuses to update across different keys, so uninstall the old MediaPro first. This deletes its settings and anything in the old vault.

## Project documents

- [`design.md`](design.md): product vision, visual system and screen specifications.
- [`todo.md`](todo.md): phased implementation checklist (ticked only when genuinely done).
- [`MASTER_PROMPT.md`](MASTER_PROMPT.md): working method for implementers.
- [`docs/architecture.md`](docs/architecture.md): architecture, package decisions and the APK size budget.
- [`docs/vault-threat-model.md`](docs/vault-threat-model.md): vault encryption design, threat model and recovery limitations.
- [`docs/permissions.md`](docs/permissions.md): permissions and Play policy review.
- [`docs/store-listing.md`](docs/store-listing.md) and [`docs/release-notes.md`](docs/release-notes.md).
- [`PRIVACY.md`](PRIVACY.md): privacy policy.
- [`CHANGELOG.md`](CHANGELOG.md)

## Requirements

- Flutter stable 3.47+ (Dart 3.13+)
- Android SDK (platform 36+) and JDK 21. If `flutter doctor` cannot run Java, point Flutter at your JDK:
  `flutter config --jdk-dir="C:\Program Files\Android\openjdk\jdk-21.0.13.1"`

## Run on an Android phone (USB debugging)

1. On the phone: **Settings → About phone →** tap **Build number** 7 times to enable Developer options.
2. **Settings → System → Developer options →** turn on **USB debugging**.
3. Connect the phone by USB and accept the "Allow USB debugging?" prompt on the phone.
4. Check that it is detected:
   ```sh
   adb devices          # should list the phone as "device", not "unauthorized"
   flutter devices
   ```
5. Run:
   ```sh
   flutter pub get
   flutter run                   # debug build with hot reload
   flutter run --release         # release-mode performance check
   ```
   If several devices are connected: `flutter run -d <device-id>`.

## Build

```sh
dart format lib test
flutter analyze
flutter test

# One APK per CPU type (smallest download)
flutter build apk --release --split-per-abi
# Output: build/app/outputs/flutter-apk/app-arm64-v8a-release.apk (most modern phones)

# Play Store bundle
flutter build appbundle --release
```

The universal `app-release.apk` (all CPU types in one file) is 27.7 MB and is copied to `MediaPro.apk` for convenience. Prefer the per-ABI APKs (about 10.6 MB) or the AAB. Check size changes with
`flutter build apk --analyze-size --target-platform android-arm64`.

### Signing

Release builds read `android/key.properties`, which is gitignored:

```properties
storeFile=C:/Users/<you>/.android/mediapro-upload.jks
storePassword=...
keyAlias=mediapro-upload
keyPassword=...
```

Keep the keystore outside the repository and back it up (together with the passwords) somewhere safe. **If it is lost, existing installs can't be updated.** Without `key.properties`, release builds fall back to the debug key so that a fresh clone still builds.

## Permissions

Android does not show permission prompts during installation. MediaPro asks on first launch ("Allow access"); you can skip and grant later in **Settings → Access**. Full review: [`docs/permissions.md`](docs/permissions.md).

| Permission | Why |
|---|---|
| Photos, videos, music (`READ_MEDIA_*`; storage on Android 12 and older) | List and play media on the phone. |
| Notifications | Music controls in the notification and on the lock screen. |
| Foreground service, wake lock | Music keeps playing with the screen off. |
| Biometrics | Optional fingerprint unlock for the Private Vault. |
| Internet | Only for a network video address you type in (HTTPS only). |

Other folders (Downloads, Documents, SD card) are opened through Android's folder picker in **Files → Device → Open a folder**. MediaPro sees only the folders you pick. It does not request "All files access".

## Platform and security notes

- MediaPro only browses locations Android lets you grant. "Show hidden files" shows dotfiles in those locations; it does not bypass scoped storage or reveal other apps' private data.
- A `.nomedia` file only hides media from galleries and players. It is not encryption.
- **Private Vault**:
  - Files are encrypted with AES-256-GCM in 64 KB authenticated chunks under a random data key.
  - That key is unlocked by your PIN, which is never stored and is checked through PBKDF2 combined with an Android Keystore key, or by your fingerprint through a Keystore key that needs biometric authentication.
  - Videos and music play straight from the encrypted file, so no decrypted copy is written.
  - Design and limits: [`docs/vault-threat-model.md`](docs/vault-threat-model.md).
- **Vault recovery**: there is none. If you forget the PIN, the vault can only be erased. Uninstalling MediaPro deletes the vault. Export files before changing phones.
- No account, ads, analytics or crash reporting. Nothing is uploaded. See [`PRIVACY.md`](PRIVACY.md).

## Known limitations

- Not yet tested on a physical phone. Background playback, SAF providers, PiP and the vault under low storage or process death all need on-device verification.
- The vault has not had an independent security review.
- Media conversion is not included (it would need large native codecs; see `docs/architecture.md` §14).
- Network streams: HTTPS only; no SMB, DLNA or FTP.
- Deleting library files needs Android 11 or newer. On Android 8–10, delete through Files → Device instead.
- Minimum Android version: 8.0 (API 26).
- Windows build note: `kotlin.incremental=false` is set in `android/gradle.properties` because the project and the pub cache are on different drives.
