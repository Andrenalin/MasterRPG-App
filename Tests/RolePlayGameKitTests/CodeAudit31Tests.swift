// @copyright André Trettin

import CoreRPG
import Foundation
import Testing

@testable import RolePlayGameKit

@MainActor
@Suite("Code audit 31: RolePlayGameKit routing")
struct CodeAudit31RoutingTests {
    /// §5.26: an external route's `.reset` dismissed the import cover, which rolled the import back.
    @Test("An external route waits while an import holds the data-mutation token")
    func externalRouteWaitsForImport() async throws {
        let appModel = AppModel.preview
        appModel.appNavigationModel.initialRouteType = .ready
        var token: UUID?
        #expect(await awaitCondition(pollInterval: .milliseconds(20)) {
            token = appModel.beginExclusiveDataMutation()
            return token != nil
        })
        let heldToken = try #require(token)

        appModel.routeToModuleWhenReady(.map, itemId: UUID())

        #expect(appModel.pendingExternalRoute?.module == .map)
        appModel.endExclusiveDataMutation(heldToken)
        #expect(await awaitCondition { appModel.pendingExternalRoute == nil })
    }
#if os(iOS)
    /// §5.27: the split layout (iPad, regular width) has a Settings tab and no Editors tab.
    @Test("The settings route selects the Settings tab in the split layout")
    func settingsRouteInSplitLayout() {
        let appModel = AppModel.preview
        let router = WindowRouter(appModel: appModel, role: .game)
        appModel.isCompactGameWindow = false

        let actions = router.actions(for: .settings)

        #expect(actions.count == 1)
        #expect(router.actions(for: .generators(nil, nil)).isEmpty)
        appModel.isCompactGameWindow = true
        #expect(router.actions(for: .settings).count == 3)
    }
#endif
}

/// CODE_AUDIT_31 §5.47: names are text, not HTML.
@Suite("Code audit 31: Foundry names")
struct CodeAudit31FoundryNameTests {
    @Test("A name with angle brackets keeps them; entities are decoded")
    func nameKeepsAngleBrackets() {
        #expect(FoundryMappingState.inertScalarText("Potion <Greater>") == "Potion <Greater>")
        #expect(FoundryMappingState.inertScalarText("Salt &amp; Pepper") == "Salt & Pepper")
        // CODE_AUDIT_29 §6.1 still holds: script blocks and HTML markup go.
        #expect(FoundryMappingState.inertScalarText("guarded<script>leak()</script>") == "guarded")
        #expect(FoundryMappingState.inertScalarText("<b>Bold</b> name") == "Bold name")
    }
}
