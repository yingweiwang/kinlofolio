import CryptoKit
import Foundation
import XCTest
@testable import KinlofolioCore

final class SignedDeviceRosterTests: XCTestCase {
    func testRejectsSubstitutionRollbackAndConflictingRevision() throws {
        let fixture = Fixture()
        let first = try fixture.sign(revision: 1, devices: fixture.allDevices)
        let verified = try fixture.verify(first)
        let second = try fixture.sign(revision: 2, devices: [fixture.sender, fixture.remaining])
        let updated = try fixture.verify(second, after: verified)
        XCTAssertEqual(try fixture.verify(second, after: updated).revision, 2)
        XCTAssertNil(updated.device(fixture.removed.deviceID))

        XCTAssertThrowsError(try fixture.verify(first, after: updated)) {
            XCTAssertEqual($0 as? SignedDeviceRoster.Failure, .rollback)
        }
        let conflicting = try fixture.sign(revision: 2, devices: fixture.allDevices)
        XCTAssertThrowsError(try fixture.verify(conflicting, after: updated)) {
            XCTAssertEqual($0 as? SignedDeviceRoster.Failure, .conflictingRevision)
        }
        let attack = SignedDeviceRoster.SignedSnapshot(payload: conflicting.payload, signature: second.signature)
        XCTAssertThrowsError(try fixture.verify(attack, after: updated)) {
            XCTAssertEqual($0 as? SignedDeviceRoster.Failure, .invalidSignature)
        }
        XCTAssertThrowsError(try SignedDeviceRoster.verify(second, groupID: UUID(),
                                                            authority: fixture.authority.publicKey)) {
            XCTAssertEqual($0 as? SignedDeviceRoster.Failure, .wrongGroup)
        }
    }

    func testRemovedDeviceCannotDecryptFutureEnvelope() throws {
        let fixture = Fixture()
        let original = try fixture.verify(fixture.sign(revision: 1, devices: fixture.allDevices))
        let updated = try fixture.verify(fixture.sign(revision: 2, devices: [fixture.sender, fixture.remaining]),
                                         after: original)
        let payload = Data("Synthetic revocation test".utf8)
        let message = UUID()
        let archived = try RosterEncryptedPilot.seal(payload, messageID: message,
            senderDeviceID: fixture.sender.deviceID, recipientDeviceID: fixture.removed.deviceID,
            using: fixture.senderKey, roster: original)
        XCTAssertEqual(try RosterEncryptedPilot.open(archived, localDeviceID: fixture.removed.deviceID,
                                                     using: fixture.removedKey, roster: original), payload)

        XCTAssertThrowsError(try RosterEncryptedPilot.seal(payload, messageID: message,
            senderDeviceID: fixture.sender.deviceID, recipientDeviceID: fixture.removed.deviceID,
            using: fixture.senderKey, roster: updated)) {
            XCTAssertEqual($0 as? RosterEncryptedPilot.Failure, .recipientNotApproved)
        }
        let future = try RosterEncryptedPilot.seal(payload, messageID: message,
            senderDeviceID: fixture.sender.deviceID, recipientDeviceID: fixture.remaining.deviceID,
            using: fixture.senderKey, roster: updated)
        XCTAssertEqual(try RosterEncryptedPilot.open(future, localDeviceID: fixture.remaining.deviceID,
                                                     using: fixture.remainingKey, roster: updated), payload)
        XCTAssertThrowsError(try RosterEncryptedPilot.open(future, localDeviceID: fixture.remaining.deviceID,
                                                           using: fixture.removedKey, roster: updated)) {
            XCTAssertEqual($0 as? RosterEncryptedPilot.Failure, .recipientNotApproved)
        }
        XCTAssertThrowsError(try RosterEncryptedPilot.open(future, localDeviceID: fixture.remaining.deviceID,
                                                           using: fixture.remainingKey, roster: original)) {
            XCTAssertEqual($0 as? RosterEncryptedPilot.Failure, .wrongRoster)
        }
        let rebound = RosterEncryptedPilot.Envelope(messageID: UUID(), senderDeviceID: future.senderDeviceID,
            recipientDeviceID: future.recipientDeviceID, revision: future.revision, rosterDigest: future.rosterDigest,
            encapsulatedKey: future.encapsulatedKey, ciphertext: future.ciphertext)
        XCTAssertThrowsError(try RosterEncryptedPilot.open(rebound, localDeviceID: fixture.remaining.deviceID,
                                                           using: fixture.remainingKey, roster: updated))
    }

