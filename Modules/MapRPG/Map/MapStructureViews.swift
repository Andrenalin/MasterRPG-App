// @copyright André Trettin

import CoreRPG
import PhotoRPG
import SwiftUI

// The walls, doors and windows of a map on the 2D canvas: drawn with their textures, selected with a tap in the editor,
// and an action menu like the pins have to choose or remove the texture.

/// The outlines of the walls, doors and windows in the editor, in map coordinates, over the map picture and below the room
/// boundaries and the fog. A structure is only the path of a shape on the photo: the picture underneath is its look, so the
/// 2D map never draws a texture. The outline lets the editor find and tap it, and shows where the next piece starts.
struct MapStructureLayer: View {
    let session: MapEditorSession
    let viewportScale: CGFloat

    private var canvasSize: CGSize { session.mapCanvasSize }

    private var showsOutlines: Bool {
        session.mapMode == .edit && session.displayMode != .player && !session.configuration.isTileEditor
    }

    var body: some View {
        let structures = session.structures
        Canvas { context, _ in
            if showsOutlines {
                for entry in structures {
                    context.stroke(Self.path(of: entry.coordinates), with: .color(.yellow.opacity(0.8)), lineWidth: 2 / max(viewportScale, 0.0001))
                }
            }
            if showsOutlines, let start = session.pendingStructureStart {
                // Where the next wall, door or window starts: the next tap ends it.
                let radius = 6 / max(viewportScale, 0.0001)
                let dot = Path(ellipseIn: CGRect(x: start.x - radius, y: start.y - radius, width: radius * 2, height: radius * 2))
                context.fill(dot, with: .color(.accentColor))
                context.stroke(dot, with: .color(.white), lineWidth: 2 / max(viewportScale, 0.0001))
            }
            if showsOutlines, let selectedId = session.selectedStructureId,
               let selected = structures.first(where: { $0.id == selectedId }) {
                context.stroke(Self.path(of: selected.coordinates), with: .color(.accentColor), lineWidth: 4 / max(viewportScale, 0.0001))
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

/// The action menu of the selected wall, door or window: a panel pointing at it, like the pin menu.
struct MapStructureViewportMenuLayer: View {
    let session: MapEditorSession
    let transform: ViewportTransform
    let viewportRectangle: CGRect
    let containerSize: CGSize

    var body: some View {
        ZStack {
            if session.mapMode == .edit, let entry = selectedEntry, let source = sourceRectangle(of: entry) {
                MapPopover(
                    source: source,
                    viewportRectangle: viewportRectangle,
                    onDismiss: { session.clearSelections() }
                ) {
                    MapStructureActionMenuRow(session: session, entry: entry)
                }
                .frame(width: containerSize.width, height: containerSize.height, alignment: .topLeading)
                .transition(.opacity)
                .zIndex(10)
            }
        }
        .modifier(MapStructureTextureSelectionModifier(session: session))
    }

    private var selectedEntry: MapEntryModel? {
        guard let id = session.selectedStructureId else { return nil }
        return session.structures.first { $0.id == id }
    }

    /// The structure's on-screen frame, at least the size of a finger, as the source of its panel.
    private func sourceRectangle(of entry: MapEntryModel) -> CGRect? {
        let geometry = session.viewport.geometry
        let corners = entry.coordinates.map { geometry.viewportPoint(fromContent: $0, transform: transform) }
        guard let box = corners.bounds, box.minX.isFinite, box.minY.isFinite, box.width.isFinite, box.height.isFinite else { return nil }
        let minimum: CGFloat = 24
        let width = max(minimum, box.width)
        let height = max(minimum, box.height)
        return CGRect(x: box.midX - width / 2, y: box.midY - height / 2, width: width, height: height)
    }
}

private struct MapStructureActionMenuRow: View {
    let session: MapEditorSession
    let entry: MapEntryModel

    var body: some View {
        HStack(spacing: MapPopoverLayout.contentInset) {
            MapPopoverButton(
                title: Text("Choose Texture", bundle: .module),
                systemImage: "photo",
                tint: .teal
            ) {
                session.isTextureSelectionPresented = true
            }
            MapPopoverButton(
                title: Text("Higher", bundle: .module),
                systemImage: "arrow.up.to.line",
                tint: .indigo
            ) {
                session.route(.stepStructureHeight(entryId: entry.id, higher: true))
            }
            MapPopoverButton(
                title: Text("Lower", bundle: .module),
                systemImage: "arrow.down.to.line",
                tint: .indigo
            ) {
                session.route(.stepStructureHeight(entryId: entry.id, higher: false))
            }
            if entry.textureId != nil {
                MapPopoverButton(
                    title: Text("Remove Texture", bundle: .module),
                    systemImage: "trash",
                    tint: .red
                ) {
                    session.route(.setStructureTexture(entryId: entry.id, photoId: nil))
                }
            }
        }
        .padding(MapPopoverLayout.contentInset)
    }
}

/// Presents the photo picker for "Choose Texture" and writes the picked photo into the selected structure.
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
        guard let entryId = session.selectedStructureId else { return }
        session.route(.setStructureTexture(entryId: entryId, photoId: photoId))
    }
}
