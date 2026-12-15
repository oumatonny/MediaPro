# MediaPro — Architecture and Technical Decisions

Status: Phase 0/1, plus brand assets, first-launch access, themes and the vault PIN/fingerprint lock. Decisions marked **Planned** still need on-device prototype validation (see "Open validation work").

## 1. Constraints that drive the design

| Constraint | Source | Consequence |
|---|---|---|
| APK **< 30 MB** | todo.md | Prefer Android's own media/crypto stacks over bundled native libraries. Ship per-ABI split APKs or an AAB. |
| Offline-first, no telemetry | design.md §8 | No analytics, crash reporting, ads or network SDKs. |
| Scoped storage, no sandbox bypass | design.md §1 | MediaStore + Storage Access Framework (SAF); no `MANAGE_EXTERNAL_STORAGE`. |
| Real vault encryption | design.md §4.8 | AES-GCM via Android Keystore / platform crypto, see `vault-threat-model.md`. |

## 2. Toolchain (verified 2026-12-15)

- Flutter 3.47.9 stable, Dart 3.13.7.
- Android SDK platform 37, build-tools 36.0.0, JDK 21.0.13.1 (Microsoft OpenJDK shipped with Android Studio).
- `android/gradle.properties` sets `kotlin.incremental=false`: with the project on `D:` and the pub cache on `C:`, Kotlin's incremental caches fail to close across drive roots on Windows and the release build fails.

## 3. Code structure

Feature-first, layered:

```text
lib/
  main.dart                 bootstrap: error hooks, preferences, ProviderScope
  app/
    app.dart                MaterialApp.router, theme mode
    router.dart             go_router, StatefulShellRoute (one navigator per tab)
    shell/app_shell.dart    NavigationBar (portrait) / NavigationRail (>= 640 dp wide)
    theme/                  colour, spacing, radius, motion tokens; light + dark ThemeData
  core/
    errors/                 AppFailure hierarchy, global error hooks
    logging/                AppLogger (debug-only, redacts paths/URIs)
    storage/                preferences provider + key registry
    widgets/                AppCard, SectionHeader, IconBadge, StateMessage,
                            dialogs/sheets/snackbar helpers, BrandMark/BrandWordmark
  features/<feature>/
    data/                   repositories, platform/plugin adapters
    domain/                 models and pure logic (unit-tested)
    presentation/           screens, widgets, Riverpod controllers
```

Features: `home`, `files`, `player` (library hub for the Player tab), `video`, `audio`, `vault`, `search`, `playlists`, `settings`. The `player` feature was added to the planned list because the Player tab spans both video and audio.

Rules:
- Presentation never calls plugins directly; it goes through a repository provider so tests can override it.
- Preferences (UI settings) are kept separate from media metadata (SQLite, Phase 3).
- No file path, URI, file name, PIN, key or plaintext reaches `AppLogger`. The logger also redacts paths defensively and is a no-op in release builds.

## 4. Dependencies

### In use

| Package | Why | Licence |
|---|---|---|
| `flutter_riverpod` | One state-management approach for the whole app; testable overrides. | MIT |
| `go_router` | Official routing; `StatefulShellRoute` keeps each tab's stack and scroll position. | BSD-3 |
| `shared_preferences` | Small preferences (`SharedPreferencesWithCache`, allow-listed keys). | BSD-3 |
| `permission_handler` | Runtime media and notification permission prompts and status. | MIT |
| `image_picker` | Android Photo Picker for the custom theme image (no storage permission). | Apache-2.0 / BSD-3 |
| `path_provider` | App-private directories (theme image, user data, library cache). | BSD-3 |
| `video_player` | Video playback on Android's Media3. | BSD-3 |
| `just_audio` | Music playback, gapless queue, Android equalizer. | MIT |
| `audio_service` | Media session, foreground service, notification and lock-screen controls. | MIT |
| `audio_session` | Audio focus, interruptions, headphone unplug. | MIT |

Native code (no extra dependency) in `android/app/src/main/kotlin/com/mediapro/mediapro/`:

- `MediaStoreBridge.kt`: the media library;
- `SafFiles.kt`: the file manager;
- `VaultLock.kt`, `VaultBiometric.kt`, `VaultCrypto.kt`, `VaultStore.kt` and `VaultProvider.kt`: the Private Vault;
- the `MainActivity.kt` platform helpers: brightness, volume, PiP, share and storage.

The only extra AndroidX library is `androidx.biometric` (BiometricPrompt with CryptoObject); it replaced `local_auth`.

