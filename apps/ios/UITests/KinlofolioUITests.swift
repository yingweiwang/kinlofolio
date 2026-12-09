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
