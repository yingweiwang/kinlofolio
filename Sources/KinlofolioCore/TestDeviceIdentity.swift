import CryptoKit
import Foundation
import Security

/// The two-device proof uses a static Noise key and one manually verified peer pin.
struct TestDeviceIdentity {
    enum Failure: LocalizedError {
        case invalidPublicKey, ownPublicKey, keychain(OSStatus), missingIdentity

        var errorDescription: String? {
            switch self {
            case .invalidPublicKey: "Enter the other device’s complete public key."
            case .ownPublicKey: "Use the public key from the other device."
            case .keychain(let status): "The device Keychain returned an error (\(status))."
            case .missingIdentity: "The device identity could not be loaded from Keychain."
            }
        }
    }

    struct PublicKey: Equatable {
        let key: Curve25519.KeyAgreement.PublicKey

        init(encoded: String) throws {
            let text = encoded.trimmingCharacters(in: .whitespacesAndNewlines)
            guard text.utf8.count == 44, let bytes = Data(base64Encoded: text),
                  bytes.base64EncodedString() == text,
                  let key = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: bytes)
            else { throw Failure.invalidPublicKey }
            self.key = key
        }

        fileprivate init(key: Curve25519.KeyAgreement.PublicKey) {
            self.key = key
        }

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.key.rawRepresentation == rhs.key.rawRepresentation
        }

        var encoded: String { key.rawRepresentation.base64EncodedString() }

        var fingerprint: String {
            SHA256.hash(data: key.rawRepresentation).map { String(format: "%02X", $0) }.joined()
        }
    }

    private let service: String
    let privateKey: Curve25519.KeyAgreement.PrivateKey
    var publicKey: PublicKey { PublicKey(key: privateKey.publicKey) }

    static func loadOrCreate(service: String = "ca.kinlofolio.prototype.test-device") throws -> Self {
        let identityQuery = query(service: service, account: "noise-static-v1")
        if let data = try read(identityQuery) {
            let key = try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: data)
            return Self(service: service, privateKey: key)
        }

        let key = Curve25519.KeyAgreement.PrivateKey()
        let status = add(key.rawRepresentation, query: identityQuery)
        if status == errSecDuplicateItem {
            guard let stored = try read(identityQuery) else { throw Failure.missingIdentity }
            return Self(service: service, privateKey: try .init(rawRepresentation: stored))
        }
        guard status == errSecSuccess else { throw Failure.keychain(status) }
        return Self(service: service, privateKey: key)
    }

    func loadPeer() throws -> PublicKey? {
        guard let data = try Self.read(peerQuery) else { return nil }
        let peer = try PublicKey(encoded: data.base64EncodedString())
        try validatePeer(peer)
        return peer
    }

    func validatePeer(_ peer: PublicKey) throws {
        guard peer != publicKey else { throw Failure.ownPublicKey }
        guard (try? privateKey.sharedSecretFromKeyAgreement(with: peer.key)) != nil else {
            throw Failure.invalidPublicKey
        }
    }

    /// The caller must first compare the fingerprint with the other device directly.
    func saveVerifiedPeer(_ peer: PublicKey) throws {
        try validatePeer(peer)
        let bytes = peer.key.rawRepresentation
        let status = Self.add(bytes, query: peerQuery)
        switch status {
        case errSecSuccess:
            return
        case errSecDuplicateItem:
            let update = SecItemUpdate(peerQuery as CFDictionary, [kSecValueData: bytes] as CFDictionary)
            guard update == errSecSuccess else { throw Failure.keychain(update) }
        default:
            throw Failure.keychain(status)
        }
    }

    private var peerQuery: [CFString: Any] {
        Self.query(service: service, account: "verified-noise-peer-v1")
    }

    static func loadPrivateValue(account: String) throws -> Data? {
        try read(query(service: "ca.kinlofolio.prototype.paired-chat", account: account))
    }

    static func savePrivateValue(_ value: Data, account: String) throws {
        let key = query(service: "ca.kinlofolio.prototype.paired-chat", account: account)
        let status = add(value, query: key)
        if status == errSecDuplicateItem {
            let updated = SecItemUpdate(key as CFDictionary, [kSecValueData: value] as CFDictionary)
            guard updated == errSecSuccess else { throw Failure.keychain(updated) }
        } else if status != errSecSuccess {
            throw Failure.keychain(status)
        }
    }

    static func removePrivateValue(account: String) throws {
        let key = query(service: "ca.kinlofolio.prototype.paired-chat", account: account)
        let status = SecItemDelete(key as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure.keychain(status) }
    }

    private static func query(service: String, account: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account,
         kSecAttrSynchronizable: false, kSecUseDataProtectionKeychain: true]
    }

    private static func read(_ query: [CFString: Any]) throws -> Data? {
        var lookup = query
        lookup[kSecReturnData] = true
        lookup[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(lookup as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw Failure.keychain(status) }
        guard let data = result as? Data else { throw Failure.missingIdentity }
        return data
    }

    private static func add(_ data: Data, query: [CFString: Any]) -> OSStatus {
        var attributes = query
        attributes[kSecValueData] = data
        attributes[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(attributes as CFDictionary, nil)
    }
}
