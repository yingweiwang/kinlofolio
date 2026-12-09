import CryptoKit
import Foundation

/// A single fixed-message proof using the pinned BitChat Noise experiment.
@MainActor
enum EncryptedRelayTest {
    enum Role: String, CaseIterable, Identifiable {
        case send = "Send"
        case receive = "Receive"

        var id: Self { self }
    }

    enum SendMode {
        case sendNow, queueForRestart
    }

    enum Outcome {
        case completed, queued
    }

    enum Failure: LocalizedError {
        case peerNotPaired, wrongPeer, invalidPayload, queueOccupied, noQueuedTest, wrongQueuedTopic

        var errorDescription: String? {
            switch self {
            case .peerNotPaired: "Pin the other device’s public key in Test device pairing first."
            case .wrongPeer: "The relay peer’s key did not match the pinned fingerprint."
            case .invalidPayload: "The peer returned an unexpected test message."
            case .queueOccupied: "Retry or discard the existing queued test first."
            case .noQueuedTest: "There is no encrypted test message to retry."
            case .wrongQueuedTopic: "Enter the invited topic used when this test was queued."
            }
        }
    }

    private struct Frame: Codable {
        let run: UUID
        let step: Int
        let bytes: Data
    }

    private static var outbox: RelayOutbox {
        RelayOutbox(directory: URL.applicationSupportDirectory.appending(path: "KinlofolioTestOutbox"))
    }

    static func queuedTest() throws -> RelayOutbox.Entry? {
        try outbox.nextPending()
    }

    static func discardQueuedTest(_ entry: RelayOutbox.Entry) throws {
        try outbox.discard(entry.id)
    }

    static func retryQueuedTest(relay: TinodeRelaySession, topic: String) async throws {
        try await publishQueuedTest(relay: relay, topic: topic, outbox: outbox)
    }

    @discardableResult
    static func run(
        relay: TinodeRelaySession, topic: String, runID: UUID, role: Role, mode: SendMode = .sendNow
    ) async throws -> Outcome {
        let identity = try TestDeviceIdentity.loadOrCreate()
        guard let peer = try identity.loadPeer() else { throw Failure.peerNotPaired }
        return try await exchange(relay: relay, topic: topic, runID: runID, role: role,
                                  localKey: identity.privateKey, peer: peer, outbox: outbox, mode: mode)
    }

    @discardableResult
    static func exchange(
        relay: TinodeRelaySession, topic: String, runID: UUID, role: Role,
        localKey: Curve25519.KeyAgreement.PrivateKey, peer: TestDeviceIdentity.PublicKey,
        outbox: RelayOutbox, mode: SendMode = .sendNow
    ) async throws -> Outcome {
        if role == .send, try outbox.nextPending() != nil { throw Failure.queueOccupied }
        let prologue = Data("kinlofolio-relay-test-v1|\(topic)|\(runID.uuidString)".utf8)
        let noise = NoiseHandshakeState(
            role: role == .send ? .initiator : .responder,
            pattern: .XX,
            keychain: ScratchMemoryClearer(),
            localStaticKey: localKey,
            prologue: prologue
        )

        func send(_ bytes: Data, step: Int) async throws {
            let frame = Frame(run: runID, step: step, bytes: bytes)
            try await relay.publish(ciphertext: JSONEncoder().encode(frame))
        }

        func receive(step: Int) async throws -> Data {
            let clock = ContinuousClock()
            let deadline = clock.now.advanced(by: .seconds(step == 4 ? 120 : 75))
            while clock.now < deadline {
                let delivery = try await relay.receive(timeout: clock.now.duration(to: deadline))
                if let frame = try? JSONDecoder().decode(Frame.self, from: delivery.ciphertext),
                   frame.run == runID, frame.step == step {
                    return frame.bytes
                }
            }
            throw TinodeRelaySession.Failure.timedOut
        }

        func verifyPeer() throws {
            let actual = noise.getRemoteStaticPublicKey()?.rawRepresentation.base64EncodedString()
            guard actual == peer.encoded else { throw Failure.wrongPeer }
        }

        let message = Data("Kinlofolio synthetic relay test v1".utf8)
        let reply = Data("Kinlofolio synthetic receipt v1".utf8)
        switch role {
        case .send:
            try await send(noise.writeMessage(payload: Data()), step: 1)
            _ = try noise.readMessage(await receive(step: 2))
            try verifyPeer()
            try await send(noise.writeMessage(payload: Data()), step: 3)
            let ciphers = try noise.getTransportCiphers(useExtractedNonce: false)
            let sealed = try ciphers.send.encrypt(plaintext: message)
            let frame = try JSONEncoder().encode(Frame(run: runID, step: 4, bytes: sealed))
            let id = LogicalMessageID(
                groupID: pilotID(for: Data("topic|\(topic)".utf8)),
                senderDeviceID: pilotID(for: localKey.publicKey.rawRepresentation),
                messageID: runID
            )
            try outbox.enqueue(.init(id: id, topic: topic, ciphertext: frame))
            if mode == .queueForRestart { return .queued }
            try await publishQueuedTest(relay: relay, topic: topic, outbox: outbox)
            let received = try ciphers.receive.decrypt(ciphertext: await receive(step: 5))
            guard received == reply else { throw Failure.invalidPayload }
        case .receive:
            _ = try noise.readMessage(await receive(step: 1))
            try await send(noise.writeMessage(payload: Data()), step: 2)
            _ = try noise.readMessage(await receive(step: 3))
            try verifyPeer()
            let ciphers = try noise.getTransportCiphers(useExtractedNonce: false)
            let received = try ciphers.receive.decrypt(ciphertext: await receive(step: 4))
            guard received == message else { throw Failure.invalidPayload }
            try await send(ciphers.send.encrypt(plaintext: reply), step: 5)
        }
        return .completed
    }

    static func publishQueuedTest(relay: TinodeRelaySession, topic: String, outbox: RelayOutbox) async throws {
        guard let entry = try outbox.nextPending() else { throw Failure.noQueuedTest }
        guard entry.topic == topic else { throw Failure.wrongQueuedTopic }
        try await relay.publish(ciphertext: entry.ciphertext, to: entry.topic)
        try outbox.recordRelayAcceptance(of: entry.id)
    }

    private static func pilotID(for data: Data) -> UUID {
        var prefix = Array(SHA256.hash(data: data).prefix(16))
        prefix[6] = (prefix[6] & 0x0F) | 0x80
        prefix[8] = (prefix[8] & 0x3F) | 0x80
        return prefix.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
    }
}
