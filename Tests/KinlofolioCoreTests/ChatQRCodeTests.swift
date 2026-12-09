import CryptoKit
import Foundation
import XCTest
@testable import KinlofolioCore

final class ChatQRCodeTests: XCTestCase {
    func testContactAndInvitationCarryOnlySetupFields() throws {
        let first = Curve25519.KeyAgreement.PrivateKey().publicKey.rawRepresentation.base64EncodedString()
        let second = Curve25519.KeyAgreement.PrivateKey().publicKey.rawRepresentation.base64EncodedString()
        let contact = ChatQRCode(user: "usrFirst", key: first)
        XCTAssertEqual(try ChatQRCode.decode(contact.encoded()), contact)
        let invitation = ChatQRCode(user: "usrFirst", key: first, topic: "grpPrivate", title: "Family",
                                    recipient: "usrSecond", recipientKey: second)
        let encoded = try invitation.encoded()
        XCTAssertEqual(try ChatQRCode.decode(encoded), invitation)
        XCTAssertEqual(try ChatQRCode.decode(encoded).acceptedChatName, "Family")
        let named = ChatQRCode(user: "usrFirst", key: first, topic: "grpPrivate", title: "Family",
                               recipient: "usrSecond", recipientKey: second, inviterName: "Alex")
        let decoded = try ChatQRCode.decode(named.encoded())
        XCTAssertEqual(decoded.inviterName, "Alex")
        XCTAssertEqual(decoded.title, "Family")
        XCTAssertEqual(decoded.acceptedChatName, "Alex")
        for field in ["apiKey", "password", "username"] {
            XCTAssertFalse(encoded.contains("\"" + field + "\""))
        }
    }

    func testRejectsMalformedOrMisdirectedCodes() throws {
        let key = Curve25519.KeyAgreement.PrivateKey().publicKey.rawRepresentation.base64EncodedString()
        let invitingSelf = ChatQRCode(user: "usrFirst", key: key, topic: "grpPrivate", title: "Family",
                                      recipient: "usrFirst", recipientKey: key)
        let missingKey = ChatQRCode(user: "usrFirst", key: "not-a-key")
        let missingName = ChatQRCode(user: "usrFirst", key: key, topic: "grpPrivate", title: " ",
            recipient: "usrSecond", recipientKey: Curve25519.KeyAgreement.PrivateKey().publicKey.rawRepresentation.base64EncodedString())
        XCTAssertThrowsError(try ChatQRCode.decode(invitingSelf.encoded()))
        XCTAssertThrowsError(try ChatQRCode.decode(missingKey.encoded()))
        XCTAssertThrowsError(try ChatQRCode.decode(missingName.encoded()))
        XCTAssertThrowsError(try ChatQRCode.decode("https://kinlofolio.com"))
    }
}
