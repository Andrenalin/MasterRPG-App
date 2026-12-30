// @copyright André Trettin

#if !os(tvOS)
import SwiftUI

/// The Story View as a window of its own: Apple Vision Pro plays a Solo Game at the table, which has no sidebar for it. See
/// CODE_AUDIT_32 §5.16.
struct CoMasterStoryWindowView: View {
    let root: GameRoot

    var body: some View {
        if let coMaster = root.gameModel.coMaster {
            CoMasterStoryView(root: root, model: coMaster)
        } else {
            ContentUnavailableView {
                Label {
                    Text("No Story", bundle: .module)
                } icon: {
                    Image(systemName: "book.closed")
                }
            }
        }
    }
}
#endif
