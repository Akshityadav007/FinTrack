# Architecture

## Current V1 foundation

- Flutter Material 3 UI, with system light/dark mode.
- Feature pages for Home, Activity, Portfolio, Accounts, and Reports.
- A small Dart ledger service owns the posting rules and calculations.
- SQLite stores ledger accounts, journal entries, journal lines, and audit events.
- SQLCipher encrypts the database; the random 256-bit key is held in Android secure storage.
- There is no backend. Local records remain the source of truth.

## Planned boundaries

Keep the ledger independent of UI, database adapter, notification APIs, Google Drive, and any classifier. Add repositories and Drift DAOs around the ledger before expanding the financial model. Notification and direct SMS ingestion should create pending candidates; a user review must post the resulting entry to the same journal as manual entry.

The initial implementation currently uses the `sqlite3` API directly to keep the first application bootable without generated ORM code. Move persistence to Drift when adding database migrations and the remaining entities; retain the accounting rules. The present Flutter SDK includes Dart 3.9, so SQLCipher is used with `sqlite3` 2.x. On a Dart 3.10+ SDK, move to Drift's recommended SQLite3MultipleCiphers executor.

## Data flow

```text
Manual entry ─┐
CSV import ───┼─> validated posting service ─> balanced journal ─> reports
Notifications ┘
```

Detected events are untrusted suggestions and never update account balances before review.
