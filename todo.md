# MediaPro — Step-by-Step Implementation TODO
focus on making it less than 30mb of apk file

This is the implementation plan for the Flutter Android application. Complete phases in order. Do not build every feature in one large step; keep the app runnable after each phase.

## Project rules

- [ ] Target Android phones first; use Flutter stable and Dart stable.
- [ ] Use null safety, feature-first architecture and clear separation of UI, domain and data layers.
- [ ] Keep the app offline-first.
- [ ] Use Android-supported storage access; never bypass scoped storage or another app's sandbox.
- [ ] Do not implement fake security. Vault encryption must be real and reviewed.
- [ ] Keep dependencies current and check maintenance, licences and Android compatibility before adoption.
- [ ] Build and test on a physical Android phone regularly.
- [ ] Maintain `README.md`, `CHANGELOG.md` and this checklist as implementation progresses.

---

## Phase 0 — Requirements and technical validation

- [ ] Read `design.md` and agree on the MVP scope.
- [ ] Confirm minimum Android SDK based on chosen playback, biometric and storage packages.
- [ ] Verify candidate Flutter packages for maintenance, licences and compatibility.
- [ ] Prototype video playback on a physical device.
- [ ] Prototype background audio playback with notification controls.
- [ ] Prototype Android Storage Access Framework folder selection and file operations.
- [ ] Prototype biometric authentication and Android Keystore-backed key storage.
- [x] Write a short vault threat model and recovery limitations.
- [x] Record technical decisions in `docs/architecture.md`.

**Exit criteria:** the high-risk Android integrations have working proof-of-concepts before full UI development begins.

## Phase 1 — Flutter project foundation

- [x] Create the Flutter project: `flutter create mediapro`.
- [x] Configure Android application ID, app name and versioning.
- [x] Configure Android permissions only as required by implemented features.
- [x] Set up lint rules and formatting.
- [x] Create feature-first folders:
  - [x] `lib/app/`
  - [x] `lib/core/`
  - [x] `lib/features/home/`
  - [x] `lib/features/files/`
  - [x] `lib/features/video/`
  - [x] `lib/features/audio/`
  - [x] `lib/features/vault/`
  - [x] `lib/features/search/`
  - [x] `lib/features/playlists/`
  - [x] `lib/features/settings/`
- [x] Add app theme, colour tokens, typography and spacing tokens.
- [x] Add routing and state management.
- [x] Add dependency injection/service registration if needed.
- [x] Create reusable buttons, cards, dialogs, sheets and empty states.
- [x] Add error handling and logging that never records sensitive file content or vault secrets.
- [x] Confirm `flutter analyze` and a debug Android build pass.

**Exit criteria:** app launches with a polished shell, theme and navigation.

## Phase 2 — Brand assets and navigation shell

- [ ] Finalize original MediaPro logo concept.
- [ ] Create SVG master, monochrome mark and wordmark.
- [x] Export Android adaptive launcher icon assets.
- [x] Create splash screen using the approved mark.
- [x] Implement five main destinations: Home, Files, Player, Private and Settings.
- [ ] Implement mini-player shell.
- [ ] Implement responsive portrait/landscape layouts.
- [x] Add first-launch onboarding and permission education.
- [x] Add dark, light and system theme support.

**Exit criteria:** all main screens are navigable and visually consistent, even if some contain placeholders.

## Phase 3 — Local media discovery and library

- [x] Implement permission status service.
- [ ] Implement Android media access using a maintained package or platform integration.
- [ ] Implement user-selected folder access using SAF/document tree APIs.
- [ ] Store granted URI permissions where supported.
- [ ] Build media repository and metadata models.
- [ ] Scan only accessible locations.
- [ ] Handle scan cancellation and progress.
- [ ] Store library metadata locally.
- [ ] Handle missing, moved and inaccessible files.
- [ ] Add Videos, Audio and Images library views.
- [ ] Add sort, filter and filename search.
- [ ] Add empty, loading, denied and error states.
- [ ] Add “Show hidden files” for accessible folders.
- [ ] Detect `.nomedia` in accessible folders and explain its meaning.
- [ ] Ensure vault content is excluded from ordinary media scanning.

