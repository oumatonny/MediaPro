# MediaPro — Product & UI Design Specification

**Product:** MediaPro  
**Platform:** Android phone (Flutter)  
**Product type:** Offline-first media player, file manager and encrypted private vault  
**Working tagline:** Play. Manage. Secure.

---

## 1. Product vision

MediaPro is a polished Android application that brings video playback, music playback, file management and private file storage into one coherent experience.

It should feel like a premium, dependable Android utility—not a collection of unrelated tools. The app must be fast on mid-range phones, work well offline, respect Android storage permissions, and explain privacy boundaries clearly.

### Primary goals

1. Play locally stored video and audio reliably.
2. Help users browse, organize, move, copy, rename, share and delete files they are permitted to access.
3. Offer an encrypted Private Vault for files the user intentionally imports.
4. Find media in user-accessible locations, including media not indexed by Android's media library.
5. Provide useful extras without making the core interface crowded.

### Non-goals and platform boundaries

- Do not bypass Android sandboxing, scoped storage, app permissions, encryption or another app's private directories.
- Do not promise to reveal another app's protected/locked folders.
- “Show hidden files” means showing dotfiles and other hidden entries in directories the user has permission to browse, and discovering accessible media omitted from the media index.
- A `.nomedia` file can affect media indexing; it is not encryption or a security boundary.
- Do not disguise vault contents as harmless files or implement deceptive decoy features.
- Do not upload, scan or transmit user files without explicit consent.

---

## 2. Brand and visual identity

### Name and positioning

**MediaPro**  
Tagline: **Play. Manage. Secure.**

The brand should communicate three capabilities:
- Play: video and music playback.
- Manage: a capable, familiar file manager.
- Secure: a genuinely encrypted private vault.

### Logo direction (implementation brief)

Create a distinctive, original vector logo:
- Core symbol: a geometric play triangle formed from two flowing, interlocking ribbon shapes.
- A small, integrated shield or subtle lock detail may communicate privacy, but must not overwhelm the play symbol.
- The mark must remain recognizable at 24×24 dp and at Android launcher icon sizes.
- Use a clean, modern silhouette; avoid tiny details, thin strokes and excessive glow.
- Wordmark: “Media” in white and “Pro” in electric blue, using a geometric sans-serif.
- Provide a monochrome version and a single-colour version for adaptive icon masks.
- Prefer SVG source and Flutter-compatible vector assets; generate Android launcher assets from the approved master.
- Do not use copyrighted logos or imitate VLC, MX Player, Solid Explorer or other brands.

### Colour palette

| Token | Hex | Usage |
|---|---|---|
| `background` | `#080D1A` | Main app background |
| `surface` | `#101A2B` | Cards, sheets, panels |
| `surfaceElevated` | `#17243A` | Elevated cards and menus |
| `primary` | `#168BFF` | Main actions, active navigation |
| `primaryBright` | `#24B5FF` | Highlights and progress |
| `secondary` | `#8B5CF6` | Secondary accent, vault identity |
| `success` | `#22C55E` | Successful operations |
| `warning` | `#F59E0B` | Warnings |
| `danger` | `#EF4444` | Destructive actions |
| `textPrimary` | `#F5F7FB` | Main text |
| `textSecondary` | `#A8B3C7` | Supporting text |
| `divider` | `#26344B` | Dividers and outlines |

Use gradients sparingly. Avoid neon glows on every element. The interface should remain readable and restrained.

### Typography

- Use a modern sans-serif such as Inter or the Android system font.
- Screen titles: 22–26 sp, semibold.
- Section titles: 16–18 sp, semibold.
- Body: 14–16 sp.
- Metadata: 12–13 sp.
- Maintain accessible contrast and support Android font scaling.

### Shape, spacing and iconography

- 8 dp base spacing system.
- Cards: 14–18 dp corner radius.
- Buttons: 12–14 dp corner radius; minimum 48 dp touch height.
- Use consistent Material Symbols or a single coherent icon family.
- Use thumbnails for media; use file-type icons for documents and unknown formats.
- Avoid emoji as primary UI icons.

---

## 3. Information architecture

### Main navigation

Use a bottom navigation bar with five destinations:

1. **Home** — overview, recent files, continue watching/listening, quick actions.
2. **Files** — storage locations, folders, file operations and search.
3. **Player** — media library, playlists, queue and now-playing entry point.
4. **Private** — vault entry and vault management after authentication.
5. **Settings** — permissions, playback, privacy, appearance and about.

