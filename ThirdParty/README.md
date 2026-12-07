# BitChat provenance

Source: https://github.com/permissionlesstech/bitchat
Pinned revision: 545ab86e450c0a0f2a45047b31452a0ec84794be

Kinlofolio acknowledges the BitChat contributors. The upstream Unlicense is retained in BitChat-LICENSE.txt.

Files reused:
- Sources/BitChatNoiseExperiment/NoiseProtocol.swift from bitchat/Noise/NoiseProtocol.swift.
- Tests/BitChatNoiseExperimentTests/Fixtures/NoiseTestVectors.json from bitchatTests/Noise/NoiseTestVectors.json (unchanged).

Changes to NoiseProtocol.swift:
- Remove BitLogger and BitFoundation imports.
- Remove SecureLogger calls, avoiding application logging dependencies.
- Replace the single Data SHA-256 extension call with the corresponding CryptoKit expression.
- Narrow KeychainManagerProtocol dependency to ScratchMemoryClearing, the only operation used here.
- Cryptographic operations and wire framing are otherwise retained.

The experimental target has no exported product and is not linked into KinlofolioCore.
It is not approved for real user data. Passing vectors does not establish identity trust,
durable key lifecycle, recovery, group security or transport integration.