**Exit criteria:** users can browse real media they are permitted to access.

## Phase 4 — Video playback

- [ ] Select and integrate a maintained video playback engine compatible with target Android versions.
- [ ] Build player screen and controller overlay.
- [ ] Implement play/pause, seek and previous/next.
- [ ] Implement playback speed.
- [ ] Implement fit/fill/aspect-ratio options.
- [ ] Implement audio track selection where supported.
- [ ] Implement subtitle loading and selection where supported.
- [ ] Implement subtitle timing/size options where supported.
- [ ] Implement configurable seek, brightness and volume gestures.
- [ ] Implement orientation and screen-lock controls.
- [ ] Implement resume position and history preferences.
- [ ] Add picture-in-picture only after verifying Android configuration and device support.
- [ ] Handle unsupported codec, corrupt file, missing file and playback interruption.
- [ ] Test portrait, landscape, headset and app-background behaviour.

**Exit criteria:** common local video formats play reliably on target devices and failures are explained clearly.

## Phase 5 — Audio playback and background service

- [ ] Integrate a maintained audio playback package.
- [ ] Build audio library: Songs, Albums, Artists, Folders and Playlists.
- [ ] Build Now Playing screen.
- [ ] Implement queue, shuffle, repeat and favourites.
- [ ] Implement seek and track navigation.
- [ ] Implement sleep timer.
- [ ] Implement audio focus and interruption handling.
- [ ] Implement Android media session and foreground service.
- [ ] Add notification and lock-screen controls.
- [ ] Handle headset unplug and Bluetooth route changes.
- [ ] Verify background playback after screen lock and app navigation.
- [ ] Add equalizer only if device-compatible support is confirmed.

**Exit criteria:** audio continues correctly in the background with Android-standard controls.

## Phase 6 — File manager

- [ ] Implement storage locations screen.
- [ ] Implement folder breadcrumb navigation.
- [ ] Implement grid/list toggle.
- [ ] Implement file type icons and media thumbnails.
- [ ] Implement file details view.
- [ ] Implement create folder.
- [ ] Implement copy and move using supported document APIs.
- [ ] Implement rename.
- [ ] Implement delete with confirmation and clear permanent-delete wording.
- [ ] Implement share using Android share sheet.
- [ ] Implement multi-select and batch operations.
- [ ] Implement conflict handling: Skip, Replace with confirmation, Keep both.
- [ ] Implement operation progress, cancellation and partial-failure reporting.
- [ ] Implement ZIP create/extract after evaluating package compatibility and security.
- [ ] Add storage usage only where reliable data is available.

**Exit criteria:** users can safely manage files in locations granted to the app.

## Phase 7 — Private Vault security

- [ ] Complete and review the vault threat model.
- [ ] Choose a maintained cryptographic implementation with authenticated encryption.
- [ ] Design key generation, key wrapping and Android Keystore integration.
- [x] Design credential verification and key derivation; never store plaintext PINs. (PIN verifier: PBKDF2 + Keystore HMAC; data-key derivation still to design)
- [ ] Define nonce/IV uniqueness and authenticated metadata format.
- [ ] Implement encrypted import pipeline.
- [ ] Ensure plaintext is not written to persistent temporary storage unnecessarily.
- [ ] Implement authenticated vault unlock.
- [x] Add biometric unlock with secure fallback where supported. (UI gate via BiometricPrompt + PIN fallback; bind to a Keystore CryptoObject when file encryption lands)
- [x] Add auto-lock on timeout and app backgrounding.
- [ ] Implement vault categories and folders.
- [ ] Implement authenticated preview/playback of vault items.
- [ ] Ensure decrypted content is not indexed by Android media scanner.
- [ ] Implement explicit authenticated export/decryption.
- [ ] Implement permanent delete and key/material cleanup.
- [ ] Ensure vault paths, filenames, PINs, keys and plaintext are excluded from logs and analytics.
- [ ] Test wrong PIN, interrupted import, low storage, process kill and device restart.
- [ ] Document recovery limitations and the risk of losing credentials/keys.
- [ ] Arrange an independent security review before claiming the vault is secure.

