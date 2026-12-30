// @copyright André Trettin

import AppIntentsTesting
import XCTest

/// `NavigateIntent` and its `NavigationOption` `AppEnum`.
@available(iOS 27, macOS 27, *)
final class NavigateIntentTests: AppIntentsUITestCase {
    /// Every `NavigationOption` case and the accessibility token of its module. Modules with a
    /// list show `module.list.<token>`; the others (game, search) are checked by their selected tab.
    private static let options: [(rawValue: String, token: String?, hasList: Bool)] = [
        ("adventure", "ADVENTURES", true),
        ("audio", "AUDIOS", true),
        ("character", "VALUES", true),
        ("dice", "DICE", true),
        ("game", "GAME", false),
        ("map", "MAPS", true),
        ("pdf", "PDFS", true),
        ("photo", "PHOTOS", true),
        ("rule", nil, false),
        ("search", "SEARCH", false),
        ("space", "SPACES", true),
        ("table", "TABLES", true),
        ("weather", "WEATHERS", true)
    ]

    func testNavigationOptionExposesEveryCase() {
        let option = definitions.enums["NavigationOption"]
        XCTAssertEqual(option.typeIdentifier, "NavigationOption")
        for (rawValue, _, _) in Self.options {
            XCTAssertEqual(option.makeCase(rawValue).rawValue, rawValue)
        }
    }

    func testNavigateRunsForEveryOption() async {
        for (rawValue, _, _) in Self.options {
            do {
                try await definitions.intents["NavigateIntent"].makeIntent(navigationOption: rawValue).run()
            } catch {
                XCTFail("\(rawValue): \(error)")
            }
        }
    }

    func testNavigateShowsTheRequestedModule() async throws {
        for (rawValue, token, hasList) in Self.options {
            guard let token else { continue }
            try await definitions.intents["NavigateIntent"].makeIntent(navigationOption: rawValue).run()

            if hasList {
                let list = app.descendants(matching: .any)
                    .matching(identifier: "module.list.\(token)")
                    .firstMatch
                XCTAssertTrue(list.waitForExistence(timeout: 15), "Navigating to \(rawValue) did not show \(token).")
            } else {
                await eventually("Navigating to \(rawValue) did not select the \(token) tab.") {
                    isModuleTabSelected(token: token, title: token.capitalized)
                }
            }
        }
    }

    func testNavigateAcceptsAnEnumCase() async throws {
        let value = definitions.enums["NavigationOption"].makeCase("map")
        try await definitions.intents["NavigateIntent"].makeIntent(navigationOption: value).run()

        let list = app.descendants(matching: .any).matching(identifier: "module.list.MAPS").firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 15), "Navigating to the map case did not show the maps.")
    }

    // MARK: Search

    /// The app-level iOS 27 search intent fills the cross-module search and shows its tab.
    /// See CODE_AUDIT_AppIntents §4.1.
    func testAppLevelSearchShowsTheSearchTab() async throws {
        try await definitions.intents["SearchInAppIntent"].makeIntent(criteria: "dragon").run()

        await eventually("The app-level search did not select the search tab.") {
            isModuleTabSelected(token: "SEARCH", title: "Search")
        }
    }

    /// Its twin for the OS 26 schema, the only other type of the app that claims a system search.
    /// See CODE_AUDIT_32 §4.1.
    func testSystemSearchShowsTheSearchTab() async throws {
        try await definitions.intents["SystemSearchIntent"].makeIntent(criteria: "dragon").run()

        await eventually("The system search did not select the search tab.") {
            isModuleTabSelected(token: "SEARCH", title: "Search")
        }
    }
}
