# Dependency review register

The core product has no external package dependencies. A separate experimental target now contains
selected BitChat source under the upstream Unlicense; see ThirdParty/README.md for pinned revision,
original paths and modifications. It is not linked into the app core.

| Candidate | Role | Revision status | Required review |
|---|---|---|---|
| tinode/chat | Opaque relay candidate | fd8801cdea3f2984008b0cdf38a253060515ce04 inspected for API; not built | Auth, topics, encrypted object storage, full license/transitive review |
| tinode/ios | Swift adapter reference | Not pinned | Plaintext assumptions, API boundary, license |
| permissionlesstech/bitchat | Crypto and nearby candidate | 545ab86e450c0a0f2a45047b31452a0ec84794be; Noise primitive experiment extracted | Full session/group lifecycle, BLE, Wi-Fi, persistence and remaining dependencies |
| matrix-org/matrix-rust-sdk | Comparison candidate | Not pinned | Device lifecycle, bindings, mesh reconciliation, license |
| GRDB.swift | Local database candidate | Not adopted | MIT. v7.12.1 needs Swift tools 6.1 and a fork to link SQLCipher. Deferred so this package stays on tools 6.0. Revisit with the key-storage decision. |
| SQLCipher.swift | Encrypted SQLite candidate | Not adopted | BSD-style. Same fork and toolchain constraint as GRDB. The catalog schema is plain SQLite so a later SQLCipher build can open it. The current file is not encrypted. |
| Nuke | Image loading candidate | Not adopted | MIT. Current releases need a newer Swift than this repository. Thumbnails are ImageIO JPEGs in the app, not a disk image cache. |
| System SQLite | Catalog, FTS5, R-tree | In use, system library | Public domain. Not vendored. Linux tests used Ubuntu 3.45.1, which includes FTS5 and R-tree. Apple platforms link the OS SQLite. No third-party package was added. |

BitChat root LICENSE and inspected source headers use the Unlicense.
Other BitChat subpackages and all future dependencies require their own review.
Kinlofolio's application license remains undecided pending dependency and distribution review.
Vector and model tests are not a security audit or production approval.
