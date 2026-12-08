import CoreGraphics
import CryptoKit
import ImageIO
import UniformTypeIdentifiers
import Foundation
import XCTest
@testable import KinlofolioCore

final class PairedChatCryptoTests: XCTestCase {
    func testOnlyPairedKeysCanOpenTheMessage() throws {
        let sender = Curve25519.KeyAgreement.PrivateKey()
        let recipient = Curve25519.KeyAgreement.PrivateKey()
        let stranger = Curve25519.KeyAgreement.PrivateKey()
        let writer = PairedChatCrypto(local: sender, peer: recipient.publicKey, topic: "grpPrivate")
        let reader = PairedChatCrypto(local: recipient, peer: sender.publicKey, topic: "grpPrivate")
        let outsider = PairedChatCrypto(local: stranger, peer: sender.publicKey, topic: "grpPrivate")
        let message = "A short private message 🌊"
        let id = UUID()
        let sealed = try writer.seal(message, id: id)

        XCTAssertFalse(String(decoding: sealed, as: UTF8.self).contains(message))
        XCTAssertEqual(try reader.open(sealed), .init(id: id, text: message, outgoing: false))
        XCTAssertEqual(try writer.open(sealed), .init(id: id, text: message, outgoing: true))
        XCTAssertNil(try outsider.open(sealed))
    }

    func testCiphertextCannotMoveToAnotherTopicOrMessageID() throws {
        let sender = Curve25519.KeyAgreement.PrivateKey()
        let recipient = Curve25519.KeyAgreement.PrivateKey()
        let writer = PairedChatCrypto(local: sender, peer: recipient.publicKey, topic: "grpPrivate")
        let reader = PairedChatCrypto(local: recipient, peer: sender.publicKey, topic: "grpPrivate")
        let wrongTopic = PairedChatCrypto(local: recipient, peer: sender.publicKey, topic: "grpDifferent")
        let sealed = try writer.seal("Bound to its relay context", id: UUID())
        let envelope = try JSONDecoder().decode(PairedChatCrypto.Envelope.self, from: sealed)
        let changed = PairedChatCrypto.Envelope(version: 1, id: UUID(), sender: envelope.sender,
                                                boxes: envelope.boxes)

        XCTAssertThrowsError(try wrongTopic.open(sealed))
        XCTAssertThrowsError(try reader.open(JSONEncoder().encode(changed)))
    }

    func testInvitationIsAuthenticatedAndDoesNotAppearAsChatText() throws {
        let sender = Curve25519.KeyAgreement.PrivateKey()
        let recipient = Curve25519.KeyAgreement.PrivateKey()
        let stranger = Curve25519.KeyAgreement.PrivateKey()
        let writer = PairedChatCrypto(local: sender, peer: recipient.publicKey, topic: "grpVerified")
        let reader = PairedChatCrypto(local: recipient, peer: sender.publicKey, topic: "grpVerified")
        let outsider = PairedChatCrypto(local: stranger, peer: sender.publicKey, topic: "grpVerified")
        let otherTopic = PairedChatCrypto(local: recipient, peer: sender.publicKey, topic: "grpOther")
        let invitation = ChatQRCode(user: "usrSender", key: sender.publicKey.rawRepresentation.base64EncodedString(),
            topic: "grpFirstChat", title: "First Chat", recipient: "usrRecipient",
            recipientKey: recipient.publicKey.rawRepresentation.base64EncodedString(),
            authority: Data(repeating: 1, count: 32), rosterDigest: Data(repeating: 2, count: 32), inviterName: "Alex")
        let sealed = try writer.sealInvitation(invitation)

        XCTAssertFalse(String(decoding: sealed, as: UTF8.self).contains("First Chat"))
        XCTAssertEqual(try reader.openInvitation(sealed), invitation)
        XCTAssertEqual(try reader.openInvitation(sealed)?.acceptedChatName, "Alex")
        XCTAssertNil(try reader.open(sealed))
        XCTAssertNil(try writer.openInvitation(sealed))
        XCTAssertNil(try outsider.openInvitation(sealed))
        XCTAssertThrowsError(try otherTopic.openInvitation(sealed))
        XCTAssertNil(try reader.openInvitation(writer.seal(invitation.encoded(), id: UUID())))
    }

    func testReadReceiptRequiresThePeerAndTheSameConversation() throws {
        let first = Curve25519.KeyAgreement.PrivateKey()
        let second = Curve25519.KeyAgreement.PrivateKey()
        let writer = PairedChatCrypto(local: first, peer: second.publicKey, topic: "grpPrivate")
        let peer = PairedChatCrypto(local: second, peer: first.publicKey, topic: "grpPrivate")
        let otherTopic = PairedChatCrypto(local: second, peer: first.publicKey, topic: "grpOther")
        let sealed = try writer.sealReadReceipt(through: 27, id: UUID())

        XCTAssertEqual(try peer.openPeerReadReceipt(sealed), 27)
        XCTAssertNil(try writer.openPeerReadReceipt(sealed))
        XCTAssertNil(try peer.open(sealed))
        XCTAssertNil(try peer.openRecall(sealed))
        XCTAssertThrowsError(try otherTopic.openPeerReadReceipt(sealed))
        XCTAssertThrowsError(try writer.sealReadReceipt(through: 0, id: UUID()))
    }

