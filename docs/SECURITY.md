# Security and privacy

- The financial database uses SQLite3MultipleCiphers in SQLCipher-compatible mode.
- A 256-bit random database key is stored with `flutter_secure_storage`, which uses Android's secure key storage integration.
- The app checks that an encryption cipher is available before creating or reading the schema.
- There is no backend and no AI provider call in the current build.
- Do not include SMS, bank identifiers, or notification contents in logs.
- When notifications are added, monitor only user-selected sources, keep a short-lived encrypted native inbox, and delete acknowledged events.
- Direct `RECEIVE_SMS` access remains an isolated experimental adapter and must not be assumed available.
- Drive backups must be encrypted on device, versioned, integrity checked, and recoverable using a user-held recovery secret on a replacement device. The device Keystore key alone is not a recovery plan.

Encryption setup still needs device-level verification after generating Android project scaffolding. No backup or notification integration is active yet.
