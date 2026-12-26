// @copyright André Trettin

import Foundation
import SnapshotTesting
import SwiftData
import SwiftUI
import Testing
import CoreRPG
@testable import PhotoRPG

@MainActor
@Suite(.serialized, .snapshots, .tags(.snapshot))
struct PhotoRPGGeneratedPreviewSnapshotTests {
    // snapshot-root: PhotoRPG::AsyncImageViewer
    @Test("AsyncImageViewer")
    func snapshotAsyncImageViewer() async throws {
        try await assertPreviewSnapshot("AsyncImageViewer") {
            PhotoRPG.AsyncImageViewer(
                model: .preview,
                size: CGSize(width: 320, height: 240),
                toolBarModel: nil
            )
        }
    }

    // snapshot-root: PhotoRPG::AsyncThumbnail
    @Test("AsyncThumbnail")
    func snapshotAsyncThumbnail() async throws {
        try await assertPreviewSnapshot("AsyncThumbnail") {
            PhotoRPG.AsyncThumbnail(itemId: PhotoModel.preview.id, size: CGSize(width: 128, height: 128), color: .gray)
                .environment(PhotoRootModel.preview)
                .frame(width: 256, height: 256)
        }
    }

    // snapshot-root: PhotoRPG::FilledImageCanvas
    @Test("FilledImageCanvas")
    func snapshotFilledImageCanvas() async throws {
        try await assertPreviewSnapshot("FilledImageCanvas") {
            PhotoRPG.FilledImageCanvas(
                image: AKImage(systemName: "photo")!,
                geometry: ImageViewportGeometry(
                    configuration: ImageViewportConfiguration(
                        id: PhotoModel.previewId,
                        imageSize: CGSize(width: 800, height: 600),
                        containerSize: CGSize(width: 600, height: 400),
                        degrees: 15
                    )
                )
            )
        }
    }

    // snapshot-root: PhotoRPG::ImageViewer
    @Test("ImageViewer")
    func snapshotImageViewer() async throws {
        try await assertPreviewSnapshot("ImageViewer") {
            PhotoRPG.ImageViewer(
                id: PhotoModel.previewId,
                image: AKImage(systemName: "photo")!,
                photoDegrees: 0,
                containerSize: CGSize(width: 600, height: 400),
                contentMode: .fit,
                accessibilityLabel: "Preview photo",
                accessibilityHint: nil,
                toolBarModel: nil
            )
        }
    }

    // snapshot-root: PhotoRPG::InteractiveImageCanvas
    @Test("InteractiveImageCanvas")
    func snapshotInteractiveImageCanvas() async throws {
        try await assertPreviewSnapshot("InteractiveImageCanvas") {
            let geometry = ImageViewportGeometry(
                configuration: ImageViewportConfiguration(
                    id: PhotoModel.previewId,
                    imageSize: CGSize(width: 800, height: 600),
                    containerSize: CGSize(width: 600, height: 400),
                    degrees: 15
                )
            )
            PhotoRPG.InteractiveImageCanvas(
                image: AKImage(systemName: "photo")!,
                geometry: geometry,
                viewport: geometry.fitViewport
            )
        }
    }

    // snapshot-root: PhotoRPG::RotatedImage
    @Test("RotatedImage")
    func snapshotRotatedImage() async throws {
        try await assertPreviewSnapshot("RotatedImage") {
            PhotoRPG.RotatedImage(
                image: AKImage(systemName: "photo")!,
                originalSize: CGSize(width: 400, height: 300),
                rotatedSize: CGSize(width: 500, height: 500),
                degrees: 45
            )
        }
    }

    // snapshot-root: PhotoRPG::LinkRootView
    @Test("LinkRootView")
    func snapshotLinkRootView() async throws {
        try await assertPreviewSnapshot("LinkRootView") {
            PhotoRPG.LinkRootView(type: .window, itemSelectionModel: ItemSelectionModel())
        }
    }

    // snapshot-root: PhotoRPG::PhotoRootView
    @Test("PhotoRootView")
    func snapshotPhotoRootView() async throws {
        try await assertPreviewSnapshot("PhotoRootView") {
            ManagedNavigationStack {
                PhotoRPG.PhotoRootView(restoresState: false)
            }
        }
    }

