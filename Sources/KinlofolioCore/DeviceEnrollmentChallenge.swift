import CryptoKit
import Foundation
import Security

/// One in-memory enrollment invitation. Deliver the group's authority and challenge key pins out of band.
public enum DeviceEnrollmentChallenge {
    public enum Failure: Error, Equatable {
        case invalidDevice, wrongResponse, expired, consumed, randomGeneration(OSStatus)
    }

    public struct Invitation: Codable, Sendable {
        public let groupID: UUID
        public let challengeID: UUID
        public let device: SignedDeviceRoster.Device
        public let encapsulatedKey: Data
        public let ciphertext: Data
    }

    public struct ApprovedDevice: ~Copyable {
        public let groupID: UUID
        public let device: SignedDeviceRoster.Device

        fileprivate init(groupID: UUID, device: SignedDeviceRoster.Device) {
            self.groupID = groupID
            self.device = device
        }
    }

    public struct Pending: ~Copyable {
        public let invitation: Invitation
        private let token: Data
        private let clock = ContinuousClock()
        private let deadline: ContinuousClock.Instant
        private var consumed = false

        fileprivate init(invitation: Invitation, token: Data, lifetime: Duration) {
            self.invitation = invitation
            self.token = token
            self.deadline = ContinuousClock().now.advanced(by: lifetime)
        }

        /// Verify possession after the owner has confirmed the presented device.
        /// Persist only the approved device in the next signed roster.
        public mutating func approve(response: Data) throws -> ApprovedDevice {
            guard !consumed else { throw Failure.consumed }
            guard clock.now < deadline else { throw Failure.expired }
            guard response.count == SHA256.byteCount else { throw Failure.wrongResponse }

            let macKey = SymmetricKey(data: token)
            let challenge = invitation.challengeID.uuidString
            guard HMAC<SHA256>.isValidAuthenticationCode(response, authenticating: Data(challenge.utf8),
                                                         using: macKey) else { throw Failure.wrongResponse }
            consumed = true
            return ApprovedDevice(groupID: invitation.groupID, device: invitation.device)
        }
    }

    private static let cipher: HPKE.Ciphersuite = .Curve25519_SHA256_ChachaPoly

    public static func begin(
        groupID: UUID, device: SignedDeviceRoster.Device,
        using authorityChallengeKey: Curve25519.KeyAgreement.PrivateKey,
        lifetime: Duration = .seconds(300)
    ) throws -> Pending {
        guard lifetime > .zero, lifetime <= .seconds(300),
              let publicKey = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: device.encryptionKey)
        else { throw Failure.invalidDevice }

        let id = UUID()
        let info = context(groupID: groupID, id: id, device: device)
        var token = Data(count: 32)
        let status = token.withUnsafeMutableBytes { buffer in
            guard let address = buffer.baseAddress else { return errSecAllocate }
            return SecRandomCopyBytes(kSecRandomDefault, buffer.count, address)
        }
        guard status == errSecSuccess else { throw Failure.randomGeneration(status) }

        var sender = try HPKE.Sender(recipientKey: publicKey, ciphersuite: cipher, info: info,
                                     authenticatedBy: authorityChallengeKey)
        let invitation = Invitation(groupID: groupID, challengeID: id, device: device,
            encapsulatedKey: sender.encapsulatedKey, ciphertext: try sender.seal(token))
        return Pending(invitation: invitation, token: token, lifetime: lifetime)
    }

    public static func respond(
        to invitation: Invitation, expectedGroupID: UUID, expectedAccountID: UUID, expectedDeviceID: UUID,
        pinnedChallengeKey: Curve25519.KeyAgreement.PublicKey,
        using deviceKey: Curve25519.KeyAgreement.PrivateKey
    ) throws -> Data {
        guard invitation.groupID == expectedGroupID,
              invitation.device.accountID == expectedAccountID,
              invitation.device.deviceID == expectedDeviceID,
              invitation.device.encryptionKey == deviceKey.publicKey.rawRepresentation,
              invitation.encapsulatedKey.count == 32, invitation.ciphertext.count == 48
        else { throw Failure.invalidDevice }

        let info = context(groupID: expectedGroupID, id: invitation.challengeID, device: invitation.device)
        var recipient = try HPKE.Recipient(privateKey: deviceKey, ciphersuite: cipher, info: info,
            encapsulatedKey: invitation.encapsulatedKey, authenticatedBy: pinnedChallengeKey)
        let token = try recipient.open(invitation.ciphertext)
        let response = HMAC<SHA256>.authenticationCode(for: Data(invitation.challengeID.uuidString.utf8),
                                                       using: SymmetricKey(data: token))
        return Data(response)
    }

    private static func context(groupID: UUID, id: UUID, device: SignedDeviceRoster.Device) -> Data {
        let fields = "kinlofolio/device-enrollment-test/v1|\(groupID)|\(id)|\(device.accountID)|\(device.deviceID)|"
        return Data(fields.utf8) + device.encryptionKey
    }
}
