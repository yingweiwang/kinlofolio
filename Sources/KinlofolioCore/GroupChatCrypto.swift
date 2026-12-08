import CryptoKit
import Foundation

/// One logical message, sealed independently to the approved keys in one roster revision.
struct GroupChatCrypto {
    enum Failure: Error, Equatable {
        case invalidContent, wrongRevision, missingRecipient, incompatibleRoom
    }

    struct SharedName: Codable, Comparable, Sendable {
        let title: String
        let counter: UInt64
        let id: UUID

        static func < (lhs: Self, rhs: Self) -> Bool {
            if lhs.counter != rhs.counter { return lhs.counter < rhs.counter }
            return lhs.id.uuidString < rhs.id.uuidString
        }

        var isValid: Bool {
            counter > 0 && counter < UInt64.max && ChatQRCode.normalizedName(title) == title
        }
    }

    private struct Content: Codable {
        let version: Int
        let text: String
        let photo: Data?
        var sharedName: SharedName? = nil
        var recalledMessage: UUID? = nil
    }

    struct Frame: Codable {
        let format: String
        let room: String
        let envelope: RosterEncryptedPilot.Envelope
    }

    struct RosterUpdate: Codable {
        let authority: Data
        let signed: SignedDeviceRoster.SignedSnapshot
        var sharedName: SharedName? = nil
    }

    private struct RosterFrame: Codable {
        let format: String
        let target: UUID
        let key: Data
        let ciphertext: Data
    }

    private static let rosterFormat = "kinlofolio-group-roster-v1"

    static func sealUpdate(
        _ update: RosterUpdate, room: String, to recipient: Curve25519.KeyAgreement.PublicKey,
        using owner: Curve25519.KeyAgreement.PrivateKey
    ) throws -> Data {
        let target = deviceID(for: recipient.rawRepresentation)
        var sender = try HPKE.Sender(recipientKey: recipient, ciphersuite: .Curve25519_SHA256_ChachaPoly,
            info: rosterInfo(room: room, target: target), authenticatedBy: owner)
        let clear = try JSONEncoder().encode(update)
        guard clear.count <= 18_000 else { throw Failure.invalidContent }
        return try JSONEncoder().encode(RosterFrame(format: rosterFormat, target: target,
            key: sender.encapsulatedKey, ciphertext: sender.seal(clear)))
    }

    static func openUpdate(
        _ bytes: Data, room: String, owner: Curve25519.KeyAgreement.PublicKey,
        using local: Curve25519.KeyAgreement.PrivateKey
    ) throws -> RosterUpdate? {
        guard bytes.count <= 28_000, let frame = try? JSONDecoder().decode(RosterFrame.self, from: bytes),
              frame.format == rosterFormat, frame.target == deviceID(for: local.publicKey.rawRepresentation),
              frame.key.count == 32, (17...18_016).contains(frame.ciphertext.count) else { return nil }
        var recipient = try HPKE.Recipient(privateKey: local, ciphersuite: .Curve25519_SHA256_ChachaPoly,
            info: rosterInfo(room: room, target: frame.target), encapsulatedKey: frame.key, authenticatedBy: owner)
        return try JSONDecoder().decode(RosterUpdate.self, from: recipient.open(frame.ciphertext))
    }

    private static func rosterInfo(room: String, target: UUID) -> Data {
        Data("kinlofolio/group-roster/v1|\(room)|\(target.uuidString)".utf8)
    }

    private static let format = "kinlofolio-group-chat-v1"