    // snapshot-root: PhotoRPG::ViewerRouteDestinationView
    @Test("ViewerRouteDestinationView")
    func snapshotViewerRouteDestinationView() async throws {
        try await assertPreviewSnapshot("ViewerRouteDestinationView") {
            PhotoRPG.ViewerRouteDestinationView(itemId: PhotoModel.previewId)
        }
    }

    // snapshot-root: PhotoRPG::MultiSelectionDestinationView
    @Test("MultiSelectionDestinationView")
    func snapshotMultiSelectionDestinationView() async throws {
        try await assertPreviewSnapshot("MultiSelectionDestinationView") {
            PhotoRPG.MultiSelectionDestinationView()
                .environment(ItemSelectionModel(isSingleSelection: false))
        }
    }

    // snapshot-root: PhotoRPG::PhotoRouteDestinationView
    @Test("PhotoRouteDestinationView")
    func snapshotPhotoRouteDestinationView() async throws {
        try await assertPreviewSnapshot("PhotoRouteDestinationView") {
            PhotoRPG.PhotoRouteDestinationView(itemId: PhotoModel.previewId)
        }
    }

    // snapshot-root: PhotoRPG::SelectionDestinationView
    @Test("SelectionDestinationView")
    func snapshotSelectionDestinationView() async throws {
        try await assertPreviewSnapshot("SelectionDestinationView") {
            PhotoRPG.SelectionDestinationView()
        }
    }

    // snapshot-root: PhotoRPG::CarouselDropAreaView
    @Test("CarouselDropAreaView")
    func snapshotCarouselDropAreaView() async throws {
        try await assertPreviewSnapshot("CarouselDropAreaView") {
            PhotoRPG.CarouselDropAreaView(photoIds: ItemSelectionModel(isSingleSelection: false))
        }
    }

    // snapshot-root: PhotoRPG::CarouselPhotoItemView
    @Test("CarouselPhotoItemView")
    func snapshotCarouselPhotoItemView() async throws {
        try await assertPreviewSnapshot("CarouselPhotoItemView") {
            PhotoRPG.CarouselPhotoItemView(
                photoSelection: WindowItemSelection(itemId: PhotoModel.previewId),
                photoIds: ItemSelectionModel(
                    selection: [WindowItemSelection(itemId: PhotoModel.previewId)],
                    isSingleSelection: false
                ),
                groupSelection: GroupItemSelectionModel()
            )
        }
    }

    // snapshot-root: PhotoRPG::ConvertImageEditor
    @Test("ConvertImageEditor")
    func snapshotConvertImageEditor() async throws {
        try await assertPreviewSnapshot("ConvertImageEditor") {
            PhotoRPG.ConvertImageEditor(model: .preview)
        }
    }

    // snapshot-root: PhotoRPG::DropChooseView
    @Test("DropChooseView")
    func snapshotDropChooseView() async throws {
        try await assertPreviewSnapshot("DropChooseView") {
            ManagedNavigationStack {
                PhotoRPG.DropChooseView(selectionModel: ItemSelectionModel())
            }
        }
    }

    // snapshot-root: PhotoRPG::EmptyDropButton
    @Test("EmptyDropButton")
    func snapshotEmptyDropButton() async throws {
        try await assertPreviewSnapshot("EmptyDropButton") {
            PhotoRPG.EmptyDropButton(selectionModel: ItemSelectionModel())
        }
    }

    private func assertPreviewSnapshot<Content: View>(
        _ name: String,
        @ViewBuilder content: () -> Content
    ) async throws {
        let root = PhotoRootModel.previewFixture()
        let container = try await PhotoRPGGeneratedPreviewSnapshotTestsFixtureCache.modelContainer()
        assertRepositorySnapshot(
            of: content()
                .modifier(MockRootViewModifier(modelContext: container.mainContext, root: root))
                .environment(AppFocusModel())
                .environment(SearchBarVisibleModel())
                .modelContainer(container)
                .deterministicSnapshotEnvironment()
                .transaction { transaction in
                    transaction.animation = nil
                    transaction.disablesAnimations = true
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.background),
            as: .screen(),
            named: name
        )
    }

@MainActor
private enum PhotoRPGGeneratedPreviewSnapshotTestsFixtureCache {
    private static var cachedContainer: ModelContainer?

    static func modelContainer() async throws -> ModelContainer {
        if let cachedContainer {
            return cachedContainer
        }
        let container = try await MockData.makeSharedContext()
        cachedContainer = container
        return container
    }
}
}
