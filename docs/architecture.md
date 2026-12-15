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

### In use (Phase 1)

| Package | Version | Why | Size impact |
|---|---|---|---|
| `flutter_riverpod` | ^3.5.0 | One state-management approach for the whole app; testable overrides. | Dart only |
| `go_router` | ^18.2.1 | Official routing package; `StatefulShellRoute` keeps each tab's stack and scroll position. | Dart only |
| `shared_preferences` | ^2.5.6 | Small UI preferences (`SharedPreferencesWithCache`, allow-listed keys). | Small (DataStore) |
| `permission_handler` | ^13.1.1 | Runtime media and notification permission prompts and status. | Small |
| `image_picker` | ^1.2.4 | Android Photo Picker for the custom theme image (needs no storage permission). | Small |
| `path_provider` | ^2.1.6 | App-private directory for the stored theme image. | Small |
| `local_auth` | ^3.0.3 | Fingerprint/face unlock through `BiometricPrompt`. Requires `FlutterFragmentActivity`. | Small |

Native code (no extra dependency): `MainActivity.kt` exposes `mediapro/platform` (API level) and `mediapro/vault_lock` (PIN verifier, lockouts, `FLAG_SECURE`), implemented in `VaultLock.kt`.

Removed: `cupertino_icons` (iOS-only glyph font; the app uses Material icons).

### Planned (validate before adoption, at the start of each phase)

| Need | Candidate | Reason / size rationale |
|---|---|---|
| Video playback | `video_player` (Android: ExoPlayer/Media3) | Uses Android's Media3. ~1–2 MB of dex. **Rejected for now:** `media_kit` (bundles libmpv/FFmpeg, ~20–30 MB per ABI; would exceed the APK budget alone). |
| Audio playback | `just_audio` + `audio_service` | Also Media3; shares the ExoPlayer code with video. `audio_service` provides the media session, foreground service and notification controls. |
| Media library DB | `sqflite` | Uses Android's built-in SQLite: no native library added. Drift/Isar ship their own native binaries. |
| Media discovery | Platform channel to `MediaStore` (Kotlin) | Small, exact control over projections and scoped-storage behaviour; evaluate `on_audio_query`/`photo_manager` only if they save real work. |
| Folder access | Platform channel to SAF (`ACTION_OPEN_DOCUMENT_TREE`, `DocumentsContract`) with persisted URI permissions | Document URIs are not file paths; a thin Kotlin layer avoids path assumptions. |
| Thumbnails | `ContentResolver.loadThumbnail` (API 29+) / `MediaMetadataRetriever` via platform channel | No extra dependency. |
| Vault crypto | Kotlin `javax.crypto` AES-256-GCM + Android Keystore via platform channel | Platform-vetted (Conscrypt/BoringSSL), hardware-backed keys where available, **zero** APK cost. Pure-Dart AES is slower and less reviewed. |
| Share | `share_plus` | Android share sheet. |
| ZIP | `archive` (pure Dart), after security review (zip-slip, size limits) | Phase 6. |

## 5. APK size budget

Measured on 2026-12-15 (with media library and `video_player`/Media3; release, R8 + resource shrinking, compressed native libs):

| Artifact | Size |
|---|---|
| `app-arm64-v8a-release.apk` | 9.7 MB |
| `app-armeabi-v7a-release.apk` | 9.3 MB |
| `app-x86_64-release.apk` | 9.9 MB |
| Universal `app-release.apk` (3 ABIs) | 25.1 MB |

Before native-library compression, arm64 was 17.4 MB. The size measures used:
- `isMinifyEnabled` + `isShrinkResources` (R8) for release.
- `packaging.jniLibs.useLegacyPackaging = true`: compresses `libflutter.so`/`libapp.so` in the APK. Trade-off: Android extracts them at install, so installed size is slightly larger. Play AAB delivery compresses downloads anyway.
- Distribute **split-per-ABI APKs** (`flutter build apk --split-per-abi`) or an **AAB**. The universal APK triples the native code and will cross 30 MB as features land.
- No bundled fonts (system font), vector brand mark instead of PNG artwork.

