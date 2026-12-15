# Master Build Prompt — MediaPro Flutter Android App

You are a senior Flutter engineer, Android platform specialist, product designer and application security engineer. Build **MediaPro**, a premium Android-first media player and file manager with a genuinely encrypted Private Vault.

Read `design.md` and `todo.md` completely before writing code. Treat them as the product specification and implementation plan. Follow the phases in `todo.md`; do not attempt a rushed, monolithic implementation.

## Product objective

Create a reliable, offline-first Android application that combines:
- Local video playback.
- Local music playback with background audio and Android media notifications.
- File manager for user-accessible storage.
- Hidden-file browsing within locations the user is permitted to access.
- A secure Private Vault that encrypts files imported by the user.
- Search, playlists, favourites, settings and carefully scoped utilities.

Product name: **MediaPro**  
Tagline: **Play. Manage. Secure.**

Target: Android phones first. Use Flutter stable and Dart stable, null safety, responsive layouts and current Android platform practices.

## Mandatory working method

1. Inspect the existing repository before changing anything. If it is empty, create the Flutter project.
2. Read `design.md` and `todo.md`.
3. Start by reporting the proposed architecture, package choices and any Android-specific proof-of-concepts required.
4. Implement one phase at a time, following `todo.md`.
5. After each phase:
   - Run formatting and `flutter analyze`.
   - Run relevant unit/widget/integration tests.
   - Build and launch on an Android emulator or physical device where available.
   - Fix errors before moving on.
   - Update `todo.md` by checking only genuinely completed tasks.
   - Summarize changed files, tests run, known issues and the next phase.
6. Never mark a feature complete when it is only a mockup or placeholder.
7. Do not silently replace a failed integration with fake data.
8. If a platform limitation or package incompatibility appears, explain it and propose a compliant alternative before proceeding.
9. Keep code readable, modular, documented and maintainable.

## Architecture requirements

Use a feature-first, layered architecture. Keep UI, application state, domain logic and data/platform access separate.

Suggested structure:

```text
lib/
  main.dart
  app/
    app.dart
    router.dart
    theme/
  core/
    errors/
    permissions/
    storage/
    database/
    services/
    widgets/
    utils/
  features/
    home/
      data/
      domain/
      presentation/
    files/
      data/
      domain/
      presentation/
    video/
      data/
      domain/
      presentation/
    audio/
      data/
      domain/
      presentation/
    vault/
      data/
      domain/
      presentation/
    search/
      data/
      domain/
      presentation/
    playlists/
      data/
      domain/
      presentation/
    settings/
      data/
      domain/
      presentation/
```

Use a consistent state-management approach such as Riverpod or Bloc. Choose one and use it consistently. Use a routing solution appropriate for nested navigation. Use a local database such as SQLite/Drift or Isar only after checking package health and fit. Persist preferences separately from media metadata.

Do not add dependencies merely for fashion. Before choosing packages, verify current maintenance, Android support, licence, minimum SDK, API compatibility and known issues. Record package choices and reasons in `docs/architecture.md`.

## Design requirements

Follow `design.md` closely.

Visual direction:
- Premium, cinematic dark interface with restrained electric-blue primary accents and violet secondary accents.
- Main background `#080D1A`; surfaces `#101A2B` and `#17243A`; primary `#168BFF`; secondary `#8B5CF6`.
- Clean sans-serif typography, clear hierarchy, generous spacing and consistent rounded surfaces.
- Avoid clutter, excessive gradients, constant glow, tiny text and generic AI-looking layouts.
- Support light mode and system theme as well as dark mode.
- Use real media thumbnails when available and tasteful file-type icons otherwise.
- Provide complete loading, empty, error and permission-denied states.
- Make the app accessible with semantic labels, contrast, scalable text and large touch targets.

Main navigation: **Home, Files, Player, Private, Settings**. Keep the mini-player accessible when audio is playing.

## Brand and logo requirements

Create an original MediaPro identity. The logo concept should combine:
- A simple geometric play symbol.
- Interlocking ribbon or flowing media shapes.
- A subtle shield/lock reference to privacy.
- A crisp silhouette that remains recognizable at small launcher-icon sizes.

Wordmark: “Media” in white and “Pro” in electric blue. Provide:
- Editable SVG master.
- Symbol-only version.
- Horizontal wordmark.
- Monochrome/light/dark variants.
- Android adaptive launcher icon exports.
- Splash-screen asset.

Do not imitate existing media-player or file-manager logos. Keep logo source in the project, for example under `assets/branding/`, and document how raster/launcher variants were generated. Do not use a text emoji as the final logo.

## Functional requirements

### A. Home
- Continue watching/listening.
- Quick access to Videos, Music, Files and Private Vault.
- Recently added and recently played.
- Accessible storage summary only when the underlying data is reliable.
- Useful first-use empty state.

