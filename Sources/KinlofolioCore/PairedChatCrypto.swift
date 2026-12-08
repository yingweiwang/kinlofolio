import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct PairedChatMessage: Identifiable, Equatable {
    let id: UUID
    let text: String
    let outgoing: Bool
    let photo: Data?
    let senderDeviceID: UUID?
    var relayTimestamp: Date? = nil
    var relaySequence: Int? = nil

    init(id: UUID, text: String, outgoing: Bool, photo: Data? = nil, senderDeviceID: UUID? = nil) {
        self.id = id
        self.text = text
        self.outgoing = outgoing
        self.photo = photo
        self.senderDeviceID = senderDeviceID
    }
}

struct ChatRecall: Equatable {
    let messageID: UUID
    let outgoing: Bool
    let senderDeviceID: UUID?

    var displayID: String { "\(messageID.uuidString)|\(senderDeviceID?.uuidString ?? String(outgoing))" }
}

struct PairedChatCrypto {
    struct Box: Codable {
        let recipient: String
        let key: Data
        let ciphertext: Data
    }

    struct Envelope: Codable {
        let version: Int
        let id: UUID
        let sender: String
        let boxes: [Box]
    }

    enum Failure: LocalizedError {
        case invalidMessage, invalidPhoto

        var errorDescription: String? {
            switch self {
            case .invalidMessage: "Enter a message of up to 4,000 UTF-8 bytes."
            case .invalidPhoto: "Could not prepare this photo for sharing."
            }
        }
    }

    let local: Curve25519.KeyAgreement.PrivateKey
    let peer: Curve25519.KeyAgreement.PublicKey
    let topic: String
    private static let suite: HPKE.Ciphersuite = .Curve25519_SHA256_ChachaPoly
    static let maximumTextBytes = 4_000
    static let maximumPhotoBytes = 48_000
    static let maximumPhotoSide = 900

    func seal(_ text: String, id: UUID) throws -> Data {
        let source = Data(text.utf8)
        guard !source.isEmpty, source.count <= Self.maximumTextBytes else { throw Failure.invalidMessage }
        return try seal(source, id: id, version: 1)
    }

    func sealPhoto(_ photo: Data, id: UUID) throws -> Data {
        guard Self.isShareablePhoto(photo) else { throw Failure.invalidPhoto }
        return try seal(photo, id: id, version: 2)
    }

    private struct ContactInvitation: Codable {
        let senderKey: String
        let contactInvitation: Data
    }

    func sealContactInvitation(_ invitation: ChatQRCode) throws -> Data {
        let packet = ContactInvitation(senderKey: invitation.key, contactInvitation: try sealInvitation(invitation))
        return try JSONEncoder().encode(packet)
    }

    static func openContactInvitation(_ bytes: Data, local: Curve25519.KeyAgreement.PrivateKey,
                                      topic: String, relaySender: String?) throws -> ChatQRCode? {
        guard bytes.count <= 16_384, let relaySender,
              let packet = try? JSONDecoder().decode(ContactInvitation.self, from: bytes)
        else { return nil }
        let sender = try TestDeviceIdentity.PublicKey(encoded: packet.senderKey)
        let crypto = PairedChatCrypto(local: local, peer: sender.key, topic: topic)
        guard let invitation = try crypto.openInvitation(packet.contactInvitation),
              invitation.kind == .invitation, invitation.key == sender.encoded,
              invitation.topic == topic, invitation.user == relaySender,
              invitation.recipientKey == local.publicKey.rawRepresentation.base64EncodedString()
        else { return nil }
        return invitation
    }

    func sealInvitation(_ invitation: ChatQRCode) throws -> Data {
        try seal(Data(invitation.encoded().utf8), id: UUID(), version: 3)
    }

    func openInvitation(_ bytes: Data) throws -> ChatQRCode? {
        guard let envelope = envelope(bytes, versions: 3...3),
              envelope.sender == Self.name(peer),
              let cleartext = try open(envelope, limit: Self.maximumTextBytes),
              let text = String(data: cleartext, encoding: .utf8)
        else { return nil }
        return try ChatQRCode.decode(text)
    }

    func sealRecall(for target: UUID, id: UUID) throws -> Data {
        try seal(Data(target.uuidString.utf8), id: id, version: 4)
    }

    func openRecall(_ bytes: Data) throws -> ChatRecall? {
        guard let envelope = envelope(bytes, versions: 4...4),
              let clear = try open(envelope, limit: 36),
              let id = UUID(uuidString: String(decoding: clear, as: UTF8.self))
        else { return nil }
        return ChatRecall(messageID: id, outgoing: envelope.sender == Self.name(local.publicKey),
                          senderDeviceID: nil)
    }

