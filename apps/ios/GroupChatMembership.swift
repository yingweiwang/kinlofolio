import CryptoKit
import Foundation

@MainActor
enum GroupChatMembership {
    struct Peer: Identifiable, Equatable {
        let user: String
        let name: String
        let key: String
        var id: String { key }
        let isMember: Bool
    }

    struct State: Codable {
        let ownerKey: String
        let authority: Data
        let ownerPrivateKey: Data?
        let initialDigest: Data?
        var revisions: [SignedDeviceRoster.SignedSnapshot]
        var pending: [Data]
    }

    enum Failure: LocalizedError {
        case ownerRequired, awaitingRoster, alreadyMember, groupFull, invalidRoster, updating

        var errorDescription: String? {
            switch self {
            case .ownerRequired: "Ask the chat owner to add members."
            case .awaitingRoster: "Waiting for the owner’s encrypted member list."
            case .alreadyMember: "This peer is already in the chat."
            case .groupFull: "This chat has reached the current limit of eight devices."
            case .invalidRoster: "Could not verify the chat’s member list."
            case .updating: "A member change is already in progress."
            }
        }
    }

    static func verifiedPeers() throws -> [Peer] {
        var found: Set<String> = []
        let account = try RelayAccount.load()
        return try PairedChats.rooms().compactMap { chat in
            guard chat.kind != .group, chat.ownerUsername == account?.username, let user = chat.peerUserID,
                  found.insert(chat.peerKey).inserted else { return nil }
            return Peer(user: user, name: chat.title, key: chat.peerKey, isMember: false)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func peers(for room: PairedChats.Room) throws -> [Peer] {
        guard let membership = try load(room), let roster = try latest(membership, room: room)
        else { throw Failure.awaitingRoster }
        let keys = Set(roster.devices.map { $0.encryptionKey.base64EncodedString() })
        return try verifiedPeers().map {
            Peer(user: $0.user, name: $0.name, key: $0.key, isMember: keys.contains($0.key))
        }
    }

    static func create(with peers: [Peer]) async throws -> Int {
        guard (2...7).contains(peers.count), Set(peers.map(\.key)).count == peers.count
        else { throw Failure.invalidRoster }
        guard let account = try RelayAccount.load() else { throw PairedChats.Failure.missingAccount }
        let identity = try TestDeviceIdentity.loadOrCreate()
        let keys = try peers.map { peer in
            let key = try TestDeviceIdentity.PublicKey(encoded: peer.key)
            try identity.validatePeer(key)
            return key.key
        }
        let (relay, user) = try await account.signIn()
        var invitations: [ChatQRCode]
        var topic: String
        do {
            topic = try await relay.createPrivateTopic(inviting: peers.map(\.user))
            do {
                let existing = Set(try PairedChats.rooms().filter { $0.ownerUsername == account.username }.map(\.title))
                let index = (1...(existing.count + 1)).first { !existing.contains("Group \($0)") } ?? 1
                let name = "Group \(index)"
                let room = PairedChats.Room(title: name, topic: topic, ownerUsername: account.username,
                                            local: identity.publicKey.fingerprint,
                                            peerKey: identity.publicKey.encoded, peerUserID: nil, kind: .group)
                let owner = Curve25519.Signing.PrivateKey()
                let devices = [device(user: user, key: identity.publicKey.key.rawRepresentation)] +
                    zip(peers, keys).map { device(user: $0.0.user, key: $0.1.rawRepresentation) }
                let signed = try SignedDeviceRoster.sign(groupID: GroupChatCrypto.groupID(for: topic),
                                                         revision: 1, devices: devices, using: owner)
                var state = State(ownerKey: identity.publicKey.encoded, authority: owner.publicKey.rawRepresentation,
                                  ownerPrivateKey: owner.rawRepresentation, initialDigest: nil, revisions: [signed], pending: [])
                let roster = try verify(signed, state: state, room: room)
                let update = GroupChatCrypto.RosterUpdate(authority: state.authority, signed: signed)
                state.pending = try keys.map {
                    try GroupChatCrypto.sealUpdate(update, room: topic, to: $0, using: identity.privateKey)
                }
                try save(state, room: room)
                try await flush(room: room, relay: relay)
                try PairedChats.saveNew(room)
                invitations = peers.map {
                    invitation(room: room, peer: $0, user: user, identity: identity, state: state, digest: roster.digest)
                }
            } catch {
                try? await relay.deleteCreatedTopic()
                throw error
            }
            await relay.close()
        } catch {
            await relay.close()
            throw error
        }

        var failed = 0
        for invitation in invitations {
            do { try await PairedChats.deliver(invitation, excluding: topic) }
            catch { failed += 1 }
        }
        return failed
    }

    static func load(_ room: PairedChats.Room) throws -> State? {
        guard let data = try TestDeviceIdentity.loadPrivateValue(account: storageKey(room)) else { return nil }
        return try JSONDecoder().decode(State.self, from: data)
    }

    static func latest(_ state: State, room: PairedChats.Room) throws -> SignedDeviceRoster.VerifiedSnapshot? {
        guard let signed = state.revisions.last else { return nil }
        return try verify(signed, state: state, room: room)
    }

    static func snapshot(_ revision: UInt64, state: State, room: PairedChats.Room) throws
        -> SignedDeviceRoster.VerifiedSnapshot? {
        for signed in state.revisions.reversed() {
            let snapshot = try verify(signed, state: state, room: room)
            if snapshot.revision == revision { return snapshot }
            if snapshot.revision < revision { break }
        }
        return nil
    }

    static func registerInvitation(_ code: ChatQRCode, room: PairedChats.Room) throws {
        guard code.kind == .groupInvitation, let authority = code.authority, let digest = code.rosterDigest
        else { throw Failure.invalidRoster }
        if let existing = try load(room) {
            guard existing.authority == authority, existing.ownerKey == code.key else { throw Failure.invalidRoster }
            return
        }

        try save(State(ownerKey: code.key, authority: authority, ownerPrivateKey: nil,
                       initialDigest: digest, revisions: [], pending: []), room: room)
    }

    private static var pendingChanges: Set<String> = []

    static func add(_ peer: Peer, to room: PairedChats.Room) async throws -> ChatQRCode {
        let scope = storageKey(room)
        guard pendingChanges.insert(scope).inserted else { throw Failure.updating }
        defer { pendingChanges.remove(scope) }
        guard let account = try RelayAccount.load(), account.username == room.ownerUsername
        else { throw PairedChats.Failure.missingAccount }
        let identity = try TestDeviceIdentity.loadOrCreate()
        let peerKey = try TestDeviceIdentity.PublicKey(encoded: peer.key)
        try identity.validatePeer(peerKey)

        let (relay, user) = try await account.signIn()
        do {
            try await relay.attach(to: room.topic)
            guard let state = try load(room), let privateKey = state.ownerPrivateKey
            else { throw Failure.ownerRequired }
            guard let prior = try latest(state, room: room) else { throw Failure.awaitingRoster }
            let owner = try Curve25519.Signing.PrivateKey(rawRepresentation: privateKey)
            let ownerKey = identity.publicKey.key.rawRepresentation
            let invitedKey = peerKey.key.rawRepresentation
            var devices = prior.devices
            let entry = device(user: peer.user, key: invitedKey)
            if let member = devices.first(where: { $0.deviceID == entry.deviceID }) {
                guard member == entry,
                      let previous = try state.revisions.map({ try verify($0, state: state, room: room) })
                          .first(where: { $0.device(entry.deviceID) == entry })
                else { throw Failure.alreadyMember }
                try await flush(room: room, relay: relay)
                await relay.close()
                return invitation(room: room, peer: peer, user: user, identity: identity, state: state,
                                  digest: previous.digest)
            }
            guard devices.count < 8 else { throw Failure.groupFull }
            devices.append(entry)
            let next = prior.revision + 1
            let signed = try SignedDeviceRoster.sign(groupID: GroupChatCrypto.groupID(for: room.topic),
                                                     revision: next, devices: devices, using: owner)
            let approved = try verify(signed, state: state, room: room, after: prior)
            try await relay.inviteToAttachedTopic(user: peer.user)
            var revised = try load(room) ?? state
            let update = GroupChatCrypto.RosterUpdate(authority: revised.authority, signed: signed,
                                                     sharedName: try PairedChats.groupName(for: room))
            let frames = try devices.filter { $0.encryptionKey != ownerKey }.map {
                try GroupChatCrypto.sealUpdate(update, room: room.topic,
                    to: .init(rawRepresentation: $0.encryptionKey), using: identity.privateKey)
            }
            revised.revisions.append(signed)
            revised.pending += frames
            try save(revised, room: room)
            try await flush(room: room, relay: relay)
            await relay.close()
            return invitation(room: room, peer: peer, user: user, identity: identity, state: revised,
                              digest: approved.digest)
        } catch {
            await relay.close()
            throw error
        }
    }

    private static var flushing: Set<String> = []

    static func flush(room: PairedChats.Room, relay: TinodeRelaySession) async throws {
        let scope = storageKey(room)
        while flushing.contains(scope) { try await Task.sleep(for: .milliseconds(100)) }
        flushing.insert(scope)
        defer { flushing.remove(scope) }
        while let state = try load(room), let next = state.pending.first {
            try await relay.publish(ciphertext: next, to: room.topic, echo: false)
            guard var current = try load(room), current.pending.first == next else { continue }
            current.pending.removeFirst()
            try save(current, room: room)
        }
    }

    static func accept(_ bytes: Data, room: PairedChats.Room, identity: TestDeviceIdentity) throws {
        let existing = try load(room)
        let ownerKey = existing?.ownerKey ?? room.peerKey
        let owner = try TestDeviceIdentity.PublicKey(encoded: ownerKey)
        guard let update = try GroupChatCrypto.openUpdate(bytes, room: room.topic,
            owner: owner.key, using: identity.privateKey) else { return }

        var state = existing ?? State(ownerKey: ownerKey, authority: update.authority,
                                     ownerPrivateKey: nil, initialDigest: nil, revisions: [], pending: [])
        guard update.authority == state.authority else { throw Failure.invalidRoster }
        let current = try latest(state, room: room)
        let incoming = try verify(update.signed, state: state, room: room)
        if let current, incoming.revision < current.revision { return }
        _ = try verify(update.signed, state: state, room: room, after: current)
        if let initial = state.initialDigest, current == nil, incoming.digest != initial { return }
        let local = GroupChatCrypto.deviceID(for: identity.publicKey.key.rawRepresentation)
        guard incoming.device(local)?.encryptionKey == identity.publicKey.key.rawRepresentation
        else { throw Failure.invalidRoster }

        if incoming.digest != current?.digest {
            state.revisions.append(update.signed)
            try save(state, room: room)
        }
        if let name = update.sharedName { try PairedChats.acceptGroupName(name, room: room) }
    }

    static func forwardNameIfRosterChanged(_ name: GroupChatCrypto.SharedName, from revision: UInt64,
                                           room: PairedChats.Room, identity: TestDeviceIdentity) throws {
        guard var state = try load(room), state.ownerPrivateKey != nil,
              let current = try latest(state, room: room), current.revision > revision,
              let signed = state.revisions.last else { return }
        let key = identity.publicKey.key.rawRepresentation
        let update = GroupChatCrypto.RosterUpdate(authority: state.authority, signed: signed, sharedName: name)
        state.pending += try current.devices.filter { $0.encryptionKey != key }.map {
            try GroupChatCrypto.sealUpdate(update, room: room.topic,
                to: .init(rawRepresentation: $0.encryptionKey), using: identity.privateKey)
        }
        try save(state, room: room)
    }

    private static func invitation(room: PairedChats.Room, peer: Peer, user: String,
                                   identity: TestDeviceIdentity, state: State, digest: Data) -> ChatQRCode {
        .init(user: user, key: identity.publicKey.encoded, topic: room.topic, title: (try? PairedChats.groupName(for: room))?.title ?? room.title,
              recipient: peer.user, recipientKey: peer.key, authority: state.authority, rosterDigest: digest,
              inviterName: AccountProfile.invitationName)
    }

    private static func verify(_ signed: SignedDeviceRoster.SignedSnapshot, state: State,
                               room: PairedChats.Room, after: SignedDeviceRoster.VerifiedSnapshot? = nil)
        throws -> SignedDeviceRoster.VerifiedSnapshot {
        try SignedDeviceRoster.verify(signed, groupID: GroupChatCrypto.groupID(for: room.topic),
            authority: .init(rawRepresentation: state.authority), after: after)
    }

    private static func device(user: String, key: Data) -> SignedDeviceRoster.Device {
        .init(accountID: GroupChatCrypto.accountID(for: user), deviceID: GroupChatCrypto.deviceID(for: key),
              encryptionKey: key)
    }

    private static func storageKey(_ room: PairedChats.Room) -> String {
        "group-membership-v1|\(room.ownerUsername)|\(room.topic)"
    }

    private static func save(_ state: State, room: PairedChats.Room) throws {
        try TestDeviceIdentity.savePrivateValue(JSONEncoder().encode(state), account: storageKey(room))
    }
}
