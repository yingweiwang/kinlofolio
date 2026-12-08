import CryptoKit
import Foundation

/// Persists the last accepted roster so an older relay snapshot stays rejected after relaunch.
public struct PinnedRosterStore: Sendable {
    public enum Failure: Error, Equatable {
        case wrongBootstrap, damagedStore, uninitialized, revisionExhausted, wrongGroup, ineligibleRosterChange
    }

    private let groupID: UUID
    private let authority: Curve25519.Signing.PublicKey
    private let bootstrapDigest: Data
    private let directory: URL
    private var snapshotURL: URL { directory.appendingPathComponent("device-roster.json") }

    /// The owner provides the authority key and the digest of the initial trusted snapshot out of band.
    public init(directory: URL, groupID: UUID, authority: Curve25519.Signing.PublicKey,
                bootstrapDigest: Data) {
        self.directory = directory.appendingPathComponent(groupID.uuidString, isDirectory: true)
        self.groupID = groupID
        self.authority = authority
        self.bootstrapDigest = bootstrapDigest
    }

    public func current() throws -> SignedDeviceRoster.VerifiedSnapshot? {
        try PilotFileLock.withLock(in: directory, filename: "device-roster.lock") {
            try load()
        }
    }

    @discardableResult
    public func apply(_ signed: SignedDeviceRoster.SignedSnapshot) throws -> SignedDeviceRoster.VerifiedSnapshot {
        try PilotFileLock.withLock(in: directory, filename: "device-roster.lock") {
            let previous = try load()
            let verified = try SignedDeviceRoster.verify(signed, groupID: groupID,
                                                           authority: authority, after: previous)
            if let previous {
                if previous.digest == verified.digest { return previous }
            } else if verified.digest != bootstrapDigest {
                throw Failure.wrongBootstrap
            }

            try save(signed)
            return verified
        }
    }

    /// Admissions require a one-use proof issued for this group.
    public func admit(_ approval: consuming DeviceEnrollmentChallenge.ApprovedDevice,
                      using owner: Curve25519.Signing.PrivateKey) throws -> SignedDeviceRoster.SignedSnapshot {
        guard approval.groupID == groupID else { throw Failure.wrongGroup }
        let device = approval.device
        return try advance(using: owner) { devices in
            guard !devices.contains(where: { $0.deviceID == device.deviceID || $0.encryptionKey == device.encryptionKey })
            else { throw Failure.ineligibleRosterChange }
            return devices + [device]
        }
    }

    public func revoke(deviceID: UUID, using owner: Curve25519.Signing.PrivateKey)
        throws -> SignedDeviceRoster.SignedSnapshot {
        try advance(using: owner) { devices in
            guard devices.count > 1, devices.contains(where: { $0.deviceID == deviceID })
            else { throw Failure.ineligibleRosterChange }
            return devices.filter { $0.deviceID != deviceID }
        }
    }

    private func advance(
        using owner: Curve25519.Signing.PrivateKey,
        changes: ([SignedDeviceRoster.Device]) throws -> [SignedDeviceRoster.Device]
    ) throws -> SignedDeviceRoster.SignedSnapshot {
        guard owner.publicKey.rawRepresentation == authority.rawRepresentation
        else { throw SignedDeviceRoster.Failure.wrongAuthority }
        return try PilotFileLock.withLock(in: directory, filename: "device-roster.lock") {
            guard let previous = try load() else { throw Failure.uninitialized }
            guard previous.revision < UInt64.max else { throw Failure.revisionExhausted }
            let revised = try SignedDeviceRoster.sign(groupID: groupID, revision: previous.revision + 1,
                devices: changes(previous.devices), using: owner)
            try save(revised)
            return revised
        }
    }

    private func save(_ signed: SignedDeviceRoster.SignedSnapshot) throws {
        let data = try JSONEncoder().encode(signed)
        #if os(iOS)
        try data.write(to: snapshotURL, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: snapshotURL, options: .atomic)
        #endif
    }

    private func load() throws -> SignedDeviceRoster.VerifiedSnapshot? {
        let attributes: [FileAttributeKey: Any]
        do {
            attributes = try FileManager.default.attributesOfItem(atPath: snapshotURL.path)
        } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
            return nil
        }
        guard let size = attributes[.size] as? NSNumber, (1...24_000).contains(size.intValue)
        else { throw Failure.damagedStore }
        let data = try Data(contentsOf: snapshotURL)
        guard let snapshot = try? JSONDecoder().decode(SignedDeviceRoster.SignedSnapshot.self, from: data)
        else { throw Failure.damagedStore }
        return try SignedDeviceRoster.verify(snapshot, groupID: groupID, authority: authority)
    }
}
