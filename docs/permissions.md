# Android permissions and Play policy review

Reviewed: 2026-12-15, against the manifest in `android/app/src/main/AndroidManifest.xml` and the merged manifest of the release build.

| Permission | Requested at runtime? | Feature | Play policy notes |
|---|---|---|---|
| `READ_MEDIA_VIDEO`, `READ_MEDIA_AUDIO`, `READ_MEDIA_IMAGES` (API 33+) | Yes, on first launch or from an "Allow access" button | Core: media library, player, photo viewer, duplicates, analyzer | Core functionality of a media player, so acceptable. Partial access (Android 14 "selected photos") is supported with a banner. |
| `READ_EXTERNAL_STORAGE` (`maxSdkVersion=32`) | Yes, Android 12 and older only | Same as above | Not requested on 13+. |
| `POST_NOTIFICATIONS` | Yes, on first launch (skippable) | Music playback notification | Optional; playback still works without it. |
| `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_MEDIA_PLAYBACK` | No (normal) | Background music via `audio_service` | Must declare the `mediaPlayback` foreground service type in Play Console with a short video of background playback. |
| `WAKE_LOCK` | No (normal) | Keeps audio playing with the screen off | |
| `INTERNET` | No (normal) | Player → Open network stream (HTTPS only) | Disclosed in the privacy policy. No other network use. |
| `USE_BIOMETRIC`, `USE_FINGERPRINT` (merged from androidx.biometric) | No | Fingerprint unlock for the vault | `USE_FINGERPRINT` is the legacy name used on older Android versions. |
| `ACCESS_NETWORK_STATE` (merged from the Media3 player) | No (normal) | Network streams: the player checks connectivity | |

Not requested, by design:

- `MANAGE_EXTERNAL_STORAGE` (All files access). Play allows it only for core file-manager use and requires a declaration. MediaPro uses the Storage Access Framework instead, so the user picks folders explicitly.
- Location, contacts, camera, microphone, phone state, accounts.
- `QUERY_ALL_PACKAGES`.

Other Play requirements checked:

- **Data safety form**: "No data collected" and "No data shared" (see `PRIVACY.md`).
- **Target API**: `targetSdk` follows Flutter's default, which is API 36 in this build. Re-check the Play target-API deadline before each release.
- **Backups**: `allowBackup=false` and `data_extraction_rules.xml` exclude all domains.
- **Deletion**: library files are deleted through `MediaStore.createDeleteRequest`, so Android asks the user to confirm. SAF deletions show MediaPro's own permanent-delete confirmation.
- **Exported components** (merged release manifest):
  - the launcher activity;
  - `audio_service`'s `AudioService`, a media browser service that Android binds to for system media controls; it only serves the music queue;
  - `MediaButtonReceiver`, for headset and Bluetooth buttons;
  - AndroidX `ProfileInstallReceiver`, which is permission-protected.

  The vault `ContentProvider` is not exported.
