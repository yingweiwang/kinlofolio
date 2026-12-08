# Tinode adapter proof boundary

Protocol inspection pinned to tinode/chat fd8801cdea3f2984008b0cdf38a253060515ce04:
https://github.com/tinode/chat/blob/fd8801cdea3f2984008b0cdf38a253060515ce04/docs/API.md

The server accepts application-defined content in a pub packet and returns it in data.
TinodeEnvelopeCodec encodes a version and base64 ciphertext inside that content.
It keeps session echo enabled for reconciliation, while request IDs are separate from encrypted logical IDs.
Incoming server data is explicitly untrusted; cryptographic verification must precede ledger insertion.
Group topic identifiers and server sequence numbers remain visible routing metadata.

Current limitations:
- The Settings check opens a WebSocket, validates the greeting and optionally signs in and attaches to an invited test topic. The shared session also correlates publish acknowledgements and buffers untrusted deliveries. A bounded history request loads missed envelopes after reconnecting. A pilot queue retains sealed bytes across sender process restart. The iOS pilot writes the sealed test message to that queue and can retry the same bytes after relaunch.
- The codec cannot prove caller-supplied bytes are encrypted.
- The version-1 wrapper is experimental and not a frozen cross-platform wire protocol.
- Server acceptance is not recipient delivery or archival backup.

A standalone two-client Swift test using the shared session relayed Noise XX frames and an encrypted synthetic
message through the isolated Tinode v0.25.5 instance. The test used independently
generated keys with pre-known peer public keys and an invitation-only topic.

The iOS Settings pilot now runs the same proof with a fixed message, an encrypted reply and manually pinned peer keys. The iPhone and iPad passed the fixed-message test. A Mac integration test recovered a queued item after sender process restart and an offline recipient decrypted it after reconnect. The recipient kept its Noise state in memory throughout that test.
Do not use a public demonstration server or existing family data for this proof.

The separate recipient-restart pilot uses authenticated CryptoKit HPKE with manually
pinned static device keys and a local receipt scoped to each run. It uses a fresh
private topic and inspects up to its first 16 stored positions. The static recipient
key does not provide forward secrecy for retained pilot ciphertext after compromise.
Production offline encryption, key lifecycle and group membership remain open design work.
