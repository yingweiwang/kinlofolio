import Foundation
import Observation

/// The device’s relay credentials are shared by its chats and saved only in Keychain.
struct RelayAccount: Codable, Sendable {
    let apiKey: String
    let username: String
    let password: String

    static func load() throws -> Self? {
        guard let data = try TestDeviceIdentity.loadPrivateValue(account: "relay-account-v1") else { return nil }
        return try JSONDecoder().decode(Self.self, from: data)
    }

    func save() throws {
        try TestDeviceIdentity.savePrivateValue(JSONEncoder().encode(self), account: "relay-account-v1")
    }

    static func removeSavedCredentials() throws {
        try TestDeviceIdentity.removePrivateValue(account: "relay-account-v1")
    }

    func signIn() async throws -> (TinodeRelaySession, String) {
        let relay = try await TinodeRelaySession.connect(apiKey: apiKey, bufferLiveDeliveries: false)
        do {
            let user = try await relay.signIn(username: username, password: password)
            return (relay, user)
        } catch {
            await relay.close()
            throw error
        }
    }

    func connect(to topic: String) async throws -> TinodeRelaySession {
        let (relay, _) = try await signIn()
        do {
            try await relay.attach(to: topic)
            return relay
        } catch {
            await relay.close()
            throw error
        }
    }
}

@MainActor
enum PairedChats {
    enum Kind: String, Codable, Sendable { case privateChat, group }

    struct Room: Codable, Equatable, Identifiable, Sendable {
        var title: String
        let topic: String
        let ownerUsername: String
        let local: String
        let peerKey: String
        let peerUserID: String?
        var kind: Kind? = nil
        var sharedName: GroupChatCrypto.SharedName? = nil
        var deleted: Bool? = nil
        var outboxGeneration: UUID? = nil
        var hiddenMessageIDs: Set<String>? = nil
        var readThrough: Int? = 0
        var receiptSentThrough: Int? = nil
        var peerReadThrough: Int? = nil
        var pinnedMessageID: String? = nil
        var unreadBadgeMuted: Bool? = nil
        var id: String { topic }
    }

    private struct LegacyConnection: Codable {
        let apiKey: String
        let username: String
        let password: String
        let topic: String

        var account: RelayAccount { .init(apiKey: apiKey, username: username, password: password) }
    }

    private struct LegacyRoom: Codable {
        let title: String
        let connection: LegacyConnection
        let local: String
        let peerKey: String
    }

    private struct LegacySingle: Codable {
        let connection: LegacyConnection
        let local: String
        let peer: String
    }

    enum Failure: LocalizedError {
        case peerChanged, topicConflict, missingAccount, invalidCode, wrongRecipient, deletedChat

        var errorDescription: String? {
            switch self {
            case .peerChanged: "The saved device identity could not be verified."
            case .topicConflict: "This topic is already saved for a different verified device."
            case .missingAccount: "Sign in with your relay account in Settings."
            case .invalidCode: "This is not a valid Kinlofolio chat QR code."
            case .wrongRecipient: "This invitation was issued to a different account or device."
            case .deletedChat: "This chat was deleted from this device."
            }
        }
    }

    static func rooms() throws -> [Room] {
        try savedRooms().filter { $0.deleted != true }
    }

    private static func savedRooms() throws -> [Room] {
        if let data = try TestDeviceIdentity.loadPrivateValue(account: "rooms-v2") {
            return try JSONDecoder().decode([Room].self, from: data)
        }
        guard let data = try TestDeviceIdentity.loadPrivateValue(account: "connection-v1") else { return [] }

        let decoder = JSONDecoder()
        let legacy: [LegacyRoom]
        if let existing = try? decoder.decode([LegacyRoom].self, from: data) {
            legacy = existing
        } else {
            let saved = try decoder.decode(LegacySingle.self, from: data)
            let identity = try TestDeviceIdentity.loadOrCreate()
            guard let peer = try identity.loadPeer(), saved.local == identity.publicKey.fingerprint,
                  saved.peer == peer.fingerprint else { throw Failure.peerChanged }
            legacy = [.init(title: "Paired chat", connection: saved.connection,
                            local: saved.local, peerKey: peer.encoded)]
        }
        if try RelayAccount.load() == nil {
            try legacy.first?.connection.account.save()
        }

        let rooms = legacy.map {
            Room(title: $0.title, topic: $0.connection.topic, ownerUsername: $0.connection.username,
                 local: $0.local, peerKey: $0.peerKey, peerUserID: nil)
        }
        try save(rooms)
        return rooms
    }

    private static func save(_ rooms: [Room]) throws {
        try TestDeviceIdentity.savePrivateValue(JSONEncoder().encode(rooms), account: "rooms-v2")
    }

