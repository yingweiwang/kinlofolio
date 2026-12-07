import XCTest
import Foundation
import CryptoKit
@testable import BitChatNoiseExperiment

private struct Vector: Decodable {
    let init_prologue: String
    let init_static: String
    let init_ephemeral: String
    let resp_static: String
    let resp_ephemeral: String
    let handshake_hash: String?
    let messages: [Message]
    struct Message: Decodable { let payload: String; let ciphertext: String }
}

private func hex(_ value: String) throws -> Data {
    enum Invalid: Error { case hex }
    guard value.count % 2 == 0 else { throw Invalid.hex }
    var result = Data()
    var index = value.startIndex
    while index < value.endIndex {
        let end = value.index(index, offsetBy: 2)
        guard let byte = UInt8(value[index..<end], radix: 16) else { throw Invalid.hex }
        result.append(byte)
        index = end
    }
    return result
}

final class NoiseTests: XCTestCase {
    func testPinnedUpstreamVectors() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "NoiseTestVectors", withExtension: "json"))
        let vectors = try JSONDecoder().decode([Vector].self, from: Data(contentsOf: url))
        XCTAssertEqual(vectors.count, 2)
        for vector in vectors {
            let initiator = NoiseHandshakeState(role: .initiator, pattern: .XX,
                keychain: ScratchMemoryClearer(),
                localStaticKey: try .init(rawRepresentation: hex(vector.init_static)),
                prologue: try hex(vector.init_prologue),
                predeterminedEphemeralKey: try .init(rawRepresentation: hex(vector.init_ephemeral)))
            let responder = NoiseHandshakeState(role: .responder, pattern: .XX,
                keychain: ScratchMemoryClearer(),
                localStaticKey: try .init(rawRepresentation: hex(vector.resp_static)),
                prologue: try hex(vector.init_prologue),
                predeterminedEphemeralKey: try .init(rawRepresentation: hex(vector.resp_ephemeral)))
            for i in 0..<3 {
                let sender = i % 2 == 0 ? initiator : responder
                let receiver = i % 2 == 0 ? responder : initiator
                let payload = try hex(vector.messages[i].payload)
                let encoded = try sender.writeMessage(payload: payload)
                XCTAssertEqual(encoded, try hex(vector.messages[i].ciphertext))
                XCTAssertEqual(try receiver.readMessage(encoded), payload)
            }
            let a = try initiator.getTransportCiphers(useExtractedNonce: false)
            let b = try responder.getTransportCiphers(useExtractedNonce: false)
            XCTAssertEqual(a.handshakeHash, b.handshakeHash)
            if let expected = vector.handshake_hash {
                XCTAssertEqual(a.handshakeHash, try hex(expected))
            }
            for i in 3..<vector.messages.count {
                let send = i % 2 == 0 ? a.send : b.send
                let receive = i % 2 == 0 ? b.receive : a.receive
                let payload = try hex(vector.messages[i].payload)
                let encrypted = try send.encrypt(plaintext: payload)
                XCTAssertEqual(encrypted, try hex(vector.messages[i].ciphertext))
                XCTAssertEqual(try receive.decrypt(ciphertext: encrypted), payload)
            }
        }
    }

    func testTamperAndReplayRejectedWithoutConsumingValidPacket() throws {
        let key = SymmetricKey(size: .bits256)
        let sender = NoiseCipherState(key: key, useExtractedNonce: true)
        let receiver = NoiseCipherState(key: key, useExtractedNonce: true)
        let original = Data("synthetic fixture".utf8)
        let encoded = try sender.encrypt(plaintext: original)
        var tampered = encoded
        tampered[tampered.count - 1] ^= 1
        XCTAssertThrowsError(try receiver.decrypt(ciphertext: tampered))
        XCTAssertEqual(try receiver.decrypt(ciphertext: encoded), original)
        XCTAssertThrowsError(try receiver.decrypt(ciphertext: encoded))
    }

    func testOutOfOrderPacketsRemainReadableOnce() throws {
        let key = SymmetricKey(size: .bits256)
        let sender = NoiseCipherState(key: key, useExtractedNonce: true)
        let receiver = NoiseCipherState(key: key, useExtractedNonce: true)
        let first = try sender.encrypt(plaintext: Data([1]))
        let second = try sender.encrypt(plaintext: Data([2]))
        XCTAssertEqual(try receiver.decrypt(ciphertext: second), Data([2]))
        XCTAssertEqual(try receiver.decrypt(ciphertext: first), Data([1]))
        XCTAssertThrowsError(try receiver.decrypt(ciphertext: first))
    }
}
