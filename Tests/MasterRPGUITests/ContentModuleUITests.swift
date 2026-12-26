// @copyright André Trettin

import FoundationModels
import XCTest

final class ContentModuleUITests: MasterRPGUITestCase {
    @MainActor
    func testAdventureAskAIAccessoryAcceptsKeyboardInput() throws {
        try XCTSkipUnless(
            SystemLanguageModel.default.isAvailable,
            "Ask AI needs Apple Intelligence, which this machine does not offer."
        )
        let app = launchPreparedApp()
        openModule(token: "ADVENTURES", title: "Adventure", app: app)

        let adventure = app.staticTexts["00 Adventure"].firstMatch
        XCTAssertTrue(adventure.waitForExistence(timeout: 15))
        adventure.tap()

        let askAI = app.buttons["Ask AI"].firstMatch
        XCTAssertTrue(askAI.waitForExistence(timeout: 15))
        XCTAssertTrue(askAI.isHittable)
        askAI.tap()

        // By identifier: the placeholder that names the field is gone once something is typed.
        let prompt = app.textFields["generator.askAI.prompt"].firstMatch
        XCTAssertTrue(prompt.waitForExistence(timeout: 10))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))

        let request = "Create a mysterious encounter"
        prompt.typeText(request)
        XCTAssertEqual(prompt.value as? String, request)
    }

    @MainActor
    func testAdventureNavigationAndCreateAction() {
        let app = launchPreparedApp()
        assertModuleNavigationAndCreateAction(
            token: "ADVENTURES",
            title: "Adventure",
            app: app,
            persistsItem: true
        )
    }

    @MainActor
    func testCharacterNavigationAndCreateAction() {
        let app = launchPreparedApp()
        assertModuleNavigationAndCreateAction(
            token: "VALUES",
            title: "Character",
            app: app
        )
    }

    @MainActor
    func testMapNavigationAndCreateAction() {
        let app = launchPreparedApp()
        assertModuleNavigationAndCreateAction(
            token: "MAPS",
            title: "Map",
            app: app
        )
    }

    @MainActor
    func testWeatherNavigationAndCreateAction() {
        let app = launchPreparedApp()
        assertModuleNavigationAndCreateAction(
            token: "WEATHERS",
            title: "Weather",
            app: app
        )
    }

    @MainActor
    func testPDFNavigationAndCreateAction() {
        let app = launchPreparedApp()
        assertModuleNavigationAndImportAction(
            token: "PDFS",
            title: "Pdf",
            importer: "Import File",
            app: app
        )
    }

    @MainActor
    func testTableNavigationAndCreateAction() {
        let app = launchPreparedApp()
        assertModuleNavigationAndCreateAction(
            token: "TABLES",
            title: "Table",
            app: app
        )
    }

    @MainActor
    func testAudioNavigationAndCreateAction() {
        let app = launchPreparedApp()
        assertModuleNavigationAndImportAction(
            token: "AUDIOS",
            title: "Audio",
            importer: "Import File",
            app: app
        )
    }

    @MainActor
    func testDiceNavigationAndCreateAction() {
        let app = launchPreparedApp()
        assertModuleNavigationAndCreateAction(
            token: "DICE",
            title: "Dice",
            app: app
        )
    }

    @MainActor
    func testPhotoNavigationAndCreateAction() {
        let app = launchPreparedApp()
        assertModuleNavigationAndImportAction(
            token: "PHOTOS",
            title: "Photo",
            importer: "Importer",
            app: app
        )
    }

    @MainActor
    func testSpaceNavigationAndCreateAction() {
        let app = launchPreparedApp()
        assertModuleNavigationAndImportAction(
            token: "SPACES",
            title: "Space",
            importer: "Importer",
            app: app
        )
    }
}
