// @copyright André Trettin

import CoreRPG
import SwiftUI

/// The empty drop area's button: opens the Audio list to choose one.
struct EmptyDropButton: View {
    let selectionModel: ItemSelectionModel

    @Environment(AudioRootModel.self) private var root
    @Environment(AppWindowSizeModel.self) private var appSizeModel
    @Environment(\.navigator) private var navigator
    @Environment(ScenesManager.self) private var scenesManager

    var body: some View {
        Button {
            root.itemSelectionModel = selectionModel
#if os(macOS)
            scenesManager.openWindow(SceneId(rawValue: NetworkModules.audio.linkWindowId))
#else
            navigator.navigate(to: SelectionRoute.selection, method: .managedSheet)
#endif
        } label: {
            VStack {
                if appSizeModel.mode == .regular {
                    Text("Drop \(root.configurable.module.title)", bundle: .module)

                    Image(systemName: "square.and.arrow.down")
                        .imageScale(.large)
                }
                Text(chooseText, bundle: .module)
            }
            .padding(.horizontal, 12)
        }
        .contentShape(.rect)
    }

    private var chooseText: LocalizedStringKey {
#if os(macOS)
        "Open \(root.configurable.module.title)"
#else
        "Choose \(root.configurable.module.title)"
#endif
    }
}

#Preview(traits: .mockData) {
    EmptyDropButton(selectionModel: ItemSelectionModel())
        .environment(AppWindowSizeModel())
        .environment(ScenesManager())
}
