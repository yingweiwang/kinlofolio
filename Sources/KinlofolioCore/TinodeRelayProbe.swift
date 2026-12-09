import Foundation
#if canImport(TinodeSDK)
import TinodeSDK
#endif

public enum TinodeRelayProbe {
    public typealias Failure = TinodeRelaySession.Failure

    public static func check(apiKey: String) async throws {
        let relay = try await TinodeRelaySession.connect(apiKey: apiKey)
        await relay.close()
    }
}

/// A single-topic test session. Callers authenticate received envelopes before using them.
public actor TinodeRelaySession {
    public enum Failure: LocalizedError {
        case invalidAPIKey, invalidCredentials, timedOut, unexpectedReply
        case rejected(Int), busy, closed, incorrectState, deliveryBufferFull, invalidHistoryRange

        public var errorDescription: String? {
            switch self {
            case .invalidAPIKey: "Enter the 32-character test relay API key."
            case .invalidCredentials: "Enter a test account username and password."
            case .timedOut: "The relay did not respond in time."
            case .unexpectedReply: "The relay returned an unexpected response."
            case .rejected(let code): "The relay rejected the request (\(code))."
            case .busy: "Another relay operation is in progress."
            case .closed: "The relay session is closed."
            case .incorrectState: "Sign in and attach to the test topic first."
            case .deliveryBufferFull: "Too many relay deliveries arrived before an acknowledgement."
            case .invalidHistoryRange: "Request between one and sixteen relay positions at a time."
            }
        }
    }

    private struct Request<Body: Encodable>: Encodable {
        let action: String
        let body: Body

        struct Key: CodingKey {
            var stringValue: String
            var intValue: Int? { nil }
            init(stringValue: String) { self.stringValue = stringValue }
            init?(intValue: Int) { return nil }
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: Key.self)
            try container.encode(body, forKey: Key(stringValue: action))
        }
    }

    #if !canImport(TinodeSDK)
    private struct Greeting: Encodable {
        let id: String
        let ver = "0.25"
        let ua = "Kinlofolio preview"
    }

    private struct Login: Encodable {
        let id: String
        let scheme = "basic"
        let secret: String
    }

    #endif

    #if !canImport(TinodeSDK)
    private struct TopicRequest: Encodable {
        let id: String
        let topic: String
    }

    private struct PrivateTopic: Encodable {
        let id: String
        let topic = "new"
        let set = Settings()

        struct Settings: Encodable {
            let desc = Description()

            struct Description: Encodable {
                let defacs = Access()

                struct Access: Encodable {
                    let auth = "N"
                    let anon = "N"
                }
            }
        }
    }

    private struct Invitation: Encodable {
        let id: String
        let topic: String
        let sub: Subscription

        struct Subscription: Encodable {
            let user: String
            let mode = "JRW"
        }
    }

    private struct DeleteTopic: Encodable {
        let id: String
        let topic: String
        let what = "topic"
        let hard = true
    }

    private struct MetadataRequest: Encodable {
        let id: String
        let topic: String
        let what: String
    }

    private struct HistoryRequest: Encodable {
        struct Range: Encodable {
            let since: Int
            let before: Int
            let limit: Int
        }

        let id: String
        let topic: String
        let what = "data"
        let data: Range
    }

    #endif

    private struct Packet: Decodable {
        let ctrl: Control?
        let data: RoutedData?
        var meta: Metadata? = nil

        struct Metadata: Decodable {
            let id: String?
            let topic: String?
            let desc: Description?
            let sub: [Subscription]?

            struct Subscription: Decodable {
                let topic: String?
                let seq: Int?
                let acs: Access?

                struct Access: Decodable {
                    let given: String?
                }
            }

            struct Description: Decodable {
                let seq: Int?
            }
        }

        struct Control: Decodable {
            let id: String?
            let code: Int
            let topic: String?
            let params: Parameters?

            struct Parameters: Decodable {
                let user: String?
            }
        }

        struct RoutedData: Decodable {
            let topic: String
        }
    }

    private final class RejectRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }

    private let session: URLSession
    private let socket: URLSessionWebSocketTask
    private let buffersLiveDeliveries: Bool
    private let codec = TinodeEnvelopeCodec()
    private var signedIn = false
    private var topic: String?
    private var deliveries: [TinodeEnvelopeCodec.UntrustedDelivery] = []
    private var busy = false
    private var closed = false

    private init(apiKey: String, bufferLiveDeliveries: Bool) {
        buffersLiveDeliveries = bufferLiveDeliveries
        let endpoint = URL(string: "wss://kinlofolio.com/v0/channels")!
        var request = URLRequest(url: endpoint)
        request.setValue(apiKey, forHTTPHeaderField: "X-Tinode-APIKey")
        session = URLSession(configuration: .ephemeral, delegate: RejectRedirects(), delegateQueue: nil)
        socket = session.webSocketTask(with: request)
        socket.maximumMessageSize = codec.maxPacketBytes
        socket.resume()
    }

    deinit {
        session.invalidateAndCancel()
    }

    /// A history-only client can skip unsolicited live delivery buffering.
    public static func connect(apiKey: String, bufferLiveDeliveries: Bool = true) async throws -> TinodeRelaySession {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard key.utf8.count == 32,
              key.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") })
        else { throw Failure.invalidAPIKey }
        let relay = TinodeRelaySession(apiKey: key, bufferLiveDeliveries: bufferLiveDeliveries)
        do {
            try await relay.greet()
            return relay
        } catch {
            await relay.close()
            throw error
        }
    }

    public func close() {
        closed = true
        deliveries.removeAll()
        socket.cancel(with: .normalClosure, reason: nil)
        session.invalidateAndCancel()
    }

    /// Returns the relay's account ID for routing. It does not establish device trust.
    public func signIn(username: String, password: String) async throws -> String {
        guard !username.isEmpty, !username.contains(":"), !password.isEmpty,
              username.utf8.count <= 128, password.utf8.count <= 256 else { throw Failure.invalidCredentials }
        guard !signedIn else { throw Failure.incorrectState }
        let id = UUID().uuidString
        let secret = Data("\(username):\(password)".utf8).base64EncodedString()
        #if canImport(TinodeSDK)
        let login = MsgClientLogin(id: id, scheme: "basic", secret: secret, credentials: nil)
        #else
        let login = Login(id: id, secret: secret)
        #endif
        let reply = try await request("login", body: login, id: id, acceptedCodes: [200])
        guard let user = reply.params?.user, user.hasPrefix("usr") else {
            close()
            throw Failure.unexpectedReply
        }
        signedIn = true
        return user
    }

    /// Creates an invitation-only chat and grants the specified existing relay account access.
    public func createPrivateTopic(inviting user: String) async throws -> String {
        try await createPrivateTopic(inviting: [user])
    }

    func createPrivateTopic(inviting users: [String]) async throws -> String {
        guard signedIn, topic == nil else { throw Failure.incorrectState }

        let createID = UUID().uuidString
        #if canImport(TinodeSDK)
        let settings = MsgSetMeta<Int, Int>(desc: .init(auth: "N", anon: "N"))
        let creation = MsgClientSub(id: createID, topic: "new", set: settings, get: nil)
        #else
        let creation = PrivateTopic(id: createID)
        #endif
        let reply = try await request("sub", body: creation, id: createID, acceptedCodes: [200, 201])
        guard let created = reply.topic, codec.isValidTopic(created) else {
            close()
            throw Failure.unexpectedReply
        }
        topic = created
        do {
            for user in Set(users).sorted() {
                try await inviteToAttachedTopic(user: user)
            }
        } catch {
            try? await deleteCreatedTopic()
            throw error
        }
        return created
    }

    func inviteToAttachedTopic(user: String, requestID: String = UUID().uuidString) async throws {
        guard signedIn, let topic else { throw Failure.incorrectState }
        guard user.hasPrefix("usr"), user.count > 3, user.count <= 128,
              user.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") })
        else { throw Failure.invalidCredentials }
        #if canImport(TinodeSDK)
        let invitation = MsgClientSet<Int, Int>(id: requestID, topic: topic, sub: .init(user: user, mode: "JRW"))
        #else
        let invitation = Invitation(id: requestID, topic: topic, sub: .init(user: user))
        #endif
        _ = try await request("set", body: invitation, id: requestID, acceptedCodes: [200])
    }

    func deleteCreatedTopic() async throws {
        guard let topic else { throw Failure.incorrectState }
        let id = UUID().uuidString
        #if canImport(TinodeSDK)
        let deletion = MsgClientDel(id: id, topic: topic, what: "topic", ranges: nil,
                                    user: nil, cred: nil, hard: true)
        #else
        let deletion = DeleteTopic(id: id, topic: topic)
        #endif
        _ = try await request("del", body: deletion, id: id, acceptedCodes: [200])
        self.topic = nil
        deliveries.removeAll()
    }

    /// Lists group topics already granted to the signed-in relay account.
    func subscribedGroupTopics() async throws -> [String: Int] {
        guard signedIn, topic == nil else { throw Failure.incorrectState }
        let attachID = UUID().uuidString
        _ = try await request("sub", body: subscriptionRequest(id: attachID, topic: "me"),
                              id: attachID, acceptedCodes: [200, 304])
        let id = UUID().uuidString
        let bytes = try JSONEncoder().encode(Request(action: "get", body: metadataRequest(id: id, topic: "me", what: "sub")))
        try begin()
        defer { busy = false }
        return try await bounded { relay in
            try await relay.socket.send(.string(String(decoding: bytes, as: UTF8.self)))
            while true {
                let (packet, _) = try await relay.nextPacket()
                if let meta = packet.meta, meta.id == id, meta.topic == "me" {
                    var result: [String: Int] = [:]
                    for subscription in meta.sub ?? [] {
                        guard let topic = subscription.topic, TinodeEnvelopeCodec().isValidTopic(topic)
                        else { continue }
                        if let sequence = subscription.seq, (1...Int(Int32.max)).contains(sequence) {
                            result[topic] = sequence
                        } else if let granted = subscription.acs?.given,
                                  granted.contains("J"), granted.contains("R") {
                            result[topic] = 0
                        }
                    }
                    return result
                }
                if let reply = packet.ctrl, reply.id == id {
                    if reply.code == 204 || reply.code == 304 { return [:] }
                    throw Failure.rejected(reply.code)
                }
            }
        }
    }

    private func metadataRequest(id: String, topic: String, what: String) -> some Encodable {
        #if canImport(TinodeSDK)
        let query = MsgGetMeta(tags: false)
        query.what = what
        return MsgClientGet(id: id, topic: topic, query: query)
        #else
        MetadataRequest(id: id, topic: topic, what: what)
        #endif
    }

    private func subscriptionRequest(id: String, topic: String) -> some Encodable {
        #if canImport(TinodeSDK)
        MsgClientSub<Int, Int>(id: id, topic: topic, set: nil, get: nil)
        #else
        TopicRequest(id: id, topic: topic)
        #endif
    }

    /// Attaches to an existing topic that has already granted the account access.
    public func attach(to topic: String) async throws {
        guard signedIn, self.topic == nil else { throw Failure.incorrectState }
        guard codec.isValidTopic(topic) else { throw TinodeEnvelopeCodec.CodecError.invalidTopic }
        let id = UUID().uuidString
        try begin()
        defer { busy = false }
        // Data for this topic can arrive before the subscription acknowledgement.
        self.topic = topic
        do {
            let bytes = try JSONEncoder().encode(Request(action: "sub", body: subscriptionRequest(id: id, topic: topic)))
            let reply = try await exchange(bytes, id: id)
            try validate(reply, acceptedCodes: [200])
            guard reply.topic == topic else { throw Failure.unexpectedReply }
        } catch {
            self.topic = nil
            deliveries.removeAll()
            if case Failure.rejected = error { throw error }
            close()
            throw error
        }
    }

    /// A successful reply confirms server acceptance. Recipient delivery is tracked separately.
    public func publish(ciphertext: Data) async throws {
        guard let topic else { throw Failure.incorrectState }
        try await publish(ciphertext: ciphertext, to: topic)
    }

    /// Checks the intended topic as well as the current session attachment.
    public func publish(ciphertext: Data, to expectedTopic: String, echo: Bool = true) async throws {
        guard topic == expectedTopic else { throw Failure.incorrectState }
        let topic = expectedTopic
        let id = UUID()
        let bytes = try codec.publish(ciphertext: ciphertext, topic: topic, requestID: id, echo: echo)
        try begin()
        defer { busy = false }
        let reply = try await exchange(bytes, id: id.uuidString)
        try validate(reply, acceptedCodes: [200, 202])
    }

    /// Returns the relay’s current history tip for the attached topic.
    public func latestSequence() async throws -> Int {
        guard let topic else { throw Failure.incorrectState }
        let id = UUID().uuidString
        let request = Request(action: "get", body: metadataRequest(id: id, topic: topic, what: "desc"))
        let bytes = try JSONEncoder().encode(request)
        try begin()
        defer { busy = false }
        return try await bounded { relay in
            try await relay.socket.send(.string(String(decoding: bytes, as: UTF8.self)))
            while true {
                let (packet, data) = try await relay.nextPacket()
                if let meta = packet.meta, meta.id == id, meta.topic == topic, let desc = meta.desc {
                    let sequence = desc.seq ?? 0
                    guard (0...Int(Int32.max)).contains(sequence) else { throw Failure.unexpectedReply }
                    return sequence
                }
                if let reply = packet.ctrl, reply.id == id { throw Failure.rejected(reply.code) }
                try await relay.bufferDelivery(packet, bytes: data)
            }
        }
    }

    /// Fetches an explicit range of untrusted relay positions after reconnecting.
    /// Positions identify server records. Verify envelopes before advancing a durable cursor.
    public func history(after previous: Int, through last: Int) async throws
        -> [TinodeEnvelopeCodec.UntrustedDelivery] {
        guard let topic else { throw Failure.incorrectState }
        guard previous >= 0, last > previous, last < Int.max, last - previous <= 16
        else { throw Failure.invalidHistoryRange }

        let id = UUID().uuidString
        #if canImport(TinodeSDK)
        let query = MsgGetMeta(tags: false)
        query.setData(since: previous + 1, before: last + 1, limit: last - previous)
        let historyRequest = MsgClientGet(id: id, topic: topic, query: query)
        #else
        let range = HistoryRequest.Range(since: previous + 1, before: last + 1, limit: last - previous)
        let historyRequest = HistoryRequest(id: id, topic: topic, data: range)
        #endif
        let bytes = try JSONEncoder().encode(Request(action: "get", body: historyRequest))
        try begin()
        defer { busy = false }
        let (reply, history) = try await bounded { relay in
            try await relay.socket.send(.string(String(decoding: bytes, as: UTF8.self)))
            var results: [TinodeEnvelopeCodec.UntrustedDelivery] = []
            while true {
                let (packet, data) = try await relay.nextPacket()
                if let reply = packet.ctrl, reply.id == id { return (reply, results) }
                guard let delivery = await relay.decodeDelivery(packet, bytes: data) else { continue }
                if delivery.sequence > previous, delivery.sequence <= last {
                    guard results.count < 32 else { throw Failure.deliveryBufferFull }
                    results.append(delivery)
                } else {
                    try await relay.buffer(delivery)
                }
            }
        }
        try validate(reply, acceptedCodes: [204, 208])
        return history.sorted { $0.sequence < $1.sequence }
    }

    /// Reads one untrusted delivery. Call this serially with the other session operations.
    public func receive(timeout: Duration = .seconds(12)) async throws -> TinodeEnvelopeCodec.UntrustedDelivery {
        guard topic != nil, buffersLiveDeliveries else { throw Failure.incorrectState }
        try begin()
        defer { busy = false }
        if !deliveries.isEmpty { return deliveries.removeFirst() }
        return try await bounded(timeout: timeout) { relay in
            while true {
                let (packet, bytes) = try await relay.nextPacket()
                if let delivery = await relay.decodeDelivery(packet, bytes: bytes) { return delivery }
            }
        }
    }

    private func greet() async throws {
        let id = UUID().uuidString
        #if canImport(TinodeSDK)
        let greeting = MsgClientHi(id: id, ver: "0.25", ua: "Kinlofolio preview",
                                   dev: nil, lang: nil, background: false)
        #else
        let greeting = Greeting(id: id)
        #endif
        _ = try await request("hi", body: greeting, id: id, acceptedCodes: [201])
    }

    private func request<Body: Encodable>(
        _ action: String, body: Body, id: String, acceptedCodes: Set<Int>
    ) async throws -> Packet.Control {
        let bytes = try JSONEncoder().encode(Request(action: action, body: body))
        try begin()
        defer { busy = false }
        let reply = try await exchange(bytes, id: id)
        try validate(reply, acceptedCodes: acceptedCodes)
        return reply
    }

    private func begin() throws {
        guard !closed else { throw Failure.closed }
        guard !busy else { throw Failure.busy }
        busy = true
    }

    private func validate(_ reply: Packet.Control, acceptedCodes: Set<Int>) throws {
        guard acceptedCodes.contains(reply.code) else { throw Failure.rejected(reply.code) }
    }

    private func exchange(_ bytes: Data, id: String) async throws -> Packet.Control {
        try await bounded { relay in
            try await relay.socket.send(.string(String(decoding: bytes, as: UTF8.self)))
            while true {
                let (packet, data) = try await relay.nextPacket()
                if let reply = packet.ctrl, reply.id == id { return reply }
                try await relay.bufferDelivery(packet, bytes: data)
            }
        }
    }

    private func nextPacket() async throws -> (Packet, Data) {
        let bytes: Data
        switch try await socket.receive() {
        case .string(let text): bytes = Data(text.utf8)
        case .data(let data): bytes = data
        @unknown default: throw Failure.unexpectedReply
        }
        // Tinode also uses protocol-level heartbeat frames that contain no JSON.
        if bytes == Data("0".utf8) || bytes == Data("1".utf8) {
            return (Packet(ctrl: nil, data: nil), bytes)
        }
        guard let packet = try? JSONDecoder().decode(Packet.self, from: bytes) else {
            throw Failure.unexpectedReply
        }
        return (packet, bytes)
    }

    private func decodeDelivery(_ packet: Packet, bytes: Data) -> TinodeEnvelopeCodec.UntrustedDelivery? {
        guard let topic, packet.data?.topic == topic else { return nil }
        // A malformed application envelope does not prevent reading later relay frames.
        return try? codec.decodeDelivery(bytes, expectedTopic: topic)
    }

    private func bufferDelivery(_ packet: Packet, bytes: Data) throws {
        guard let delivery = decodeDelivery(packet, bytes: bytes) else { return }
        try buffer(delivery)
    }

    private func buffer(_ delivery: TinodeEnvelopeCodec.UntrustedDelivery) throws {
        guard buffersLiveDeliveries else { return }
        guard deliveries.count < 16 else { throw Failure.deliveryBufferFull }
        deliveries.append(delivery)
    }

    private func bounded<Result: Sendable>(
        timeout: Duration = .seconds(12),
        _ operation: @escaping @Sendable (TinodeRelaySession) async throws -> Result
    ) async throws -> Result {
        do {
            return try await withThrowingTaskGroup(of: Result.self) { group in
                group.addTask {
                    try await withTaskCancellationHandler {
                        try await operation(self)
                    } onCancel: {
                        self.socket.cancel(with: .goingAway, reason: nil)
                    }
                }
                group.addTask {
                    try await Task.sleep(for: timeout)
                    throw Failure.timedOut
                }
                defer { group.cancelAll() }
                guard let result = try await group.next() else { throw Failure.closed }
                try Task.checkCancellation()
                guard !closed else { throw Failure.closed }
                return result
            }
        } catch {
            close()
            throw error
        }
    }
}
