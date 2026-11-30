# FinTrack

FinTrack is an Android-first, offline-first personal finance app. It uses a Material 3 interface and an integer-paise INR ledger backed by SQLCipher-encrypted SQLite.

## Run

Install Flutter 3.35 or newer and Android SDK 36. From this directory, run:

```sh
flutter pub get
flutter run
```

The random database key is stored in Android secure storage. The Dart 3.9 compatible SQLCipher integration uses the sqlite3 2.x line; migrate to SQLite3MultipleCiphers after moving to Flutter/Dart 3.10 or newer.

## Implemented V1 workflows

- Balanced journal entries for manual income, expenses, transfers, opening balances, and reversals.
- Dashboard balances and cash flow calculated from ledger records, with recorded assets and liabilities included in net worth.
- Investment holdings with quantities, purchases, sales, invested cost, and user-entered valuations.
- Monthly category budgets, savings goals and contributions, manual assets, liabilities, recurring rules, and due-entry posting.
- Monthly, quarterly, calendar-year, and April–March financial-year reports with category breakdowns.
- CSV import with duplicate detection.
- Client-side AES-256-GCM encrypted backup and restore using a passphrase and Android document picker. The selected provider can be Google Drive.
- Optional notification listener with explicit source selection and experimental SMS tracking for new messages. SMS inbox history is not accessed. All suggestions require review.
- Optional Gemini merchant classification, off by default. Only the merchant label is sent for classification; local rules remain available.
- Optional biometric/device-credential app lock at launch and after the app is backgrounded.
- Transaction corrections use audit reversals and balanced replacement entries; date, merchant, notes, category, account, and amount can be corrected.
- Google Drive API upload and restore use the `drive.file` OAuth scope, verify uploaded ciphertext, and retain up to 30 generations.
- Optional daily Android WorkManager backup. It creates a local encrypted generation and uploads to Drive when the account can silently refresh authorization.
- Appearance follows the system theme.

The user chooses which Google account to use when starting a Drive backup or restore; FinTrack does not bind everyone to a preselected Drive. Google OAuth still requires a one-time app registration so Google can identify this Android app before showing runtime sign-in and consent screens. Recovery has not been verified on a second device. Android store distribution must review the experimental SMS permission against current store policy. Backup users must retain their recovery passphrase themselves.

### Enable Google Drive API backup

Create a Google Cloud project, enable the Google Drive API, and configure the OAuth consent screen. Register an Android OAuth client for package `com.fintrack.app` using the signing certificate SHA-1 and a Web application OAuth client. The web client ID previously configured for FinTrack is the default; it is a public identifier and can be overridden at build time if needed:

```sh
flutter run --dart-define=GOOGLE_SERVER_CLIENT_ID=YOUR_WEB_CLIENT_ID.apps.googleusercontent.com
```

At runtime, the user taps a Drive backup or restore action, signs in to their Google account, and grants FinTrack the `drive.file` scope. The user's Drive is selected at sign-in. Do not put an OAuth client secret in the APK. Register the release signing certificate in Google Cloud; for Play installs, also register the Play App Signing certificate fingerprint shown in Play Console.

Scheduled backups use Android WorkManager, so execution is approximate and subject to OS/network scheduling. FinTrack stores the backup passphrase in Android secure storage only when scheduled backup is enabled; keep a separate copy for a new device.

### Production Android signing

Release builds no longer use the debug certificate. Create a private upload keystore (keep a secure backup and never commit it):

```powershell
keytool -genkeypair -v -keystore android\app\upload-keystore.jks -storetype JKS -keyalg RSA -keysize 2048 -validity 10000 -alias upload
Copy-Item android\key.properties.example android\key.properties
```

Edit `android/key.properties` with the passwords chosen in `keytool`; the file and keystore are ignored by Git. Then run `cd android; .\gradlew signingReport` and add the release certificate SHA-1 to the Android OAuth client. Build the Play artifact with `flutter build appbundle --release` or a signed sideload APK with `flutter build apk --release`.

Before distributing through Google Play, complete the SMS permission declaration. FinTrack's SMS-based money management use case may be eligible, but Google reviews the declaration and can require an approved exception; publication is not guaranteed while `RECEIVE_SMS` is in the manifest. Direct APK distribution does not use Play's app review, though Android still requires the user to grant SMS permission.

See `docs/` for the financial rules, security model, ingestion behavior, and recovery details.
