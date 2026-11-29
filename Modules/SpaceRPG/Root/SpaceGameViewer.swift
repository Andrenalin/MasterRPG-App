// @copyright André Trettin

#if !os(tvOS) && !os(visionOS)
import CoreRPG
import SwiftUI

/// The 3D object the game shows on iOS and macOS. Keyed by item, file version and retry like
/// `ViewerRootView`: without it a replaced file kept showing the old model and a failed load
/// could not be tried again. See CODE_AUDIT_30 §5.21.
struct SpaceGameViewer: View {
    let root: SpaceRootModel
    let itemId: UUID

    @State private var loadAttempt = 0

    var body: some View {
        SpaceViewer(root: root, id: itemId, isModal: false, retry: { loadAttempt += 1 })
            .id(SpaceViewerLoadKey(id: itemId, version: root.itemController.itemOrEmpty(for: itemId).version, attempt: loadAttempt))
    }
}
#endif
