import Foundation

/// Identity must come from authenticated, decrypted context in a future adapter.
/// This model does not authenticate inputs.
public struct LogicalMessageID: Hashable, Codable, Sendable {
    public let groupID: UUID
    public let senderDeviceID: UUID
    public let messageID: UUID

    public init(groupID: UUID, senderDeviceID: UUID, messageID: UUID) {
        self.groupID = groupID
        self.senderDeviceID = senderDeviceID
        self.messageID = messageID
    }
}

/// In-memory reconciliation harness only. Production requires transactional persistence.
public struct DeliveryLedger: Sendable {
    private var receipts: [LogicalMessageID: Set<Transport>] = [:]
    public init() {}

    /// Returns true once per logical message, while retaining every observed path.
    @discardableResult
    public mutating func record(_ id: LogicalMessageID, via transport: Transport) -> Bool {
        let isNew = receipts[id] == nil
        receipts[id, default: []].insert(transport)
        return isNew
    }

    public func paths(for id: LogicalMessageID) -> Set<Transport> {
        receipts[id] ?? []
    }

    public var logicalMessageCount: Int { receipts.count }
}
