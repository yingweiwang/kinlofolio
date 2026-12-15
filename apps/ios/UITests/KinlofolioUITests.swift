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

    func testDefaultAudienceFamilySurvivesRelaunch() {
        let app = launch(arguments: ["-KFTab", "entities"])
        let family = "Audience family \(UUID().uuidString.prefix(6))"
        let add = app.buttons["Add entity"]
        XCTAssertTrue(add.waitForExistence(timeout: 15))
        add.tap()
        app.buttons["Add family"].tap()
        let name = app.textFields["Family name"]
        name.tap()
        name.typeText(family)
        app.navigationBars.buttons["Save"].tap()
        app.buttons["app.settings"].tap()
        let picker = app.buttons["settings.defaultAudience"]
        XCTAssertTrue(picker.waitForExistence(timeout: 10))
        picker.tap()
        let choices = app.buttons.matching(identifier: family).allElementsBoundByIndex
        guard let choice = choices.last(where: \.isHittable) else { return XCTFail("Family option is missing") }
        choice.tap()
        app.terminate()
        app.launch()
        app.buttons["app.settings"].tap()
        XCTAssertTrue(picker.waitForExistence(timeout: 10))
        XCTAssertTrue(picker.label.contains(family) || (picker.value as? String) == family)
    }

    func testDatabaseBackupAndRestoreThroughFiles() {
        let app = launch(arguments: ["-KFTab", "entities", "-KFSeedPhotoFixtures"])
        let house = "Backup house \(UUID().uuidString.prefix(6))"
        let addEntity = app.buttons["Add entity"]
        XCTAssertTrue(addEntity.waitForExistence(timeout: 15))
        addEntity.tap()
        app.buttons["Add house"].tap()
        let houseName = app.textFields["House name"]
        XCTAssertTrue(houseName.waitForExistence(timeout: 5))
        houseName.tap()
        houseName.typeText(house)
        XCTAssertFalse(app.switches["Move-out Date accurate"].exists)
        app.navigationBars.buttons["Save"].tap()
        let houseRow = app.staticTexts[house]
        XCTAssertTrue(houseRow.waitForExistence(timeout: 5))
        app.buttons["app.settings"].tap()
        let backup = app.buttons["Database Backup"]
        XCTAssertTrue(backup.waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["Database Restore"].exists)
        backup.tap()
        let name = app.alerts["Name your backup"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        let filename = name.textFields["Filename"]
        XCTAssertTrue((filename.value as? String)?.hasPrefix("Kinlofolio Backup ") == true)
        let suffix = String(UUID().uuidString.prefix(8))
        filename.tap()
        filename.typeText(suffix)
        name.buttons["Continue"].tap()
        let save = app.buttons["Save"]
        XCTAssertTrue(save.waitForExistence(timeout: 20))
        if !save.isEnabled {
            app.staticTexts["On My iPhone"].firstMatch.tap()
        }
        save.tap()
        XCTAssertTrue(app.staticTexts["Backup saved to Files."].waitForExistence(timeout: 15))
        app.navigationBars["Settings"].buttons["Done"].tap()
        houseRow.tap()
        XCTAssertTrue(app.staticTexts["entity.information.title"].waitForExistence(timeout: 5)
                      && app.staticTexts["entity.information.title"].label == house)
        XCTAssertFalse(app.staticTexts["Move-out Date"].exists)
        app.buttons["Edit"].tap()
        houseName.tap()
        houseName.typeText(" updated")
        app.navigationBars.buttons["Save"].tap()
        app.navigationBars.buttons["Entities"].tap()
        XCTAssertTrue(houseRow.waitForNonExistence(timeout: 5))
        app.buttons["app.settings"].tap()
        app.buttons["Database Restore"].tap()
        let saved = app.cells.matching(NSPredicate(format: "identifier CONTAINS[c] %@", suffix)).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 10))
        saved.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
        let confirmation = app.buttons["Restore and Replace Database"]
        for _ in 0..<4 where !confirmation.isHittable { app.swipeUp() }
        guard confirmation.waitForExistence(timeout: 8) else {
            let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            screenshot.lifetime = .keepAlways
            add(screenshot)
            return XCTFail(app.debugDescription)
        }
        confirmation.tap()
        XCTAssertTrue(app.staticTexts["Database restored."].waitForExistence(timeout: 15))
        app.navigationBars["Settings"].buttons["Done"].tap()
        XCTAssertTrue(houseRow.waitForExistence(timeout: 5))

        app.tabBars.buttons["Memories"].tap()
        let photo = app.descendants(matching: .any).matching(identifier: "memory.photo").firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 15))
        app.buttons["Library options"].tap()
        app.buttons["Select"].tap()
        photo.tap()
        app.buttons["Selected photo information"].tap()
        app.buttons["Edit tags"].tap()
        app.buttons["House tag"].tap()
        let tag = app.switches[house]
        XCTAssertTrue(tag.waitForExistence(timeout: 5))
        tag.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        XCTAssertEqual(tag.value as? String, "1")
        app.navigationBars["Tags"].buttons["Done"].tap()
        app.buttons["Edit tags"].tap()
        app.buttons["House tag"].tap()
        XCTAssertTrue(tag.waitForExistence(timeout: 5))
        XCTAssertEqual(tag.value as? String, "1")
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
        XCTAssertTrue(app.staticTexts["entity.information.title"].waitForExistence(timeout: 10)
                      && app.staticTexts["entity.information.title"].label == person)
        XCTAssertFalse(app.staticTexts["Status"].exists)
        XCTAssertFalse(app.staticTexts["Date of Death"].exists)
        XCTAssertFalse(app.staticTexts["ID"].exists)
        app.buttons["Edit"].tap()
        XCTAssertTrue(app.buttons["Male"].isSelected)
        XCTAssertEqual(app.switches["Date of birth accurate"].value as? String, "1")
        app.navigationBars.buttons["Cancel"].tap()
        app.navigationBars.buttons["Entities"].tap()
        app.buttons["Families"].tap()
        app.staticTexts[family].tap()
        XCTAssertTrue(app.staticTexts["entity.information.title"].waitForExistence(timeout: 10)
                      && app.staticTexts["entity.information.title"].label == family)
        XCTAssertTrue(app.staticTexts[person].exists)
        XCTAssertFalse(app.staticTexts["Date Vanished"].exists)
        app.buttons["Edit"].tap()
        let deleteFamily = app.buttons["Delete family"]
        for _ in 0..<10 where !deleteFamily.isHittable { app.swipeUp() }
        deleteFamily.tap()
        app.alerts.buttons["Cancel"].tap()
        deleteFamily.tap()
        app.alerts.buttons["Delete family"].tap()
        XCTAssertTrue(app.buttons["Families"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts[family].exists)
        app.buttons["People"].tap()
        app.staticTexts[person].tap()
        app.buttons["Edit"].tap()
        let deletePerson = app.buttons["Delete person"]
        for _ in 0..<8 where !deletePerson.isHittable { app.swipeUp() }
        deletePerson.tap()
        app.alerts.buttons["Delete person"].tap()
        XCTAssertTrue(app.buttons["People"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts[person].exists)
    }

    func testTimelineEventCanBeSavedAndDeleted() {
        let app = launch(arguments: ["-KFTab", "timeline"])
        app.buttons["Add event"].tap()
        let input = app.descendants(matching: .any)["event.description"]
        XCTAssertTrue(input.waitForExistence(timeout: 10))
        input.tap()
        let description = "Test event \(UUID().uuidString.prefix(6))"
        input.typeText(description)
        let alias = "Test alias \(UUID().uuidString.prefix(6))"
        app.textFields["Alias"].tap()
        app.textFields["Alias"].typeText(alias)
        let note = app.descendants(matching: .any)["event.note"]
        note.tap()
        note.typeText("Test event note")
        app.navigationBars.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts[description].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts[alias].exists)
        app.staticTexts[description].tap()
        XCTAssertTrue(app.navigationBars[description].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Test event note"].exists)
        app.buttons["Edit"].tap()
        let delete = app.buttons["Delete event"]
        for _ in 0..<5 where !delete.isHittable { app.swipeUp() }
        delete.tap()
        app.alerts.buttons["Delete event"].tap()
        XCTAssertTrue(app.navigationBars["Timeline"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts[description].exists)
    }

    func testDocumentTagPickerStaysOpenUntilDone() {
        let app = launch(arguments: ["-KFTab", "entities"])
        let alias = "Tag \(UUID().uuidString.prefix(6))"
        app.buttons["Add entity"].tap()
        app.buttons["Add family"].tap()
        let name = app.textFields["Family name"]
        name.tap()
        name.typeText(alias)
        app.navigationBars.buttons["Save"].tap()
        app.terminate()

        app.launchArguments = ["-KFTab", "documents", "-KFOpenFirst"]
        app.launch()
        let information = app.buttons["Show details"]
        XCTAssertTrue(information.waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["Edit tags"].exists)
        information.tap()
        let edit = app.buttons["Edit tags"]
        for _ in 0..<8 where !edit.isHittable { app.swipeUp() }
        XCTAssertTrue(edit.isHittable)
        edit.tap()
        let picker = app.navigationBars["Tags"]
        XCTAssertTrue(picker.waitForExistence(timeout: 10))
        let tag = app.switches[alias]
        XCTAssertTrue(tag.waitForExistence(timeout: 10))
        let control = tag.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5))
        control.tap()
        XCTAssertTrue(picker.exists)
        XCTAssertEqual(tag.value as? String, "1")
        control.tap()
        XCTAssertTrue(picker.exists)
        XCTAssertEqual(tag.value as? String, "0")
        picker.buttons["Done"].tap()
        XCTAssertTrue(picker.waitForNonExistence(timeout: 10))
    }

    func testMemoriesBatchInformationClosesSelection() {
        let app = launch(arguments: ["-KFTab", "memories", "-KFSeedPhotoFixtures"])
        let photo = app.descendants(matching: .any).matching(identifier: "memory.photo").firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["Selected photo information"].exists)
        XCTAssertFalse(app.navigationBars.buttons["Personal"].exists)
        app.buttons["Library options"].tap()
        app.buttons["Select"].tap()
        let done = app.navigationBars.buttons["Done"]
        XCTAssertTrue(done.exists)
        let information = app.buttons["Selected photo information"]
        XCTAssertTrue(information.exists)
        XCTAssertLessThan(information.frame.midX, done.frame.midX)
        XCTAssertFalse(information.isEnabled)
        photo.tap()
        information.tap()
        XCTAssertTrue(app.buttons["Edit audience"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Edit tags"].exists)
        app.navigationBars.buttons["Close"].tap()
        XCTAssertTrue(app.buttons["Library options"].waitForExistence(timeout: 10))
        XCTAssertFalse(done.exists)
    }

    func testBatchPhotoDeleteRequiresConfirmation() {
        let app = launch(arguments: ["-KFTab", "memories", "-KFSeedPhotoFixtures"])
        let photos = app.descendants(matching: .any).matching(identifier: "memory.photo")
        XCTAssertTrue(photos.firstMatch.waitForExistence(timeout: 15))
        let selectedLabel = photos.firstMatch.label
        app.buttons["Library options"].tap()
        app.buttons["Select"].tap()
        photos.firstMatch.tap()
        app.buttons["Selected photo information"].tap()
        let delete = app.buttons["Delete all selected"]
        XCTAssertTrue(delete.waitForExistence(timeout: 10))
        delete.tap()
        let confirmation = app.alerts["Delete all selected?"]
        XCTAssertTrue(confirmation.exists)
        confirmation.buttons["Cancel"].tap()
        XCTAssertTrue(delete.exists)
        delete.tap()
        confirmation.buttons["Delete"].tap()
        XCTAssertTrue(app.buttons["Library options"].waitForExistence(timeout: 10))
        XCTAssertFalse(photos.matching(NSPredicate(format: "label == %@", selectedLabel)).firstMatch.exists)
    }

    func testMemoriesGrid() {
        let app = launch(arguments: ["-KFTab", "memories", "-KFSeedPhotoFixtures"])
        let grid = app.descendants(matching: .any)["memories.grid"].waitForExistence(timeout: 20)
        let photo = app.descendants(matching: .any)["memory.photo"].waitForExistence(timeout: 10)
        XCTAssertTrue(grid)
        XCTAssertTrue(photo)
    }

    func testFirstRowThumbnailsOpenTheirOwnPhotos() {
        var arguments = ["-KFTab", "memories", "-KFVerifyPhotoSelection"]
        #if targetEnvironment(simulator)
        arguments.append("-KFSeedPhotoFixtures")
        #endif
        let app = launch(arguments: arguments)
        let photos = app.descendants(matching: .any).matching(identifier: "memory.photo")
        XCTAssertTrue(photos.element(boundBy: 2).waitForExistence(timeout: 20))
        let firstRowY = photos.firstMatch.frame.midY
        let firstRow = photos.allElementsBoundByIndex.filter {
            abs($0.frame.midY - firstRowY) < 1
        }.sorted { $0.frame.minX < $1.frame.minX }
        XCTAssertGreaterThanOrEqual(firstRow.count, 3)
        for photo in firstRow.prefix(3) {
            guard let id = photo.value as? String, UUID(uuidString: id) != nil else {
                return XCTFail("The thumbnail has no photo ID")
            }
            photo.tap()
            let close = app.buttons["Close"]
            XCTAssertTrue(close.waitForExistence(timeout: 5))
            let image = app.images["photo.image.\(id)"]
            XCTAssertTrue(image.waitForExistence(timeout: 5))
            XCTAssertTrue(image.isHittable, "The selected photo should be visible in the viewer")
            close.tap()
        }
    }

    func testOpenFirstPhoto() {
        let app = launch(arguments: ["-KFTab", "memories", "-KFOpenFirst", "-KFSeedPhotoFixtures"])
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
