// @copyright André Trettin

import XCTest

class MasterRPGUITestCase: XCTestCase {
    @MainActor
    func launchPreparedApp() -> XCUIApplication {
        continueAfterFailure = false

        let app = XCUIApplication()
        app.launchArguments = [
            "-disable-tips",
            "-allowCloudKitSync", "0",
            // An empty in-memory library, so the first-launch prompt below installs the same example
            // data on every launch and nothing a test creates is left on the simulator.
            "-uiTestingStore",
            "-AppleLanguages", "(en)",
            "-AppleLocale", "en_US"
        ]
        app.launch()

        let initialize = app.buttons["Initialize"]
        XCTAssertTrue(initialize.waitForExistence(timeout: 20), "The first-launch prompt did not appear.")
        initialize.tap()
        let installed = app.buttons["OK"]
        XCTAssertTrue(installed.waitForExistence(timeout: 60), "The example data was not installed.")
        installed.tap()

        addTeardownBlock { [weak self, weak app] in
            guard let self, let app, self.testRun?.failureCount ?? 0 > 0 else { return }
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.lifetime = .keepAlways
            self.add(attachment)
        }
        return app
    }

    /// Opens a module's root page. A wide layout has a tab for every module. The compact layout has
    /// tabs for the game, adventures, characters and search only, and reaches the other modules
    /// through the grid on the Editors tab.
    @MainActor
    func openModule(
        token: String,
        title: String,
        app: XCUIApplication,
        timeout: TimeInterval = 15
    ) {
        let identifiedTab = app.descendants(matching: .any)
            .matching(identifier: "module.tab.\(token)")
            .firstMatch
        if identifiedTab.waitForExistence(timeout: 2) {
            identifiedTab.tap()
            return
        }

        // iOS 27 does not always expose a tab label's identifier on the tab-bar button.
        let titledTab = app.tabBars.buttons[title].firstMatch
        if titledTab.exists {
            titledTab.tap()
            return
        }

        let sidebarToggle = app.buttons["ToggleSideBar"].firstMatch
        if sidebarToggle.exists && sidebarToggle.isHittable {
            sidebarToggle.tap()
            if identifiedTab.waitForExistence(timeout: 5) {
                identifiedTab.tap()
                return
            }
        }

        let editorsTab = app.tabBars.buttons["Editors"].firstMatch
        XCTAssertTrue(editorsTab.waitForExistence(timeout: timeout), "The Editors tab is missing.")
        editorsTab.tap()

        let gridButton = app.buttons["module.editor.\(token)"].firstMatch
        if !gridButton.waitForExistence(timeout: 3) {
            // The tab reopens the module of the last run; tapping it again goes back to the grid.
            editorsTab.tap()
        }
        XCTAssertTrue(gridButton.waitForExistence(timeout: timeout), "The grid has no \(title) module.")
        gridButton.tap()
    }

    /// Opens a module and taps its add-item action.
    @MainActor
    func addItem(token: String, title: String, app: XCUIApplication) {
        openModule(token: token, title: title, app: app)

        let listIdentifier = "module.list.\(token)"
        let list = app.descendants(matching: .any)
            .matching(identifier: listIdentifier)
            .firstMatch
        XCTAssertTrue(
            list.waitForExistence(timeout: 15),
            "The \(title) module did not display its list."
        )

        let addItem = app.buttons["Add Item"].firstMatch
        XCTAssertTrue(
            addItem.waitForExistence(timeout: 10),
            "The \(title) module has no add-item action."
        )
        addItem.tap()
    }

    /// For the modules whose item is a file: adding one opens it with its importer, not the name editor.
    @MainActor
    func assertModuleNavigationAndImportAction(
        token: String,
        title: String,
        importer: String,
        app: XCUIApplication
    ) {
        addItem(token: token, title: title, app: app)

        XCTAssertTrue(
            app.buttons[importer].firstMatch.waitForExistence(timeout: 15),
            "Creating a \(title) item did not offer to import its file."
        )
    }

    @MainActor
    func assertModuleNavigationAndCreateAction(
        token: String,
        title: String,
        app: XCUIApplication,
        persistsItem: Bool = false
    ) {
        addItem(token: token, title: title, app: app)

        let keyboardSetupContinue = app.buttons["Continue"].firstMatch
        if keyboardSetupContinue.waitForExistence(timeout: 2), keyboardSetupContinue.isHittable {
            keyboardSetupContinue.tap()
        }

        // By identifier: the first text field of an editor can be a property such as the tags.
        let nameField = app.descendants(matching: .any)
            .matching(identifier: "item.editor.name")
            .firstMatch
        XCTAssertTrue(
            nameField.waitForExistence(timeout: 15),
            "Creating a \(title) item did not open the header editor."
        )

        let clearName = app.buttons["Clear name"].firstMatch
        if clearName.exists && clearName.isHittable {
            clearName.tap()
        }

        let name = "UI \(title) \(UUID().uuidString.prefix(6))"
        nameField.tap()
        nameField.typeText(name)

        let save = app.buttons["Save"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        XCTAssertTrue(save.isEnabled)

        if persistsItem {
            save.tap()
            XCTAssertTrue(
                app.staticTexts[name].firstMatch.waitForExistence(timeout: 15),
                "The saved \(title) item did not appear after the editor action."
            )
        } else {
            let cancel = app.buttons["Cancel"].firstMatch
            XCTAssertTrue(cancel.waitForExistence(timeout: 5))
            cancel.tap()
            XCTAssertTrue(
                cancel.waitForNonExistence(timeout: 10),
                "Cancelling the \(title) editor did not dismiss it."
            )
        }
    }
}