    static func rename(_ room: Room, to title: String) throws {
        guard try !isGroup(room) else { throw Failure.invalidCode }
        var rooms = try savedRooms()
        guard let index = rooms.firstIndex(where: { $0.id == room.id && $0.peerKey == room.peerKey && $0.deleted != true })
        else { throw Failure.topicConflict }
        rooms[index].title = try validatedTitle(title)
        try save(rooms)
    }

    static func readPosition(in room: Room) throws -> Int? {
        try rooms().first { $0.id == room.id && $0.ownerUsername == room.ownerUsername }?.readThrough
    }

    static func markRead(through sequence: Int, in room: Room) throws {
        var rooms = try savedRooms()
        guard let index = rooms.firstIndex(where: {
            $0.id == room.id && $0.ownerUsername == room.ownerUsername && $0.deleted != true
        }) else { throw Failure.deletedChat }
        guard rooms[index].readThrough.map({ sequence > $0 }) ?? true else { return }
        rooms[index].readThrough = sequence
        try save(rooms)
    }

    static func receiptPositions(in room: Room) throws -> (sent: Int, peer: Int) {
        let saved = try rooms().first { $0.id == room.id && $0.ownerUsername == room.ownerUsername }
        return (saved?.receiptSentThrough ?? 0, saved?.peerReadThrough ?? 0)
    }

    static func recordReceipt(through sequence: Int, received: Bool, in room: Room) throws {
        var rooms = try savedRooms()
        guard let index = rooms.firstIndex(where: {
            $0.id == room.id && $0.ownerUsername == room.ownerUsername && $0.deleted != true
        }) else { throw Failure.deletedChat }
        let position = received ? rooms[index].peerReadThrough : rooms[index].receiptSentThrough
        guard sequence > (position ?? 0) else { return }
        if received {
            rooms[index].peerReadThrough = sequence
        } else {
            rooms[index].receiptSentThrough = sequence
        }
        try save(rooms)
    }

    static func toggleMessagePin(_ id: String, in room: Room) throws {
        try updateLocalPreferences(in: room) { saved in
            if saved.pinnedMessageID == id {
                saved.pinnedMessageID = nil
            } else if saved.hiddenMessageIDs?.contains(id) != true {
                saved.pinnedMessageID = id
            }
        }
    }

    static func setUnreadBadgeMuted(_ muted: Bool, in room: Room) throws {
        try updateLocalPreferences(in: room) { $0.unreadBadgeMuted = muted }
    }

    private static func updateLocalPreferences(in room: Room, update: (inout Room) -> Void) throws {
        var rooms = try savedRooms()
        guard let index = rooms.firstIndex(where: {
            $0.id == room.id && $0.ownerUsername == room.ownerUsername && $0.deleted != true &&
                $0.outboxGeneration == room.outboxGeneration
        }) else { throw Failure.deletedChat }
        update(&rooms[index])
        try save(rooms)
    }

    static func hiddenMessages(in room: Room) throws -> Set<String> {
        try rooms().first { $0.id == room.id && $0.ownerUsername == room.ownerUsername }?.hiddenMessageIDs ?? []
    }

    static func hideMessage(_ id: String, in room: Room) throws {
        var rooms = try savedRooms()
        guard let index = rooms.firstIndex(where: {
            $0.id == room.id && $0.ownerUsername == room.ownerUsername && $0.deleted != true
        }) else { throw Failure.deletedChat }
        var hidden = rooms[index].hiddenMessageIDs ?? []
        guard hidden.insert(id).inserted else { return }
        rooms[index].hiddenMessageIDs = hidden
        if rooms[index].pinnedMessageID == id { rooms[index].pinnedMessageID = nil }
        try save(rooms)
    }

    static func isGroup(_ room: Room) throws -> Bool {
        if let kind = room.kind { return kind == .group }
        return try GroupChatMembership.load(room) != nil
    }

    static func groupName(for room: Room) throws -> GroupChatCrypto.SharedName? {
        try rooms().first(where: { $0.topic == room.topic && $0.ownerUsername == room.ownerUsername })?.sharedName
    }

    @discardableResult
    static func acceptGroupName(_ name: GroupChatCrypto.SharedName, room: Room) throws -> Bool {
        guard name.isValid else { throw Failure.invalidCode }
        var rooms = try savedRooms()
        guard let index = rooms.firstIndex(where: {
            $0.topic == room.topic && $0.ownerUsername == room.ownerUsername && $0.deleted != true
        }) else { throw Failure.deletedChat }
        if let previous = rooms[index].sharedName, !(previous < name) { return false }
        rooms[index].title = name.title
        rooms[index].sharedName = name
        try save(rooms)
        return true
    }

