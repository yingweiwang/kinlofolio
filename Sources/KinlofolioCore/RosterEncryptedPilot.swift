import CryptoKit
import Foundation

/// Per-device HPKE envelopes for verifying signed-roster revocation with synthetic data.
public enum RosterEncryptedPilot {
    public enum Failure: Error, Equatable {
        case senderNotApproved, recipientNotApproved, wrongRoster, malformedEnvelope
    }

    public struct Envelope: Codable, Equatable, Sendable {
        public let messageID: UUID
        public let senderDeviceID: UUID
        public let recipientDeviceID: UUID
        public let revision: UInt64
        public let rosterDigest: Data
        public let encapsulatedKey: Data
        public let ciphertext: Data
    }

    private static let maximumPayloadBytes = 72_000
    private static let cipher: HPKE.Ciphersuite = .Curve25519_SHA256_ChachaPoly

    public static func seal(
        _ payload: Data, messageID: UUID, senderDeviceID: UUID, recipientDeviceID: UUID,
        using key: Curve25519.KeyAgreement.PrivateKey, roster: SignedDeviceRoster.VerifiedSnapshot
    ) throws -> Envelope {
        guard roster.device(senderDeviceID)?.encryptionKey == key.publicKey.rawRepresentation
        else { throw Failure.senderNotApproved }
        guard let recipient = roster.device(recipientDeviceID) else { throw Failure.recipientNotApproved }
        guard !payload.isEmpty, payload.count <= maximumPayloadBytes else { throw Failure.malformedEnvelope }
        let recipientKey = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: recipient.encryptionKey)
        let context = info(roster: roster, messageID: messageID, sender: senderDeviceID, recipient: recipientDeviceID)
        var sender = try HPKE.Sender(recipientKey: recipientKey, ciphersuite: cipher, info: context,
                                     authenticatedBy: key)
        return Envelope(messageID: messageID, senderDeviceID: senderDeviceID,
                        recipientDeviceID: recipientDeviceID, revision: roster.revision,
                        rosterDigest: roster.digest, encapsulatedKey: sender.encapsulatedKey,
                        ciphertext: try sender.seal(payload))
    }

    public static func open(
        _ envelope: Envelope, localDeviceID: UUID, using key: Curve25519.KeyAgreement.PrivateKey,
        roster: SignedDeviceRoster.VerifiedSnapshot
    ) throws -> Data {
        guard envelope.revision == roster.revision, envelope.rosterDigest == roster.digest
        else { throw Failure.wrongRoster }
        guard envelope.recipientDeviceID == localDeviceID,
              roster.device(localDeviceID)?.encryptionKey == key.publicKey.rawRepresentation
        else { throw Failure.recipientNotApproved }
        guard let sender = roster.device(envelope.senderDeviceID) else { throw Failure.senderNotApproved }
        guard envelope.encapsulatedKey.count == 32, (17...(maximumPayloadBytes + 16)).contains(envelope.ciphertext.count)
        else { throw Failure.malformedEnvelope }
        let senderKey = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: sender.encryptionKey)
        let context = info(roster: roster, messageID: envelope.messageID,
                           sender: envelope.senderDeviceID, recipient: localDeviceID)
        var recipient = try HPKE.Recipient(privateKey: key, ciphersuite: cipher, info: context,
                                           encapsulatedKey: envelope.encapsulatedKey, authenticatedBy: senderKey)
        return try recipient.open(envelope.ciphertext)
    }

    private static func info(roster: SignedDeviceRoster.VerifiedSnapshot,
                             messageID: UUID, sender: UUID, recipient: UUID) -> Data {
        let context = "kinlofolio/roster-hpke-test/v1|\(roster.groupID)|\(roster.revision)|\(messageID)|\(sender)|\(recipient)|"
        return Data(context.utf8) + roster.digest
    }
}
