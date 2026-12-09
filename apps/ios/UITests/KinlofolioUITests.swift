import XCTest

final class KinlofolioUITests: XCTestCase {
    func testMemoriesGrid() {
        let app = launch(arguments: ["-KFTab", "memories"])
        XCTAssertTrue(app.descendants(matching: .any)["memories.grid"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.descendants(matching: .any)["memory.photo"].waitForExistence(timeout: 5))
    }

    func testOpenFirstPhoto() {
        let app = launch(arguments: ["-KFTab", "memories", "-KFOpenFirst"])
        XCTAssertTrue(app.descendants(matching: .any)["photo.viewer"].waitForExistence(timeout: 15))
    }

    func testOpenFirstDocument() {
        let app = launch(arguments: ["-KFTab", "documents", "-KFOpenFirst"])
        XCTAssertTrue(app.descendants(matching: .any)["document.detail"].waitForExistence(timeout: 15))
    }

    private func launch(arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
        return app
    }
}
