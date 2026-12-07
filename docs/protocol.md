# Protocol and adapter boundary — exploratory draft

This is a requirements document, not a cryptographic wire specification.

A logical item needs a stable client-generated message ID, group ID, authenticated sender device context,
protocol version and key epoch. Bind these fields cryptographically before trusting them.
Map transport-specific receipt IDs separately. Retransmission across nearby and server routes must preserve
the same logical identity and original author. Never trust a sender label supplied by a relay.

The current DeliveryLedger only models this identity and received-path reconciliation in memory.
It neither verifies authors nor survives a restart. Adapters must authenticate and validate before insertion.
Production insertion, outbox updates and receipt mappings require transactional protected storage.

Proposed boundaries:
- Identity service: device enrollment, verification, revocation and recovery.
- Encryption service: reviewed protocol sessions and group epochs; no transport dependency.
- Transport adapter: opaque envelopes and receipts, capability/availability reporting.
- Transfer coordinator: user policy, durable outbox, retries and reconciliation.
- Object store: immutable encrypted originals and previews, independently keyed.
- Library service: group-scoped local metadata and item history.

Do not freeze cipher suites, nonce formats, canonical encoding or signatures until upstream review.
No independent implementation may claim interoperability before shared fixtures pass on iOS and Android.
