// @copyright André Trettin

#if os(visionOS)
import CoreRPG
import MapRPG
import RealityKit
import SwiftUI

/// The map editor's 3D preview on visionOS: a volume that shows the map the way the game master
/// sees it on the table, with the map's rooms and pins.
///
/// It is the table without the game: no seats, no dice, no TabletopKit session and no SharePlay,
/// and no gesture touches a pin or a room. The model it builds registers nowhere and never reads
/// the game's map or writes to it, so closing the window leaves everything as it was. The
/// editor hands over a snapshot (`MapTablePreviewModel`); the window closes itself when the
/// editor takes it back.
public struct GameTablePreviewView: View {
    let root: GameRoot

    @Environment(\.dismissWindow) private var dismissWindow

    public init(root: GameRoot) {
        self.root = root
    }

    public var body: some View {
        let preview = root.mapRoot.tablePreview
        Group {
            if let map = preview.map {
                // A new snapshot builds a new table: moving one model's entities into the next
                // scene is what left the flat table black (see `GameTableView` on iOS).
                GameTablePreviewVolume(root: root, map: map, displayMode: preview.displayMode)
                    .id(preview.revision)
            }
        }
        .onChange(of: preview.map == nil) { _, hasNoMap in
            guard hasNoMap else { return }
            dismissWindow(id: SceneId.mapTablePreview.rawValue)
        }
    }
}

private struct GameTablePreviewVolume: View {
    let root: GameRoot
    let map: MapModel
    let displayMode: MapDisplayMode

    @State private var game: GameTableModel?

    var body: some View {
        GeometryReader3D { proxy in
            if let game {
                RealityView { content in
                    content.add(game.renderer.root)
                    placeTable(of: game, in: content, proxy: proxy)
                } update: { content in
                    // Keeps the table on the floor of the volume when the person resizes it.
                    placeTable(of: game, in: content, proxy: proxy)
                }
            }
        }
        .task {
            await loadGame()
        }
        .onChange(of: displayMode) { _, newValue in
            game?.displayMode = newValue
        }
    }

    private func placeTable(of game: GameTableModel, in content: RealityViewContent, proxy: GeometryProxy3D) {
        let volumeBounds = content.convert(proxy.frame(in: .local), from: .local, to: .scene)
        game.renderer.placeTable(bottomY: volumeBounds.min.y)
    }

    private func loadGame() async {
        let model = GameTableModel(mapRoot: root.mapRoot, photoRoot: root.photoRoot)
        // Before anything else, so that nothing of the model reads or writes the game's map.
        model.previewMap = map
        await model.renderer.loadAssets()
        guard !Task.isCancelled else { return }

        // Seen as the game master sees the map, with the editor's display mode as lens.
        model.isGameMaster = true
        model.displayMode = displayMode
        game = model

        await model.handleMapChange(isGameMaster: true)
        guard !Task.isCancelled else { return }
        model.resetReshare()
        model.syncPawnsWithMapPins()
    }
}

#endif