    static func renameGroup(_ room: Room, to title: String) throws {
        guard let title = ChatQRCode.normalizedName(title) else { throw Failure.invalidCode }
        guard try isActive(room), let state = try GroupChatMembership.load(room),
              let roster = try GroupChatMembership.latest(state, room: room)
        else { throw GroupChatMembership.Failure.awaitingRoster }
        let identity = try TestDeviceIdentity.loadOrCreate()
        let crypto = try invitationCrypto(for: room, identity: identity)
        let previous = try groupName(for: room)
        let name = GroupChatCrypto.SharedName(title: title, counter: (previous?.counter ?? 0) + 1, id: UUID())
        let sender = GroupChatCrypto.deviceID(for: identity.publicKey.key.rawRepresentation)
        let copies = try GroupChatCrypto.seal(room: room.topic, text: "", sharedName: name, messageID: name.id,
                                             senderDeviceID: sender, using: identity.privateKey, roster: roster)
        let outbox = RelayOutbox(directory: outboxDirectory(for: room, crypto: crypto))
        try outbox.enqueue(copies.map {
            .init(id: crypto.outboxID(messageID: GroupChatCrypto.queueID(messageID: name.id, recipient: $0.recipient)),
                  topic: room.topic, ciphertext: $0.bytes)
        })
        try acceptGroupName(name, room: room)
    }

    static func openGroupFrame(_ bytes: Data, room: Room, identity: TestDeviceIdentity) throws -> GroupChatCrypto.Opened? {
        try GroupChatMembership.accept(bytes, room: room, identity: identity)
        guard let revision = GroupChatCrypto.revision(bytes), let state = try GroupChatMembership.load(room),
              let roster = try GroupChatMembership.snapshot(revision, state: state, room: room) else { return nil }
        let local = GroupChatCrypto.deviceID(for: identity.publicKey.key.rawRepresentation)
        let content = try GroupChatCrypto.openContent(bytes, room: room.topic, deviceID: local,
                                                      using: identity.privateKey, roster: roster)
        if case let .rename(name) = content, try acceptGroupName(name, room: room) {
            try GroupChatMembership.forwardNameIfRosterChanged(name, from: revision, room: room, identity: identity)
        }
        return content
    }

    static func openMessageFrame(_ bytes: Data, room: Room, crypto: PairedChatCrypto, identity: TestDeviceIdentity)
        throws -> PairedChatMessage? {
        switch try openGroupFrame(bytes, room: room, identity: identity) {
        case .message(let message): return message
        case .recall(let recall):
            try hideMessage(recall.displayID, in: room)
            return nil
        case .rename: return nil
        case nil: break
        }
        guard room.kind != .group else { return nil }
        if let recall = try crypto.openRecall(bytes) {
            try hideMessage(recall.displayID, in: room)
            return nil
        }
        return try crypto.open(bytes)
    }

    static func delete(_ room: Room) throws {
        var rooms = try savedRooms()
        guard let index = rooms.firstIndex(where: {
            $0.id == room.id && $0.ownerUsername == room.ownerUsername &&
                $0.outboxGeneration == room.outboxGeneration && $0.deleted != true
        }) else { throw Failure.topicConflict }
        let identity = try TestDeviceIdentity.loadOrCreate()
        let crypto = try invitationCrypto(for: room, identity: identity)
        rooms[index].deleted = true
        try save(rooms)
        try? RelayOutbox(directory: outboxDirectory(for: room, crypto: crypto)).discardAll()
    }

    fileprivate static func outboxDirectory(for room: Room, crypto: PairedChatCrypto) -> URL {
        let directory = URL.applicationSupportDirectory.appending(path: "PairedChatOutbox")
            .appending(path: crypto.storageScope)
        guard let generation = room.outboxGeneration else { return directory }
        return directory.appending(path: generation.uuidString)
    }

    private static var publishing: Set<String> = []

    fileprivate static func publishPending(room: Room, relay: TinodeRelaySession, outbox: RelayOutbox) async throws {
        let scope = room.ownerUsername + "|" + room.topic
        guard publishing.insert(scope).inserted else { return }
        defer { publishing.remove(scope) }
        guard try isActive(room) else { throw Failure.deletedChat }
        try await GroupChatMembership.flush(room: room, relay: relay)
        while try isActive(room), let pending = try outbox.nextPending() {
            try await relay.publish(ciphertext: pending.ciphertext, to: pending.topic, echo: false)
            try outbox.recordRelayAcceptance(of: pending.id)
        }
    }

    fileprivate static func isActive(_ room: Room) throws -> Bool {
        try rooms().contains { $0.id == room.id && $0.ownerUsername == room.ownerUsername &&
            $0.outboxGeneration == room.outboxGeneration }
    }

