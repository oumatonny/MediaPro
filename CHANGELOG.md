# Changelog

## Unreleased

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
