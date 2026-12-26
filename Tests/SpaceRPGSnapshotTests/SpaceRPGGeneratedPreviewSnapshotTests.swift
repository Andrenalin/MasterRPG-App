// @copyright André Trettin

import Foundation
import SnapshotTesting
import SwiftData
import SwiftUI
import Testing
import CoreRPG
import QuickLook
import RealityKit
import UniformTypeIdentifiers
@testable import SpaceRPG

@MainActor
@Suite(.serialized, .snapshots, .tags(.snapshot))
struct SpaceRPGGeneratedPreviewSnapshotTests {
    // snapshot-root: SpaceRPG::SpaceQuickLook
    @Test("SpaceQuickLook")
    func snapshotSpaceQuickLook() async throws {
        try await assertPreviewSnapshot("SpaceQuickLook") {
            SpaceRPG.SpaceQuickLook(
                root: .preview,
                item: ItemSelection(itemId: SpaceModel.previewId, entryId: nil),
                startLoading: false,
                gameMode: false,
                dismiss: nil
            )
            .environment(ScenesManager())
            .contrastSnapshotBackground()
        }
    }

    // snapshot-root: SpaceRPG::LinkRootView
    @Test("LinkRootView")
    func snapshotLinkRootView() async throws {
        try await assertPreviewSnapshot("LinkRootView") {
            SpaceRPG.LinkRootView(type: .window, itemSelectionModel: ItemSelectionModel())
        }
    }

    // snapshot-root: SpaceRPG::SpaceRootView
    @Test("SpaceRootView")
    func snapshotSpaceRootView() async throws {
        try await assertPreviewSnapshot("SpaceRootView") {
            ManagedNavigationStack {
                SpaceRPG.SpaceRootView(restoresState: false)
            }
        }
    }

    // snapshot-root: SpaceRPG::ViewerRouteDestinationView
    @Test("ViewerRouteDestinationView")
    func snapshotViewerRouteDestinationView() async throws {
        try await assertPreviewSnapshot("ViewerRouteDestinationView") {
            SpaceRPG.ViewerRouteDestinationView(itemId: SpaceModel.previewId)
        }
    }

    // snapshot-root: SpaceRPG::SpaceRouteDestinationView
    @Test("SpaceRouteDestinationView")
    func snapshotSpaceRouteDestinationView() async throws {
        try await assertPreviewSnapshot("SpaceRouteDestinationView") {
            SpaceRPG.SpaceRouteDestinationView(itemId: SpaceModel.previewId)
        }
    }

    // snapshot-root: SpaceRPG::SpaceViewer
    @Test("SpaceViewer")
    func snapshotSpaceViewer() async throws {
        try await assertPreviewSnapshot("SpaceViewer") {
            SpaceRPG.SpaceViewer(root: .preview, id: SpaceModel.previewId, isModal: false)
                .environment(ScenesManager())
        }
    }

    // snapshot-root: SpaceRPG::InlineRowViewer
    @Test("InlineRowViewer")
    func snapshotInlineRowViewer() async throws {
        try await assertPreviewSnapshot("InlineRowViewer") {
            SpaceRPG.InlineRowViewer(source: ItemRowModel(itemId: MockData.previewId, typeId: .space), destination: ItemRowModel(itemId: UUID(), entryId: nil, typeId: .table))
        }
    }

    private func assertPreviewSnapshot<Content: View>(
        _ name: String,
        @ViewBuilder content: () -> Content
    ) async throws {
        let container = try await SpaceRPGGeneratedPreviewSnapshotTestsFixtureCache.modelContainer()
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
private enum SpaceRPGGeneratedPreviewSnapshotTestsFixtureCache {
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
