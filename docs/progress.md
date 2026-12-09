# Development checkpoint — December 7, 2026

## Verified
- Independent Kinlofolio repository and Phase 0 draft specifications.
- Core routing restrictions, reconciliation identity and transfer fallback behavior.
- Attributed BitChat Noise extraction in an isolated experimental target.
- Two exact pinned upstream Noise vectors; tamper/replay/out-of-order regression tests.
- SwiftUI preview with sample groups, four content tabs and a policy inspector.
- Unsigned arm64 iPhone compile locally.
- GitHub Actions run 47843718829 passed unit tests and iOS compile.
- Tinode ciphertext JSON codec: local total 16 XCTest cases, zero failures.

## 9 December 2026
Local Memories and Documents: platform-neutral library, SQLite catalog, Chinese and English search, and the two iOS tabs. Catalog encryption, sync and the proof gates are unchanged. The iOS screens were not launched in this environment.

## Not yet implemented
Real accounts, verified device enrollment, production key storage, recovery,
durable outbox, group crypto integration, websocket relay session, BLE/LAN adapters,
file encryption/transfer and actual albums/documents.

## Inputs for physical integration
Record available iPhone models/iOS versions and Android availability.
Choose an isolated Tinode test environment. No Docker, Podman or Go executable was found on this Mac.
The session's shell could not resolve github.com; repository changes used the GitHub connection.
Simulator service access failed in this session. This is not evidence the user cannot run Simulator in Xcode.

## Next evidence
Two enrolled test devices, opaque relay handshake and encrypted synthetic text;
process restart/offline recipient; then independent device keys, group rotation and file transfer.
Do not label the current preview a working encrypted messenger.
