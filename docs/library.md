# Local Memories and Documents

Status: local preview, 9 December 2026. Decisions below replace the 8 December planning draft where they differ. The draft's open questions are closed as follows.

1. These two tabs only. Conversations, identity, keys and transports are unchanged. The roadmap line that blocked a library until the proof gates pass is waived for this scope. Sample data only.
2. Each device keeps originals. The app also stores a 480 px thumbnail and a 2800 px screen JPEG. Zoom past that size, export and share open the original.
3. Search is English-first and indexes Chinese, Japanese kana and Hangul as characters. OCR languages are English, Simplified Chinese and Traditional Chinese.
4. Gregorian dates only. Fuzzy dates and ranges keep a precision and a verbatim label.
5. iOS now. The domain model, catalog schema, operation log and search rules are a plain Swift package with no UIKit, SwiftUI or Photos imports. Android can reimplement that package from [library-schema.md](library-schema.md). There is no Android code.
6. Records use stable UUIDs and an append-only operation log so sync can be added later. Sync itself is not implemented.

The product targets are still the ones in [product.md](product.md): originals preserved, import never deletes the source, documents have tags, dates and versions, concurrent edits must be visible, deletion leaves a tombstone. People are tags a person types. Face recognition stays deferred. Map tiles and reverse geocoding are not called.

## What this change contains

- `KinlofolioLibrary`: dates, EDTF subset, hybrid clock, multi-value registers, observed-remove sets, tag identity, search tokenizer, derivative policy, SHA-256 duplicate hash, difference hash.
- `KinlofolioCatalog`: per-group SQLite catalog, FTS5, R-tree day index, operation log, import, bulk tagging, combined filters, versions, tombstones.
- `apps/ios`: Memories and Documents. Grids, timeline, tags, albums, places, photo detail with date and tag editing, document import, preview, scan, OCR text and search. Layout uses a three-column split on a regular-width, regular-height iPad and a stack on iPhone, including the iPhone 13 Pro Max in landscape. Grids use an adaptive column size.
- Tests cover Chinese and English search, date overlap, register and set convergence, replay, cross-group isolation, and a 100,000-row synthetic catalog.

## What is deliberately not here

Sync, relay upload, SQLCipher, Nuke, PhotoKit full-library import, maps, Live Photo special cases, video editing, and any Android UI. The catalog file is not encrypted. Do not put real family photos or documents in it. See [ADR 0002](adr-0002-local-catalog.md).

GRDB and SQLCipher remain the intended protected database once the toolchain can move to Swift tools 6.1 and the key-storage decision exists. The tables were written so that change is a SQLite build swap, not a new schema.

## Build

Package tests, from the repository root, with Swift 6:

```sh
swift test
```

The iOS app links that local package. It does not download remote packages. Steps for Xcode and `xcodebuild` are in [apps/ios/README.md](../apps/ios/README.md).
