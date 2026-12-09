# Delivery checklist

## Initial foundation
- [x] Swift package with routing policy and in-memory reconciliation harness.
- [x] Draft product, threat and protocol boundaries.
- [ ] Pin Tinode server/client and inspect licenses and transitive dependencies.
- [ ] Revalidate the BitChat planning snapshot and inspect crypto/transport extraction.
- [ ] Decide protected database, key storage and restart semantics.
- [ ] Specify device admission, history sharing, revocation and recovery flows.
- [ ] Record architecture decision after proof evidence.

## Architecture proof gates
1. Two iPhones exchange ciphertext through Tinode with verified identities.
2. Established groups exchange authenticated envelopes over server and BLE.
3. Offline recipient plus sender restart preserves delivery and key lifecycle.
4. One account with two independently enrolled devices receives its own messages.
5. Member removal rotates future access under the documented offline policy.
6. Original photo and PDF transfer through server and LAN; interruption resumes and tampering fails.
7. Reconnect collapses paths into one authenticated logical item.
8. Server only and Nearby only produce no traffic on prohibited paths.
9. Minimal Android peer passes exact protocol fixtures; measure real phone runtime and throughput.
10. Fresh-device recovery restores encrypted data without operator access.

On 9 December 2026 Dr. Wang waived the line below for the local Memories and Documents tabs only, using synthetic data. Conversations, identity, keys and transports stay behind the proof gates. The catalog is not the protected database in the threat model yet.

Do not expand to full library implementation until identity, key lifecycle and reconciliation gates pass.

## Local Memories and Documents
- [x] Record the local catalog decision (ADR 0002) and the schema an Android client can reimplement.
- [x] Platform-neutral dates, tags, people-as-tags, albums, places, operations and search rules.
- [x] SQLite catalog with FTS, Chinese and English search, date overlap, duplicate hashes and an operation log.
- [x] iOS Memories and Documents tabs, including iPhone and iPad layouts, Photos import, Files import and the document scanner.
- [ ] Encrypt the catalog and blobs after the key-storage decision. SQLCipher remains the candidate.
- [ ] Sync the operation log and originals. The log is append-only so this can be added without a new model.
- [ ] PhotoKit full-library import, near-duplicate review UI, maps, and an Android client.

Current library tests use synthetic rows. They do not prove encryption, device backup, Bluetooth, Wi-Fi or background execution.