    fileprivate static func invitationTopics(for username: String) throws -> Set<String> {
        Set(try savedRooms().filter { $0.ownerUsername == username }.map(\.topic))
    }

    static func saveNew(_ room: Room) throws {
        var rooms = try savedRooms()
        if let index = rooms.firstIndex(where: { $0.id == room.id }) {
            let existing = rooms[index]
            guard existing.local == room.local, existing.peerKey == room.peerKey,
                  existing.ownerUsername == room.ownerUsername else { throw Failure.topicConflict }
            guard existing.deleted == true else { return }
            var restored = room
            restored.outboxGeneration = UUID()
            restored.hiddenMessageIDs = existing.hiddenMessageIDs
            rooms[index] = restored
        } else {
            rooms.append(room)
        }
        try save(rooms)
    }

    static func validatedTitle(_ value: String) throws -> String {
        let title = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title.count <= 80, title.utf8.count <= 240 else { throw Failure.invalidCode }
        return title
    }

    static func contact() async throws -> ChatQRCode {
        _ = try rooms()
        guard let account = try RelayAccount.load() else { throw Failure.missingAccount }
        let identity = try TestDeviceIdentity.loadOrCreate()
        let (relay, user) = try await account.signIn()
        await relay.close()
        return .init(user: user, key: identity.publicKey.encoded)
    }

    static func create(title: String, contact: ChatQRCode) async throws -> ChatQRCode {
        let name = try validatedTitle(title)
        guard contact.kind == .contact, let account = try RelayAccount.load()
        else { throw Failure.missingAccount }
        let identity = try TestDeviceIdentity.loadOrCreate()
        let peer = try TestDeviceIdentity.PublicKey(encoded: contact.key)
        try identity.validatePeer(peer)
        let (relay, user) = try await account.signIn()
        do {
            guard user != contact.user else { throw Failure.invalidCode }
            let topic = try await relay.createPrivateTopic(inviting: contact.user)
            let invitation = ChatQRCode(user: user, key: identity.publicKey.encoded, topic: topic, title: name,
                recipient: contact.user, recipientKey: contact.key, inviterName: AccountProfile.invitationName)
            do {
                try Task.checkCancellation()
                try await publishContactInvitation(invitation, identity: identity, relay: relay)
                try saveNew(.init(title: name, topic: topic, ownerUsername: account.username,
                                  local: identity.publicKey.fingerprint, peerKey: peer.encoded,
                                  peerUserID: contact.user, kind: .privateChat))
            } catch {
                try? await relay.deleteCreatedTopic()
                throw error
            }
            await relay.close()
            return invitation
        } catch {
            await relay.close()
            throw error
        }
    }

    private static func publishContactInvitation(_ code: ChatQRCode, identity: TestDeviceIdentity,
                                                 relay: TinodeRelaySession) async throws {
        guard let topic = code.topic, let recipient = code.recipientKey else { throw Failure.invalidCode }
        let key = try TestDeviceIdentity.PublicKey(encoded: recipient)
        let crypto = PairedChatCrypto(local: identity.privateKey, peer: key.key, topic: topic)
        try await relay.publish(ciphertext: crypto.sealContactInvitation(code), to: topic, echo: false)
    }

    static func invitation(for room: Room, resend: Bool = false) async throws -> ChatQRCode {
        guard let account = try RelayAccount.load(), account.username == room.ownerUsername
        else { throw Failure.missingAccount }
        guard let recipient = room.peerUserID, try !isGroup(room)
        else { throw Failure.invalidCode }
        let identity = try TestDeviceIdentity.loadOrCreate()
        guard identity.publicKey.fingerprint == room.local else { throw Failure.peerChanged }
        let (relay, user) = try await account.signIn()
        do {
            guard user != recipient else { throw Failure.wrongRecipient }
            try await relay.attach(to: room.topic)
            let code = ChatQRCode(user: user, key: identity.publicKey.encoded, topic: room.topic, title: room.title,
                recipient: recipient, recipientKey: room.peerKey, inviterName: AccountProfile.invitationName)
            if resend { try await publishContactInvitation(code, identity: identity, relay: relay) }
            await relay.close()
            return code
        } catch {
            await relay.close()
            throw error
        }
    }

    static func deliver(_ invitation: ChatQRCode, excluding topic: String) async throws {
        guard let account = try RelayAccount.load(),
              let channel = try rooms().first(where: {
                  $0.topic != topic && $0.kind != .group && $0.ownerUsername == account.username &&
                  $0.peerUserID == invitation.recipient && $0.peerKey == invitation.recipientKey
              }) else { throw Failure.wrongRecipient }
        let identity = try TestDeviceIdentity.loadOrCreate()
        let crypto = try invitationCrypto(for: channel, identity: identity)
        let ciphertext = try crypto.sealInvitation(invitation)
        let relay = try await account.connect(to: channel.topic)
        do {
            try await relay.publish(ciphertext: ciphertext, to: channel.topic, echo: false)
            await relay.close()
        } catch {
            await relay.close()
            throw error
        }
    }

