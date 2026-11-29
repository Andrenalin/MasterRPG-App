// @copyright André Trettin

import SwiftUI

/// The sections of the Logs window: the sharing options, the SharePlay attachments and the
/// messages. The Logs window and the game master's Players panel show the same three.
struct LogSections: View {
    let logController: LogGameController

    @State private var showAttachments = true

    var body: some View {
        // Through `GameRoot.setFeatures`, which sends the change to the players.
        // See CODE_AUDIT_30 §5.28.
        SharingOptionsSection(features: Binding(
            get: { logController.gameModel.gameControl.features },
            set: { features in
                if let root = logController.root {
                    root.setFeatures(features)
                } else {
                    logController.gameModel.gameControl.features = features
                }
            }
        ))
        AttachmentSection(logController: logController, isExpanded: $showAttachments)
        LogRowsSection(logController: logController)
    }
}
