# Initial upstream extraction review

Reviewed December 7, 2026. Targeted source inspection, not a security audit.

BitChat revision: 545ab86e450c0a0f2a45047b31452a0ec84794be.
The root LICENSE is the Unlicense; inspected NoiseSession.swift and GroupProtocol.swift
also carry public-domain/Unlicense notices. Transitive packages still require separate review.

## Findings
- Package.swift exports an executable, not a reusable networking or crypto library.
  It links local Arti, BitFoundation, BitLogger and BitSecp256k1 packages.
  Importing the whole application would pull unrelated responsibilities into Kinlofolio.
- NoiseSession depends on BitLogger, BitFoundation, CryptoKit, os locks, keychain abstractions,
  handshake/cipher types and security validators. It is not a standalone file.
- Its session lifecycle includes timeout and message-count limits, renegotiation and reset.
  Offline recipient, restart and delayed ciphertext scenarios therefore require explicit tests.
- GroupProtocol implements signed group states and group ciphertext and refers to application models.
  Its state has multiple signature versions, administrator fields and optional Nostr routing.
  Extracting it must preserve authenticated semantics while excluding unwanted network routes.
- Exact account/device binding, durable history and recovery are Kinlofolio integration requirements,
  not properties demonstrated by this inspection.

## Next extraction slice
Inventory all Noise primitive dependencies and their tests before copying code.
Build a separate experimental adapter target with synthetic identities.
Pass upstream Noise vectors, then paired-device/restart tests before making it reachable from product UI.
Keep group key lifecycle evaluation separate from pairwise session success.

Sources:
- https://github.com/permissionlesstech/bitchat/blob/545ab86e450c0a0f2a45047b31452a0ec84794be/LICENSE
- https://github.com/permissionlesstech/bitchat/blob/545ab86e450c0a0f2a45047b31452a0ec84794be/Package.swift
- https://github.com/permissionlesstech/bitchat/blob/545ab86e450c0a0f2a45047b31452a0ec84794be/bitchat/Noise/NoiseSession.swift
- https://github.com/permissionlesstech/bitchat/blob/545ab86e450c0a0f2a45047b31452a0ec84794be/bitchat/Services/Groups/GroupProtocol.swift
