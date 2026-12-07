public enum Transport: String, CaseIterable, Hashable, Sendable {
    case server, lan, peerWiFi, bluetooth
}

public enum RoutingMode: Sendable {
    case automatic, serverOnly, nearbyOnly
}

/// A pure policy filter. Availability is supplied by adapters; no delivery is implied.
public struct RoutingPolicy: Sendable {
    public var mode: RoutingMode
    public var enabledNearby: Set<Transport>

    public init(mode: RoutingMode = .automatic,
                enabledNearby: Set<Transport> = [.lan, .peerWiFi, .bluetooth]) {
        self.mode = mode
        self.enabledNearby = enabledNearby.subtracting([.server])
    }

    public func permitted(available: Set<Transport>) -> Set<Transport> {
        switch mode {
        case .serverOnly:
            return available.intersection([.server])
        case .nearbyOnly:
            return available.intersection(enabledNearby)
        case .automatic:
            return available.intersection(enabledNearby.union([.server]))
        }
    }
}
