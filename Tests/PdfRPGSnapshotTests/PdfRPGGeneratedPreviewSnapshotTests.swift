// @copyright André Trettin

import Foundation
import SnapshotTesting
import SwiftData
import SwiftUI
import Testing
import CoreRPG
import GeneratorRPG
import PDFKit
import UIKit
@testable import PdfRPG

@MainActor
@Suite(.serialized, .snapshots, .tags(.snapshot))
struct PdfRPGGeneratedPreviewSnapshotTests {
    // snapshot-root: PdfRPG::LinkRootView
    @Test("LinkRootView")
    func snapshotLinkRootView() async throws {
        try await assertPreviewSnapshot("LinkRootView") {
            PdfRPG.LinkRootView(type: .window, itemSelectionModel: ItemSelectionModel())
        }
    }

    // snapshot-root: PdfRPG::PdfRootView
    @Test("PdfRootView")
    func snapshotPdfRootView() async throws {
        try await assertPreviewSnapshot("PdfRootView") {
            ManagedNavigationStack {
                PdfRPG.PdfRootView(restoresState: false)
            }
        }
    }

    // snapshot-root: PdfRPG::ViewerRootView
    @Test("ViewerRootView")
    func snapshotViewerRootView() async throws {
        try await assertPreviewSnapshot("ViewerRootView") {
            ManagedNavigationStack {
                    PdfRPG.ViewerRootView(model: PdfModel.preview, configuration: ViewerConfiguration())
                }
            #if os(macOS)
                .frame(width: 800, height: 600)
            #endif
        }
    }

    // snapshot-root: PdfRPG::ViewerRouteDestinationView
    @Test("ViewerRouteDestinationView")
    func snapshotViewerRouteDestinationView() async throws {
        try await assertPreviewSnapshot("ViewerRouteDestinationView") {
            PdfRPG.ViewerRouteDestinationView(itemId: PdfModel.previewId, entryId: nil)
        }
    }

    // snapshot-root: PdfRPG::SelectionDestinationView
    @Test("SelectionDestinationView")
    func snapshotSelectionDestinationView() async throws {
        try await assertPreviewSnapshot("SelectionDestinationView") {
            PdfRPG.SelectionDestinationView()
        }
    }

    // snapshot-root: PdfRPG::ContentBlocksView
    @Test("ContentBlocksView")
    func snapshotContentBlocksView() async throws {
        try await assertPreviewSnapshot("ContentBlocksView") {
            PdfRPG.ContentBlocksView(content: [
                BlockEntryGenModel(
                    title: "The Forgotten Shrine",
                    content: "A weathered stone doorway leads into a quiet underground chamber."
                )
            ])
        }
    }

    // snapshot-root: PdfRPG::ContentExtractionView
    @Test("ContentExtractionView")
    func snapshotContentExtractionView() async throws {
        try await assertPreviewSnapshot("ContentExtractionView") {
            PdfRPG.ContentExtractionView(itemId: PdfModel.previewId)
        }
    }

    // snapshot-root: PdfRPG::InlineRowViewer
    @Test("InlineRowViewer")
    func snapshotInlineRowViewer() async throws {
        try await assertPreviewSnapshot("InlineRowViewer") {
            PdfRPG.InlineRowViewer(source: ItemRowModel(itemId: MockData.previewId, typeId: .pdf), destination: ItemRowModel(itemId: UUID(), entryId: nil, typeId: .table))
        }
    }

    // snapshot-root: PdfRPG::SummaryAnalysisView
    @Test("SummaryAnalysisView")
    func snapshotSummaryAnalysisView() async throws {
        try await assertPreviewSnapshot("SummaryAnalysisView") {
            PdfRPG.SummaryAnalysisView(itemId: PdfModel.previewId)
        }
    }

    private func assertPreviewSnapshot<Content: View>(
        _ name: String,
        @ViewBuilder content: () -> Content
    ) async throws {
        let container = try await PdfRPGGeneratedPreviewSnapshotTestsFixtureCache.modelContainer()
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
private enum PdfRPGGeneratedPreviewSnapshotTestsFixtureCache {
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
