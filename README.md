# Kinlofolio

A private digital home for conversations, memories and documents across independent groups.

## Status
The iOS preview combines end-to-end encrypted relay chats with a local Memories and Documents catalog seeded with sample data. The catalog does not provide application-level encryption. See the [iOS guide](apps/ios/README.md).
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
