# Transaction notifications and SMS

FinTrack supports two opt-in event sources. The notification listener tracks only user-selected SMS, bank, and UPI notification packages. The experimental SMS receiver handles new incoming SMS broadcasts after the user grants `RECEIVE_SMS`. It does not request `READ_SMS` and does not read inbox history.

Both native adapters encrypt a short-lived queue using an Android Keystore-protected AES-GCM key and expose events to Flutter through a method channel. Flutter persists a candidate before acknowledging and deleting the native event. Queues expire after 14 days and cap at 100 events.

Parsing extracts amount, direction, timestamp, and merchant. OTPs and failed payments are ignored. Candidates require user review before posting. CSV import uses a normalized content fingerprint for duplicate detection; native event IDs deduplicate queued events. Selected notification text is processed only after package allowlisting.

Direct SMS reception remains experimental. `RECEIVE_SMS` access is restricted by Android and distribution policy; app distribution must comply with applicable store rules. The financial app works when the adapter is unavailable or permission is denied. Suggestions are never posted automatically.
