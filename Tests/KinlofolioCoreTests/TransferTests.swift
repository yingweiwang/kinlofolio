import Foundation
import XCTest
@testable import KinlofolioCore

private actor Recorder {
    var kinds: [Transport] = []
    func record(_ kind: Transport) { kinds.append(kind) }
    func snapshot() -> [Transport] { kinds }
}
private struct StubTransport: EnvelopeTransport {
    let kind: Transport
    let recorder: Recorder
    var fails = false
    struct Failure: Error {}
    func submit(_ envelope: OutboundEnvelope) async throws {
        await recorder.record(kind)
        if fails { throw Failure() }
    }
}

final class TransferTests: XCTestCase {
    private func envelope() -> OutboundEnvelope {
        .init(id: .init(groupID: UUID(), senderDeviceID: UUID(), messageID: UUID()),
              bytes: Data([1, 2, 3]))
    }

    func testNearbyFailureNeverFallsBackToServer() async {
        let recorder = Recorder()
        let outcome = await TransferCoordinator().submit(envelope(),
            policy: .init(mode: .nearbyOnly), available: [.lan, .server],
            adapters: [StubTransport(kind: .lan, recorder: recorder, fails: true),
                       StubTransport(kind: .server, recorder: recorder)])
        XCTAssertEqual(outcome, .failed([.lan]))
        let calls = await recorder.snapshot()
        XCTAssertEqual(calls, [.lan])
    }

    func testAutomaticFallsBackAfterFailure() async {
        let recorder = Recorder()
        let outcome = await TransferCoordinator().submit(envelope(),
            policy: .init(), available: [.lan, .server, .bluetooth],
            adapters: [StubTransport(kind: .lan, recorder: recorder, fails: true),
                       StubTransport(kind: .server, recorder: recorder),
                       StubTransport(kind: .bluetooth, recorder: recorder)])
        XCTAssertEqual(outcome, .accepted(.server))
        let calls = await recorder.snapshot()
        XCTAssertEqual(calls, [.lan, .server])
    }

    func testRetryUsesChangedPolicy() async {
        let recorder = Recorder()
        let adapters = [StubTransport(kind: .server, recorder: recorder)]
        let item = envelope()
        let first = await TransferCoordinator().submit(item,
            policy: .init(mode: .serverOnly), available: [.server], adapters: adapters)
        let retry = await TransferCoordinator().submit(item,
            policy: .init(mode: .nearbyOnly), available: [.server], adapters: adapters)
        XCTAssertEqual(first, .accepted(.server))
        XCTAssertEqual(retry, .blocked)
        let calls = await recorder.snapshot()
        XCTAssertEqual(calls, [.server])
    }

    func testUnavailableAdapterIsNeverCalled() async {
        let recorder = Recorder()
        let outcome = await TransferCoordinator().submit(envelope(),
            policy: .init(), available: [],
            adapters: [StubTransport(kind: .server, recorder: recorder)])
        XCTAssertEqual(outcome, .blocked)
        let calls = await recorder.snapshot()
        XCTAssertTrue(calls.isEmpty)
    }
}
