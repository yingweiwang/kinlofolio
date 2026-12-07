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

Do not expand to full library implementation until identity, key lifecycle and reconciliation gates pass.
Current unit tests prove pure model behavior only. They do not prove encryption, persistence,
server integration, Bluetooth, Wi-Fi interoperability or background execution.
