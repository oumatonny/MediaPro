# MediaPro

**Play. Manage. Secure.** An Android-first, offline-first media player and file manager with an encrypted Private Vault, built with Flutter.

> Status: **media library, playback, themes and vault lock.** Implemented: your videos, music and photos (Player and Files tabs, search/sort, folders), video player, music queue with mini player and Now Playing, photo viewer, MediaPro icon and splash, first-launch access prompts, theme presets and image themes, and a PIN/fingerprint lock on the Private tab. Not yet implemented: notification/lock-screen music controls, subtitles, file operations (copy/move/delete), and vault file encryption. See [`todo.md`](todo.md).

**Install:** copy [`MediaPro.apk`](MediaPro.apk) (built locally into the project root, not committed) to an Android 8.0+ phone and open it. Allow "Install unknown apps" for your file manager or browser if asked.

## Project documents

- [`design.md`](design.md): product vision, visual system and screen specifications.
- [`todo.md`](todo.md): phased implementation checklist (ticked only when genuinely done).
- [`MASTER_PROMPT.md`](MASTER_PROMPT.md): working method for implementers.
- [`docs/architecture.md`](docs/architecture.md): architecture, package decisions and the APK size budget.
- [`docs/vault-threat-model.md`](docs/vault-threat-model.md): vault threat model and recovery limitations (draft).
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

Avoid distributing the universal `app-release.apk` (all CPU types in one file, 25.1 MB today; copied to `MediaPro.apk` in the project root for convenience). It will exceed the 30 MB target as features are added. Check size deltas with
`flutter build apk --analyze-size --target-platform android-arm64`.

Release builds are currently signed with the **debug key**. Configure a real upload key before publishing (Phase 11), and never commit it.

## Permissions

Android does not show permission prompts during installation. MediaPro asks on first launch ("Allow access"), and you can skip and grant later in **Settings → Access**:

| Permission | Why |
|---|---|
| Photos, videos, music (`READ_MEDIA_*`; storage on Android 12 and older) | List and play media on the phone. |
| Notifications | Playback controls while music plays in the background. |
| Biometrics | Optional fingerprint unlock for the Private Vault. |

The theme image picker uses Android's Photo Picker and needs no permission. MediaPro does not request "All files access".

## Platform and security notes

- MediaPro only browses locations Android lets the user grant. "Show hidden files" shows dotfiles in those locations; it does not bypass scoped storage or reveal other apps' private data.
- A `.nomedia` file only affects media indexing. It is not encryption.
- The Private Vault is locked with a PIN (never stored; checked against a Keystore-bound verifier with lockouts) and optional fingerprint. **File import and encryption are not implemented yet.** When they are, files will be encrypted with AES-GCM under Keystore-protected keys. Forgetting the PIN means the vault can only be reset (erased). There is no cloud recovery.
- No account, ads, analytics or crash reporting. Nothing is uploaded.

## Known limitations (current)

- On-device proof-of-concepts for video, background audio, SAF and Keystore are pending (Phase 0).
- Fingerprint unlock is a UI gate for now; it will be bound to the vault's encryption key when file encryption lands.
- Minimum Android version: 8.0 (API 26).
- Windows build note: `kotlin.incremental=false` is set in `android/gradle.properties` because the project and the pub cache are on different drives.
