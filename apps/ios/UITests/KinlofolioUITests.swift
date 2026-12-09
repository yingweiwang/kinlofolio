import XCTest

@MainActor
final class KinlofolioUITests: XCTestCase {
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
