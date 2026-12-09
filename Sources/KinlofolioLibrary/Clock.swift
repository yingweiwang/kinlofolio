import Foundation

/// Hybrid logical clock stamp. `deviceID` is only a total-order tie break.
/// Causality uses the stamps a writer observed, not the wall time of another device.
public struct ClockStamp: Codable, Equatable, Hashable, Sendable, Comparable {
    public var wallMicros: Int64
    public var logical: Int32
    public var deviceID: UUID

    public init(wallMicros: Int64, logical: Int32, deviceID: UUID) {
        self.wallMicros = wallMicros
        self.logical = logical
        self.deviceID = deviceID
    }

    public static func < (lhs: ClockStamp, rhs: ClockStamp) -> Bool {
        if lhs.wallMicros != rhs.wallMicros { return lhs.wallMicros < rhs.wallMicros }
        if lhs.logical != rhs.logical { return lhs.logical < rhs.logical }
        return lhs.deviceID.storageString < rhs.deviceID.storageString
    }

    /// Order on one device, or nil when the stamps come from different devices.
    public func sameDeviceOrder(against other: ClockStamp) -> ComparisonResult? {
        guard deviceID == other.deviceID else { return nil }
        if wallMicros == other.wallMicros && logical == other.logical { return .orderedSame }
        if wallMicros < other.wallMicros || (wallMicros == other.wallMicros && logical < other.logical) {
            return .orderedAscending
        }
        return .orderedDescending
    }
}

public struct LibraryError: Error, Equatable, CustomStringConvertible {
    public var message: String
    public init(_ message: String) { self.message = message }
    public var description: String { message }
}

public enum HybridClock {
    public static let defaultMaxSkewMicros: Int64 = 24 * CivilCalendar.microsPerHour

    public static func tick(now: Int64, last: ClockStamp?, deviceID: UUID) -> ClockStamp {
        let wall = max(now, last?.wallMicros ?? now)
        let logical: Int32
        if let last, wall == last.wallMicros {
            logical = last.logical &+ 1
        } else {
            logical = 0
        }
        return ClockStamp(wallMicros: wall, logical: logical, deviceID: deviceID)
    }

    /// Merge a remote stamp. Rejects clocks more than `maxSkewMicros` ahead of `now`.
    /// Sync delivery is not implemented; callers can use this when it is.
    public static func receive(remote: ClockStamp, now: Int64, last: ClockStamp?, localDeviceID: UUID,
                                maxSkewMicros: Int64 = defaultMaxSkewMicros) throws -> ClockStamp {
        if remote.wallMicros > now + maxSkewMicros {
            throw LibraryError("remote clock is too far in the future")
        }
        let wall = max(now, max(remote.wallMicros, last?.wallMicros ?? 0))
        var logical: Int32 = 0
        if wall == remote.wallMicros { logical = max(logical, remote.logical) }
        if let last, wall == last.wallMicros { logical = max(logical, last.logical) }
        let touchedRemote = wall == remote.wallMicros
        let touchedLocal = last.map { wall == $0.wallMicros } ?? false
        if touchedRemote || touchedLocal {
            logical = logical &+ 1
        }
        return ClockStamp(wallMicros: wall, logical: logical, deviceID: localDeviceID)
    }
}

public enum TombstoneRetention {
    public static let days = 30

    public static func purgeAfter(deletedAtMicros: Int64) -> Int64 {
        deletedAtMicros + Int64(days) * CivilCalendar.microsPerDay
    }
}
