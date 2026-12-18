// @copyright André Trettin

import CoreRPG
import PhotoRPG
import SwiftUI

// The walls, doors and windows of a map on the 2D canvas: their outlines in the editor, and the photo picker for the
// texture of the one being edited. A structure is edited like a room, with needles on its polygon; its texture, height
// and delete actions are in the toolbar.

/// The outlines of the walls, doors and windows in the editor, in map coordinates, over the map picture and below the room
/// boundaries and the fog. A structure is only the path of a shape on the photo: the picture underneath is its look, so the
/// 2D map never draws a texture. The outline lets the editor find and tap it. The one being edited is left out: the active
/// room layer draws it with its needles.
struct MapStructureLayer: View {
    let session: MapEditorSession
    let viewportScale: CGFloat

    private var canvasSize: CGSize { session.mapCanvasSize }

    private var showsOutlines: Bool {
        session.mapMode == .edit && session.displayMode != .player && !session.configuration.isTileEditor
    }

    var body: some View {
        let structures = session.structures
        let editedId = session.editEntries.entries.first?.id
        // The walls, doors or windows `+` found, dashed blue, while the editor draws that type; the one whose menu is open is
        // drawn thicker.
        let pending = session.wallSuggestions.pending(for: session.drawingType)
        let selectedId = session.wallSuggestions.selectedId
        Canvas { context, _ in
            guard showsOutlines else { return }
            let lineWidth = 2 / max(viewportScale, 0.0001)
            for entry in structures where entry.id != editedId {
                context.stroke(Self.path(of: entry.coordinates), with: .color(.yellow.opacity(0.8)), lineWidth: lineWidth)
            }
            for wall in pending {
                let width = wall.id == selectedId ? lineWidth * 2 : lineWidth
                // A room is an area: a light fill shows what a tap or double tap hits.
                if wall.roomType == .room {
                    context.fill(Self.path(of: wall.coordinates), with: .color(.blue.opacity(wall.id == selectedId ? 0.25 : 0.12)))
                }
                context.stroke(
                    Self.path(of: wall.coordinates),
                    with: .color(.blue),
                    style: StrokeStyle(lineWidth: width, dash: [width * 4, width * 3])
                )
            }
        }
        .frame(width: canvasSize.width, height: canvasSize.height, alignment: .topLeading)
        .allowsHitTesting(false)
    }

    private static func path(of polygon: [CGPoint]) -> Path {
        var path = Path()
        path.addLines(polygon)
        path.closeSubpath()
        return path
    }
}

/// Hosts the photo picker for "Choose Texture", which the toolbar opens for the wall, door or window being edited.
struct MapStructureTexturePicker: View {
    let session: MapEditorSession

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
            .modifier(MapStructureTextureSelectionModifier(session: session))
    }
}

/// Presents the photo picker for "Choose Texture" and writes the picked photo into the structure it was opened for.
private struct MapStructureTextureSelectionModifier: ViewModifier {
    let session: MapEditorSession

    @Environment(MapRootModel.self) private var root
#if os(macOS)
    @Environment(ScenesManager.self) private var scenesManager
#endif

    @State private var selectedPhoto = ItemSelectionModel(isSingleSelection: true, allowCollections: false)

    func body(content: Content) -> some View {
        @Bindable var session = session

        content
#if os(macOS)
            .onChange(of: session.isTextureSelectionPresented) { _, isPresented in
                guard isPresented else { return }
                root.photoRoot.itemSelectionModel = selectedPhoto
                scenesManager.openWindow(SceneId(rawValue: NetworkModules.photo.linkWindowId))
                session.isTextureSelectionPresented = false
            }
            .onChange(of: selectedPhoto.selection) {
                guard let itemId = selectedPhoto.itemId else { return }
                applyTexture(itemId)
            }
#else
            .sheet(isPresented: $session.isTextureSelectionPresented) {
                ManagedPresentationView {
                    root.viewController.photoSelection(root: root, selectionModel: selectedPhoto)
                }
            }
            .onChange(of: session.isTextureSelectionPresented) {
                guard !session.isTextureSelectionPresented, let itemId = selectedPhoto.itemId else { return }
                applyTexture(itemId)
            }
#endif
    }

    private func applyTexture(_ photoId: UUID) {
        defer { selectedPhoto.resetSelection(itemId: nil, entryId: nil) }
        guard let entryId = session.textureStructureId else { return }
        session.route(.setStructureTexture(entryId: entryId, photoId: photoId))
    }
}
