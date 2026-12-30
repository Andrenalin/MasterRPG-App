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
    /// The current pan and zoom, applied inside this view's own `GraphicsContext`. A Canvas the size of the whole map that an
    /// ancestor scales is rasterized at that size and then stretched or shrunk, so its lines drift off the picture at some zoom
    /// levels. The room canvases are drawn like this one for the same reason (see `MapRoomCanvas`).
    let transform: ViewportTransform
    /// The visible viewport: the Canvas is framed and rasterized at this size, not at the size of the map.
    let viewportSize: CGSize

    private var showsOutlines: Bool {
        session.mapMode == .edit && session.displayMode != .player && !session.configuration.isTileEditor
    }

    var body: some View {
        let structures = session.structures
        let editedId = session.editEntries.entries.first?.id
        let cover = session.workingCopy?.displayConfig.tileCoordinates ?? []
        let coverId = session.workingCopy?.displayConfig.id
        // The walls, doors or windows `+` found, dashed blue, while the editor draws that type; the one whose menu is open is
        // drawn thicker.
        let pending = session.wallSuggestions.pending(for: session.drawingType)
        let selectedId = session.wallSuggestions.selectedId
        let selectedIds = Set(session.selectedStructureIds)
        let canvasSize = session.canvasSize
        Canvas(opaque: false, colorMode: .nonLinear, rendersAsynchronously: false) { context, _ in
            guard showsOutlines else { return }
            // Translate then scale, like `ViewportGeometry.viewportPoint`: `content * scale + offset`. Everything below stays in
            // map coordinates, and the lines keep their width on the screen.
            context.translateBy(x: transform.offset.x, y: transform.offset.y)
            context.scaleBy(x: transform.scale, y: transform.scale)
            let lineWidth = 2 / max(transform.scale, 0.0001)
            for entry in structures where entry.id != editedId {
                // A fill has no outline of its own in the game; the editor draws it violet, a wall yellow, a door red and a window blue.
                // Only the type being drawn keeps its colour, thicker; the other types are grey.
                let path = Self.path(of: entry.coordinates)
                let isHighlighted = entry.roomType.isHighlighted(by: session.highlightedType)
                let color = entry.roomType.editorColor(highlighting: session.highlightedType)
                if entry.isFill { context.fill(path, with: .color(color.opacity(isHighlighted ? 0.18 : 0.08))) }
                // While furniture is drawn, the solids of each piece show what it is: its legs, back and arms.
                if entry.isFurniture, session.drawingType == .furniture {
                    var solids = Path()
                    for part in MapFurnitureShape.parts(of: entry, forCanvas: canvasSize) {
                        solids.addPath(Self.path(of: part.coordinates))
                    }
                    context.stroke(solids, with: .color(color.opacity(0.6)), lineWidth: lineWidth * 0.5)
                }
                // The walls or doors picked together (those along a room): filled and thick, so the group is plain to see.
                let isSelected = selectedIds.contains(entry.id)
                if isSelected { context.fill(path, with: .color(color.opacity(0.55))) }
                // The lines that join the loops of a fill are no outline.
                let outline = entry.isFill ? MapFillOutline.cachedPath(of: entry.coordinates) : path
                context.stroke(
                    outline,
                    with: .color(color.opacity(isHighlighted ? 0.9 : 0.5)),
                    lineWidth: isSelected ? lineWidth * 3 : (isHighlighted ? lineWidth * 1.5 : lineWidth)
                )
            }
            // The cover tile, while the editor draws that type: it is no entry, so it is not among the structures. The one being
            // edited is left out like them.
            if cover.count >= 2, session.drawingType == .cover, editedId != coverId {
                let path = Self.path(of: cover)
                context.fill(path, with: .color(MapRoomType.cover.editorColor.opacity(0.18)))
                context.stroke(path, with: .color(MapRoomType.cover.editorColor.opacity(0.9)), lineWidth: lineWidth * 1.5)
            }
            for wall in pending {
                let width = wall.id == selectedId ? lineWidth * 2 : lineWidth
                // A room is an area: a light fill shows what a tap or double tap hits.
                if wall.roomType == .room {
                    context.fill(Self.path(of: wall.coordinates), with: .color(.blue.opacity(wall.id == selectedId ? 0.25 : 0.12)))
                }
                context.stroke(
                    wall.isFill ? MapFillOutline.cachedPath(of: wall.coordinates) : Self.path(of: wall.coordinates),
                    with: .color(.blue),
                    style: StrokeStyle(lineWidth: width, dash: [width * 4, width * 3])
                )
            }
        }
        .frame(width: viewportSize.width, height: viewportSize.height, alignment: .topLeading)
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
        let entryIds = session.textureStructureIds
        guard let entryId = entryIds.first else { return }
        // Several walls or doors picked together get it all at once.
        if entryIds.count > 1 {
            session.route(.setStructuresTexture(entryIds: entryIds, photoId: photoId))
            return
        }
        // A room's texture is its floor; a wall, door or window wears it on its faces.
        if session.workingCopy?[entryId].isRoom == true {
            session.route(.setFloorTexture(entryId: entryId, photoId: photoId))
        } else {
            session.route(.setStructureTexture(entryId: entryId, photoId: photoId))
        }
    }
}
