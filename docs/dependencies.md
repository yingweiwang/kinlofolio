# Dependency review register

No third-party packages are linked or vendored in this initial package.
All candidates remain unapproved until exact revision, license text, transitive dependencies and adapter boundaries are reviewed.

| Candidate | Role | Revision status | Required review |
|---|---|---|---|
| tinode/chat | Opaque relay candidate | Not pinned | Auth, topics, encrypted object storage, license |
| tinode/ios | Swift adapter reference | Not pinned | Plaintext assumptions, API boundary, license |
| permissionlesstech/bitchat | Crypto and nearby candidate | Planning snapshot 545ab86e450c0a0f2a45047b31452a0ec84794be; not vendored or revalidated here | Noise/group lifecycle, BLE, Wi-Fi, persistence, provenance, license |
| matrix-org/matrix-rust-sdk | Comparison candidate | Not pinned | Device lifecycle, bindings, mesh reconciliation, license |
| GRDB.swift | Local database candidate | Not pinned | Encryption configuration, migrations, license |
| Nuke | Image loading candidate | Not pinned | Plaintext disk-cache prevention, license |

The application license remains undecided pending dependency and distribution review.
The planning snapshot is a review starting point, not an approval.
