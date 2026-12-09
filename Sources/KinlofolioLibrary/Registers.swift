import Foundation

public enum LivenessValue: String, Codable, Equatable, Sendable {
    case alive, deleted
}

/// Multi-value register. A write drops stamps it observed and older stamps from the same device.
/// Values from other devices stay until a later write observes them, so conflicts remain visible.
public struct MVRegister<Value: Equatable & Sendable>: Equatable, Sendable {
    public struct Entry: Equatable, Sendable {
        public var stamp: ClockStamp
        public var value: Value
        public init(stamp: ClockStamp, value: Value) {
            self.stamp = stamp
            self.value = value
        }
    }

    public private(set) var entries: [Entry]

    public init(entries: [Entry] = []) {
        self.entries = entries
    }

    public mutating func write(value: Value, stamp: ClockStamp, observed: [ClockStamp]) {
        let seen = Set(observed)
        entries.removeAll { seen.contains($0.stamp) }
        entries.removeAll { existing in
            guard let order = existing.stamp.sameDeviceOrder(against: stamp) else { return false }
            return order != .orderedDescending
        }
        if entries.contains(where: { existing in
            guard let order = stamp.sameDeviceOrder(against: existing.stamp) else { return false }
            return order == .orderedAscending
        }) {
            return
        }
        entries.append(Entry(stamp: stamp, value: value))
        entries.sort { $0.stamp < $1.stamp }
    }

    public var preferred: Entry? {
        entries.max { $0.stamp < $1.stamp }
    }

    public var hasConflict: Bool { entries.count > 1 }
}

public extension MVRegister where Value == LivenessValue {
    var deletionConflict: Bool {
        let values = Set(entries.map(\.value))
        return values.contains(.alive) && values.contains(.deleted)
    }

    /// An edit that is concurrent with a delete keeps the item visible.
    var isVisible: Bool {
        entries.contains { $0.value == .alive } || entries.isEmpty
    }
}

public struct NormalizedRect: Codable, Equatable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

/// Observed-remove set. Removing a tag records that add-id, so a re-add uses a new id.
/// Applying the remove before the add does not resurrect the add.
public struct ORSet: Equatable, Sendable {
    public struct Add: Equatable, Sendable {
        public var element: UUID
        public var tag: UUID
        public var removed: Bool
        public var region: NormalizedRect?

        public init(element: UUID, tag: UUID, removed: Bool, region: NormalizedRect? = nil) {
            self.element = element
            self.tag = tag
            self.removed = removed
            self.region = region
        }
    }

    public private(set) var adds: [Add]

    public init(adds: [Add] = []) { self.adds = adds }

    public mutating func add(element: UUID, tag: UUID, region: NormalizedRect? = nil) {
        if let index = adds.firstIndex(where: { $0.tag == tag }) {
            if adds[index].region == nil { adds[index].region = region }
            return
        }
        adds.append(Add(element: element, tag: tag, removed: false, region: region))
    }

    public mutating func remove(element: UUID, observedTags: [UUID]) {
        for tag in observedTags {
            if let index = adds.firstIndex(where: { $0.tag == tag }) {
                adds[index].removed = true
            } else {
                adds.append(Add(element: element, tag: tag, removed: true))
            }
        }
    }

    public func contains(_ element: UUID) -> Bool {
        adds.contains { $0.element == element && !$0.removed }
    }

    public var members: Set<UUID> {
        Set(adds.filter { !$0.removed }.map(\.element))
    }

    public func liveTags(for element: UUID) -> [UUID] {
        adds.filter { $0.element == element && !$0.removed }.map(\.tag)
    }
}
