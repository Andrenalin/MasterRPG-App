// @copyright André Trettin

import Foundation
import SnapshotTesting
import SwiftData
import SwiftUI
import Testing
import CoreRPG
import DiceRPG
import PdfRPG
import PhotoRPG
import TableRPG
@testable import CharacterRPG

@MainActor
@Suite(.serialized, .snapshots, .tags(.snapshot))
struct CharacterRPGGeneratedPreviewSnapshotTests {
    // snapshot-root: CharacterRPG::CharacterRootView
    @Test("CharacterRootView")
    func snapshotCharacterRootView() async throws {
        try await assertPreviewSnapshot("CharacterRootView") {
            ManagedNavigationStack {
                CharacterRPG.CharacterRootView(restoresState: false)
            }
        }
    }

    // snapshot-root: CharacterRPG::LinkRootView
    @Test("LinkRootView")
    func snapshotLinkRootView() async throws {
        try await assertPreviewSnapshot("LinkRootView") {
            CharacterRPG.LinkRootView(type: .window, itemSelectionModel: ItemSelectionModel())
        }
    }

    // snapshot-root: CharacterRPG::ViewerRootView
    @Test("ViewerRootView")
    func snapshotViewerRootView() async throws {
        try await assertPreviewSnapshot("ViewerRootView") {
            CharacterRPG.ViewerRootView(model: .preview, configuration: .init(), dismissAction: nil)
        }
    }

    // snapshot-root: CharacterRPG::CharacterRouteDestinationView
    @Test("CharacterRouteDestinationView")
    func snapshotCharacterRouteDestinationView() async throws {
        try await assertPreviewSnapshot("CharacterRouteDestinationView") {
            CharacterRPG.CharacterRouteDestinationView(itemId: ValueModel.previewId)
        }
    }

    // snapshot-root: CharacterRPG::ViewerRouteDestinationView
    @Test("ViewerRouteDestinationView")
    func snapshotViewerRouteDestinationView() async throws {
        try await assertPreviewSnapshot("ViewerRouteDestinationView") {
            CharacterRPG.ViewerRouteDestinationView(itemId: ValueModel.previewId)
        }
    }

    // snapshot-root: CharacterRPG::SelectionDestinationView
    @Test("SelectionDestinationView")
    func snapshotSelectionDestinationView() async throws {
        try await assertPreviewSnapshot("SelectionDestinationView") {
            CharacterRPG.SelectionDestinationView()
        }
    }

    // snapshot-root: CharacterRPG::AddLinkButton
    @Test("AddLinkButton")
    func snapshotAddLinkButton() async throws {
        try await assertPreviewSnapshot("AddLinkButton") {
            CharacterRPG.AddLinkButton(root: .preview, model: .preview, module: .photo)
        }
    }

    // snapshot-root: CharacterRPG::DetailEditorView
    @Test("DetailEditorView")
    func snapshotDetailEditorView() async throws {
        try await assertPreviewSnapshot("DetailEditorView") {
            CharacterRPG.DetailEditorView(root: .preview, model: .preview)
        }
    }

    // snapshot-root: CharacterRPG::DetailSelectionEditorView
    @Test("DetailSelectionEditorView")
    func snapshotDetailSelectionEditorView() async throws {
        try await assertPreviewSnapshot("DetailSelectionEditorView") {
            CharacterRPG.DetailSelectionEditorView(root: .preview, model: .preview)
        }
    }

    // snapshot-root: CharacterRPG::DiceDropSection
    @Test("DiceDropSection")
    func snapshotDiceDropSection() async throws {
        try await assertPreviewSnapshot("DiceDropSection") {
            CharacterRPG.DiceDropSection(root: .preview, model: .preview)
        }
    }

    // snapshot-root: CharacterRPG::DiceRowRemoveButton
    @Test("DiceRowRemoveButton")
    func snapshotDiceRowRemoveButton() async throws {
        try await assertPreviewSnapshot("DiceRowRemoveButton") {
            CharacterRPG.DiceRowRemoveButton(itemId: ValueModel.previewId, entryId: UUID())
                .environment(CharacterRootModel.preview)
                .padding()
        }
    }

    // snapshot-root: CharacterRPG::DropChooseView
    @Test("DropChooseView")
    func snapshotDropChooseView() async throws {
        try await assertPreviewSnapshot("DropChooseView") {
            ManagedNavigationStack {
                CharacterRPG.DropChooseView(selectionModel: ItemSelectionModel())
            }
        }
    }

    // snapshot-root: CharacterRPG::EmptyDropButton
    @Test("EmptyDropButton")
    func snapshotEmptyDropButton() async throws {
        try await assertPreviewSnapshot("EmptyDropButton") {
            CharacterRPG.EmptyDropButton(selectionModel: ItemSelectionModel())
                .environment(AppWindowSizeModel())
                .environment(ScenesManager())
        }
    }

    // snapshot-root: CharacterRPG::PhotoDropSection
    @Test("PhotoDropSection")
    func snapshotPhotoDropSection() async throws {
        try await assertPreviewSnapshot("PhotoDropSection") {
            CharacterRPG.PhotoDropSection(root: .preview, model: .preview)
        }
    }

    // snapshot-root: CharacterRPG::ThumbnailPhotoRow
    @Test("ThumbnailPhotoRow")
    func snapshotThumbnailPhotoRow() async throws {
        try await assertPreviewSnapshot("ThumbnailPhotoRow") {
            CharacterRPG.ThumbnailPhotoRow(itemId: MockData.previewId)
        }
    }

    private func assertPreviewSnapshot<Content: View>(
        _ name: String,
        @ViewBuilder content: () -> Content
    ) async throws {
        let container = try await CharacterRPGGeneratedPreviewSnapshotTestsFixtureCache.modelContainer()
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
private enum CharacterRPGGeneratedPreviewSnapshotTestsFixtureCache {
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
