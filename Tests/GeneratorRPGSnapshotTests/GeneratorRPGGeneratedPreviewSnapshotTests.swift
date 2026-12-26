// @copyright André Trettin

import Foundation
import SnapshotTesting
import SwiftData
import SwiftUI
import Testing
import CoreRPG
import FoundationModels
import PDFKit
@testable import GeneratorRPG

@MainActor
@Suite(.serialized, .snapshots, .tags(.snapshot))
struct GeneratorRPGGeneratedPreviewSnapshotTests {
    // snapshot-root: GeneratorRPG::FoundationBasicView
    @Test("FoundationBasicView")
    func snapshotFoundationBasicView() async throws {
        try await assertPreviewSnapshot("FoundationBasicView") {
            GeneratorRPG.FoundationBasicView {
                Text(verbatim: "Test")
            }
            .environment(\.locale, Locale(identifier: "de"))
        }
    }

    // snapshot-root: GeneratorRPG::IntelligenceUnavailableView
    @Test("IntelligenceUnavailableView")
    func snapshotIntelligenceUnavailableView() async throws {
        try await assertPreviewSnapshot("IntelligenceUnavailableView") {
            GeneratorRPG.IntelligenceUnavailableView()
                .environment(FoundationManager())
        }
    }

    // snapshot-root: GeneratorRPG::GeneratorRootView
    @Test("GeneratorRootView")
    func snapshotGeneratorRootView() async throws {
        try await assertPreviewSnapshot("GeneratorRootView") {
            ManagedNavigationStack {
                GeneratorRPG.GeneratorRootView(restoresState: false)
            }
        }
    }

    // snapshot-root: GeneratorRPG::LinkRootView
    @Test("LinkRootView")
    func snapshotLinkRootView() async throws {
        try await assertPreviewSnapshot("LinkRootView") {
            GeneratorRPG.LinkRootView(type: .window, itemSelectionModel: ItemSelectionModel())
        }
    }

    // snapshot-root: GeneratorRPG::GeneratorDetailRouteDestinationView
    @Test("GeneratorDetailRouteDestinationView")
    func snapshotGeneratorDetailRouteDestinationView() async throws {
        try await assertPreviewSnapshot("GeneratorDetailRouteDestinationView") {
            GeneratorRPG.GeneratorDetailRouteDestinationView(itemId: GeneratorModel.previewId)
        }
    }

    // snapshot-root: GeneratorRPG::GeneratorRouteDestinationView
    @Test("GeneratorRouteDestinationView")
    func snapshotGeneratorRouteDestinationView() async throws {
        try await assertPreviewSnapshot("GeneratorRouteDestinationView") {
            GeneratorRPG.GeneratorRouteDestinationView(itemId: GeneratorModel.previewId)
        }
    }

    // snapshot-root: GeneratorRPG::PdfContentExtractionView
    @Test("PdfContentExtractionView")
    func snapshotPdfContentExtractionView() async throws {
        try await assertPreviewSnapshot("PdfContentExtractionView") {
            let document = PreviewAssetFixture.url(.pdf)
                .flatMap(PDFDocument.init(url:))
                ?? PDFDocument()
            GeneratorRPG.PdfContentExtractionView(pdfDocument: document) { _ in }
        }
    }

    // snapshot-root: GeneratorRPG::PdfSummaryAnalysisView
    @Test("PdfSummaryAnalysisView")
    func snapshotPdfSummaryAnalysisView() async throws {
        try await assertPreviewSnapshot("PdfSummaryAnalysisView") {
            if let url = PreviewAssetFixture.url(.pdf),
                   let pdfDocument = PDFDocument(url: url) {
                    GeneratorRPG.PdfSummaryAnalysisView(pdfDocument: pdfDocument) { content in
            #if DEBUG
                        print("Analyzed: \(content.title)")
            #endif
                    }
                } else {
                    Text(verbatim: "PDF fixture is available in Debug previews")
                }
        }
    }

    // snapshot-root: GeneratorRPG::TableSummaryAnalysisView
    @Test("TableSummaryAnalysisView")
    func snapshotTableSummaryAnalysisView() async throws {
        try await assertPreviewSnapshot("TableSummaryAnalysisView") {
            GeneratorRPG.TableSummaryAnalysisView(entriesText: "A ruined watchtower overlooks the northern road.") { _ in }
        }
    }

    // snapshot-root: GeneratorRPG::TextSummaryExtractionView
    @Test("TextSummaryExtractionView")
    func snapshotTextSummaryExtractionView() async throws {
        try await assertPreviewSnapshot("TextSummaryExtractionView") {
            NavigationStack {
                GeneratorRPG.TextSummaryExtractionView(
                    module: .table,
                    entriesText: "A moss-covered altar stands in the center of the chamber."
                ) { _, _ in }
            }
        }
    }

    private func assertPreviewSnapshot<Content: View>(
        _ name: String,
        @ViewBuilder content: () -> Content
    ) async throws {
        let container = try await GeneratorRPGGeneratedPreviewSnapshotTestsFixtureCache.modelContainer()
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
private enum GeneratorRPGGeneratedPreviewSnapshotTestsFixtureCache {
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
