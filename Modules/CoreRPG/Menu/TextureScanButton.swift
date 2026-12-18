// @copyright André Trettin

import SwiftUI

/// Opens the module's scan of its items for textures (the Photo library), for the modules that have one. Not while a
/// game runs: the scan adds items to the permanent library.
struct TextureScanButton: View {
    let root: any ItemRootControllable

    var body: some View {
        if root.viewControllable.supportsTextureScan {
            Button {
                root.navigationModel.triggerTextureScan = true
            } label: {
                Label {
                    Text("Scan for Textures…", bundle: .module)
                } icon: {
                    Image(systemName: "square.grid.3x3.topleft.filled")
                }
            }
            .disabled(root.itemControllable.itemDataModel.isGameMode)
        }
    }
}

#Preview { TextureScanButton(root: ItemRootController.fake) }
