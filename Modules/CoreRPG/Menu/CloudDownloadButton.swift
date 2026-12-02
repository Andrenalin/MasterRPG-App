// @copyright André Trettin

import SwiftUI

/// Opens the download of the files of the module's items. Only for modules that keep files
/// (audio, PDF, photo, 3D space), and not while a game runs: replacing a URL changes the
/// permanent library.
struct CloudDownloadButton: View {
    let root: any ItemRootControllable

    var body: some View {
        if root.itemControllable.fileUrlDataController != nil {
            Button {
                root.navigationModel.triggerCloudDownload = true
            } label: {
                Label {
                    Text("Download All Files…", bundle: .module)
                } icon: {
                    Image(systemName: "icloud.and.arrow.down")
                }
            }
            .disabled(root.itemControllable.itemDataModel.isGameMode)
        }
    }
}

#Preview { CloudDownloadButton(root: ItemRootController.fake) }
