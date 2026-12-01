# V1 roadmap

1. **Foundation — implemented** — Flutter shell, encrypted local database, integer-paise ledger, manual income/expenses, transfers, opening balances, and calculated home metrics.
2. **Ledger workflows — implemented** — reversal entries, audit records, financial accounts, and CSV import with deduplication.
3. **Financial domains — implemented** — holdings and trades, manual asset valuations, liabilities, recurring rules, budgets, and savings goals.
4. **Automation — implemented experimentally** — notification source allowlist, Android Keystore encrypted queues, opt-in SMS receiver for new messages, parser, local suggestions, and review-before-posting.
5. **Reports — implemented** — monthly, quarterly, calendar-year, and April–March financial-year totals with category breakdowns.
6. **Backup — implemented** — account-key AES-GCM backups through Google Drive, passphrase-protected portable backup files, and scheduled encrypted local/Drive generations. Verify restore on a second device before relying on it as the only copy.
7. **Release readiness — remaining** — migration/versioning, accounting and backup verification on devices, permission/store-policy review, and signed release artifacts.