    static func seal(
        room: String, text: String, photo: Data? = nil, sharedName: SharedName? = nil, recalledMessage: UUID? = nil,
        messageID: UUID, senderDeviceID: UUID,
        using key: Curve25519.KeyAgreement.PrivateKey, roster: SignedDeviceRoster.VerifiedSnapshot
    ) throws -> [(recipient: UUID, bytes: Data)] {
        guard TinodeEnvelopeCodec().isValidTopic(room), roster.groupID == groupID(for: room)
        else { throw Failure.incompatibleRoom }
        if recalledMessage != nil {
            guard recalledMessage != messageID, sharedName == nil, text.isEmpty, photo == nil
            else { throw Failure.invalidContent }
        } else if let sharedName {
            guard sharedName.isValid, sharedName.id == messageID, text.isEmpty, photo == nil
            else { throw Failure.invalidContent }
        } else {
            guard text.utf8.count <= PairedChatCrypto.maximumTextBytes, !text.isEmpty || photo != nil,
                  photo.map(PairedChatCrypto.isShareablePhoto) ?? true
            else { throw Failure.invalidContent }
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        let version = recalledMessage != nil ? 3 : (sharedName == nil ? 1 : 2)
        let clear = try encoder.encode(Content(version: version, text: text, photo: photo,
                                               sharedName: sharedName, recalledMessage: recalledMessage))
        return try roster.devices.map { device in
            let envelope = try RosterEncryptedPilot.seal(clear, messageID: messageID,
                senderDeviceID: senderDeviceID, recipientDeviceID: device.deviceID,
                using: key, roster: roster)
            let frame = Frame(format: format, room: room, envelope: envelope)
            return (device.deviceID, try encoder.encode(frame))
        }
    }

    enum Opened {
        case message(PairedChatMessage)
        case rename(SharedName)
        case recall(ChatRecall)
    }

    static func open(
        _ bytes: Data, room: String, deviceID: UUID, using key: Curve25519.KeyAgreement.PrivateKey,
        roster: SignedDeviceRoster.VerifiedSnapshot
    ) throws -> PairedChatMessage? {
        guard case let .message(message) = try openContent(bytes, room: room, deviceID: deviceID,
                                                           using: key, roster: roster) else { return nil }
        return message
    }

    static func openContent(
        _ bytes: Data, room: String, deviceID: UUID, using key: Curve25519.KeyAgreement.PrivateKey,
        roster: SignedDeviceRoster.VerifiedSnapshot
    ) throws -> Opened? {
        guard bytes.count <= 105_000, let frame = try? JSONDecoder().decode(Frame.self, from: bytes),
              frame.format == format else { return nil }
        guard frame.room == room, roster.groupID == groupID(for: room) else { throw Failure.incompatibleRoom }
        guard frame.envelope.revision == roster.revision else { throw Failure.wrongRevision }
        guard frame.envelope.recipientDeviceID == deviceID else { return nil }
        let clear = try RosterEncryptedPilot.open(frame.envelope, localDeviceID: deviceID, using: key, roster: roster)
        let content = try JSONDecoder().decode(Content.self, from: clear)
        if content.version == 3, let target = content.recalledMessage, target != frame.envelope.messageID,
           content.sharedName == nil, content.text.isEmpty, content.photo == nil {
            return .recall(ChatRecall(messageID: target, outgoing: frame.envelope.senderDeviceID == deviceID,
                                      senderDeviceID: frame.envelope.senderDeviceID))
        }
        if content.version == 2, content.recalledMessage == nil, let name = content.sharedName, name.isValid,
           name.id == frame.envelope.messageID, content.text.isEmpty, content.photo == nil {
            return .rename(name)
        }
        guard content.version == 1, content.sharedName == nil, content.recalledMessage == nil, content.text.utf8.count <= PairedChatCrypto.maximumTextBytes,
              !content.text.isEmpty || content.photo != nil,
              content.photo.map(PairedChatCrypto.isShareablePhoto) ?? true
        else { throw Failure.invalidContent }
        return .message(PairedChatMessage(id: frame.envelope.messageID, text: content.text,
                                          outgoing: frame.envelope.senderDeviceID == deviceID, photo: content.photo,
                                          senderDeviceID: frame.envelope.senderDeviceID))
    }

    static func revision(_ bytes: Data) -> UInt64? {
        guard bytes.count <= 105_000, let frame = try? JSONDecoder().decode(Frame.self, from: bytes),
              frame.format == format else { return nil }
        return frame.envelope.revision
    }

    static func queueID(messageID: UUID, recipient: UUID) -> UUID {
        scopedID(prefix: "queue", value: Data("\(messageID)|\(recipient)".utf8))
    }

    static func groupID(for topic: String) -> UUID {
        scopedID(prefix: "group", value: Data(topic.utf8))
    }

    static func deviceID(for key: Data) -> UUID {
        scopedID(prefix: "device", value: key)
    }

    static func accountID(for user: String) -> UUID {
        scopedID(prefix: "account", value: Data(user.utf8))
    }

    private static func scopedID(prefix: String, value: Data) -> UUID {
        var bytes = Array(SHA256.hash(data: Data("kinlofolio/group-chat/v1|\(prefix)|".utf8) + value).prefix(16))
        bytes[6] = (bytes[6] & 0x0f) | 0x80
        bytes[8] = (bytes[8] & 0x3f) | 0x80
        return bytes.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
    }
}
