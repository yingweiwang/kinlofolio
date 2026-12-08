import CryptoKit
import Foundation
import XCTest
@testable import KinlofolioCore

final class GroupChatCryptoTests: XCTestCase {
    func testRegularMemberCanSendAnEncryptedSharedNameToEveryMember() throws {
        let owner = Curve25519.Signing.PrivateKey()
        let keys = (0..<3).map { _ in Curve25519.KeyAgreement.PrivateKey() }
        let topic = "grpSharedName"
        let group = GroupChatCrypto.groupID(for: topic)
        let devices = keys.map {
            let bytes = $0.publicKey.rawRepresentation
            return SignedDeviceRoster.Device(accountID: UUID(), deviceID: GroupChatCrypto.deviceID(for: bytes),
                                             encryptionKey: bytes)
        }
        let signed = try SignedDeviceRoster.sign(groupID: group, revision: 1, devices: devices, using: owner)
        let roster = try SignedDeviceRoster.verify(signed, groupID: group, authority: owner.publicKey)
        let name = GroupChatCrypto.SharedName(title: "Family plans", counter: 2, id: UUID())
        let copies = try GroupChatCrypto.seal(room: topic, text: "", sharedName: name, messageID: name.id,
                                              senderDeviceID: devices[1].deviceID, using: keys[1], roster: roster)
        for (key, device) in zip(keys, devices) {
            let copy = try XCTUnwrap(copies.first { $0.recipient == device.deviceID })
            XCTAssertFalse(String(decoding: copy.bytes, as: UTF8.self).contains(name.title))
            guard case let .rename(received) = try GroupChatCrypto.openContent(copy.bytes, room: topic,
                deviceID: device.deviceID, using: key, roster: roster) else { return XCTFail("Missing name") }
            XCTAssertEqual(received, name)
            XCTAssertNil(try GroupChatCrypto.open(copy.bytes, room: topic, deviceID: device.deviceID,
                                                  using: key, roster: roster))
        }
        let earlier = GroupChatCrypto.SharedName(title: "Group 1", counter: 1, id: UUID())
        XCTAssertLessThan(earlier, name)
    }

    func testGroupRecallTargetsOnlyMessagesFromTheAuthenticatedSender() throws {
        let authority = Curve25519.Signing.PrivateKey()
        let keys = (0..<3).map { _ in Curve25519.KeyAgreement.PrivateKey() }
        let topic = "grpRecall"
        let id = GroupChatCrypto.groupID(for: topic)
        let devices = keys.map { key in
            let bytes = key.publicKey.rawRepresentation
            return SignedDeviceRoster.Device(accountID: UUID(), deviceID: GroupChatCrypto.deviceID(for: bytes),
                                             encryptionKey: bytes)
        }
        let signed = try SignedDeviceRoster.sign(groupID: id, revision: 1, devices: devices, using: authority)
        let roster = try SignedDeviceRoster.verify(signed, groupID: id, authority: authority.publicKey)
        let target = UUID()
        let copies = try GroupChatCrypto.seal(room: topic, text: "", recalledMessage: target, messageID: UUID(),
                                              senderDeviceID: devices[1].deviceID, using: keys[1], roster: roster)
        let copy = try XCTUnwrap(copies.first { $0.recipient == devices[2].deviceID })
        guard case let .recall(recall) = try GroupChatCrypto.openContent(copy.bytes, room: topic,
            deviceID: devices[2].deviceID, using: keys[2], roster: roster) else { return XCTFail("Missing recall") }
        XCTAssertEqual(recall.displayID, "\(target.uuidString)|\(devices[1].deviceID.uuidString)")
        XCTAssertNotEqual(recall.displayID, "\(target.uuidString)|\(devices[0].deviceID.uuidString)")
        XCTAssertNil(try GroupChatCrypto.open(copy.bytes, room: topic, deviceID: devices[2].deviceID,
                                              using: keys[2], roster: roster))
    }

    func testJoiningMemberCannotOpenEarlierMessages() throws {
        let owner = Curve25519.Signing.PrivateKey()
        let sender = Curve25519.KeyAgreement.PrivateKey()
        let member = Curve25519.KeyAgreement.PrivateKey()
        let newcomer = Curve25519.KeyAgreement.PrivateKey()
        let topic = "grpFamily"
        let group = GroupChatCrypto.groupID(for: topic)
        func device(_ key: Curve25519.KeyAgreement.PrivateKey) -> SignedDeviceRoster.Device {
            let bytes = key.publicKey.rawRepresentation
            return .init(accountID: UUID(), deviceID: GroupChatCrypto.deviceID(for: bytes), encryptionKey: bytes)
        }
        let a = device(sender)
        let b = device(member)
        let c = device(newcomer)
        let first = try SignedDeviceRoster.sign(groupID: group, revision: 1, devices: [a, b], using: owner)
        let old = try SignedDeviceRoster.verify(first, groupID: group, authority: owner.publicKey)
        let second = try SignedDeviceRoster.sign(groupID: group, revision: 2, devices: [a, b, c], using: owner)
        let updated = try SignedDeviceRoster.verify(second, groupID: group, authority: owner.publicKey, after: old)
        let before = try GroupChatCrypto.seal(room: topic, text: "Before", messageID: UUID(),
            senderDeviceID: a.deviceID, using: sender, roster: old)
        XCTAssertEqual(Set(before.map(\.recipient)), [a.deviceID, b.deviceID])
        for packet in before {
            XCTAssertNil(try GroupChatCrypto.open(packet.bytes, room: topic, deviceID: c.deviceID,
                                                   using: newcomer, roster: old))
            XCTAssertThrowsError(try GroupChatCrypto.open(packet.bytes, room: topic, deviceID: c.deviceID,
                                                          using: newcomer, roster: updated))
        }
        let id = UUID()
        let after = try GroupChatCrypto.seal(room: topic, text: "After", messageID: id,
            senderDeviceID: a.deviceID, using: sender, roster: updated)
        XCTAssertEqual(Set(after.map(\.recipient)), [a.deviceID, b.deviceID, c.deviceID])
        let addressed = try XCTUnwrap(after.first { $0.recipient == c.deviceID })
        let opened = try GroupChatCrypto.open(addressed.bytes, room: topic, deviceID: c.deviceID,
                                              using: newcomer, roster: updated)
        XCTAssertEqual(opened, .init(id: id, text: "After", outgoing: false, senderDeviceID: a.deviceID))
        XCTAssertThrowsError(try GroupChatCrypto.open(addressed.bytes, room: topic, deviceID: c.deviceID,
                                                       using: member, roster: updated))
    }
}
