# Changelog

## Unreleased

### Music
- Background playback with notification and lock-screen controls (`just_audio` + `audio_service`). Pauses when headphones are unplugged or Bluetooth disconnects, and handles calls and other apps' audio.
- Music library with Songs, Albums, Artists, Folders and Playlists tabs, plus shuffle-all.
- Playlists: create, rename, delete, add, remove and drag to reorder. Also Favourites and Recently played.
- Now Playing: shuffle, repeat, favourite, add to playlist, sleep timer (15/30/45/60 min or end of track) and equalizer (on devices that have one).
- The last queue is restored, paused, when MediaPro starts.

### Video
- Swipe gestures: seek, left-side brightness, right-side volume (can be turned off).
- Subtitles (SRT/WebVTT) with timing offset and size, and audio-track selection.
- Orientation lock, screen lock, picture-in-picture and aspect modes.
- Resume where you stopped, with "Start over", and a "Continue watching" list.
- HTTPS network streams. Clear messages for missing, moved or unsupported files.

### Files
- Files → Device:
  - storage usage, folders you opened, and "Open a folder" (Android folder picker, persisted);
  - browse with breadcrumbs, grid or list, and thumbnails;
  - create folder, rename, delete permanently (with confirmation), share and details;
  - multi-select;
  - copy and move with Skip / Replace / Keep both, progress, cancel and a summary of failures;
  - zip and unzip, with protection against unsafe archives;
  - search, a hidden-files option and a `.nomedia` explanation.
- Storage analyzer and duplicate finder.
- Long-press any video, song or photo for Play, Favourite, Add to playlist, Share, Details, Move to Private Vault and Delete. Delete uses Android's own confirmation.
- Global search across videos, music, photos, playlists and folders, plus documents in the folders you opened. The vault is never searched.
- The library opens instantly from a cache, rescans in the background, and can be stopped.

### Private Vault
- Real file encryption: AES-256-GCM in 64 KB authenticated chunks, a random data key wrapped by a key derived from your PIN and an Android Keystore key, and files on disk named by random ids.
- Fingerprint unlock now uses a Keystore key that needs biometric authentication to release the data key. Enrolling a new fingerprint turns it off safely. **Turn fingerprint unlock on again after updating.**
- Import from the picker or the library, with progress, cancel, a low-storage check and an offer to delete the originals.
- Folders and categories; rename, move, export (decrypt to a folder you choose) and permanent delete.
- In-app photo viewer and player streaming straight from the encrypted file. Vault media never appears in notifications.
- Configurable auto-lock (30 s to 10 min).

### Settings and app
- New settings: playback, library and files, privacy (history, vault timeout), storage (caches), version and help.
- Accessibility: contrast fixes (button text on the primary colour, selected segments), tests for tap targets, labels and contrast, and layout at 200% text size.
- Release builds are signed with MediaPro's upload key. **Uninstall older (debug-signed) builds before installing.**
- Privacy policy, permissions review, store listing draft and release notes added.
- Sizes: universal APK 27.7 MB, arm64 10.6 MB.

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
