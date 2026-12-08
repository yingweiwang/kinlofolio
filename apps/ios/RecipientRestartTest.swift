import CryptoKit
import Foundation

/// An offline fixed-message proof using authenticated HPKE and manually pinned device keys.
@MainActor
enum RecipientRestartTest {
    enum Outcome {
        case sent, accepted, alreadyAccepted
    }

    enum Failure: LocalizedError {
        case noAuthenticatedMessage

        var errorDescription: String? {
            "No authenticated restart message was found for this run code. Use a fresh private test topic."
        }
    }

    private struct Frame: Codable {
        let version: Int
        let run: UUID
        let encapsulatedKey: Data
        let ciphertext: Data
    }

    private static let payload = Data("Kinlofolio recipient restart test v1".utf8)
    private static let cipher: HPKE.Ciphersuite = .Curve25519_SHA256_ChachaPoly

    static func run(
        relay: TinodeRelaySession, topic: String, runID: UUID, role: EncryptedRelayTest.Role
    ) async throws -> Outcome {
        let identity = try TestDeviceIdentity.loadOrCreate()
        guard let peer = try identity.loadPeer() else { throw EncryptedRelayTest.Failure.peerNotPaired }
        let directory = URL.applicationSupportDirectory.appending(path: "KinlofolioRestartReceipts")
        return try await exchange(relay: relay, topic: topic, runID: runID, role: role,
                                  localKey: identity.privateKey, peer: peer.key, receiptDirectory: directory)
    }

    static func exchange(
        relay: TinodeRelaySession, topic: String, runID: UUID, role: EncryptedRelayTest.Role,
        localKey: Curve25519.KeyAgreement.PrivateKey, peer: Curve25519.KeyAgreement.PublicKey,
        receiptDirectory: URL
    ) async throws -> Outcome {
        let info = Data("kinlofolio/hpke-recipient-test/v1|\(topic)|\(runID.uuidString)".utf8)
        switch role {
        case .send:
            var sender = try HPKE.Sender(recipientKey: peer, ciphersuite: cipher, info: info,
                                         authenticatedBy: localKey)
            let frame = Frame(version: 1, run: runID, encapsulatedKey: sender.encapsulatedKey,
                              ciphertext: try sender.seal(payload))
            try await relay.publish(ciphertext: JSONEncoder().encode(frame), to: topic)
            return .sent
        case .receive:
            // The digest scopes the durable receipt to this exact run and direction.
            var receiptScope = info
            receiptScope.append(peer.rawRepresentation)
            receiptScope.append(localKey.publicKey.rawRepresentation)
            let name = SHA256.hash(data: receiptScope).map { String(format: "%02x", $0) }.joined()
            let receipt = receiptDirectory.appending(path: name)
            if try hasReceipt(at: receipt) { return .alreadyAccepted }

            let deliveries = try await relay.history(after: 0, through: 16)
            for delivery in deliveries {
                guard let frame = try? JSONDecoder().decode(Frame.self, from: delivery.ciphertext),
                      frame.version == 1, frame.run == runID,
                      frame.encapsulatedKey.count == 32,
                      frame.ciphertext.count == payload.count + 16
                else { continue }
                guard var recipient = try? HPKE.Recipient(privateKey: localKey, ciphersuite: cipher,
                    info: info, encapsulatedKey: frame.encapsulatedKey, authenticatedBy: peer),
                    let plaintext = try? recipient.open(frame.ciphertext), plaintext == payload
                else { continue }
                try Task.checkCancellation()
                return try recordReceipt(at: receipt) ? .accepted : .alreadyAccepted
            }
            throw Failure.noAuthenticatedMessage
        }
    }

    private static func hasReceipt(at url: URL) throws -> Bool {
        do {
            _ = try FileManager.default.attributesOfItem(atPath: url.path)
            return true
        } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
            return false
        }
    }

    private static func recordReceipt(at url: URL) throws -> Bool {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        // The empty file is the receipt. Exclusive creation prevents two acceptances.
        #if os(iOS)
        let options: Data.WritingOptions = [.withoutOverwriting, .completeFileProtection]
        #else
        let options: Data.WritingOptions = .withoutOverwriting
        #endif
        do {
            try Data().write(to: url, options: options)
            return true
        } catch let error as CocoaError where error.code == .fileWriteFileExists {
            return false
        }
    }
}
