# ADR 0002: Local catalog and library model

Status: accepted for the local Memories and Documents preview, 9 December 2026.
Supersedes nothing. ADR 0001 still governs transport and upstream reuse.

Dr. Yingwei Wang waived the roadmap gate for this scope only: build the local Memories and Documents tabs, with synthetic data, and do not change conversations, identity, keys or transports. Sync is designed for and not implemented.

## Decision

The local library is two Swift package targets:

- `KinlofolioLibrary` is pure Swift. It holds dates, tags, albums, people-as-tags, places, the operation types, the search tokenizer, the derivative policy and content hashing. It links only `KinlofolioCore` and uses no UIKit, SwiftUI, Photos, Vision or CryptoKit.
- `KinlofolioCatalog` stores that model in SQLite (FTS5 and R-tree) through the system library. The schema and operation JSON are documented in [library-schema.md](library-schema.md) so an Android client can reimplement them.

Apple-only work stays in `apps/ios`: PhotoKit import, ImageIO derivatives, Vision OCR, the VisionKit scanner and the SwiftUI tabs.

## Why not GRDB and SQLCipher yet

GRDB 7.12.1 needs Swift tools 6.1. SQLCipher through SwiftPM needs a fork of GRDB's manifest. Nuke 13 needs a newer Swift than this repository. Those bumps would touch the toolchain for the whole package, including the existing core, before the key-storage decision exists.

System SQLite is public domain. Ubuntu 3.45 and Apple's SQLite both ship FTS5 and R-tree. The tables are ordinary SQL, so SQLCipher can wrap the same file later without an ORM migration. Until that wrap exists, the catalog is **not encrypted**. It must not hold real private photos or documents. Sample bytes are generated in code and are excluded from backup on iOS, with complete file protection, as a device control only.

Blob names are random UUIDs. SHA-256 of the plaintext is stored inside the catalog for duplicate detection. It is not an encryption scheme.

## Derivatives

Every device keeps the original. Browsing uses two JPEGs:

| Tier | Longest edge | JPEG quality | Used for |
|---|---|---|---|
| thumbnail | 480 px | 0.70 | Grids and timelines |
| screen | 2800 px | 0.80 | Fit-to-screen on iPhone 13 Pro Max (1284×2778) and iPad Pro 13-inch M4 (2064×2752) |

The original is opened for zoom past 2800 px, export and share. Files live at `objects/<role>/<blob-uuid>` with no filename and no extension.

## Search

English words are case-folded, width-folded and stripped of diacritics, then matched as prefixes. Han, kana and Hangul scalars are indexed one character at a time. A query of two or more of those characters is a phrase, so 北京 matches and 北家 does not. OCR asks Vision for `en-US`, `zh-Hans` and `zh-Hant`. There is no lunar calendar.

## Sync shape, not sync

Edits are append-only `LibraryOperation` values with stable UUIDs, a per-device sequence and a hybrid logical clock. Tags, albums and places use an observed-remove set. Single-value fields use a multi-value register so two devices can disagree visibly. Derived data (thumbnails, OCR text, the difference hash) is not in the operation log. Nothing is sent to a relay.

## Deployment

The iOS app still deploys to iOS 17, which runs on the iPhone 13 Pro Max, the 13-inch iPad Pro (M5) and the iPhone 18 Pro simulator when those devices are on iOS/iPadOS 27.2.1. Signing uses team `997W5VQ6LA`. There is no Android target.
