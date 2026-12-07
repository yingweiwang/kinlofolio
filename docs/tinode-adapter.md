# Tinode adapter proof boundary

Protocol inspection pinned to tinode/chat fd8801cdea3f2984008b0cdf38a253060515ce04:
https://github.com/tinode/chat/blob/fd8801cdea3f2984008b0cdf38a253060515ce04/docs/API.md

The server accepts application-defined content in a pub packet and returns it in data.
TinodeEnvelopeCodec encodes a version and base64 ciphertext inside that content.
It keeps session echo enabled for reconciliation, while request IDs are separate from encrypted logical IDs.
Incoming server data is explicitly untrusted; cryptographic verification must precede ledger insertion.
Group topic identifiers and server sequence numbers remain visible routing metadata.

Current limitations:
- JSON codec only; no sockets, login, topic attachment, acknowledgement correlation or retry persistence.
- The codec cannot prove caller-supplied bytes are encrypted.
- The version-1 wrapper is experimental and not a frozen cross-platform wire protocol.
- Integration needs an isolated Tinode instance and synthetic test accounts.
- Server acceptance is not recipient delivery or archival backup.

Next live test: establish two test sessions, attach to a test group, relay Noise handshake frames,
then exchange encrypted synthetic content. Repeat through reconnect and process restart.
Do not use a public demonstration server or existing family data for this proof.
