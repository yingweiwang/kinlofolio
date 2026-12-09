import XCTest

@MainActor
final class KinlofolioUITests: XCTestCase {
    func testChatsAndAccountRemainAvailable() {
        let app = launch(arguments: ["-KFTab", "chats"])
        XCTAssertTrue(app.staticTexts["Notes"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Invitations"].exists)
        app.buttons["app.settings"].tap()
        XCTAssertTrue(app.buttons["Show my QR code"].waitForExistence(timeout: 10))
    }

    func testSettingsGearIsAvailableOnEveryTab() {
        let app = launch(arguments: ["-KFTab", "chats"])
        let tabs = app.tabBars.buttons
        let labels = ["Chats", "Entities", "Timeline", "Memories", "Documents"]
        XCTAssertTrue(tabs["Chats"].waitForExistence(timeout: 20))
        XCTAssertEqual(tabs.allElementsBoundByIndex.map(\.label), labels)
        for label in labels {
            tabs[label].tap()
            let settings = app.buttons["app.settings"]
            XCTAssertTrue(settings.waitForExistence(timeout: 10), label)
            settings.tap()
            XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10), label)
            app.navigationBars["Settings"].buttons["Done"].tap()
        }
    }

    func testLocalEntitiesAndFamilyMembershipSurviveRelaunch() {
        let app = launch(arguments: ["-KFTab", "entities"])
        let suffix = UUID().uuidString.prefix(6)
        let person = "Test person \(suffix)"
        let family = "Test family \(suffix)"
        let add = app.buttons["Add entity"]
        XCTAssertTrue(add.waitForExistence(timeout: 20))
        add.tap()
        app.buttons["Add person"].tap()
        app.buttons["person.gender"].tap()
        XCTAssertTrue(app.buttons["Female"].waitForExistence(timeout: 5))
        app.buttons["Male"].tap()
        let name = app.textFields["Name"]
        name.tap()
        name.typeText(person)
        let birthAccuracy = app.switches["Date of birth accurate"]
        XCTAssertEqual(birthAccuracy.value as? String, "1")
        app.navigationBars.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts[person].waitForExistence(timeout: 10))
        add.tap()
        app.buttons["Add family"].tap()
        let familyName = app.textFields["Family name"]
        familyName.tap()
        familyName.typeText(family)
        app.navigationBars.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts[family].waitForExistence(timeout: 10))
        add.tap()
        app.buttons["Add person to family"].tap()
        app.buttons["Family, Choose a family"].tap()
        app.buttons.matching(identifier: family).firstMatch.tap()
        app.buttons["Person, Choose a person"].tap()
        app.buttons[person].tap()
        app.navigationBars.buttons["Save"].tap()
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts[person].waitForExistence(timeout: 15))
        app.staticTexts[person].tap()
        XCTAssertEqual(app.buttons["person.gender"].label, "Gender, Male")
        XCTAssertEqual(app.switches["Date of birth accurate"].value as? String, "1")
        app.navigationBars.buttons["Cancel"].tap()
        app.buttons["Families"].tap()
        app.staticTexts[family].tap()
        let member = app.switches[person]
        for _ in 0..<4 where !member.isHittable { app.swipeUp() }
        XCTAssertEqual(member.value as? String, "1")
    }

    func testMemoriesGrid() {
        let app = launch(arguments: ["-KFTab", "memories"])
        let grid = app.descendants(matching: .any)["memories.grid"].waitForExistence(timeout: 20)
        let photo = app.descendants(matching: .any)["memory.photo"].waitForExistence(timeout: 10)
        XCTAssertTrue(grid)
        XCTAssertTrue(photo)
    }

    func testOpenFirstPhoto() {
        let app = launch(arguments: ["-KFTab", "memories", "-KFOpenFirst"])
        let viewer = app.descendants(matching: .any)["photo.viewer"].waitForExistence(timeout: 20)
        XCTAssertTrue(viewer)
    }

    func testOpenFirstDocument() {
        let app = launch(arguments: ["-KFTab", "documents", "-KFOpenFirst"])
        let detail = app.descendants(matching: .any)["document.detail"].waitForExistence(timeout: 20)
        XCTAssertTrue(detail)
    }

    private func launch(arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
        return app
    }
}
