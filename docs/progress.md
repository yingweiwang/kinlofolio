# Development checkpoint — December 7, 2026

## Verified
- Independent Kinlofolio repository and Phase 0 draft specifications.
- Core routing restrictions, reconciliation identity and transfer fallback behavior.
- Attributed BitChat Noise extraction in an isolated experimental target.
- Two exact pinned upstream Noise vectors; tamper/replay/out-of-order regression tests.
- SwiftUI preview with sample groups, four content tabs and a policy inspector.
- Unsigned arm64 iPhone compile locally.
- GitHub Actions run 47843718829 passed unit tests and iOS compile.
- Tinode ciphertext JSON codec: local total 16 XCTest cases, zero failures.
- Tinode v0.25.5 is online at `wss://kinlofolio.com/v0/channels` for API-key-gated tests.
- The iOS Settings screen has a relay greeting check. The unsigned iOS build and all
  16 Swift tests passed. The Swift check completed a live greeting and rejected an invalid key.
- Two macOS Swift clients used independent test keys and two temporary relay accounts
  to exchange Noise XX frames in an invitation-only topic. They matched the expected peer
  keys and handshake hash, then decrypted a synthetic relayed message. The test topic
  and accounts were removed.
- The shared Swift relay session signs in, attaches to one invited topic, correlates
  publish acknowledgements and returns untrusted envelopes. Two clients using this
  session passed the live Noise exchange. The relay rejected a test account before
  its invitation. The iOS Settings preview can check sign-in and topic access.
- The iOS pilot has a device-only Keychain identity, manual peer fingerprint verification
  and a fixed encrypted message with an encrypted reply. The exact exchange code passed
  against the live relay using two Mac test sessions. The simulator launch passed.
  Xcode signed, installed and launched the pilot on the iPhone 13 Pro Max and
  13-inch iPad Pro (M4). The physical pilot reported success and the relay
  recorded all five expected frames from two accounts. The private test topic and
  temporary accounts were removed.
- On the iPhone and iPad, a temporary read-only build compared the local key fingerprint
  and pinned peer fingerprint across two cold launches. Both devices kept the same keys,
  and the peer pins were reciprocal. The regular builds were restored and launched.
- A Mac relay test disconnected the recipient, queued sealed ciphertext, and exited the
  writer process. A new sender process reopened the queue, published the sealed item,
  and cleared it after relay acceptance. The recipient reconnected, fetched the missed
  item, and decrypted it using its existing Noise session. The topic and accounts were removed.
- The iOS encrypted pilot saves the sealed message before publishing and can pause for
  a sender relaunch. Its exact queue and retry code passed a live integration test in
  which a fresh process sent the saved ciphertext and the waiting recipient decrypted it.
  The physical test also passed. The iPhone saved a sealed payload, the app process
  relaunched and published the saved bytes, and the waiting iPad decrypted the message.
  The isolated test credentials and relay topic were removed.
- The recipient-restart pilot uses authenticated CryptoKit HPKE with the manually
  pinned test keys. On physical devices, the iPhone sent while Kinlofolio was fully
  stopped on the iPad. The iPad cold-launched, fetched and decrypted the stored message,
  then suppressed a second acceptance after another cold launch using its device-local
  receipt. A separate live test rejected an envelope from an unpinned sender.
- The iPhone and iPad signed in to one temporary account using distinct Keychain
  identities. The Mac test sender encrypted separately to each verified public key.
  The iPad could not decrypt the iPhone-only copy. Both devices authenticated the
  sender and decrypted their own copy. The harness supplied the verified device
  keys directly. A production enrollment directory is still pending.
- The enrollment pilot requires an expiring, one-use proof of the proposed device’s
  X25519 private key before owner admission. Owner changes advance a signed roster
  revision atomically. A live Mac relay test admitted two recipient devices, removed
  one, reopened the roster store, and rejected the older correctly signed roster.
  The remaining device decrypted the new ciphertext. The removed device could still
  fetch the ciphertext from the shared relay account but could not decrypt it.
- Both physical devices answered the owner’s proof-of-possession challenge. The
  removed iPad key could open its archived message and could not open the message
  published after removal. The iPhone retained revision 4 across a cold launch and
  rejected revision 3.
- The Chats tab uses authenticated HPKE and the verified device pair. The relay
  stores an encrypted copy for each endpoint, pending ciphertext is queued locally,
  and the transcript is reconstructed from relay history. The installed devices
  exchanged encrypted test messages in both directions through the chat model.
  A physical Xcode UI test typed a synthetic message into the real iPhone Chats
  composer, tapped Send, and verified the exact text appeared in the iPad Chats
  transcript. The known text was absent from the relay payload.
- Chats now lists independent private topics and supports creating and joining
  invited chats. After the update, the original conversation and a second
  **Photo sharing** conversation were verified on both physical devices. The iPad
  decrypted the exact synthetic JPEG preview sent by the iPhone in the second
  conversation. The first conversation remained readable and separate.
- Settings now stores the device relay account and transport preferences. Chats
  contains a built-in local Notes conversation and a QR add flow. Each private chat
  has a settings screen with a local name and members. A physical-device test
  decoded actual QR images across the iPhone and iPad, joined the right device,
  rejected the wrong one, and verified migration and local rename. Notes reopened
  after a cold launch from its encrypted, device-local store. The temporary QR
  verification topic was removed.
- Notes now accepts encrypted local photo attachments. A physical iPhone test
  reopened the same decrypted synthetic photo after relaunch. Chat settings can
  invite a saved verified peer using Members → +. The iPhone invited a third
  relay client, the iPad showed all three members, and the new client decrypted
  the new message without being able to read earlier pair history. Temporary test
  topics and the third account were removed.

## 9 December 2026
Local Memories and Documents: platform-neutral library, SQLite catalog, Chinese and English search, and the two iOS tabs. Catalog encryption, sync and the proof gates are unchanged. The iOS screens were not launched in this environment.

## Not yet implemented
Real accounts, verified device enrollment, production key storage, recovery,
recipient session recovery, group crypto integration, BLE/LAN adapters,
file encryption/transfer and actual albums/documents.

## Physical test devices

| Device | Reported operating system |
| --- | --- |
| iPhone 13 Pro Max | iOS 27.2.1 |
| iPhone 12 Pro Max | iOS 27.2.1 |
| iPad Pro M4 | iPadOS 27.2.1 |

The iPhone 13 Pro Max and iPad Pro M4 completed the first physical relay exchange.
Android phones are available. Models and OS versions are pending.

## Next evidence

The verified paired chat uses the existing device pins. The separate enrollment pilot
has yet to control the production chat membership lifecycle. Then test multi-device accounts, group rotation and file transfer.
