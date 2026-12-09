# Kinlofolio

A private digital home for conversations, memories and documents across independent groups.

## Status
Phase 0 foundation, plus a local Memories and Documents preview. The Swift package still has routing, a ledger and a Tinode codec. `KinlofolioLibrary` and `KinlofolioCatalog` add an offline photo and document catalog. The iOS preview in [apps/ios](apps/ios/README.md) shows those two tabs with generated sample data. The catalog is not encrypted. No production encryption, Tinode session, BLE or file transfer is implemented.
An isolated BitChat Noise experiment now validates pinned upstream vectors, tamper rejection,
replay rejection and out-of-order packets. It is not linked into the application core.

## Build and test
Install Swift 6 or later, then run:
```sh
swift test
```
Open Package.swift in Xcode to explore the core library.

## Architecture
SwiftUI → group/conversation/library services → protected local store and durable outbox → encryption boundary → permitted transports.
Investigate Tinode as an opaque relay with BitChat-derived encryption and nearby networking first.
Matrix remains a comparison candidate. Selection requires device, lifecycle and reconciliation evidence.

- [Product specification](docs/product.md)
- [Threat model](docs/threat-model.md)
- [Protocol boundary](docs/protocol.md)
- [Phase 0 and proof checklist](docs/roadmap.md)
- [Local Memories and Documents](docs/library.md)
- [Dependency review](docs/dependencies.md)

Do not put private family content, credentials or device keys in this repository.
Kinlofolio's own licensing is undecided. Selected BitChat experimental code is reused under the
upstream Unlicense; see [provenance and changes](ThirdParty/README.md).
