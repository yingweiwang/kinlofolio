# Threat model — draft 0

## Assets and boundaries
Protect messages, originals, previews, filenames, captions, group labels, search indexes,
identity keys, group keys and recovery material. Treat server operators, networks and relay peers as untrusted.
Authorized endpoints necessarily see plaintext. A compromised unlocked endpoint and recipients retaining
downloaded content remain limits, not problems server encryption can fix.

## Required controls and evidence
| Threat | Required boundary | Evidence before alpha |
|---|---|---|
| Server or relay reads content | Encrypt on sender before any transport; no keys on relay | Capture traffic and inspect server storage |
| Key substitution | Trusted-device or recovery-based device admission | Reject substituted directory keys |
| Cross-group access | Group-scoped authorization and keys | Overlapping-group isolation tests |
| Replay or altered authorship | Authenticated context and replay handling | Reject altered, repeated and misbound envelopes |
| Stale revoked device | Defined epoch/revocation policy | Offline reconnect test |
| Local plaintext leakage | Protected/encrypted database, caches and temporary previews | Inspect files, backups and logs |
| Lost devices | Recovery secret plus encrypted backup | Restore on fresh device |
| Interrupted file transfer | Reviewed authenticated chunk scheme and final integrity | Resume, reorder and tamper tests |

Do not invent crypto primitives or a group agreement protocol. Protocol adoption requires source and security review.
Account password resets alone must not recover content keys. Losing all devices and recovery material can mean permanent loss.
Revocation affects future access after applicable updates; downloaded copies cannot be recalled.
Servers may still observe routing identifiers, membership, timestamps and sizes. Radio discovery needs its own metadata review.
The Swift cryptography pilots are limited to synthetic test content. Production key management and protocol review are pending.
The local catalog uses SHA-256 for duplicate detection and has no application-level encryption. Use synthetic content in the catalog. See [ADR 0002](adr-0002-local-catalog.md).