### B. Video player
- Reliable local playback using a maintained Android-compatible playback engine.
- Play/pause, seek, skip, previous/next.
- Playback speed, aspect ratio and orientation controls.
- Subtitle loading/selection and track selection where supported.
- Configurable gestures for seek, brightness and volume.
- Resume position and playback history preferences.
- Picture-in-picture only where supported and correctly configured.
- Clear errors for unsupported codecs, missing files and corrupt media.
- Do not claim all formats are supported unless tested.

### C. Audio player
- Browse songs, albums, artists, folders and playlists.
- Now Playing screen with artwork, queue, shuffle, repeat and favourites.
- Sleep timer.
- Correct Android audio focus and interruption handling.
- Background playback through Android media session/foreground service.
- Notification and lock-screen controls.
- Headset unplug behaviour and Bluetooth route handling.
- Equalizer only if a real, compatible implementation is available.

### D. File manager
- Browse internal storage and user-selected folders through Android-supported APIs.
- Use Storage Access Framework/document URIs where required; do not assume every URI maps to a filesystem path.
- Grid/list view, breadcrumbs, search, sort, filters and file details.
- Create folder, copy, move, rename, share and delete.
- Multi-select and batch operations.
- Confirm destructive actions and overwrites.
- Show progress, cancellation and partial failures.
- ZIP support may be added after dependency and security review.

### E. Hidden files
- Offer a clear “Show hidden files” setting.
- Show dotfiles and hidden entries only where the selected storage provider exposes them and access is granted.
- Detect `.nomedia` in accessible locations and explain that it affects media indexing, not encryption.
- Allow scanning user-selected folders for media omitted from the media index.
- Never bypass scoped storage or Android app sandboxing.

### F. Private Vault — security-critical
Build a real encrypted vault, not a hidden folder.

- The user explicitly imports files into the vault using the Android system picker.
- Encrypt file contents with authenticated encryption such as AES-GCM using a vetted, maintained cryptographic implementation.
- Use unique nonces/IVs correctly.
- Protect encryption keys with Android Keystore-backed facilities where feasible.
- Never hard-code keys or store plaintext PINs.
- Use a reviewed credential-verification/key-derivation design.
- Authenticate before listing or opening vault content.
- Support biometrics with a secure fallback where supported.
- Auto-lock after inactivity and when the app backgrounds.
- Keep vault plaintext out of media scans, thumbnails, search, logs, analytics and ordinary backups.
- Avoid plaintext temporary files; minimize and clean up any unavoidable temporary data.
- Require authentication for export/decryption.
- Explain that losing the required credential/key may make vault content unrecoverable.
- Document threat-model limitations, including rooted devices, malware and a compromised OS.
- Do not claim that the vault can reveal or unlock another app's protected folders.
- Obtain an independent security review before making strong security claims.

### G. Search and playlists
- Global search across accessible filenames and metadata.
- Filter by media/file type.
- Do not index vault plaintext.
- Playlists, queue, favourites and recently played.
- Handle missing or moved media gracefully.

### H. Settings
- Theme, playback, scan, hidden-file, privacy, vault timeout and cache settings.
- Explain permissions and offer a shortcut to Android settings when appropriate.
- Include app version and open-source licence notices.

## Android permissions and privacy

Use least privilege. Ask only when a user invokes a feature that needs a permission. Prefer Android system pickers and SAF grants for user-selected content. Do not request broad all-files access unless a documented, policy-compliant product requirement genuinely needs it and the app qualifies under current Google Play policy.

Core functionality should work offline. Do not add cloud sync, advertising or analytics to the initial release. Never upload, inspect remotely or transmit personal files without explicit consent.

## Quality requirements

- No fake media records, fake storage statistics or demo-only controls in production.
- No dead buttons.
- No unhandled exceptions in normal flows.
- No file overwrite without clear confirmation.
- No plaintext vault data in logs or ordinary media caches.
- Gracefully handle permission revocation, missing files, low storage, app process death and interrupted operations.
- Test on physical Android devices, including a lower-spec device.
- Profile memory during video playback and large folder browsing.
- Include unit, widget and integration tests.
- Run `dart format`, `flutter analyze`, tests and a signed release build before release.

## Initial task

Begin with Phase 0 and Phase 1 only:
1. Inspect the repository and environment.
2. Validate the critical Android integrations with small proof-of-concepts.
3. Propose and document the architecture and dependency choices.
4. Create the Flutter project foundation, theme, routing and navigation shell.
5. Update `todo.md` honestly.
6. Provide exact commands to run the app on an Android phone over USB debugging.

Do not jump ahead to the vault or advanced tools until the platform proof-of-concepts and architecture are sound.