    fileprivate static func invitationCrypto(for channel: Room, identity: TestDeviceIdentity) throws -> PairedChatCrypto {
        guard channel.local == identity.publicKey.fingerprint else { throw Failure.peerChanged }
        let peer = try TestDeviceIdentity.PublicKey(encoded: channel.peerKey)
        return .init(local: identity.privateKey, peer: peer.key, topic: channel.topic)
    }

    static func join(_ invitation: ChatQRCode) async throws {
        guard invitation.kind == .invitation || invitation.kind == .groupInvitation,
              let topic = invitation.topic,
              let title = invitation.kind == .groupInvitation ? invitation.title : invitation.acceptedChatName,
              let recipient = invitation.recipient
        else { throw Failure.invalidCode }
        guard let account = try RelayAccount.load() else { throw Failure.missingAccount }
        let identity = try TestDeviceIdentity.loadOrCreate()
        guard invitation.recipientKey == identity.publicKey.encoded else { throw Failure.wrongRecipient }
        let peer = try TestDeviceIdentity.PublicKey(encoded: invitation.key)
        try identity.validatePeer(peer)
        let (relay, user) = try await account.signIn()
        do {
            guard user == recipient, user != invitation.user else { throw Failure.wrongRecipient }
            try await relay.attach(to: topic)
            let name = try validatedTitle(title)
            try Task.checkCancellation()
            let room = Room(title: name, topic: topic, ownerUsername: account.username,
                            local: identity.publicKey.fingerprint, peerKey: peer.encoded,
                            peerUserID: invitation.user, kind: invitation.kind == .groupInvitation ? .group : .privateChat)
            if let existing = try savedRooms().first(where: { $0.topic == room.topic }) {
                guard existing.local == room.local, existing.peerKey == room.peerKey,
                      existing.ownerUsername == room.ownerUsername else { throw Failure.topicConflict }
            }
            if invitation.kind == .groupInvitation {
                try GroupChatMembership.registerInvitation(invitation, room: room)
            }
            try saveNew(room)
            await relay.close()
        } catch {
            await relay.close()
            throw error
        }
    }
}

@MainActor
@Observable
final class PairedChatModel {
    private(set) var messages: [PairedChatMessage] = []
    private(set) var status = ""
    private(set) var ready = false
    private(set) var sending = false
    private(set) var peerReadThrough = 0
    private var syncing = false
    private var viewingToken: UUID?
    private let room: PairedChats.Room
    private var cursor = 0
    private var accepted: Set<MessageKey> = []
    private struct MessageKey: Hashable {
        let id: UUID
        let outgoing: Bool
        let senderDeviceID: UUID?
    }

    init(room: PairedChats.Room) { self.room = room }

    func run(serverAllowed: Bool) async {
        let token = UUID()
        viewingToken = token
        defer { if viewingToken == token { viewingToken = nil } }
        await refresh(serverAllowed: serverAllowed)
        guard serverAllowed else { return }
        while !Task.isCancelled {
            do { try await Task.sleep(for: .seconds(4)) } catch { return }
            await refresh(serverAllowed: true)
        }
    }

    func deleteForMe(_ message: PairedChatMessage) throws {
        try PairedChats.hideMessage(message.displayID, in: room)
        messages.removeAll { $0.displayID == message.displayID }
    }

    func recall(_ message: PairedChatMessage, serverAllowed: Bool) async throws {
        guard serverAllowed, message.outgoing, messages.contains(where: { $0.displayID == message.displayID })
        else { throw PairedChats.Failure.invalidCode }
        let (_, crypto, outbox) = try configuration()
        let id = UUID()
        if let state = try GroupChatMembership.load(room) {
            let sender = GroupChatCrypto.deviceID(for: crypto.local.publicKey.rawRepresentation)
            guard message.senderDeviceID == sender, let roster = try GroupChatMembership.latest(state, room: room)
            else { throw GroupChatMembership.Failure.awaitingRoster }
            let copies = try GroupChatCrypto.seal(room: room.topic, text: "", recalledMessage: message.id,
                                                  messageID: id, senderDeviceID: sender, using: crypto.local, roster: roster)
            try outbox.enqueue(copies.map {
                .init(id: crypto.outboxID(messageID: GroupChatCrypto.queueID(messageID: id, recipient: $0.recipient)),
                      topic: room.topic, ciphertext: $0.bytes)
            })
        } else {
            let ciphertext = try crypto.sealRecall(for: message.id, id: id)
            try outbox.enqueue(.init(id: crypto.outboxID(messageID: id), topic: room.topic, ciphertext: ciphertext))
        }
        try deleteForMe(message)
        await refresh(serverAllowed: true)
    }

