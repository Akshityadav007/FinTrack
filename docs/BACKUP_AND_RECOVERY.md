# Backup and recovery

FinTrack creates a versioned logical database snapshot and encrypts it on device using AES-256-GCM. The key is derived from the user's recovery passphrase with PBKDF2-HMAC-SHA256 (310,000 iterations); the salt, nonce, and authentication tag are stored with the ciphertext. Restore authenticates and validates the snapshot before replacing local records.

## Destinations

- **Google Drive API:** Google Sign-In requests the narrow `drive.file` scope. FinTrack uploads the encrypted file, downloads it again to verify its SHA-256 digest, and retains up to 30 app-created backup generations. Restore lists FinTrack backup objects and validates the selected file before restoring.
- **Android document provider:** A passphrase-protected `.ftbackup` file can be exported to or restored from a user-selected provider such as Google Drive.
- **Scheduled backup:** Android WorkManager schedules an approximate daily task when network is available. The task writes an encrypted app-private generation and attempts a Drive upload with existing silent authorization. Local copies are capped at 30.

## OAuth setup

The user selects their Google account in the app when starting a Drive backup or restore, then approves FinTrack's `drive.file` access. This is runtime account selection; the app does not store a fixed user's Drive in its build. Google still needs a one-time app registration before it can safely identify FinTrack and issue tokens. Register an Android OAuth client for package `com.fintrack.app` with the signing SHA-1, create a Web OAuth client, enable the Google Drive API, and configure the OAuth consent screen. Supply the Web client ID at build/run time using `--dart-define=GOOGLE_SERVER_CLIENT_ID=YOUR_WEB_CLIENT_ID.apps.googleusercontent.com`. The client ID identifies this app and is not a secret; never bundle an OAuth client secret. Replace the placeholder with the real Web client ID to enable Google sign-in.

## Recovery and scheduled backups

The recovery passphrase is never included in a backup. Scheduled backup stores it in Android secure storage only while scheduling is enabled. Users must retain their own copy to recover on a replacement device. Disabling scheduled backup cancels the WorkManager task and deletes the stored passphrase.

WorkManager execution is approximate and Android may defer it for battery or network conditions. A failed silent Drive authorization still leaves the encrypted local generation. Google Drive account consent may need to be renewed in the foreground.

Backups have not yet been verified through an actual second-device restore. Keep an independent encrypted copy until that recovery path is confirmed on your device.
