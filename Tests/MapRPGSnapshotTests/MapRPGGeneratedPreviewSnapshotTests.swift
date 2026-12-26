// @copyright André Trettin

import Foundation
import SnapshotTesting
import SwiftData
import SwiftUI
import Testing
import AudioRPG
import CharacterRPG
import CoreRPG
import DiceRPG
import GeneratorRPG
import PdfRPG
import PhotoRPG
import TableRPG
import TipKit
@testable import MapRPG

@MainActor
@Suite(.serialized, .snapshots, .tags(.snapshot))
struct MapRPGGeneratedPreviewSnapshotTests {
    // snapshot-root: MapRPG::ChooseMapPinsButton
    @Test("ChooseMapPinsButton")
    func snapshotChooseMapPinsButton() async throws {
        try await assertPreviewSnapshot("ChooseMapPinsButton") {
            MapRPG.ChooseMapPinsButton(root: .preview, focusedRoomId: nil, onMonstersAdded: {})
                .environment(ScenesManager())
        }
    }

    // snapshot-root: MapRPG::RootCanvasMap
    @Test("RootCanvasMap")
    func snapshotRootCanvasMap() async throws {
        try await assertPreviewSnapshot("RootCanvasMap") {
            MapRPG.RootCanvasMap(
                root: .previewFixture(),
                itemId: MapModel.previewId,
                mode: .master,
                playerPinId: nil,
                initialImage: AKImage(),
                loadsImage: false
            )
        }
    }

    // snapshot-root: MapRPG::RootGameMapViewer
    @Test("RootGameMapViewer")
    func snapshotRootGameMapViewer() async throws {
        try await assertPreviewSnapshot("RootGameMapViewer") {
            MapRPG.RootGameMapViewer(
                root: .previewFixture(),
                itemId: MapModel.previewId,
                mode: .master,
                playerPinId: nil,
                registersGameToolbarSession: true,
                image: AKImage(systemName: "photo") ?? AKImage(),
                degrees: 0
            )
            .environment(DropPinModel())
        }
    }

    // snapshot-root: MapRPG::LinkRootView
    @Test("LinkRootView")
    func snapshotLinkRootView() async throws {
        try await assertPreviewSnapshot("LinkRootView") {
            MapRPG.LinkRootView(type: .window, itemSelectionModel: ItemSelectionModel())
        }
    }

    // snapshot-root: MapRPG::MapRootView
    @Test("MapRootView")
    func snapshotMapRootView() async throws {
        try await assertPreviewSnapshot("MapRootView") {
            ManagedNavigationStack {
                MapRPG.MapRootView(restoresState: false)
            }
        }
    }

    // snapshot-root: MapRPG::ViewerRootView
    @Test("ViewerRootView")
    func snapshotViewerRootView() async throws {
        try await assertPreviewSnapshot("ViewerRootView") {
            ManagedNavigationStack {
                MapRPG.ViewerRootView(model: .preview, configuration: .init())
                    .preferredColorScheme(.dark)
            }
        }
    }

    // snapshot-root: MapRPG::ViewerRouteDestinationView
    @Test("ViewerRouteDestinationView")
    func snapshotViewerRouteDestinationView() async throws {
        try await assertPreviewSnapshot("ViewerRouteDestinationView") {
            MapRPG.ViewerRouteDestinationView(itemId: MapModel.previewId)
        }
    }

    // snapshot-root: MapRPG::MapExtractionDestination
    @Test("MapExtractionDestination")
    func snapshotMapExtractionDestination() async throws {
        try await assertPreviewSnapshot("MapExtractionDestination") {
            MapRPG.MapExtractionDestination(itemId: MapModel.previewEmptyId)
        }
    }

    // snapshot-root: MapRPG::MapRouteDestinationView
    @Test("MapRouteDestinationView")
    func snapshotMapRouteDestinationView() async throws {
        try await assertPreviewSnapshot("MapRouteDestinationView") {
            MapRPG.MapRouteDestinationView(itemId: MapModel.previewId)
        }
    }