    func forward(_ message: PairedChatMessage, serverAllowed: Bool) async -> Bool {
        await enqueue(message.text, photo: message.photo, serverAllowed: serverAllowed)
    }

    func send(_ text: String, serverAllowed: Bool) async -> Bool {
        await enqueue(text, photo: nil, serverAllowed: serverAllowed)
    }

    func sendPhoto(_ bytes: Data, serverAllowed: Bool) async -> Bool {
        await enqueue("", photo: bytes, serverAllowed: serverAllowed)
    }

    private func enqueue(_ text: String, photo: Data?, serverAllowed: Bool) async -> Bool {
        guard serverAllowed, !sending else { return false }
        sending = true
        defer { sending = false }
        do {
            let (_, crypto, outbox) = try configuration()
            let id = UUID()
            if let group = try GroupChatMembership.load(room) {
                guard let roster = try GroupChatMembership.latest(group, room: room)
                else { throw GroupChatMembership.Failure.awaitingRoster }
                let senderID = GroupChatCrypto.deviceID(for: crypto.local.publicKey.rawRepresentation)
                let copies = try GroupChatCrypto.seal(room: room.topic, text: text, photo: photo, messageID: id,
                    senderDeviceID: senderID, using: crypto.local, roster: roster)
                let entries = copies.map { copy in
                    RelayOutbox.Entry(id: crypto.outboxID(messageID: GroupChatCrypto.queueID(messageID: id,
                                      recipient: copy.recipient)), topic: room.topic, ciphertext: copy.bytes)
                }
                try outbox.enqueue(entries)
            } else {
                let bytes = try photo.map { try crypto.sealPhoto($0, id: id) } ?? crypto.seal(text, id: id)
                try outbox.enqueue(.init(id: crypto.outboxID(messageID: id), topic: room.topic, ciphertext: bytes))
            }
            status = "Message saved for sending."
        } catch {
            status = description(of: error)
            return false
        }
        await refresh(serverAllowed: true)
        return true
    }

    func refresh(serverAllowed: Bool) async {
        guard !syncing else { return }
        syncing = true
        defer { syncing = false }
        do {
            let (account, crypto, outbox) = try configuration()
            guard serverAllowed else {
                status = "Relay chat is paused in Nearby only mode."
                return
            }

            let relay = try await account.connect(to: room.topic)
            do {
                try await sync(relay: relay, crypto: crypto, outbox: outbox)
            } catch {
                await relay.close()
                throw error
            }
            await relay.close()
            status = ""
        } catch {
            guard !Task.isCancelled else { return }
            if error is PairedChats.Failure || error is EncryptedRelayTest.Failure {
                messages = []
                ready = false
            }
            status = description(of: error)
        }
    }

    private func configuration() throws -> (RelayAccount, PairedChatCrypto, RelayOutbox) {
        let identity = try TestDeviceIdentity.loadOrCreate()
        guard identity.publicKey.fingerprint == room.local else { throw PairedChats.Failure.peerChanged }
        let peer = try TestDeviceIdentity.PublicKey(encoded: room.peerKey)
        guard let account = try RelayAccount.load(), account.username == room.ownerUsername
        else { throw PairedChats.Failure.missingAccount }
        let crypto = PairedChatCrypto(local: identity.privateKey, peer: peer.key, topic: room.topic)
        ready = true
        guard try PairedChats.isActive(room) else { throw PairedChats.Failure.deletedChat }
        return (account, crypto, RelayOutbox(directory: PairedChats.outboxDirectory(for: room, crypto: crypto)))
    }

