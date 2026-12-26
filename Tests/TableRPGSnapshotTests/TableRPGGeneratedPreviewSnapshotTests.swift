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
@testable import TableRPG

@MainActor
@Suite(.serialized, .snapshots, .tags(.snapshot))
struct TableRPGGeneratedPreviewSnapshotTests {
    // snapshot-root: TableRPG::LinkRootView
    @Test("LinkRootView")
    func snapshotLinkRootView() async throws {
        try await assertPreviewSnapshot("LinkRootView") {
            ManagedNavigationStack(name: "Test") {
                TableRPG.LinkRootView(type: .inspector, itemSelectionModel: ItemSelectionModel(allowCollections: true, allowEntrySelection: true))
            }
        }
    }

    // snapshot-root: TableRPG::TableRootView
    @Test("TableRootView")
    func snapshotTableRootView() async throws {
        try await assertPreviewSnapshot("TableRootView") {
            ManagedNavigationStack {
                TableRPG.TableRootView(restoresState: false)
            }
        }
    }

    // snapshot-root: TableRPG::ViewerRootView
    @Test("ViewerRootView")
    func snapshotViewerRootView() async throws {
        try await assertPreviewSnapshot("ViewerRootView") {
            ManagedNavigationStack {
                TableRPG.ViewerRootView(model: .preview, configuration: .init(), dismissAction: nil)
            }
        }
    }

    // snapshot-root: TableRPG::ViewerRouteDestinationView
    @Test("ViewerRouteDestinationView")
    func snapshotViewerRouteDestinationView() async throws {
        try await assertPreviewSnapshot("ViewerRouteDestinationView") {
            TableRPG.ViewerRouteDestinationView(itemId: TableModel.previewId)
        }
    }

    // snapshot-root: TableRPG::TableExtractionDestination
    @Test("TableExtractionDestination")
    func snapshotTableExtractionDestination() async throws {
        try await assertPreviewSnapshot("TableExtractionDestination") {
            TableRPG.TableExtractionDestination(itemId: TableModel.previewId)
        }
    }

    // snapshot-root: TableRPG::TableRouteDestinationView
    @Test("TableRouteDestinationView")
    func snapshotTableRouteDestinationView() async throws {
        try await assertPreviewSnapshot("TableRouteDestinationView") {
            TableRPG.TableRouteDestinationView(itemId: TableModel.previewId)
        }
    }

    // snapshot-root: TableRPG::AddLinkButton
    @Test("AddLinkButton")
    func snapshotAddLinkButton() async throws {
        try await assertPreviewSnapshot("AddLinkButton") {
            TableRPG.AddLinkButton(root: .preview, model: .preview, module: .photo)
        }
    }

    // snapshot-root: TableRPG::TableExtractToolBarButton
    @Test("TableExtractToolBarButton")
    func snapshotTableExtractToolBarButton() async throws {
        try await assertPreviewSnapshot("TableExtractToolBarButton") {
            TableRPG.TableExtractToolBarButton(model: .preview)
        }
    }

    // snapshot-root: TableRPG::DetailEditorView
    @Test("DetailEditorView")
    func snapshotDetailEditorView() async throws {
        try await assertPreviewSnapshot("DetailEditorView") {
            TableRPG.DetailEditorView(root: .preview, model: .preview)
        }
    }

    // snapshot-root: TableRPG::DetailSelectionEditorView
    @Test("DetailSelectionEditorView")
    func snapshotDetailSelectionEditorView() async throws {
        try await assertPreviewSnapshot("DetailSelectionEditorView") {
            TableRPG.DetailSelectionEditorView(root: .preview, model: .preview)
        }
    }

    // snapshot-root: TableRPG::TableGenerationEditAsSheetButton
    @Test("TableGenerationEditAsSheetButton")
    func snapshotTableGenerationEditAsSheetButton() async throws {
        try await assertPreviewSnapshot("TableGenerationEditAsSheetButton") {
            TableRPG.TableGenerationEditAsSheetButton(model: .previewFullyDecided, controller: .preview)
                .padding()
                .contrastSnapshotBackground()
        }
    }

    // snapshot-root: TableRPG::TableGenerationFooterView
    @Test("TableGenerationFooterView")
    func snapshotTableGenerationFooterView() async throws {
        try await assertPreviewSnapshot("TableGenerationFooterView") {
            TableRPG.TableGenerationFooterView(
                closeAction: {},
                isEditingOutcomeSheet: false,
                saveAction: {},
                sendAction: { _ in }
            )
            .contrastSnapshotBackground()
        }
    }

    // snapshot-root: TableRPG::TableGenerationHeaderView
    @Test("TableGenerationHeaderView")
    func snapshotTableGenerationHeaderView() async throws {
        try await assertPreviewSnapshot("TableGenerationHeaderView") {
            TableRPG.TableGenerationHeaderView(model: .preview, controller: .preview)
        }
    }

    // snapshot-root: TableRPG::TableGenerationResultView
    @Test("TableGenerationResultView")
    func snapshotTableGenerationResultView() async throws {
        try await assertPreviewSnapshot("TableGenerationResultView") {
            // Multi-select table: only the linked entry is decided so far, the
            // rest are still undecided — not fully decided yet, stays compact.
            TableRPG.TableGenerationResultView(model: .previewNested)
                .padding()
        }
    }

    // snapshot-root: TableRPG::TableGenerationRootView
    @Test("TableGenerationRootView")
    func snapshotTableGenerationRootView() async throws {
        try await assertPreviewSnapshot("TableGenerationRootView") {
            TableRPG.TableGenerationRootView(
                itemId: TableModel.previewId,
                controller: .preview,
                sessionStore: .preview,
                dismissAction: {}
            )
            .preferredColorScheme(.dark)
        }
    }

    // snapshot-root: TableRPG::TableGenerationSaveSendButton
    @Test("TableGenerationSaveSendButton")
    func snapshotTableGenerationSaveSendButton() async throws {
        try await assertPreviewSnapshot("TableGenerationSaveSendButton") {
            TableRPG.TableGenerationSaveSendButton(saveAction: {}, sendAction: { _ in })
                .padding()
                .contrastSnapshotBackground()
        }
    }

    private func assertPreviewSnapshot<Content: View>(
        _ name: String,
        @ViewBuilder content: () -> Content
    ) async throws {
        let container = try await TableRPGGeneratedPreviewSnapshotTestsFixtureCache.modelContainer()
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
private enum TableRPGGeneratedPreviewSnapshotTestsFixtureCache {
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
