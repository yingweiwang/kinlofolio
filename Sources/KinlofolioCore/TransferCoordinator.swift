import Foundation

/// Opaque bytes supplied by the encryption layer. Construction does not prove encryption.
/// Use synthetic bytes only until a reviewed encryption adapter exists.
public struct OutboundEnvelope: Equatable, Sendable {
    public let id: LogicalMessageID
    public let bytes: Data
    public init(id: LogicalMessageID, bytes: Data) {
        self.id = id
        self.bytes = bytes
    }
}

public protocol EnvelopeTransport: Sendable {
    var kind: Transport { get }
    /// Success means the adapter accepted the envelope, not recipient delivery or backup.
    func submit(_ envelope: OutboundEnvelope) async throws
}

public enum TransferOutcome: Equatable, Sendable {
    case blocked
    case accepted(Transport)
    case failed(Set<Transport>)
}

/// Sequential routing harness. The caller retains the envelope until a durable receipt.
/// Availability is a snapshot; every retry must call submit with the current policy.
public struct TransferCoordinator: Sendable {
    public init() {}

    public func submit(
        _ envelope: OutboundEnvelope,
        policy: RoutingPolicy,
        available: Set<Transport>,
        adapters: [any EnvelopeTransport]
    ) async -> TransferOutcome {
        let permitted = policy.permitted(available: available)
        // Prefer LAN for nearby delivery, then peer Wi-Fi, server and finally BLE.
        let priority: [Transport] = [.lan, .peerWiFi, .server, .bluetooth]
        var attempted: Set<Transport> = []
        for kind in priority where permitted.contains(kind) {
            guard let adapter = adapters.first(where: { $0.kind == kind }) else { continue }
            // Do not fall through to another route after cancellation.
            if Task.isCancelled { return attempted.isEmpty ? .blocked : .failed(attempted) }
            attempted.insert(kind)
            do {
                try await adapter.submit(envelope)
                return .accepted(kind)
            } catch {
                if Task.isCancelled { return .failed(attempted) }
            }
        }
        return attempted.isEmpty ? .blocked : .failed(attempted)
    }
}