    private func sync(relay: TinodeRelaySession, crypto: PairedChatCrypto, outbox: RelayOutbox) async throws {
        try await PairedChats.publishPending(room: room, relay: relay, outbox: outbox)

        let tip = try await relay.latestSequence()
        let privateChat = try !PairedChats.isGroup(room)
        peerReadThrough = privateChat ? try PairedChats.receiptPositions(in: room).peer : 0
        // Get bounded pages to leave the UI responsive and limit work per refresh.
        for _ in 0..<8 where cursor < tip {
            let end = min(cursor + 16, tip)
            let history = try await relay.history(after: cursor, through: end)
            let hidden = try PairedChats.hiddenMessages(in: room)
            for delivery in history {
                if privateChat, let receipt = try? crypto.openPeerReadReceipt(delivery.ciphertext),
                   receipt < delivery.sequence, receipt > peerReadThrough {
                    try PairedChats.recordReceipt(through: receipt, received: true, in: room)
                    peerReadThrough = receipt
                    continue
                }
                let message: PairedChatMessage?
                do { message = try open(delivery.ciphertext, crypto: crypto) } catch { continue }
                guard var message, !hidden.contains(message.displayID) else { continue }
                message.relayTimestamp = delivery.relayTimestamp
                message.relaySequence = delivery.sequence
                if accepted.insert(.init(id: message.id, outgoing: message.outgoing,
                                         senderDeviceID: message.senderDeviceID)).inserted {
                    messages.append(message)
                }
            }
            cursor = end
            let hiddenAfterPage = try PairedChats.hiddenMessages(in: room)
            messages.removeAll { hiddenAfterPage.contains($0.displayID) }
        }
        let hidden = try PairedChats.hiddenMessages(in: room)
        messages.removeAll { hidden.contains($0.displayID) }
        let viewing = viewingToken != nil && !Task.isCancelled
        if viewing, cursor > 0 || tip == 0 { try PairedChats.markRead(through: cursor, in: room) }
        if viewing, privateChat {
            try await publishReadReceipt(relay: relay, crypto: crypto, outbox: outbox)
        }
    }

    private func publishReadReceipt(relay: TinodeRelaySession, crypto: PairedChatCrypto, outbox: RelayOutbox)
        async throws {
        let newestIncoming = messages.lazy.filter { !$0.outgoing }.compactMap(\.relaySequence).max() ?? 0
        let sent = try PairedChats.receiptPositions(in: room).sent
        guard newestIncoming > sent else { return }
        let id = UUID()
        let ciphertext = try crypto.sealReadReceipt(through: newestIncoming, id: id)
        try outbox.enqueue(.init(id: crypto.outboxID(messageID: id), topic: room.topic, ciphertext: ciphertext))
        try PairedChats.recordReceipt(through: newestIncoming, received: false, in: room)
        try await PairedChats.publishPending(room: room, relay: relay, outbox: outbox)
    }

    private func open(_ bytes: Data, crypto: PairedChatCrypto) throws -> PairedChatMessage? {
        let identity = try TestDeviceIdentity.loadOrCreate()
        return try PairedChats.openMessageFrame(bytes, room: room, crypto: crypto, identity: identity)
    }

    private func description(of error: any Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? "Could not sync chat. Saved messages will retry."
    }
}

@MainActor
@Observable
final class ChatInvitationInbox {
    struct ConversationPreview: Equatable {
        let id: String
        let text: String
        let timestamp: Date?
        let outgoing: Bool
    }

    private(set) var previews: [String: ConversationPreview] = [:]
    private var recentMessages: [String: [ConversationPreview]] = [:]
    private(set) var invitations: [String: ChatQRCode] = [:]
    private(set) var unread: [String: Int] = [:]
    private var unreadPositions: [String: [String: Int]] = [:]
    private var seenMessages: [String: Set<String>] = [:]
    private(set) var error: String?
    private var cursors: [String: Int] = [:]
    private var contactCursors: [String: Int] = [:]
    private var username: String?

    func run(serverAllowed: Bool, onGroupsChanged: @MainActor () -> Void) async {
        guard serverAllowed else { return }
        while !Task.isCancelled {
            do {
                try await refresh()
                error = nil
            } catch {
                guard !Task.isCancelled else { return }
                self.error = "Could not sync all invitations. Kinlofolio will retry."
            }
            if !Task.isCancelled { onGroupsChanged() }
            do { try await Task.sleep(for: .seconds(5)) } catch { return }
        }
    }

    func remove(_ topic: String) {
        invitations.removeValue(forKey: topic)
    }

    private func refresh() async throws {
        let account = try RelayAccount.load()
        if account?.username != username {
            username = account?.username
            invitations = [:]
            unread = [:]
            previews = [:]
            recentMessages = [:]
            unreadPositions = [:]
            seenMessages = [:]
            cursors = [:]
            contactCursors = [:]
        }
        guard let account else { return }
        let rooms = try PairedChats.rooms().filter { $0.ownerUsername == account.username }
        let known = try PairedChats.invitationTopics(for: account.username)
        for topic in known { remove(topic) }
        let activeTopics = Set(rooms.map(\.topic))
        unread = unread.filter { activeTopics.contains($0.key) }
        previews = previews.filter { activeTopics.contains($0.key) }
        recentMessages = recentMessages.filter { activeTopics.contains($0.key) }
        cursors = cursors.filter { activeTopics.contains($0.key) }
        unreadPositions = unreadPositions.filter { activeTopics.contains($0.key) }
        seenMessages = seenMessages.filter { activeTopics.contains($0.key) }
        let channels = rooms
        let identity = try TestDeviceIdentity.loadOrCreate()
        var failure: (any Error)?
        for channel in channels {
            do {
                try Task.checkCancellation()
                let crypto = try PairedChats.invitationCrypto(for: channel, identity: identity)
                let (relay, user) = try await account.signIn()
                do {
                    try await relay.attach(to: channel.topic)
                    try await read(relay: relay, channel: channel, crypto: crypto, known: known,
                                   user: user, identity: identity)
                } catch {
                    await relay.close()
                    throw error
                }
                await relay.close()
            } catch { failure = error }
        }
        do { try await discoverContacts(account: account, identity: identity, known: known) }
        catch { failure = error }
        if let failure { throw failure }
    }