Rejected:

- `media_kit`: bundles libmpv/FFmpeg, about 20–30 MB per ABI.
- `sqflite`: the library cache and user data are small JSON files.
- `archive`: ZIP is done natively with `java.util.zip` and explicit limits.
- `share_plus`: replaced by a platform channel.
- Removed: `cupertino_icons`.

Dependency versions are pinned in `pubspec.lock`. Before upgrading `just_audio`, check that its Media3 version still matches the one `video_player` resolves.

## 5. APK size budget

Measured on 2026-12-15 with all features (release, R8 + resource shrinking, compressed native libs, signed with the upload key):

| Artifact | Size |
|---|---|
| `app-arm64-v8a-release.apk` | 10.6 MB |
| `app-armeabi-v7a-release.apk` | 10.3 MB |
| `app-x86_64-release.apk` | 10.8 MB |
| Universal `app-release.apk` (3 ABIs) | 27.7 MB |
| `app-release.aab` (Play delivers per-device splits from it) | 59.6 MB |

Before native-library compression, arm64 was 17.4 MB. The size measures used:
- `isMinifyEnabled` + `isShrinkResources` (R8) for release.
- `packaging.jniLibs.useLegacyPackaging = true`: compresses `libflutter.so`/`libapp.so` in the APK. Trade-off: Android extracts them at install, so installed size is slightly larger. Play AAB delivery compresses downloads anyway.
- Distribute **split-per-ABI APKs** (`flutter build apk --split-per-abi`) or an **AAB**. The universal APK triples the native code and will cross 30 MB as features land.
- No bundled fonts (system font), vector brand mark instead of PNG artwork.

Per-ABI headroom is about 20 MB. Every new dependency must report its size delta (`flutter build apk --analyze-size --target-platform android-arm64`).

## 6. Android configuration

- `applicationId`: `com.mediapro.app` (Kotlin namespace kept as `com.mediapro.mediapro`; changing it only affects generated code).
- `minSdk` **26** (Android 8.0): needed for `PBKDF2WithHmacSHA256` in the vault PIN verifier. `targetSdk`: Flutter default (36). `compileSdk` **37**: required by `permission_handler` 13 (AGP 9.1 warning suppressed in `gradle.properties`). `minSdk` 26 is final: it covers `audio_service`, `androidx.biometric`, `ContentResolver.openProxyFileDescriptor` (vault playback, API 26) and SAF `DocumentsContract` operations. Features newer than API 26 are gated at runtime: `createDeleteRequest` (API 30), `loadThumbnail` (API 29), `ImageDecoder` (API 28) and PiP parameters.
- `android:allowBackup="false"` plus `res/xml/data_extraction_rules.xml`, which excludes every domain from cloud backup and device transfer (Android 12+).
- Permissions: see `docs/permissions.md` for the full review. Runtime permissions are requested on the first-launch "Allow access" screen, can be skipped, and are shown with grant/settings actions in Settings → Access. No `MANAGE_EXTERNAL_STORAGE`.
- Release signing: `android/key.properties` (gitignored) points at an upload keystore kept outside the repository. Without it, release builds fall back to the debug key so that clones still build.

## 7. Open validation work (needs a physical device)

The features below are implemented, but none has been run on a phone yet; no device has been connected during development.

1. Video playback prototype: `video_player` with local `content://` URIs, H.264/HEVC/VP9, subtitles.
2. Background audio prototype: `just_audio` + `audio_service`, notification and lock-screen controls, focus loss, headset unplug.
3. SAF prototype: pick a tree, persist the permission, list, copy, rename and delete through `DocumentsContract`.
4. Keystore prototype: generate an AES-GCM key (StrongBox where available), require user authentication, encrypt/decrypt a chunked stream, `BiometricPrompt` with a `CryptoObject`.

## 8. Brand assets

`tool/generate_brand_assets.py` (Pillow) generates every logo asset from one geometry, which matches `BrandMark` in `lib/core/widgets/brand_mark.dart`:
- `assets/branding/`: SVG masters (colour, monochrome, app icon) and a 512 px PNG.
- Adaptive launcher icon (vector foreground, brand background colour, Android 13 themed-icon monochrome layer) and PNG fallbacks.
- Splash: `splash_mark.xml` on the brand background (`values-v31` / `values-night-v31` for the Android 12+ splash API, `launch_background.xml` for older versions).

Re-run after changing the geometry: `python tool/generate_brand_assets.py`.

## 9. Themes

