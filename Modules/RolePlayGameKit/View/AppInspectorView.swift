// @copyright André Trettin

import CoreRPG
import SwiftUI
import AdventureRPG

struct AppInspectorView: View {
    let module: NetworkModules
    
    @Environment(AppModel.self) private var appModel
    
    var body: some View {
        let _ = Self.printViewChangesOnlyInDebug()
        ModuleInspectorView(rootController: rootController)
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
