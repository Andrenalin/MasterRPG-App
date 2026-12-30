// @copyright André Trettin

import CoreRPG
import PhotoRPG
import SwiftUI

struct RootEditCanvasMap: View {
    init(
        itemId: UUID,
        isTileEditor: Bool = false,
        initialImage: AKImage? = nil,
        initialModel: MapModel? = nil,
        loadsImage: Bool = true,
        openInEditor: (@MainActor (UUID) -> Void)? = nil
    ) {
        self.openInEditor = openInEditor
        self.itemId = itemId
        self.isTileEditor = isTileEditor
        self.loadsImage = loadsImage
        self._image = State(wrappedValue: initialImage)
        self._model = State(wrappedValue: initialModel ?? .empty(itemId))
    }
    
    let itemId: UUID
    let isTileEditor: Bool
    private let loadsImage: Bool
    /// Shows another map in place of this one, such as the village of a landscape.
    private let openInEditor: (@MainActor (UUID) -> Void)?

    @Environment(MapRootModel.self) private var root
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var image: AKImage?
    /// The playable video when the map's photo is a video; `image` is its poster frame.
    @State private var video: PhotoVideoSource?
    @State private var degrees: Double = 0
    @State private var dropPinModel = DropPinModel()
    @State private var model: MapModel

    var body: some View {
        ZStack {
            if let image {
                MapEditor(
                    editController: root.editController,
                    image: image,
                    video: video,
                    photoDegrees: degrees,
                    map: model,
                    configuration: MapEditorConfiguration(
                        mode: .edit,
                        displayMode: .master,
                        isTileEditor: isTileEditor
                    ),
                    openInEditor: openInEditor
                )
                .environment(dropPinModel)
            }
#if os(iOS)
            if model.photoId == nil {
                EmptyMapEditorView()
            }
#endif
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
#if os(iOS)
        // This root is used only by the normal and tile map editors. Keeping
        // the policy here avoids overriding game-mode status-bar ownership.
        .statusBarHidden(true)
#endif
        .onAppear {
#if os(iOS)
            root.editController.editorModel.deactivateEntryEditor = true
#endif
        }
        .onDisappear {
#if os(iOS)
            root.editController.editorModel.deactivateEntryEditor = false
#endif
        }
        .onChange(of: itemId, initial: true) {
            updateModel()
        }
        .onChange(of: mapPresentationIdentity) {
            updateModel()
        }
        .task(id: imageLoadIdentity) {
            guard loadsImage else { return }
            await reloadImage(for: imageLoadIdentity)
        }
#if !os(tvOS)
        .dropDestination(for: MapPinDropTransferable.self) { items, point in
            // A character (not one of its entries) or a photo becomes a pin.
            let dropItems = items
                .filter { $0.module == .photo || ($0.module == .value && $0.entryId == nil) }
                .map { ItemRowModel(itemId: $0.itemId, typeId: $0.module) }
            guard !dropItems.isEmpty else { return false }
            dropPinModel.point = point
            dropPinModel.items = dropItems
            return true
        } isTargeted: { inDropArea in
            dropPinModel.isTarget = inDropArea
        }
#endif
    }
    
    func updateModel() {
        let updatedModel = root.itemController.itemOrEmpty(for: itemId)
        if model.id != updatedModel.id || !model.isSame(updatedModel) {
            withAnimation(.default.reduced(if: reduceMotion)) {
                model = updatedModel
            }
        }
    }

    private var imageLoadIdentity: EditMapImageLoadIdentity {
        EditMapImageLoadIdentity(mapId: model.id, photoId: model.photoId)
    }

    private var mapPresentationIdentity: EditMapPresentationIdentity {
        let current = root.itemController.itemOrEmpty(for: itemId)
        return EditMapPresentationIdentity(
            mapId: current.id,
            photoId: current.photoId,
            width: current.width,
            height: current.height,
            degrees: current.degrees,
            entries: current.entries
        )
    }

    fileprivate func reloadImage(for identity: EditMapImageLoadIdentity) async {
        let (updateImage, updateDegrees) = await root.photoRoot.fetchPhotoImage(
            for: identity.photoId,
            useGame: false
        ) ?? (nil, 0)
        let updateVideo = updateImage == nil
            ? nil
            : await root.photoRoot.fetchPhotoPlayback(for: identity.photoId, useGame: false)
        guard !Task.isCancelled, imageLoadIdentity == identity else { return }
        image = updateImage
        video = updateVideo
        degrees <=> updateDegrees
    }
}

#if os(iOS)
/// What the editor shows for a map without a photo: the way out, which the editor's own toolbar would have been.
private struct EmptyMapEditorView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ContentUnavailableView {
            Label {
                Text("No Photo", bundle: .module)
            } icon: {
                Image(systemName: "photo")
            }
        } actions: {
            Button(role: .close) {
                dismiss()
            }
        }
    }
}
#endif

fileprivate struct EditMapImageLoadIdentity: Hashable {
    let mapId: UUID
    let photoId: UUID?
}

fileprivate struct EditMapPresentationIdentity: Equatable {
    let mapId: UUID
    let photoId: UUID?
    let width: CGFloat
    let height: CGFloat
    let degrees: Double
    let entries: [MapEntryModel]
}

#Preview(traits: .mockData) {
    RootEditCanvasMap(
        itemId: MapModel.previewId,
        initialModel: .preview,
        loadsImage: false
    )
}
