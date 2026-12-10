// @copyright André Trettin

import CoreRPG
import SwiftUI
import AdventureRPG

struct AppInspectorView: View {
    let module: NetworkModules
    
    /// The gap above the first module picker, the same as the one between the stacked pickers.
    /// The game's module list has it as `GameScreenModel.mapOverlaySpacing`; an inspector beside
    /// the editor's detail view starts right at the top edge without it.
    private static let topMargin: CGFloat = 8

    @Environment(AppModel.self) private var appModel

    var body: some View {
        let _ = Self.printViewChangesOnlyInDebug()
        ModuleInspectorView(rootController: rootController)
            .padding(.top, Self.topMargin)
#if os(iOS) || os(macOS)
            // Bounded like the other inspectors: without limits the split view solver could not fit
            // the open inspector into the narrow window a folded iPhone Duo reports.
            .inspectorColumnWidth(min: 260, ideal: 300, max: 420)
#endif
    }
    
    var rootController: ItemRootController {
        appModel.itemRootController(for: module) ?? appModel.adventureRoot.rootController
    }
}

#Preview {
    AppInspectorView(module: .adventure)
        .environment(AppModel.preview)
}