    func testEnrollmentChecksPossessionAndConsumesInvitation() throws {
        let fixture = Fixture()
        let challengeKey = Curve25519.KeyAgreement.PrivateKey()
        var pending = try DeviceEnrollmentChallenge.begin(groupID: fixture.groupID,
            device: fixture.remaining, using: challengeKey)
        let invitation = pending.invitation
        XCTAssertThrowsError(try DeviceEnrollmentChallenge.respond(to: invitation,
            expectedGroupID: fixture.groupID, expectedAccountID: fixture.remaining.accountID,
            expectedDeviceID: fixture.remaining.deviceID, pinnedChallengeKey: challengeKey.publicKey,
            using: fixture.removedKey)) {
            XCTAssertEqual($0 as? DeviceEnrollmentChallenge.Failure, .invalidDevice)
        }
        XCTAssertThrowsError(try DeviceEnrollmentChallenge.respond(to: invitation,
            expectedGroupID: fixture.groupID, expectedAccountID: fixture.remaining.accountID,
            expectedDeviceID: fixture.remaining.deviceID,
            pinnedChallengeKey: fixture.removedKey.publicKey, using: fixture.remainingKey))
        let proof = try DeviceEnrollmentChallenge.respond(to: invitation,
            expectedGroupID: fixture.groupID, expectedAccountID: fixture.remaining.accountID,
            expectedDeviceID: fixture.remaining.deviceID, pinnedChallengeKey: challengeKey.publicKey,
            using: fixture.remainingKey)
        XCTAssertThrowsError(try pending.approve(response: Data(repeating: 0, count: 32)).device)
        let approved = try pending.approve(response: proof)
        XCTAssertEqual(approved.device, fixture.remaining)
        XCTAssertThrowsError(try pending.approve(response: proof).device) {
            XCTAssertEqual($0 as? DeviceEnrollmentChallenge.Failure, .consumed)
        }
    }

    func testRelaunchedStoreRejectsOlderSignedRoster() throws {
        let fixture = Fixture()
        let dir = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let first = try fixture.sign(revision: 1, devices: fixture.allDevices)
        let second = try fixture.sign(revision: 2, devices: [fixture.sender, fixture.remaining])
        let digest = try fixture.verify(first).digest

        func reopen() -> PinnedRosterStore {
            .init(directory: dir, groupID: fixture.groupID, authority: fixture.authority.publicKey,
                  bootstrapDigest: digest)
        }
        let store = reopen()
        XCTAssertThrowsError(try store.apply(second)) {
            XCTAssertEqual($0 as? PinnedRosterStore.Failure, .wrongBootstrap)
        }
        try store.apply(first)
        try store.apply(second)
        XCTAssertEqual(try reopen().current()?.revision, 2)
        XCTAssertThrowsError(try reopen().apply(first)) {
            XCTAssertEqual($0 as? SignedDeviceRoster.Failure, .rollback)
        }
    }

    private struct Fixture {
        let groupID = UUID()
        let authority = Curve25519.Signing.PrivateKey()
        let senderKey = Curve25519.KeyAgreement.PrivateKey()
        let remainingKey = Curve25519.KeyAgreement.PrivateKey()
        let removedKey = Curve25519.KeyAgreement.PrivateKey()
        let accounts = [UUID(), UUID(), UUID()]
        let deviceIDs = [UUID(), UUID(), UUID()]

        var sender: SignedDeviceRoster.Device { device(0, key: senderKey) }
        var remaining: SignedDeviceRoster.Device { device(1, key: remainingKey) }
        var removed: SignedDeviceRoster.Device { device(2, key: removedKey) }
        var allDevices: [SignedDeviceRoster.Device] { [sender, remaining, removed] }

        func sign(revision: UInt64, devices: [SignedDeviceRoster.Device]) throws -> SignedDeviceRoster.SignedSnapshot {
            try SignedDeviceRoster.sign(groupID: groupID, revision: revision, devices: devices, using: authority)
        }

        func verify(_ snapshot: SignedDeviceRoster.SignedSnapshot, after previous: SignedDeviceRoster.VerifiedSnapshot? = nil)
            throws -> SignedDeviceRoster.VerifiedSnapshot {
            try SignedDeviceRoster.verify(snapshot, groupID: groupID, authority: authority.publicKey, after: previous)
        }

        private func device(_ index: Int, key: Curve25519.KeyAgreement.PrivateKey) -> SignedDeviceRoster.Device {
            .init(accountID: accounts[index], deviceID: deviceIDs[index], encryptionKey: key.publicKey.rawRepresentation)
        }
    }
}
