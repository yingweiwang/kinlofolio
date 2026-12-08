import Foundation
#if canImport(TinodeSDK)
import TinodeSDK
#endif

/// Small exploratory JSON adapter for Tinode's application-defined content.
/// It does not open sockets, authenticate accounts or establish cryptographic trust.
public struct TinodeEnvelopeCodec: Sendable {
    public enum CodecError: Error { case invalidTopic, emptyCiphertext, packetTooLarge, invalidContent }
    private struct Content: Codable {
        let version: Int
        let ciphertext: String
    }
    #if !canImport(TinodeSDK)
    private struct Publish: Encodable {
        let id: String
        let topic: String
        let noecho: Bool
        let content: Content
    }
    #endif
    private struct PublishPacket<Body: Encodable>: Encodable { let pub: Body }
    private struct Incoming: Decodable {
        let data: Item
        struct Item: Decodable {
            let topic: String
            let seq: Int
            let from: String?
            let timestamp: Date?
            let content: Content

            private enum CodingKeys: String, CodingKey { case topic, seq, from, ts, content }

            init(from decoder: Decoder) throws {
                let fields = try decoder.container(keyedBy: CodingKeys.self)
                topic = try fields.decode(String.self, forKey: .topic)
                seq = try fields.decode(Int.self, forKey: .seq)
                from = try fields.decodeIfPresent(String.self, forKey: .from)
                content = try fields.decode(Content.self, forKey: .content)
                if let value = try? fields.decode(String.self, forKey: .ts) {
                    timestamp = (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(value))
                        ?? (try? Date.ISO8601FormatStyle().parse(value))
                } else {
                    timestamp = nil
                }
            }
        }
    }

    public let maxPacketBytes: Int
    public init(maxPacketBytes: Int = 262_144) {
        self.maxPacketBytes = max(1, maxPacketBytes)
    }

    /// Request IDs correlate server acknowledgements only; logical identity stays inside ciphertext.
    public func publish(ciphertext: Data, topic: String, requestID: UUID = UUID(), echo: Bool = true) throws -> Data {
        guard isValidTopic(topic) else { throw CodecError.invalidTopic }
        guard !ciphertext.isEmpty else { throw CodecError.emptyCiphertext }
        guard ciphertext.count <= maxPacketBytes else { throw CodecError.packetTooLarge }
        let content = ciphertext.base64EncodedString()
        #if canImport(TinodeSDK)
        let publish = MsgClientPub(id: requestID.uuidString, topic: topic, noecho: !echo,
                                   applicationContent: .dict(["version": .int(1), "ciphertext": .string(content)]))
        #else
        let publish = Publish(id: requestID.uuidString, topic: topic, noecho: !echo,
                              content: Content(version: 1, ciphertext: content))
        #endif
        let packet = PublishPacket(pub: publish)
        let encoded = try JSONEncoder().encode(packet)
        guard encoded.count <= maxPacketBytes else { throw CodecError.packetTooLarge }
        return encoded
    }

    func isValidTopic(_ topic: String) -> Bool {
        topic.hasPrefix("grp") && topic.count > 3 && topic.count <= 128 &&
            topic.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
    }

    public struct UntrustedDelivery: Equatable, Sendable {
        public let topic: String
        public let sequence: Int
        public let relaySender: String?
        public let relayTimestamp: Date?
        public let ciphertext: Data
    }

    /// The server's topic/sequence are routing metadata, not authenticated sender context.
    public func decodeDelivery(_ packet: Data, expectedTopic: String) throws -> UntrustedDelivery {
        guard packet.count <= maxPacketBytes else { throw CodecError.packetTooLarge }
        let decoded = try JSONDecoder().decode(Incoming.self, from: packet).data
        guard decoded.topic == expectedTopic, decoded.seq > 0, decoded.content.version == 1,
              let bytes = Data(base64Encoded: decoded.content.ciphertext), !bytes.isEmpty
        else { throw CodecError.invalidContent }
        return UntrustedDelivery(topic: decoded.topic, sequence: decoded.seq, relaySender: decoded.from,
                                 relayTimestamp: decoded.timestamp, ciphertext: bytes)
    }
}
