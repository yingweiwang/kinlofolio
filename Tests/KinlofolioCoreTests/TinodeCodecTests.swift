import XCTest
import Foundation
@testable import KinlofolioCore

final class TinodeCodecTests: XCTestCase {
    func testPublishesOnlyOpaqueContentAndKeepsEchoForReconciliation() throws {
        let encoded = try TinodeEnvelopeCodec().publish(ciphertext: Data([0, 255]), topic: "grpFixture")
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        let pub = try XCTUnwrap(root["pub"] as? [String: Any])
        let content = try XCTUnwrap(pub["content"] as? [String: Any])
        XCTAssertEqual(Set(pub.keys), ["id", "topic", "noecho", "content"])
        XCTAssertEqual(Set(content.keys), ["version", "ciphertext"])
        XCTAssertEqual(content["ciphertext"] as? String, "AP8=")
        XCTAssertEqual(pub["noecho"] as? Bool, false)
    }

    func testIncomingContentRemainsExplicitlyUntrusted() throws {
        let packet = Data(#"{"data":{"topic":"grpFixture","seq":7,"content":{"version":1,"ciphertext":"AP8="}}}"#.utf8)
        let delivery = try TinodeEnvelopeCodec().decodeDelivery(packet, expectedTopic: "grpFixture")
        XCTAssertEqual(delivery.ciphertext, Data([0, 255]))
        XCTAssertEqual(delivery.sequence, 7)
        XCTAssertThrowsError(try TinodeEnvelopeCodec().decodeDelivery(packet, expectedTopic: "grpOther"))
    }

    func testParsesOptionalRelayTimestampWithoutBlockingCiphertext() throws {
        let codec = TinodeEnvelopeCodec()
        let cases: [(String, Double?)] = [
            (#""2024-01-01T00:00:00.125Z""#, 1_704_067_200.125),
            (#""2024-01-01T01:00:00+01:00""#, 1_704_067_200),
            (#""invalid""#, nil),
            ("123", nil)
        ]
        for (timestamp, expected) in cases {
            let json = #"{"data":{"topic":"grpFixture","seq":7,"content":{"version":1,"ciphertext":"AP8="},"ts":"#
                + timestamp + "}}"
            let packet = try codec.decodeDelivery(Data(json.utf8), expectedTopic: "grpFixture")
            XCTAssertEqual(packet.relayTimestamp?.timeIntervalSince1970, expected)
            XCTAssertEqual(packet.ciphertext, Data([0, 255]))
        }
    }

    func testRejectsInvalidVersionEncodingAndSequence() {
        for content in [
            #"{"version":2,"ciphertext":"AP8="}"#,
            #"{"version":1,"ciphertext":"!not-base64"}"#,
            #"{"version":1,"ciphertext":""}"#
        ] {
            let json = "{\"data\":{\"topic\":\"grpFixture\",\"seq\":1,\"content\":" + content + "}}"
            XCTAssertThrowsError(try TinodeEnvelopeCodec().decodeDelivery(Data(json.utf8), expectedTopic: "grpFixture"))
        }
        let zero = Data(#"{"data":{"topic":"grpFixture","seq":0,"content":{"version":1,"ciphertext":"AP8="}}}"#.utf8)
        XCTAssertThrowsError(try TinodeEnvelopeCodec().decodeDelivery(zero, expectedTopic: "grpFixture"))
    }

    func testRejectsEmptyOversizedAndInvalidDestination() {
        let codec = TinodeEnvelopeCodec(maxPacketBytes: 200)
        XCTAssertThrowsError(try codec.publish(ciphertext: Data(), topic: "grpFixture"))
        XCTAssertThrowsError(try codec.publish(ciphertext: Data([1]), topic: "me"))
        XCTAssertThrowsError(try codec.publish(ciphertext: Data([1]), topic: "grp invalid"))
        // Includes base64 expansion and JSON overhead.
        XCTAssertThrowsError(try codec.publish(ciphertext: Data(repeating: 1, count: 180), topic: "grpFixture"))
        XCTAssertThrowsError(try codec.decodeDelivery(Data(repeating: 0, count: 201), expectedTopic: "grpFixture"))
    }
}
