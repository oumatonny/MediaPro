# MediaPro privacy policy

Effective: 15 December 2026

MediaPro is a media player and file manager that runs entirely on your phone.

## What MediaPro collects

Nothing. MediaPro has no account, no ads, no analytics, no crash reporting and no server. It does not send your files, your file names or any information about how you use the app to anyone, including the developer.

## What stays on your phone

MediaPro keeps the following in its private app storage so the app works between launches:

- **Settings**: theme, playback and library preferences.
- **Library index**: names, sizes and dates of the media Android reports, so the library opens quickly.
- **Your playlists, favourites, recently played songs and video positions.** You can turn history off and clear it in Settings → Privacy.
- **Private Vault**: files you import, encrypted with AES-256-GCM, plus an encrypted index of their names. Your PIN is never stored.

Android's backup and device-to-device transfer are turned off for MediaPro, so none of this leaves your phone. Uninstalling MediaPro deletes all of it, including the Private Vault.

## Permissions

| Permission | Used for |
|---|---|
| Photos and videos, Music and audio (storage on Android 12 and older) | Listing and playing the media on your phone. |
| Notifications | Showing music playback controls. |
| Biometrics | Optional fingerprint unlock for the Private Vault. |
| Foreground service, wake lock | Keeping music playing with the screen off. |
| Internet | Only for a network video address that **you** enter (HTTPS only). MediaPro makes no other network connections. |

Folders you open in Files are granted through Android's folder picker. MediaPro can only see those folders, and you can remove access in Files → Device.

## Sharing

When you use Share or "Open with", Android passes the chosen file to the app you pick. That app's privacy policy then applies.

## Children

MediaPro does not knowingly collect any data from anyone, including children.

## Contact

Questions or problems: open an issue at https://github.com/oumatonny/MediaPro/issues