    // snapshot-root: MapRPG::AddLinkButton
    @Test("AddLinkButton")
    func snapshotAddLinkButton() async throws {
        try await assertPreviewSnapshot("AddLinkButton") {
            MapRPG.AddLinkButton(root: .preview, model: .preview, module: .photo)
        }
    }

    // snapshot-root: MapRPG::AdditionalEntryRow
    @Test("AdditionalEntryRow")
    func snapshotAdditionalEntryRow() async throws {
        try await assertPreviewSnapshot("AdditionalEntryRow") {
            MapRPG.AdditionalEntryRow(
                source: ItemRowModel(
                    itemId: MapModel.previewId,
                    entryId: MapEntryModel.previewId,
                    typeId: .map
                ),
                entry: MapEntryModel.preview
            )
            .environment(MapRootModel.previewFixture())
        }
    }

    // snapshot-root: MapRPG::DetailEditorView
    @Test("DetailEditorView")
    func snapshotDetailEditorView() async throws {
        try await assertPreviewSnapshot("DetailEditorView") {
            let root = MapRootModel.previewFixture()
            MapRPG.DetailEditorView(
                root: root,
                model: root.itemController.itemOrEmpty(for: MapModel.previewId)
            )
            .environment(root)
        }
    }

    // snapshot-root: MapRPG::DetailSelectionEditorView
    @Test("DetailSelectionEditorView")
    func snapshotDetailSelectionEditorView() async throws {
        try await assertPreviewSnapshot("DetailSelectionEditorView") {
            MapRPG.DetailSelectionEditorView(root: .preview, model: .preview)
        }
    }

    // snapshot-root: MapRPG::DisplayConfigBorderEditor
    @Test("DisplayConfigBorderEditor")
    func snapshotDisplayConfigBorderEditor() async throws {
        try await assertPreviewSnapshot("DisplayConfigBorderEditor") {
            MapRPG.DisplayConfigBorderEditor(model: .preview)
        }
    }

    // snapshot-root: MapRPG::DisplayConfigEditor
    @Test("DisplayConfigEditor")
    func snapshotDisplayConfigEditor() async throws {
        try await assertPreviewSnapshot("DisplayConfigEditor") {
            MapRPG.DisplayConfigEditor(model: .preview).environment(ScenesManager())
        }
    }

    // snapshot-root: MapRPG::EditTileButton
    @Test("EditTileButton")
    func snapshotEditTileButton() async throws {
        try await assertPreviewSnapshot("EditTileButton") {
            MapRPG.EditTileButton(model: .preview)
        }
    }

    // snapshot-root: MapRPG::InlineRowViewer
    @Test("InlineRowViewer")
    func snapshotInlineRowViewer() async throws {
        try await assertPreviewSnapshot("InlineRowViewer") {
            MapRPG.InlineRowViewer(source: ItemRowModel(itemId: MockData.previewId, typeId: .photo), destination: ItemRowModel(itemId: UUID(), entryId: nil, typeId: .table))
        }
    }

    // snapshot-root: MapRPG::MapExtractToolBarButton
    @Test("MapExtractToolBarButton")
    func snapshotMapExtractToolBarButton() async throws {
        try await assertPreviewSnapshot("MapExtractToolBarButton") {
            MapRPG.MapExtractToolBarButton(model: .preview)
        }
    }

    // snapshot-root: MapRPG::MapEditorButton
    @Test("MapEditorButton")
    func snapshotMapEditorButton() async throws {
        try await assertPreviewSnapshot("MapEditorButton") {
            MapRPG.MapEditorButton(model: .preview)
        }
    }

    private func assertPreviewSnapshot<Content: View>(
        _ name: String,
        @ViewBuilder content: () -> Content
    ) async throws {
        let container = try await MapRPGGeneratedPreviewSnapshotTestsFixtureCache.modelContainer()
        assertRepositorySnapshot(
            of: content()
                .modifier(MockRootViewModifier(modelContext: container.mainContext))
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
private enum MapRPGGeneratedPreviewSnapshotTestsFixtureCache {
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