**Exit criteria:** vault content is encrypted at rest, access is authenticated, and limitations are honestly documented.

## Phase 8 — Search, playlists and utilities

- [ ] Implement global search across accessible file metadata.
- [ ] Add filters for Videos, Audio, Images, Documents and Folders.
- [ ] Exclude vault plaintext and sensitive metadata from search.
- [ ] Implement playlist create, rename and delete.
- [ ] Implement add/remove/reorder tracks.
- [ ] Persist queue and playlists.
- [ ] Implement favourites and recently played.
- [ ] Add duplicate detection only with a clear, privacy-conscious strategy.
- [ ] Add storage analyzer for accessible locations.
- [ ] Evaluate media conversion as a separate optional feature; do not bundle large native codecs without reviewing licences and app size.
- [ ] Add network streaming only after defining supported protocols and security constraints.

**Exit criteria:** secondary features work without compromising the core app's speed or privacy.

## Phase 9 — Settings, accessibility and polish

- [x] Implement theme preferences. (System/Light/Dark, 5 presets, custom image theme)
- [ ] Implement playback preferences.
- [ ] Implement scan and hidden-file preferences.
- [ ] Implement privacy and vault timeout preferences.
- [ ] Implement cache management.
- [ ] Add accessible labels and semantic order.
- [ ] Test large font scaling and contrast.
- [ ] Verify minimum 48 dp touch targets.
- [ ] Review keyboard, TalkBack and screen-reader behaviour.
- [ ] Review all dialogs, snackbars and error messages.
- [ ] Remove placeholder data and unfinished controls.
- [ ] Add app version and open-source licences screen.

**Exit criteria:** all visible controls work, accessibility is checked and the product feels consistent.

## Phase 10 — Testing and performance

- [ ] Unit-test repositories, sorting, filtering and state logic.
- [ ] Widget-test navigation and important screen states.
- [ ] Integration-test playback and file operations on Android.
- [ ] Test permission denial and permission revocation.
- [ ] Test SAF providers and removable storage where available.
- [ ] Test low-storage and interrupted file operations.
- [ ] Test process death and app restart.
- [ ] Test vault encryption/decryption and tamper detection.
- [ ] Test vault exclusion from media scans, backups and logs.
- [ ] Profile memory use during large video playback.
- [ ] Optimize thumbnail caching and list rendering.
- [ ] Test on at least one lower-spec Android phone and one newer phone.
- [ ] Run `flutter analyze`, all tests and release build.
- [ ] Fix all critical and high-severity defects.

## Phase 11 — Release preparation

- [ ] Create privacy policy and support contact.
- [ ] Review Android permissions and Play policy requirements.
- [ ] Add app icon, screenshots and store description.
- [ ] Configure signing securely; never commit signing keys.
- [ ] Build and test signed release APK/AAB.
- [ ] Verify upgrade behaviour and local database migrations.
- [ ] Verify backup behaviour does not expose vault content or keys.
- [ ] Prepare release notes.
- [ ] Publish internal testing build.
- [ ] Collect feedback and fix blockers.
- [ ] Publish only after security and compatibility checks pass.

---

## Suggested MVP release boundary

For the first usable release, prioritize:
1. Home and navigation.
2. Local video playback.
3. Local audio playback with background controls.
4. File browsing and basic file operations.
5. User-selected folder access.
6. A properly encrypted, carefully tested Private Vault.
7. Search, favourites and settings.

Defer advanced conversion, cloud sync, network streaming, archive edge cases and extensive analytics until the core product is stable.

## Final release checklist

- [ ] No fake/demo content remains.
- [ ] No nonfunctional buttons remain.
- [ ] No storage permission is requested without a feature need.
- [ ] No attempt is made to access another app's private sandbox.
- [ ] Vault encryption and recovery limitations are documented.
- [ ] No sensitive content appears in logs, notifications, backups or analytics.
- [ ] All major flows have been tested on a physical Android device.
- [ ] `design.md` matches the shipped experience.
- [ ] `README.md` explains setup, build, permissions and known limitations.
