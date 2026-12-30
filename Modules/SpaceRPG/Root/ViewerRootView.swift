// @copyright André Trettin

import CoreRPG
import SwiftUI

struct ViewerRootView: View {
    let model: SpaceModel
    let configuration: ViewerConfiguration
    var dismissAction: (() -> Void)? = nil

    @Environment(SpaceRootModel.self) private var root

    @Environment(\.colorScheme) private var colorScheme
    @State private var loadAttempt = 0

    var body: some View {
        VStack {
#if os(tvOS)
            SpaceUnsupportedView()
#else
            SpaceViewer(root: root, id: model.id, isModal: configuration.addToolbar, retry: { loadAttempt += 1 })
                .id(SpaceViewerLoadKey(id: model.id, version: model.version, attempt: loadAttempt))
#endif
        }
        .ignoresSafeArea(.container, edges: ignoredSafeAreaEdges)
        .applyIf(configuration.addToolbar) {
            $0.toolbar {
                SpaceViewerToolbarContent(showsCloseButton: configuration.closeButton, dismissAction: dismissAction)
            }
            .navigationTitle(Text(verbatim: model.name))
            .navigationBarTitleDisplayModeAll(.inline)
        }
#if !os(visionOS)
        .background(.black.gradient)
#endif
        .environment(CacheItemListModel())
    }

    private var ignoredSafeAreaEdges: Edge.Set {
        configuration.addToolbar || configuration.isGame ? [.top, .bottom] : []
    }
}

/// A `ToolbarContent` struct, like the Weather twin, not a computed property of the view.
private struct SpaceViewerToolbarContent: ToolbarContent {
    let showsCloseButton: Bool
    var dismissAction: (() -> Void)?

    var body: some ToolbarContent {
        if showsCloseButton {
            ToolbarItem(placement: .cancellationAction) {
                SpaceCloseButtonView(dismissAction: dismissAction)
            }
        }
    }
}

private struct SpaceCloseButtonView: View {
    var dismissAction: (() -> Void)?

    @Environment(SpaceRootModel.self) private var root
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Button {
            if let dismissAction {
                dismissAction()
            } else {
                dismiss()
            }
        } label: {
            Label {
                Text("Close", bundle: .module)
            } icon: {
                Image(systemName: "xmark.circle")
            }
            .labelStyle(.iconOnly)
        }
#if os(macOS)
        .moduleForegroundStyle(root.config.module)
#else
        .moduleTint(root.config.module)
#endif
    }
}

#Preview(traits: .mockData) {
    @Previewable @Environment(SpaceRootModel.self) var root

    ViewerRootView(model: root.itemController.itemOrEmpty(for: root.itemController.itemDataModel.items[0]), configuration: ViewerConfiguration())
#if os(macOS)
        .frame(width: 800, height: 600)
#endif
}
