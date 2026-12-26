// @copyright André Trettin

import Foundation
import SnapshotTesting
import SwiftData
import SwiftUI
import Testing
import CoreRPG
import DiceRPG
import GeneratorRPG
import PdfRPG
import PhotoRPG
@testable import AdventureRPG

@MainActor
@Suite(.serialized, .snapshots, .tags(.snapshot))
struct AdventureRPGGeneratedPreviewSnapshotTests {
    // snapshot-root: AdventureRPG::AdventureRootView
    @Test("AdventureRootView")
    func snapshotAdventureRootView() async throws {
        try await assertPreviewSnapshot("AdventureRootView") {
            ManagedNavigationStack {
                AdventureRPG.AdventureRootView(restoresState: false)
            }
            .environment(\.locale, .init(identifier: "de"))
        }
    }

    // snapshot-root: AdventureRPG::LinkRootView
    @Test("LinkRootView")
    func snapshotLinkRootView() async throws {
        try await assertPreviewSnapshot("LinkRootView") {
            AdventureRPG.LinkRootView(type: .window, itemSelectionModel: ItemSelectionModel())
        }
    }

    // snapshot-root: AdventureRPG::AdventureExtractionDestination
    @Test("AdventureExtractionDestination")
    func snapshotAdventureExtractionDestination() async throws {
        try await assertPreviewSnapshot("AdventureExtractionDestination") {
            AdventureRPG.AdventureExtractionDestination(itemId: AdventureModel.previewId)
        }
    }

    // snapshot-root: AdventureRPG::DestinationAdventureRouteView
    @Test("DestinationAdventureRouteView")
    func snapshotDestinationAdventureRouteView() async throws {
        try await assertPreviewSnapshot("DestinationAdventureRouteView") {
            AdventureRPG.DestinationAdventureRouteView(itemId: AdventureModel.previewId)
        }
    }

    // snapshot-root: AdventureRPG::ViewerRouteDestinationView
    @Test("ViewerRouteDestinationView")
    func snapshotViewerRouteDestinationView() async throws {
        try await assertPreviewSnapshot("ViewerRouteDestinationView") {
            AdventureRPG.ViewerRouteDestinationView(itemId: AdventureModel.previewId)
        }
    }

    // snapshot-root: AdventureRPG::SelectionDestinationView
    @Test("SelectionDestinationView")
    func snapshotSelectionDestinationView() async throws {
        try await assertPreviewSnapshot("SelectionDestinationView") {
            AdventureRPG.SelectionDestinationView()
        }
    }

    // snapshot-root: AdventureRPG::AdventureAddLinkButton
    @Test("AdventureAddLinkButton")
    func snapshotAdventureAddLinkButton() async throws {
        try await assertPreviewSnapshot("AdventureAddLinkButton") {
            AdventureRPG.AdventureAddLinkButton(root: .preview, model: .preview, module: .photo)
        }
    }

    // snapshot-root: AdventureRPG::AdventureExtractToolBarButton
    @Test("AdventureExtractToolBarButton")
    func snapshotAdventureExtractToolBarButton() async throws {
        try await assertPreviewSnapshot("AdventureExtractToolBarButton") {
            AdventureRPG.AdventureExtractToolBarButton(model: .preview)
        }
    }

    // snapshot-root: AdventureRPG::AdventureSheet
    @Test("AdventureSheet")
    func snapshotAdventureSheet() async throws {
        try await assertPreviewSnapshot("AdventureSheet") {
            AdventureRPG.AdventureSheet(model: .preview, configuration: .init(), dismissAction: nil)
        }
    }

    // snapshot-root: AdventureRPG::DetailEditorView
    @Test("DetailEditorView")
    func snapshotDetailEditorView() async throws {
        try await assertPreviewSnapshot("DetailEditorView") {
            AdventureRPG.DetailEditorView(root: .preview, model: .preview)
        }
    }

    // snapshot-root: AdventureRPG::DetailSelectionEditorView
    @Test("DetailSelectionEditorView")
    func snapshotDetailSelectionEditorView() async throws {
        try await assertPreviewSnapshot("DetailSelectionEditorView") {
            AdventureRPG.DetailSelectionEditorView(root: .preview, model: .preview)
        }
    }

    // snapshot-root: AdventureRPG::DiceDropSection
    @Test("DiceDropSection")
    func snapshotDiceDropSection() async throws {
        try await assertPreviewSnapshot("DiceDropSection") {
            AdventureRPG.DiceDropSection(root: .preview, model: .preview)
        }
    }

    // snapshot-root: AdventureRPG::DropChooseView
    @Test("DropChooseView")
    func snapshotDropChooseView() async throws {
        try await assertPreviewSnapshot("DropChooseView") {
            ManagedNavigationStack {
                AdventureRPG.DropChooseView(selectionModel: ItemSelectionModel())
            }
        }
    }

    // snapshot-root: AdventureRPG::EmptyDropButton
    @Test("EmptyDropButton")
    func snapshotEmptyDropButton() async throws {
        try await assertPreviewSnapshot("EmptyDropButton") {
            AdventureRPG.EmptyDropButton(selectionModel: ItemSelectionModel())
                .environment(AppWindowSizeModel())
                .environment(ScenesManager())
        }
    }

    // snapshot-root: AdventureRPG::PhotoDropSection
    @Test("PhotoDropSection")
    func snapshotPhotoDropSection() async throws {
        try await assertPreviewSnapshot("PhotoDropSection") {
            AdventureRPG.PhotoDropSection(root: .preview, model: .preview)
        }
    }

    // snapshot-root: AdventureRPG::ThumbnailPhotoRow
    @Test("ThumbnailPhotoRow")
    func snapshotThumbnailPhotoRow() async throws {
        try await assertPreviewSnapshot("ThumbnailPhotoRow") {
            AdventureRPG.ThumbnailPhotoRow(itemId: MockData.previewId)
        }
    }

    private func assertPreviewSnapshot<Content: View>(
        _ name: String,
        @ViewBuilder content: () -> Content
    ) async throws {
        let container = try await AdventureRPGGeneratedPreviewSnapshotTestsFixtureCache.modelContainer()
        assertRepositorySnapshot(
            of: content()
                .modifier(MockRootViewModifier())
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
}

@MainActor
private enum AdventureRPGGeneratedPreviewSnapshotTestsFixtureCache {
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
