// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import SwiftUI

/// What became of "Create 3D Landscape" or "Remove 3D Landscape", as a glass card in the middle of the map's detail view.
/// The 2D picture looks the same afterwards, so the card says it, and offers the 3D preview for a new landscape.
struct MapPictureTerrainCardOverlay: View {
    let root: MapRootModel
    let model: MapModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let card = root.pictureTerrainModel.card(for: model)
        ZStack {
            if let card {
                MapPictureTerrainCard(root: root, model: model, card: card)
                    .transition(.scale(scale: 0.82).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(reduceMotion ? nil : .spring(duration: 0.4, bounce: 0.18), value: card)
        .task(id: MapPictureTerrainCardIdentity(mapId: model.id, card: card)) {
            guard let card else { return }
            AccessibilityNotification.Announcement(card.announcement).post()
            // The other cards stay: one until the landscape is there, one until its offer is taken or closed.
            guard card == .removed else { return }
            do {
                try await Task.sleep(for: .seconds(2))
            } catch {
                return
            }
            root.pictureTerrainModel.dismissCard(for: model.id)
        }
        .onChange(of: model.id) { oldId, _ in
            root.pictureTerrainModel.dismissCard(for: oldId)
        }
        .onDisappear {
            root.pictureTerrainModel.dismissCard(for: model.id)
        }
    }
}

private struct MapPictureTerrainCardIdentity: Equatable {
    let mapId: UUID
    let card: MapPictureTerrainModel.Card?
}

private struct MapPictureTerrainCard: View {
    let root: MapRootModel
    let model: MapModel
    let card: MapPictureTerrainModel.Card

    var body: some View {
        VStack(spacing: 12) {
            switch card {
            case .creating:
                ProgressView()
                    .controlSize(.large)
                Text("Creating 3D Landscape", bundle: .module)
                    .font(.headline)
            case .created:
                Image(systemName: "mountain.2")
                    .font(.largeTitle)
                    .accessibilityHidden(true)
                Text("3D Landscape Created", bundle: .module)
                    .font(.headline)
                MapPictureTerrainCardActions(root: root, model: model)
            case .removed:
                Image(systemName: "square.3.layers.3d.slash")
                    .font(.largeTitle)
                    .accessibilityHidden(true)
                Text("3D Landscape Removed", bundle: .module)
                    .font(.headline)
            }
        }
        .multilineTextAlignment(.center)
        .padding(24)
#if os(visionOS)
        .glassBackgroundEffect(in: .rect(cornerRadius: 24))
#else
        .glassEffect(in: .rect(cornerRadius: 24))
#endif
        .shadow(color: .black.opacity(0.18), radius: 16, y: 6)
    }
}

private struct MapPictureTerrainCardActions: View {
    let root: MapRootModel
    let model: MapModel

    @Environment(\.navigator) private var navigator
    @Environment(ScenesManager.self) private var scenesManager

    var body: some View {
        HStack {
            Button(role: .close) {
                root.pictureTerrainModel.dismissCard(for: model.id)
            }
            if root.hasTablePreview {
                Button {
                    root.pictureTerrainModel.dismissCard(for: model.id)
                    MapEditorKind.map.open(
                        model: model, root: root, navigator: navigator, scenesManager: scenesManager, showsTablePreview: true
                    )
                } label: {
                    Text("Show 3D Preview", bundle: .module)
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }
}

#endif
