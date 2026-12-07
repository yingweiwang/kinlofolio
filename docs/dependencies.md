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
| GRDB.swift | Local database candidate | Not pinned | Encryption configuration, migrations, license |
| Nuke | Image loading candidate | Not pinned | Plaintext disk-cache prevention, license |

BitChat root LICENSE and inspected source headers use the Unlicense.
Other BitChat subpackages and all future dependencies require their own review.
Kinlofolio's application license remains undecided pending dependency and distribution review.
Vector and model tests are not a security audit or production approval.
