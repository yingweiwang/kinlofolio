import CryptoKit
import Foundation

/// A test authorization document. The caller provisions and pins the authority key.
public enum SignedDeviceRoster {
    public enum Failure: Error, Equatable {
        case malformed, invalidSignature, wrongGroup, wrongAuthority, rollback, conflictingRevision
    }

    public struct Device: Codable, Equatable, Sendable {
        public let accountID: UUID
        public let deviceID: UUID
        public let encryptionKey: Data

        public init(accountID: UUID, deviceID: UUID, encryptionKey: Data) {
            self.accountID = accountID
            self.deviceID = deviceID
            self.encryptionKey = encryptionKey
        }
    }

    public struct SignedSnapshot: Codable, Equatable, Sendable {
        public let payload: Data
        public let signature: Data
    }

    public struct VerifiedSnapshot: Sendable {
        public let groupID: UUID
        public let revision: UInt64
        public let devices: [Device]
        public let digest: Data
        fileprivate let authorityKey: Data

        public func device(_ id: UUID) -> Device? {
            devices.first { $0.deviceID == id }
        }
    }

    private struct Payload: Codable {
        let version: Int
        let groupID: UUID
        let revision: UInt64
        let devices: [Device]
    }

    public static func sign(
        groupID: UUID, revision: UInt64, devices: [Device],
        using authority: Curve25519.Signing.PrivateKey
    ) throws -> SignedSnapshot {
        let snapshot = Payload(version: 1, groupID: groupID, revision: revision,
                               devices: devices.sorted { $0.deviceID.uuidString < $1.deviceID.uuidString })
        try validate(snapshot)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let payload = try encoder.encode(snapshot)
        let signature = try authority.signature(for: signatureInput(payload))
        return SignedSnapshot(payload: payload, signature: signature)
    }

    /// Supply the last trusted snapshot when verifying updates, including after relaunch.
    /// A first install obtains that checkpoint out of band with the authority pin.
    public static func verify(
        _ snapshot: SignedSnapshot, groupID: UUID,
        authority: Curve25519.Signing.PublicKey, after previous: VerifiedSnapshot? = nil
    ) throws -> VerifiedSnapshot {
        guard snapshot.payload.count <= 16_384, snapshot.signature.count == 64 else { throw Failure.malformed }
        if let previous {
            guard previous.groupID == groupID else { throw Failure.wrongGroup }
            guard previous.authorityKey == authority.rawRepresentation else { throw Failure.wrongAuthority }
        }
        guard authority.isValidSignature(snapshot.signature, for: signatureInput(snapshot.payload))
        else { throw Failure.invalidSignature }

        guard let decoded = try? JSONDecoder().decode(Payload.self, from: snapshot.payload)
        else { throw Failure.malformed }
        try validate(decoded)
        guard decoded.groupID == groupID else { throw Failure.wrongGroup }

        let digest = Data(SHA256.hash(data: snapshot.payload))
        if let previous {
            guard decoded.revision >= previous.revision else { throw Failure.rollback }
            if decoded.revision == previous.revision, digest != previous.digest {
                throw Failure.conflictingRevision
            }
        }
        return VerifiedSnapshot(groupID: groupID, revision: decoded.revision,
                                devices: decoded.devices, digest: digest,
                                authorityKey: authority.rawRepresentation)
    }

    private static func signatureInput(_ payload: Data) -> Data {
        Data("kinlofolio/signed-device-roster/v1\u{0}".utf8) + payload
    }

    private static func validate(_ payload: Payload) throws {
        let validationKey = Curve25519.KeyAgreement.PrivateKey()
        guard payload.version == 1, payload.revision > 0, payload.devices.count <= 32,
              Set(payload.devices.map(\.deviceID)).count == payload.devices.count,
              Set(payload.devices.map(\.encryptionKey)).count == payload.devices.count,
              payload.devices.allSatisfy({
                  guard let key = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: $0.encryptionKey)
                  else { return false }
                  return (try? validationKey.sharedSecretFromKeyAgreement(with: key)) != nil
              })
        else { throw Failure.malformed }
    }
}
