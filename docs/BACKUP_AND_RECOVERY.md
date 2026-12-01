# Backup and recovery

FinTrack creates a versioned logical database snapshot and encrypts it with AES-256-GCM. Google Drive backups use a random 256-bit account key. FinTrack stores that key in the app's hidden Drive `appDataFolder`, then retrieves it after the same Google account signs in on another device. The key is never derived from an email address or other public account identifier. Restore decrypts and validates the snapshot before replacing local records.

Google's `drive.appdata` scope is used for the hidden key file, alongside `drive.file` for backup generations. The hidden folder is accessible to FinTrack through the Drive API and isn't visible in the normal Drive file list. This makes recovery automatic after Google sign-in, without a user-entered passphrase. Anyone who can authorize FinTrack through that Google account can access the account key and its backups. If the app's Drive data or key file is deleted, the corresponding backups can no longer be decrypted.

## Destinations

- **Google Drive API:** Google Sign-In requests `drive.file` and `drive.appdata`. FinTrack encrypts the snapshot, uploads it, downloads it again to verify its SHA-256 digest, and retains up to 30 app-created backup generations. Restore lists FinTrack backup objects, decrypts them with the account key, and validates the snapshot before restoring.
- **Android document provider:** A separately passphrase-protected `.ftbackup` file can be exported to or restored from a user-selected provider. This remains an optional portable file format; it is not used for the direct Drive flow.
- **Scheduled backup:** Android WorkManager schedules an approximate daily task when network is available. It writes an AES-GCM encrypted app-private generation using a random key in Android secure storage, and attempts an account-key-encrypted Drive upload with silent authorization. Local copies are capped at 30.

## OAuth setup

The user selects their Google account in the app when starting a Drive backup or restore, then approves FinTrack's `drive.file` and `drive.appdata` access. This is runtime account selection; the app does not store a fixed user's Drive in its build. Google still needs a one-time app registration before it can safely identify FinTrack and issue tokens. Register an Android OAuth client for package `com.fintrack.app` with the signing SHA-1, create a Web OAuth client, enable the Google Drive API, and configure the OAuth consent screen. Supply the Web client ID at build/run time using `--dart-define=GOOGLE_SERVER_CLIENT_ID=YOUR_WEB_CLIENT_ID.apps.googleusercontent.com`. The client ID identifies this app and is not a secret; never bundle an OAuth client secret. Replace the placeholder with the real Web client ID to enable Google sign-in. If an existing OAuth consent session doesn't include the new `drive.appdata` scope, Google may ask the user to approve the added access.

## Recovery and scheduled backups

The direct Google Drive flow does not ask for or store a recovery passphrase. The account key is stored in the user's hidden Drive app data so same-account recovery can work on a new device. Optional file exports remain passphrase-protected. Scheduled local copies use a separate random key in Android secure storage and aren't portable to another device; the Drive copy is portable through Google account sign-in. A recovery passphrase saved by an earlier version is retained only to restore older passphrase-encrypted backups; new scheduled backups don't use or save one.

WorkManager execution is approximate and Android may defer it for battery or network conditions. A failed silent Drive authorization still leaves the encrypted local generation. Google Drive account consent may need to be renewed in the foreground.

Backups have not yet been verified through an actual second-device restore. Keep an independent backup until that recovery path is confirmed on your device.
