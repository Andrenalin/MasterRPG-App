// @copyright André Trettin

#if !os(tvOS)

import SwiftUI

/// The sheet shown while the sheet PDF is read: what is being done, and Cancel.
struct CharacterPdfImportProgressView: View {
    let model: CharacterPdfImportModel

    var body: some View {
        VStack {
            Spacer()
            ProgressView {
                Text(model.stepTitle)
            }
            Spacer()
            Button(role: .cancel) {
                model.cancel()
            } label: {
                Text("Cancel", bundle: .module)
            }
            .buttonStyle(.bordered)
        }
        .interactiveDismissDisabled()
        .accessibilityElement(children: .contain)
    }
}

#endif
