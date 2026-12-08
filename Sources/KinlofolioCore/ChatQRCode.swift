import Foundation

struct ChatQRCode: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable { case contact, invitation, groupInvitation }

    enum DecodeFailure: LocalizedError {
        case invalid

        var errorDescription: String? { "This is not a valid Kinlofolio chat QR code." }
    }

    let version: Int
    let kind: Kind
    let user: String
    let key: String
    let topic: String?
    let title: String?
    let recipient: String?
    let recipientKey: String?
    let authority: Data?
    let rosterDigest: Data?
    let inviterName: String?

    var acceptedChatName: String? { inviterName ?? title }

    static func normalizedName(_ value: String) -> String? {
        let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 80, name.utf8.count <= 240,
              name.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        return name
    }

    private static let prefix = "kinlofolio-chat:"

    init(user: String, key: String) {
        self.init(version: 1, kind: .contact, user: user, key: key, topic: nil, title: nil,
                  recipient: nil, recipientKey: nil, authority: nil, rosterDigest: nil, inviterName: nil)
    }

    init(user: String, key: String, topic: String, title: String, recipient: String, recipientKey: String,
         authority: Data? = nil, rosterDigest: Data? = nil, inviterName: String? = nil) {
        self.init(version: 1, kind: authority == nil ? .invitation : .groupInvitation,
                  user: user, key: key, topic: topic, title: title,
                  recipient: recipient, recipientKey: recipientKey, authority: authority, rosterDigest: rosterDigest,
                  inviterName: inviterName)
    }

    private init(version: Int, kind: Kind, user: String, key: String, topic: String?, title: String?,
                 recipient: String?, recipientKey: String?, authority: Data?, rosterDigest: Data?, inviterName: String?) {
        self.version = version
        self.kind = kind
        self.user = user
        self.key = key
        self.topic = topic
        self.title = title
        self.recipient = recipient
        self.recipientKey = recipientKey
        self.authority = authority
        self.rosterDigest = rosterDigest
        self.inviterName = inviterName
    }

    func encoded() throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        return Self.prefix + String(decoding: try encoder.encode(self), as: UTF8.self)
    }

    static func decode(_ value: String) throws -> Self {
        guard value.hasPrefix(prefix), value.utf8.count <= 1_500,
              let code = try? JSONDecoder().decode(Self.self, from: Data(value.dropFirst(prefix.count).utf8)),
              code.version == 1, validUser(code.user),
              validKey(code.key)
        else { throw DecodeFailure.invalid }

        switch code.kind {
        case .contact:
            guard code.topic == nil, code.title == nil, code.recipient == nil, code.recipientKey == nil,
                  code.inviterName == nil
            else { throw DecodeFailure.invalid }
        case .invitation, .groupInvitation:
            guard let topic = code.topic, TinodeEnvelopeCodec().isValidTopic(topic),
                  let title = code.title, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  title.count <= 80, title.utf8.count <= 240,
                  let recipient = code.recipient, validUser(recipient), recipient != code.user,
                  let recipientKey = code.recipientKey, recipientKey != code.key,
                  validKey(recipientKey)
            else { throw DecodeFailure.invalid }
        }
        if let name = code.inviterName, normalizedName(name) != name { throw DecodeFailure.invalid }
        if code.kind == .groupInvitation {
            guard code.authority?.count == 32, code.rosterDigest?.count == 32 else { throw DecodeFailure.invalid }
        } else if code.authority != nil || code.rosterDigest != nil {
            throw DecodeFailure.invalid
        }
        return code
    }

    private static func validKey(_ encoded: String) -> Bool {
        (try? TestDeviceIdentity.PublicKey(encoded: encoded).encoded) == encoded
    }

    private static func validUser(_ user: String) -> Bool {
        user.hasPrefix("usr") && user.count > 3 && user.count <= 128 &&
            user.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
    }
}