    func sealReadReceipt(through sequence: Int, id: UUID) throws -> Data {
        guard (1...Int(Int32.max)).contains(sequence) else { throw Failure.invalidMessage }
        return try seal(Data(String(sequence).utf8), id: id, version: 5)
    }

    func openPeerReadReceipt(_ bytes: Data) throws -> Int? {
        guard let envelope = envelope(bytes, versions: 5...5),
              envelope.sender == Self.name(peer),
              let clear = try open(envelope, limit: 10),
              let sequence = Int(String(decoding: clear, as: UTF8.self)),
              (1...Int(Int32.max)).contains(sequence)
        else { return nil }
        return sequence
    }

    private func seal(_ source: Data, id: UUID, version: Int) throws -> Data {
        let fingerprint = Self.name(local.publicKey)
        let boxes = try [local.publicKey, peer].map { recipient in
            let target = Self.name(recipient)
            var sender = try HPKE.Sender(recipientKey: recipient, ciphersuite: Self.suite,
                                          info: info(version: version, id: id, source: fingerprint, target: target),
                                          authenticatedBy: local)
            return Box(recipient: target, key: sender.encapsulatedKey, ciphertext: try sender.seal(source))
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        return try encoder.encode(Envelope(version: version, id: id, sender: fingerprint, boxes: boxes))
    }

    func open(_ bytes: Data) throws -> PairedChatMessage? {
        guard let envelope = envelope(bytes, versions: 1...2),
              let cleartext = try open(envelope, limit: envelope.version == 1 ? Self.maximumTextBytes : Self.maximumPhotoBytes)
        else { return nil }
        let outgoing = envelope.sender == Self.name(local.publicKey)
        if envelope.version == 2 {
            guard Self.isShareablePhoto(cleartext) else { return nil }
            return PairedChatMessage(id: envelope.id, text: "", outgoing: outgoing, photo: cleartext)
        }
        guard let text = String(data: cleartext, encoding: .utf8), !text.isEmpty else { return nil }
        return PairedChatMessage(id: envelope.id, text: text, outgoing: outgoing)
    }

    private func envelope(_ bytes: Data, versions: ClosedRange<Int>) -> Envelope? {
        guard bytes.count <= 150_000, let envelope = try? JSONDecoder().decode(Envelope.self, from: bytes),
              versions.contains(envelope.version), envelope.boxes.count == 2 else { return nil }
        return envelope
    }

    private func open(_ envelope: Envelope, limit: Int) throws -> Data? {
        let ownName = Self.name(local.publicKey)
        let peerName = Self.name(peer)
        let outgoing = envelope.sender == ownName
        guard outgoing || envelope.sender == peerName,
              Set(envelope.boxes.map(\.recipient)) == [ownName, peerName],
              let box = envelope.boxes.first(where: { $0.recipient == ownName }),
              box.key.count == 32, (17...(limit + 16)).contains(box.ciphertext.count)
        else { return nil }

        var receiver = try HPKE.Recipient(privateKey: local, ciphersuite: Self.suite,
            info: info(version: envelope.version, id: envelope.id, source: envelope.sender, target: ownName),
            encapsulatedKey: box.key, authenticatedBy: outgoing ? local.publicKey : peer)
        return try receiver.open(box.ciphertext)
    }

    var storageScope: String {
        let digest = SHA256.hash(data: Data("\(topic)|\(Self.name(local.publicKey))|\(Self.name(peer))".utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    func outboxID(messageID: UUID) -> LogicalMessageID {
        .init(groupID: Self.uuid(from: Data(topic.utf8)),
              senderDeviceID: Self.uuid(from: local.publicKey.rawRepresentation), messageID: messageID)
    }

    static func isShareablePhoto(_ data: Data) -> Bool {
        guard !data.isEmpty, data.count <= maximumPhotoBytes,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetType(source) == UTType.jpeg.identifier as CFString,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int
        else { return false }
        return (1...maximumPhotoSide).contains(width) && (1...maximumPhotoSide).contains(height)
    }

    private func info(version: Int, id: UUID, source: String, target: String) -> Data {
        Data("kinlofolio/paired-chat/v\(version)|\(topic)|\(id.uuidString)|\(source)|\(target)".utf8)
    }

    private static func name(_ key: Curve25519.KeyAgreement.PublicKey) -> String {
        Data(SHA256.hash(data: key.rawRepresentation)).base64EncodedString()
    }

    private static func uuid(from data: Data) -> UUID {
        var prefix = Array(SHA256.hash(data: data).prefix(16))
        prefix[6] = (prefix[6] & 0x0F) | 0x80
        prefix[8] = (prefix[8] & 0x3F) | 0x80
        return prefix.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
    }
}