The currently playing media should remain accessible through a compact mini-player above the bottom navigation when appropriate.

### Global interaction rules

- Preserve the user's current folder and scroll position when navigating back.
- Use confirmation for permanent deletion and vault removal.
- Offer undo for reversible file operations where practical.
- Show progress and cancellation for long-running operations.
- Never silently overwrite a file.
- Explain why a permission is needed at the point it becomes relevant.
- Do not request every Android permission at first launch.

---

## 4. Screen specifications

### 4.1 First launch and onboarding

Purpose: explain the app and request only necessary access.

Screens:
1. Welcome: logo, short value proposition and “Get started”.
2. Feature introduction: Play, Manage, Secure.
3. Permission education: explain media access and folder access separately.
4. Optional vault setup: allow the user to set this up later.

Requirements:
- App must remain useful if the user declines optional permissions.
- Use Android's supported permission and folder-picker flows.
- Provide a clear “Not now” option where possible.

### 4.2 Home dashboard

Layout:
- Top app bar: logo/name, search, overflow menu.
- “Continue” card with last played item and progress.
- Quick access tiles: Videos, Music, Files, Private Vault.
- Recently added media list.
- Recent folders or pinned locations.
- Storage summary only for locations the app can actually inspect.

States:
- First-use empty state with “Scan folders” and “Browse files”.
- Permission-denied state with an explanation and settings shortcut.
- Loading skeletons; no fake placeholder statistics.

### 4.3 Video library

- Tabs or filters: All, Folders, Recently added, Watched.
- Sort by name, date, size and duration.
- Grid/list toggle.
- Thumbnail, title, duration, file size and folder.
- Multi-select mode for supported file operations.
- Search by filename.
- Do not claim a file is playable until its format/decoder is supported.

### 4.4 Video player

Design:
- Immersive full-screen playback.
- Tap to show/hide controls.
- Top row: back, title, audio/subtitle track and overflow actions.
- Centre: seek/skip and play/pause controls.
- Bottom: timeline, elapsed time, duration and playback options.

Controls and features:
- Play/pause, seek, previous/next.
- Playback speed (supported range determined by player engine).
- Aspect ratio / fit modes.
- Audio track selection when available.
- Subtitle selection and local subtitle loading where supported.
- Subtitle delay and size controls where supported.
- Screen orientation and screen-lock toggle.
- Picture-in-picture only where Android version, app configuration and device support it.
- Resume playback from last position, with a user setting to disable history.
- Gesture controls for seeking, brightness and volume must be configurable and must not interfere with accessibility.
- Handle unsupported codecs and corrupted files with actionable messages.

### 4.5 Audio library and player

Library:
- Songs, Albums, Artists, Folders and Playlists.
- Search, sort, favourites and recently played.
- Metadata editing only if implemented safely and supported.

Now Playing:
- Album art or generated artwork fallback.
- Track title, artist, album.
- Seek bar and elapsed/remaining time.
- Previous, play/pause, next.
- Shuffle, repeat and queue.
- Output route where supported.
- Sleep timer.
- Optional equalizer only if a compatible Android audio-effects implementation is available on the device.

Background playback:
- Android media session and foreground playback service.
- Notification controls and lock-screen metadata.
- Correct audio focus handling, interruptions and headset unplug behaviour.
- Stop/release resources when playback ends.

### 4.6 File manager

Top bar:
- Current location breadcrumb.
- Search.
- Sort/filter.
- Overflow menu.

Views:
- Grid and list modes.
- Internal storage and user-granted folders.
- Common categories: Videos, Audio, Images, Documents, Archives and Downloads, based on accessible content.
- File details: name, type, size, modified date and location.

Operations:
- Open/play, copy, move, rename, share, delete and create folder.
- Multi-select and batch actions.
- Sort by name, modified date, size and type.
- ZIP create/extract in a later phase; RAR support only if a suitable lawful library is selected.
- Conflict handling: Skip, Replace (with clear confirmation), Keep both.
- Show progress, errors and partial failures.
- Respect SAF document and tree URIs; do not assume every file has a normal filesystem path.

### 4.7 Hidden files and folders

- Add a “Show hidden files” preference.
- Show dot-prefixed entries where the granted provider exposes them.
- Explain that some Android providers do not expose every hidden entry.
- Detect `.nomedia` only in accessible locations and explain its media-indexing effect.
- Offer “Scan this folder” for user-selected locations.
- Never imply this reveals private data from other apps.

