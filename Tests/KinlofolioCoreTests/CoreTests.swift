import XCTest
@testable import KinlofolioCore

final class CoreTests: XCTestCase {
    func testModesNeverEscapeUserRestrictions() {
        let transports = Transport.allCases
        for mask in 0..<(1 << transports.count) {
            let available = Set(transports.enumerated().compactMap {
                mask & (1 << $0.offset) != 0 ? $0.element : nil
            })
            XCTAssertEqual(RoutingPolicy(mode: .serverOnly).permitted(available: available),
                           available.intersection([.server]))
            let nearby = RoutingPolicy(mode: .nearbyOnly).permitted(available: available)
            XCTAssertFalse(nearby.contains(.server))
            XCTAssertTrue(nearby.isSubset(of: available))
        }
    }

    func testAutomaticHonorsDisabledNearbyPaths() {
        let policy = RoutingPolicy(enabledNearby: [.bluetooth])
        XCTAssertEqual(policy.permitted(available: Set(Transport.allCases)), [.server, .bluetooth])
        XCTAssertTrue(policy.permitted(available: []).isEmpty)
    }

    func testServerCannotBeInjectedIntoNearbyAllowlist() {
        let policy = RoutingPolicy(mode: .nearbyOnly, enabledNearby: [.server, .lan])
        XCTAssertEqual(policy.permitted(available: [.server, .lan]), [.lan])
    }

    func testReconnectReconcilesPathsWithoutDuplicatingItem() {
        let id = LogicalMessageID(groupID: .init(), senderDeviceID: .init(), messageID: .init())
        var ledger = DeliveryLedger()
        XCTAssertTrue(ledger.record(id, via: .bluetooth))
        XCTAssertFalse(ledger.record(id, via: .server))
        XCTAssertFalse(ledger.record(id, via: .server))
        XCTAssertEqual(ledger.logicalMessageCount, 1)
        XCTAssertEqual(ledger.paths(for: id), [.bluetooth, .server])
    }

    func testIdenticalMessageUUIDInDifferentContextsRemainsDistinct() {
        let group = UUID(), device = UUID(), message = UUID()
        var ledger = DeliveryLedger()
        ledger.record(.init(groupID: group, senderDeviceID: device, messageID: message), via: .lan)
        ledger.record(.init(groupID: UUID(), senderDeviceID: device, messageID: message), via: .lan)
        ledger.record(.init(groupID: group, senderDeviceID: UUID(), messageID: message), via: .lan)
        XCTAssertEqual(ledger.logicalMessageCount, 3)
    }
}
