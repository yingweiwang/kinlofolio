import Foundation

/// A bounded pilot queue for ciphertext that has already been sealed.
/// The caller owns encryption, logical identity and recipient delivery tracking.
public struct RelayOutbox: Sendable {
    public enum Failure: Error {
        case full, conflictingMessage, unreadableQueue, unsupportedVersion
    }

    public struct Entry: Codable, Equatable, Sendable {
        public let id: LogicalMessageID
        public let topic: String
        public let ciphertext: Data

        public init(id: LogicalMessageID, topic: String, ciphertext: Data) {
            self.id = id
            self.topic = topic
            self.ciphertext = ciphertext
        }
    }

    private struct Queue: Codable {
        var version: Int = 1
        var entries: [Entry] = []
    }

    private let directory: URL
    private var queueURL: URL { directory.appendingPathComponent("sealed-relay-outbox.json") }
    private static let maximumEntries = 32
    private static let maximumFileBytes = 10 * 1024 * 1024

    /// Use a private app directory such as Application Support.
    public init(directory: URL) {
        self.directory = directory
    }

    /// Duplicate enqueue of the exact same sealed message is idempotent.
    public func enqueue(_ entry: Entry) throws {
        try enqueue([entry])
    }

    /// Store all encrypted copies of a group message in one atomic write.
    public func enqueue(_ entries: [Entry]) throws {
        for entry in entries {
            _ = try TinodeEnvelopeCodec().publish(ciphertext: entry.ciphertext, topic: entry.topic)
        }
        try withLock {
            var queue = try load()
            for entry in entries {
                if let existing = queue.entries.first(where: { $0.id == entry.id }) {
                    guard existing == entry else { throw Failure.conflictingMessage }
                } else {
                    guard queue.entries.count < Self.maximumEntries else { throw Failure.full }
                    queue.entries.append(entry)
                }
            }
            try save(queue)
        }
    }

    public func nextPending() throws -> Entry? {
        try withLock { try load().entries.first }
    }

    /// Remove an entry only after the relay acknowledges its published ciphertext.
    /// A crash before removal may replay that same ciphertext after restart.
    public func recordRelayAcceptance(of id: LogicalMessageID) throws {
        try remove(id)
    }

    /// Explicit cancellation by the user, independent of relay delivery.
    public func discard(_ id: LogicalMessageID) throws {
        try remove(id)
    }

    public func discardAll() throws {
        try withLock {
            do { try FileManager.default.removeItem(at: queueURL) }
            catch let error as CocoaError where error.code == .fileNoSuchFile ||
                error.code == .fileReadNoSuchFile {}
        }
    }

    private func remove(_ id: LogicalMessageID) throws {
        try withLock {
            var queue = try load()
            guard let index = queue.entries.firstIndex(where: { $0.id == id }) else { return }
            queue.entries.remove(at: index)
            try save(queue)
        }
    }

    private func load() throws -> Queue {
        let data: Data
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: queueURL.path)
            guard let size = attributes[.size] as? NSNumber, size.intValue <= Self.maximumFileBytes
            else { throw Failure.unreadableQueue }
            data = try Data(contentsOf: queueURL)
        } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
            return Queue()
        }

        guard let queue = try? JSONDecoder().decode(Queue.self, from: data),
              queue.entries.count <= Self.maximumEntries,
              Set(queue.entries.map(\.id)).count == queue.entries.count
        else { throw Failure.unreadableQueue }
        guard queue.version == 1 else { throw Failure.unsupportedVersion }
        return queue
    }

    private func save(_ queue: Queue) throws {
        let data = try JSONEncoder().encode(queue)
        #if os(iOS)
        try data.write(to: queueURL, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: queueURL, options: .atomic)
        #endif
    }

    private func withLock<Result>(_ operation: () throws -> Result) throws -> Result {
        try PilotFileLock.withLock(in: directory, filename: "sealed-relay-outbox.lock", operation)
    }
}