`ThemeSpec` (colours plus `CornerStyle`) drives both light and dark `ThemeData`. Presets: Midnight Blue (default, design.md palette), Amethyst, Emerald, Sunset and AMOLED Black, with sharp, rounded or soft corners. The image theme copies a user-picked photo into app-private storage, derives colours with `ColorScheme.fromImageProvider`, and paints it behind translucent scaffolds with an adjustable dim layer.

## 10. Vault lock

See `vault-threat-model.md` §"Implemented". In short: the PIN is never stored. It is checked against `HMAC(Keystore key, PBKDF2-SHA256(PIN, salt, 310k))`, with growing lockouts after 5 failures. Fingerprint unlock releases a Keystore key through `BiometricPrompt` with a `CryptoObject`, which unwraps the vault's data key. Auto-lock happens on background, on leaving the tab and after 2 minutes idle. `FLAG_SECURE` is set while unlocked.

## 11. Media library and playback

- **Discovery:** `MediaStoreBridge.kt` queries MediaStore (`mediapro/media` channel: `query`, `thumbnail`, `image`) on a 3-thread pool. All external volumes on Android 10+ (SD cards). Folder = `RELATIVE_PATH` (API 29+) or derived from `_data` (API 26-28). Only content URIs reach Dart; nothing is copied.
- **Thumbnails:** `ContentResolver.loadThumbnail` (API 29+), or the legacy thumbnail APIs / `MediaMetadataRetriever` artwork on API 26-28. JPEG bytes cached in a 400-entry in-memory LRU (`ThumbnailCache`).
- **Photos:** decoded natively (`ImageDecoder` on API 28+, so HEIC works and EXIF rotation is applied), max 2560 px.
- **State:** `mediaLibraryProvider` (FutureProvider) checks the permission first, queries the three kinds in parallel and tolerates one kind failing (partial access). It is invalidated on app resume, after permission requests and on pull-to-refresh.
- **Video:** `video_player` (Media3). Audio tracks via `getAudioTracks`/`selectAudioTrack`; SRT/WebVTT subtitles read through `readText` (4 MB cap) with a ±offset; PiP through the platform channel. HTTPS streams use `networkUrl`, and plain http is refused.
- **Music:** `just_audio` (playback, gapless queue, `AndroidEqualizer`) + `audio_service` (media session, `mediaPlayback` foreground service, notification and lock-screen controls) + `audio_session` (focus, becoming-noisy). `MediaProAudioHandler` implements the `AudioEngine` interface, and tests use a fake. `AudioController` restores the last queue paused on launch.
- **Library cache:** `LibraryCache` stores the last scan as JSON in app support storage, so the library shows instantly and rescans in the background. The scan is cancellable through a `CancellationSignal`.
- **Vault separation:** vault files live in `noBackupFilesDir`, which MediaStore never indexes, so they can't appear in the library.

## 12. User data

`UserDataStore` keeps playlists, favourites, recently played, video positions and the saved queue in `user_data.json`. Saves are debounced (600 ms) and atomic, and the file is versioned (`schema`; `UserData.migrate`). A file that can't be read is renamed to `.unreadable` rather than overwritten. Preferences carry their own `prefsSchemaVersion` and `migratePreferences`.

## 13. File manager

`SafFiles.kt` (`mediapro/files`) works only on folders granted through `ACTION_OPEN_DOCUMENT_TREE`, which are persisted with `takePersistableUriPermission`. It provides:

- list, stat, create, rename and delete;
- copy and move, using provider-side `moveDocument` when possible and a streamed copy otherwise. Conflicts are handled as skip, replace or keep both, and operations report progress and can be cancelled;
- ZIP and unzip, guarded against zip slip, more than 20,000 entries and more than 8 GB of output;
- bounded name search.

Library files are deleted through `MediaStore.createDeleteRequest`, so Android confirms each deletion.

## 14. Decisions

- **Media conversion: not included.** Converting formats needs FFmpeg or similar native codecs. That would add 15–40 MB per ABI, break the 30 MB budget and bring GPL/LGPL and codec-patent obligations. Android's Media3 already plays every format the device supports. Revisit only as a separate optional download.
- **Network streaming: HTTPS only.** Supported: progressive HTTPS video and HLS/DASH as far as Media3 supports them. Not supported: plain http, SMB/DLNA/FTP, and credentials in URLs. Stream addresses are not stored in history.
- **Duplicates:** candidates are grouped by exact size, then compared by SHA-256 of the size plus the first and last megabyte. Only media in the library is checked, and only on the device.