Per-ABI headroom is about 20 MB. Every new dependency must report its size delta (`flutter build apk --analyze-size --target-platform android-arm64`).

## 6. Android configuration

- `applicationId`: `com.mediapro.app` (Kotlin namespace kept as `com.mediapro.mediapro`; changing it only affects generated code).
- `minSdk` **26** (Android 8.0): needed for `PBKDF2WithHmacSHA256` in the vault PIN verifier. `targetSdk`: Flutter default (36). `compileSdk` **37**: required by `permission_handler` 13 (AGP 9.1 warning suppressed in `gradle.properties`). Final `minSdk` is decided after the Phase 0 prototypes (`audio_service`, `local_auth` and `loadThumbnail` each have floors; API 29 would simplify scoped storage and thumbnails).
- `android:allowBackup="false"`: app data, and later vault material, is excluded from Android backup and device-transfer. Revisit with explicit `dataExtractionRules` if non-vault settings backup is wanted.
- Permissions: `READ_MEDIA_VIDEO`, `READ_MEDIA_AUDIO`, `READ_MEDIA_IMAGES` (Android 13+), `READ_EXTERNAL_STORAGE` (`maxSdkVersion=32`), `POST_NOTIFICATIONS`, and `USE_BIOMETRIC` (merged from `local_auth`). Android has no install-time prompt for these. They are requested on the first-launch "Allow access" screen with an explanation, can be skipped, and are shown with grant/settings actions in Settings → Access. No `MANAGE_EXTERNAL_STORAGE`. Debug/profile manifests carry `INTERNET` only for Flutter tooling.
- Release signing still uses the debug key. A real upload key is configured in Phase 11 and never committed.

## 7. Open validation work (Phase 0, needs a physical device)

These are not done. No device was connected during Phase 0/1.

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

See `vault-threat-model.md` §"Implemented". In short: the PIN is never stored. It is checked against `HMAC(Keystore key, PBKDF2-SHA256(PIN, salt, 310k))`, with growing lockouts after 5 failures. Fingerprint unlock uses `BiometricPrompt` as a gate (not yet bound to a crypto key). Auto-lock happens on background, on leaving the tab and after 2 minutes idle. `FLAG_SECURE` is set while unlocked.

## 11. Media library and playback

- **Discovery:** `MediaStoreBridge.kt` queries MediaStore (`mediapro/media` channel: `query`, `thumbnail`, `image`) on a 3-thread pool. All external volumes on Android 10+ (SD cards). Folder = `RELATIVE_PATH` (API 29+) or derived from `_data` (API 26-28). Only content URIs reach Dart; nothing is copied.
- **Thumbnails:** `ContentResolver.loadThumbnail` (API 29+), or the legacy thumbnail APIs / `MediaMetadataRetriever` artwork on API 26-28. JPEG bytes cached in a 400-entry in-memory LRU (`ThumbnailCache`).
- **Photos:** decoded natively (`ImageDecoder` on API 28+, so HEIC works and EXIF rotation is applied), max 2560 px.
- **State:** `mediaLibraryProvider` (FutureProvider) checks the permission first, queries the three kinds in parallel and tolerates one kind failing (partial access). It is invalidated on app resume, after permission requests and on pull-to-refresh.
- **Playback:** `video_player` (Media3/ExoPlayer) for both video and music, so there is no second audio engine. `AudioController` (Riverpod Notifier) owns the music queue and uses `allowBackgroundPlayback`. **Not yet:** media session, foreground service, notification/lock-screen controls. Android may stop background music when it reclaims memory; that needs `audio_service` (Phase 5).
- **Vault separation:** vault files will live in app-private storage, which MediaStore never indexes, so they can't appear in the library.