    func testRecallIsBoundToTheAuthenticatedSenderAndConversation() throws {
        let alice = Curve25519.KeyAgreement.PrivateKey()
        let bob = Curve25519.KeyAgreement.PrivateKey()
        let target = UUID()
        let writer = PairedChatCrypto(local: alice, peer: bob.publicKey, topic: "grpPrivate")
        let reader = PairedChatCrypto(local: bob, peer: alice.publicKey, topic: "grpPrivate")
        let otherChat = PairedChatCrypto(local: bob, peer: alice.publicKey, topic: "grpOther")
        let sealed = try writer.sealRecall(for: target, id: UUID())

        XCTAssertNil(try reader.open(sealed))
        XCTAssertEqual(try reader.openRecall(sealed)?.displayID, "\(target.uuidString)|false")
        XCTAssertEqual(try writer.openRecall(sealed)?.displayID, "\(target.uuidString)|true")
        XCTAssertThrowsError(try otherChat.openRecall(sealed))
        let fromBob = try reader.sealRecall(for: target, id: UUID())
        XCTAssertNotEqual(try reader.openRecall(sealed)?.displayID, try reader.openRecall(fromBob)?.displayID)
    }

    func testFirstContactInvitationOpensWithoutAPreviouslySavedPeerKey() throws {
        let sender = Curve25519.KeyAgreement.PrivateKey()
        let recipient = Curve25519.KeyAgreement.PrivateKey()
        let stranger = Curve25519.KeyAgreement.PrivateKey()
        let topic = "grpNewChat"
        let invitation = ChatQRCode(user: "usrSender", key: sender.publicKey.rawRepresentation.base64EncodedString(),
            topic: topic, title: "Private chat", recipient: "usrRecipient",
            recipientKey: recipient.publicKey.rawRepresentation.base64EncodedString(), inviterName: "Alex")
        let writer = PairedChatCrypto(local: sender, peer: recipient.publicKey, topic: topic)
        let sealed = try writer.sealContactInvitation(invitation)

        XCTAssertFalse(String(decoding: sealed, as: UTF8.self).contains("Alex"))
        XCTAssertEqual(try PairedChatCrypto.openContactInvitation(sealed, local: recipient, topic: topic,
                                                                  relaySender: "usrSender"), invitation)
        XCTAssertNil(try PairedChatCrypto.openContactInvitation(sealed, local: recipient, topic: topic,
                                                                relaySender: "usrOther"))
        XCTAssertThrowsError(try PairedChatCrypto.openContactInvitation(sealed, local: recipient,
                                                                        topic: "grpOther", relaySender: "usrSender"))
        XCTAssertNil(try PairedChatCrypto.openContactInvitation(sealed, local: stranger, topic: topic,
                                                                relaySender: "usrSender"))
        XCTAssertNil(try writer.open(sealed))
    }

    func testEncryptedPhotoFitsRelayAndCanOnlyOpenInItsChat() throws {
        let writerKey = Curve25519.KeyAgreement.PrivateKey()
        let readerKey = Curve25519.KeyAgreement.PrivateKey()
        let writer = PairedChatCrypto(local: writerKey, peer: readerKey.publicKey, topic: "grpPhotos")
        let reader = PairedChatCrypto(local: readerKey, peer: writerKey.publicKey, topic: "grpPhotos")
        let unrelated = PairedChatCrypto(local: readerKey, peer: writerKey.publicKey, topic: "grpOtherChat")
        let context = try XCTUnwrap(CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8,
            bytesPerRow: 32, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(red: 0.2, green: 0.5, blue: 0.8, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        let bytes = NSMutableData()
        let encoder = try XCTUnwrap(CGImageDestinationCreateWithData(bytes, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(encoder, try XCTUnwrap(context.makeImage()), nil)
        XCTAssertTrue(CGImageDestinationFinalize(encoder))
        let photo = bytes as Data
        let id = UUID()
        let encrypted = try writer.sealPhoto(photo, id: id)
        XCTAssertNoThrow(try TinodeEnvelopeCodec().publish(ciphertext: encrypted, topic: "grpPhotos"))
        XCTAssertEqual(try reader.open(encrypted), .init(id: id, text: "", outgoing: false, photo: photo))
        XCTAssertThrowsError(try unrelated.open(encrypted))
        XCTAssertThrowsError(try writer.sealPhoto(Data("plain text".utf8), id: id))
    }

}
