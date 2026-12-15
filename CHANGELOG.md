# Changelog

## Unreleased

### Media library and playback
- The app now reads your media: videos, music and photos from Android's media index (MediaStore), including SD cards on Android 10+. Read-only: no folder walking and no other apps' private storage. Ringtones and notification sounds are left out, and so are folders with a `.nomedia` file.
- Player tab: Videos and Music lists with thumbnails, album art, duration, search and sort, plus pull-to-refresh. The library rescans whenever you return to the app.
- Files tab: media folders (with SD-card marker) that open to their contents, and a Photos grid.
- Home: real counts and a "Recently added" row. Screens without access show an "Allow access" button, or "Open settings" once Android stops asking. Partial access (Android 14 "selected photos") shows a banner offering full access.
- Video player: full screen, auto-rotate to the video's shape, play/pause, seek bar, ±10 s buttons and double-tap, previous/next, speed 0.5×-2×, fit/fill, auto-advance, screen kept on, and a clear message for unsupported or damaged files. Uses Android's Media3 player through `video_player`.
- Music: queue from any list ("Play all" or tap a song), mini player above the navigation bar, Now Playing screen (artwork, seek, previous/next, repeat off/all/one, up next) and auto-advance. Music keeps playing when the app goes to the background, but there are no notification or lock-screen controls yet.
- Photo viewer: swipe between photos, pinch to zoom, details sheet. HEIC and EXIF rotation are handled by Android's decoder.
- Build fixes: `compileSdk` 37 (required by `permission_handler`). Universal APK 25.1 MB, arm64 9.7 MB.

### Branding, access, themes and vault lock
- MediaPro launcher icon: adaptive icon with an Android 13 themed-icon layer, round icon and PNG fallbacks, generated from one geometry by `tool/generate_brand_assets.py`. SVG masters are in `assets/branding/`.
- Branded splash screen on Android 8-11 and on the Android 12+ splash API.
- First-launch welcome and "Allow access" screen that triggers Android's prompts for photos/videos/music (or storage on Android 12 and older) and notifications. "Not now" skips them.
- Settings → Access: current permission status with Allow / Open settings actions; refreshes when returning to the app.
- Themes: five presets (Midnight Blue, Amethyst, Emerald, Sunset, AMOLED Black) with different colours and corner styles, plus "Your image": pick a photo, its colours theme the app and it shows as the background, with a dim slider.
- Private Vault lock: 4-12 digit PIN (never stored; Keystore-bound PBKDF2 verifier), growing lockouts after wrong attempts, optional fingerprint unlock, auto-lock on background, tab change and 2 minutes idle, screenshots blocked while unlocked, "Forgot PIN?" reset with explicit warning. File import/encryption is not implemented yet.
- Minimum Android version raised to 8.0 (API 26).

### Phase 0 — Technical decisions
- Architecture, package choices and APK size budget recorded in `docs/architecture.md`.
- Draft Private Vault threat model and recovery limitations in `docs/vault-threat-model.md`.
- On-device prototypes (video, background audio, SAF, Keystore/biometrics) still pending: no device was connected.

### Phase 1 — Project foundation
- Flutter Android project `mediapro` (application ID `com.mediapro.app`, label "MediaPro").
- Feature-first structure, Riverpod state management, go_router with per-tab navigation stacks.
- Light and dark themes from the design tokens; theme preference (System/Light/Dark) persisted.
- Navigation shell with Home, Files, Player, Private and Settings: bottom bar in portrait, side rail on wide/landscape screens.
- Reusable cards, section headers, icon badges, empty/info/error states, confirmation dialog, option sheet and snackbar helpers.
- Vector MediaPro brand mark and wordmark.
- Privacy-preserving logger (debug-only, redacts paths/URIs) and global error hooks; no crash reporting.
- Release size: R8 code/resource shrinking and compressed native libraries; arm64 APK 8.0 MB.
- Android backup disabled for app data.
- Stricter lint rules; widget tests for navigation, theme persistence and responsive layout; logger redaction unit tests.