    private func discoverContacts(account: RelayAccount, identity: TestDeviceIdentity,
                                  known: Set<String>) async throws {
        let (directory, user) = try await account.signIn()
        let topics: [String: Int]
        do {
            topics = try await directory.subscribedGroupTopics()
        } catch {
            await directory.close()
            throw error
        }
        await directory.close()

        var failure: (any Error)?
        for (topic, listedTip) in topics.sorted(by: { $0.key < $1.key }) {
            try Task.checkCancellation()
            let cursor = contactCursors[topic, default: 0]
            guard !known.contains(topic), invitations[topic] == nil, listedTip == 0 || cursor < listedTip
            else { continue }
            do {
                let relay = try await account.connect(to: topic)
                do {
                    let tip = try await relay.latestSequence()
                    let end = min(tip, cursor + 16)
                    let history = end > cursor ? try await relay.history(after: cursor, through: end) : []
                    try Task.checkCancellation()
                    if let invitation = history.compactMap({ item in
                        try? PairedChatCrypto.openContactInvitation(item.ciphertext, local: identity.privateKey,
                                                                  topic: topic, relaySender: item.relaySender)
                    }).first(where: { $0.recipient == user && $0.user != user }) {
                        invitations[topic] = invitation
                    }
                    contactCursors[topic] = max(cursor, end)
                } catch {
                    await relay.close()
                    throw error
                }
                await relay.close()
            } catch { failure = error }
        }
        if let failure { throw failure }
    }

    private func read(relay: TinodeRelaySession, channel: PairedChats.Room, crypto: PairedChatCrypto,
                      known: Set<String>, user: String, identity: TestDeviceIdentity) async throws {
        let outbox = RelayOutbox(directory: PairedChats.outboxDirectory(for: channel, crypto: crypto))
        try await PairedChats.publishPending(room: channel, relay: relay, outbox: outbox)
        let tip = try await relay.latestSequence()
        if try PairedChats.readPosition(in: channel) == nil {
            try PairedChats.markRead(through: tip, in: channel)
        }
        let readThrough = try PairedChats.readPosition(in: channel) ?? tip
        var cursor = cursors[channel.topic, default: 0]
        var positions = unreadPositions[channel.topic, default: [:]]
        var seen = seenMessages[channel.topic, default: []]
        var recent = recentMessages[channel.topic, default: []]
        for _ in 0..<8 where cursor < tip {
            let end = min(cursor + 16, tip)
            let history = try await relay.history(after: cursor, through: end)
            try Task.checkCancellation()
            for item in history {
                if let message = try? PairedChats.openMessageFrame(item.ciphertext, room: channel, crypto: crypto,
                                                                   identity: identity),
                   seen.insert(message.displayID).inserted {
                    let text = message.photo == nil ? String(message.text.prefix(120)) : "Photo"
                    recent.append(.init(id: message.displayID, text: text,
                                        timestamp: item.relayTimestamp, outgoing: message.outgoing))
                    if recent.count > 24 { recent.removeFirst() }
                    if !message.outgoing, item.sequence > readThrough {
                        positions[message.displayID] = item.sequence
                    }
                }
                guard channel.kind != .group, let code = try? crypto.openInvitation(item.ciphertext),
                      code.kind == .groupInvitation, let topic = code.topic,
                      !known.contains(topic), code.user == channel.peerUserID,
                      code.key == channel.peerKey, code.recipient == user,
                      code.recipientKey == identity.publicKey.encoded else { continue }
                invitations[topic] = code
            }
            cursor = end
            cursors[channel.topic] = end
            unreadPositions[channel.topic] = positions
            seenMessages[channel.topic] = seen
            recentMessages[channel.topic] = recent
        }
        let latestRead = try PairedChats.readPosition(in: channel) ?? tip
        let hidden = try PairedChats.hiddenMessages(in: channel)
        positions = positions.filter { $0.value > latestRead && !hidden.contains($0.key) }
        unreadPositions[channel.topic] = positions
        unread[channel.topic] = positions.count
        recent.removeAll { hidden.contains($0.id) }
        recentMessages[channel.topic] = recent
        previews[channel.topic] = cursor == tip ? recent.last : nil
    }
}