### 4.8 Private Vault

The vault is a secure, app-managed storage area—not merely a hidden directory.

Entry:
- Private tab.
- Authenticate before listing vault content.
- Support device biometrics where available, with a secure fallback credential.
- Auto-lock after configurable inactivity and when app leaves foreground.

Vault home:
- Categories: Photos, Videos, Audio, Documents and Folders.
- Import files using Android's system picker.
- Export/decrypt only after authentication and explicit user action.
- Rename, organize and permanently delete vault items.
- Display storage usage for vault content.

Security requirements:
- Encrypt file contents using a vetted cryptographic library and authenticated encryption (AES-GCM or an equally reviewed construction).
- Generate and protect encryption keys using Android Keystore-backed facilities where feasible.
- Never hard-code keys, passwords, PINs or secrets.
- Never store a plaintext PIN. Use a properly designed credential-verification/key-derivation scheme; document threat-model trade-offs.
- Use unique nonces/IVs correctly and authenticate metadata where appropriate.
- Avoid plaintext temporary files; if unavoidable, minimize exposure and clean up reliably.
- Do not claim protection against rooted devices, malware, forensic access or a compromised operating system.
- Provide a recovery warning: losing the vault credential/key may make content unrecoverable. Do not invent a cloud recovery mechanism.
- Exclude vault plaintext from media scanning, thumbnails, backups and logs.
- Do not send vault contents to analytics or crash reporting.
- Test app reinstall, device migration and key invalidation behaviour.

### 4.9 Search and discovery

- Global search for accessible file names and media metadata.
- Filters: Videos, Audio, Images, Documents, Folders.
- Search should not index vault plaintext.
- Recent searches can be cleared.
- Search results must show actual location and file type.

### 4.10 Playlists and queue

- Create, rename and delete playlists.
- Add/remove/reorder tracks.
- Queue management.
- Favourite tracks.
- Persist playlists locally.
- Handle missing/moved files gracefully.

### 4.11 Settings

Sections:
- Appearance: dark/light/system theme, grid/list default, thumbnail preference.
- Playback: resume, speed default, gestures, orientation, history.
- Library: scan folders, hidden files, sorting.
- Privacy: vault timeout, biometric preference, clear history.
- Storage: cache management and accessible storage locations.
- About: version, licences, privacy policy and open-source notices.

---

## 5. Responsive and accessibility requirements

Although the first target is Android phones:
- Support compact and large phones.
- Adapt to portrait and landscape.
- Avoid fixed-width layouts.
- Respect system insets, cutouts and gesture navigation.
- Support Android font scaling and screen readers.
- Use semantic labels for icon-only controls.
- Provide adequate contrast and touch targets.
- Do not rely on colour alone to communicate status.
- Ensure controls remain reachable in one-handed use.

---

## 6. Motion and feedback

- Use short, subtle transitions (roughly 150–250 ms).
- Use shared-element transitions only where they improve orientation.
- Animate mini-player expansion/collapse.
- Use progress indicators for scans, imports, exports and file operations.
- Provide haptic feedback only for meaningful actions and respect system settings.
- Avoid excessive blur, glass effects and animated gradients.

---

## 7. Empty, loading and error states

Every major screen must have:
- Loading state.
- Empty state with a useful next action.
- Permission-denied state.
- Recoverable error state.
- Offline state where relevant.

Examples:
- “No videos found” → Browse folders / Scan selected folder.
- “Folder access required” → Choose folder.
- “This format isn't supported” → Open with another app / View details.
- “Import failed” → Retry; show which item failed.
- “File moved or deleted” → Remove stale library entry.

---

## 8. Privacy and data principles

- Offline-first by default.
- No account required for core features.
- No cloud sync in the initial release.
- No advertising SDK in the initial release.
- No collection of file names, paths, thumbnails or vault metadata for analytics.
- Any future telemetry must be opt-in, minimal and documented.
- Provide a privacy policy before public release.
- Use Android's supported storage APIs and least-privilege permissions.

---

## 9. Definition of done

The UI is ready when:
- Navigation is consistent and every destination has complete states.
- Playback controls are usable in portrait and landscape.
- File operations work through Android-supported storage APIs.
- The vault encrypts imported files and does not expose plaintext in normal library scans.
- Permissions are requested contextually.
- The app handles missing files, unsupported formats and process recreation.
- Accessibility, performance and privacy checks pass on real Android devices.
