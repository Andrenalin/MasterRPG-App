// @copyright André Trettin

import Foundation
import SnapshotTesting
import SwiftData
import SwiftUI
import Testing
import CoreRPG
@testable import DiceRPG

@MainActor
@Suite(.serialized, .snapshots, .tags(.snapshot))
struct DiceRPGGeneratedPreviewSnapshotTests {
    // snapshot-root: DiceRPG::DiceFocusActionBar
    @Test("DiceFocusActionBar")
    func snapshotDiceFocusActionBar() async throws {
        try await assertPreviewSnapshot("DiceFocusActionBar") {
            DiceRPG.DiceFocusActionBar()
                .environment(DiceDisplayModel())
                .contrastSnapshotBackground()
        }
    }

    // snapshot-root: DiceRPG::DiceFocusResult
    @Test("DiceFocusResult")
    func snapshotDiceFocusResult() async throws {
        try await assertPreviewSnapshot("DiceFocusResult") {
            DiceRPG.DiceFocusResult()
                .environment(DiceDisplayModel())
        }
    }

    // snapshot-root: DiceRPG::DiceFocusRoll
    @Test("DiceFocusRoll")
    func snapshotDiceFocusRoll() async throws {
        try await assertPreviewSnapshot("DiceFocusRoll") {
            DiceRPG.DiceFocusRoll()
                .environment(DiceDisplayModel())
        }
    }

    // snapshot-root: DiceRPG::DiceGameActionBar
    @Test("DiceGameActionBar")
    func snapshotDiceGameActionBar() async throws {
        try await assertPreviewSnapshot("DiceGameActionBar") {
            ZStack {
                Color.black
            
                DiceRPG.DiceGameActionBar(itemId: DiceModel.previewId, showFocusButton: true, canShowPlayer: true, hideOwnDice: false)
            }
        }
    }

    // snapshot-root: DiceRPG::DiceGameResult
    @Test("DiceGameResult")
    func snapshotDiceGameResult() async throws {
        try await assertPreviewSnapshot("DiceGameResult") {
            ZStack(alignment: .topLeading) {
                DiceRPG.DiceGameResult(itemId: DiceModel.previewId, isTrailing: false)
                    .environment(DiceRootModel.preview)
                    .environment(DiceDisplayModel())
            }
        }
    }

    // snapshot-root: DiceRPG::DicePlayerRoot
    @Test("DicePlayerRoot")
    func snapshotDicePlayerRoot() async throws {
        try await assertPreviewSnapshot("DicePlayerRoot") {
            DiceRPG.DicePlayerRoot()
                .environment(DiceRootModel.preview)
                .environment(DiceDisplayModel(showPlayerDice: true))
        }
    }

    // snapshot-root: DiceRPG::DiceRoll
    @Test("DiceRoll")
    func snapshotDiceRoll() async throws {
        try await assertPreviewSnapshot("DiceRoll") {
            DiceRPG.DiceRoll(itemId: DiceModel.previewId)
        }
    }

    // snapshot-root: DiceRPG::DieViewerView
    @Test("DieViewerView")
    func snapshotDieViewerView() async throws {
        try await assertPreviewSnapshot("DieViewerView") {
            Group {
                DiceRPG.DieViewerView(gameController: .preview, diceId: DiceModel.previewId, die: .previewDisplayTen, withoutResult: true, resultColor: [])
                DieViewerView(gameController: .preview, diceId: DiceModel.previewId, die: .previewDisplayTwenty, withoutResult: true, resultColor: [])
                DieViewerView(gameController: .preview, diceId: DiceModel.previewId, die: .previewDisplaySuccess, withoutResult: false, resultColor: [true, false])
                DieViewerView(gameController: .preview, diceId: DiceModel.previewId, die: .previewDisplayFailure, withoutResult: false, resultColor: [false, true])
            }
            .padding(32)
            .background(.blue.opacity(0.8))
        }
    }

    // snapshot-root: DiceRPG::DiceOverlay
    @Test("DiceOverlay")
    func snapshotDiceOverlay() async throws {
        try await assertPreviewSnapshot("DiceOverlay") {
            ZStack(alignment: .topLeading) {
                DiceRPG.DiceOverlay(item: .preview)
                    .environment(DiceDisplayModel(isEditing: true, showPlayerDice: false, showDiceValueEditor: false))
            }
        }
    }

    // snapshot-root: DiceRPG::DiceInlineEditor
    @Test("DiceInlineEditor")
    func snapshotDiceInlineEditor() async throws {
        try await assertPreviewSnapshot("DiceInlineEditor") {
            ZStack(alignment: .topLeading) {
                DiceRPG.DiceInlineEditor(itemId: DiceModel.previewId)
                    .environment(DiceDisplayModel(isEditing: true, showPlayerDice: false, showDiceValueEditor: false))
            }
        }
    }

    // snapshot-root: DiceRPG::DiceQuickEditor
    @Test("DiceQuickEditor")
    func snapshotDiceQuickEditor() async throws {
        try await assertPreviewSnapshot("DiceQuickEditor") {
            DiceRPG.DiceQuickEditor(itemId: DiceModel.previewId) { _ in }
        }
    }

    // snapshot-root: DiceRPG::GameDiceBag
    @Test("GameDiceBag")
    func snapshotGameDiceBag() async throws {
        try await assertPreviewSnapshot("GameDiceBag") {
            DiceRPG.GameDiceBag { _ in }
                .environment(DiceRootModel.previewWithData)
        }
    }

    // snapshot-root: DiceRPG::RootDiceOverlay
    @Test("RootDiceOverlay")
    func snapshotRootDiceOverlay() async throws {
        try await assertPreviewSnapshot("RootDiceOverlay") {
            Rectangle().fill(Color.red.gradient.opacity(0.5)).ignoresSafeArea()
                .overlay {
                    DiceRPG.RootDiceOverlay()
                }
                .environment(DiceDisplayModel())
        }
    }

    // snapshot-root: DiceRPG::DiceRootView
    @Test("DiceRootView")
    func snapshotDiceRootView() async throws {
        try await assertPreviewSnapshot("DiceRootView") {
            ManagedNavigationStack {
                DiceRPG.DiceRootView(restoresState: false)
            }
        }
    }

    // snapshot-root: DiceRPG::LinkRootView
    @Test("LinkRootView")
    func snapshotLinkRootView() async throws {
        try await assertPreviewSnapshot("LinkRootView") {
            DiceRPG.LinkRootView(type: .window, itemSelectionModel: ItemSelectionModel())
        }
    }

    // snapshot-root: DiceRPG::DiceRouteDestinationView
    @Test("DiceRouteDestinationView")
    func snapshotDiceRouteDestinationView() async throws {
        try await assertPreviewSnapshot("DiceRouteDestinationView") {
            DiceRPG.DiceRouteDestinationView(itemId: DiceModel.previewId)
        }
    }

    // snapshot-root: DiceRPG::SelectionDestinationView
    @Test("SelectionDestinationView")
    func snapshotSelectionDestinationView() async throws {
        try await assertPreviewSnapshot("SelectionDestinationView") {
            DiceRPG.SelectionDestinationView()
        }
    }

    // snapshot-root: DiceRPG::DiceInline
    @Test("DiceInline")
    func snapshotDiceInline() async throws {
        try await assertPreviewSnapshot("DiceInline") {
            DiceRPG.DiceInline(itemId: DiceModel.previewId, resultCategory: ResultCategory(id: UUID(), module: .dice), player: true)
                .environment(DiceRootModel.preview)
        }
    }

    // snapshot-root: DiceRPG::DropChooseView
    @Test("DropChooseView")
    func snapshotDropChooseView() async throws {
        try await assertPreviewSnapshot("DropChooseView") {
            ManagedNavigationStack {
                DiceRPG.DropChooseView(selectionModel: ItemSelectionModel())
            }
        }
    }

    // snapshot-root: DiceRPG::EmptyDropButton
    @Test("EmptyDropButton")
    func snapshotEmptyDropButton() async throws {
        try await assertPreviewSnapshot("EmptyDropButton") {
            DiceRPG.EmptyDropButton(selectionModel: ItemSelectionModel())
                .environment(AppWindowSizeModel())
                .environment(ScenesManager())
        }
    }

    // snapshot-root: DiceRPG::InlineRowViewer
    @Test("InlineRowViewer")
    func snapshotInlineRowViewer() async throws {
        try await assertPreviewSnapshot("InlineRowViewer") {
            DiceRPG.InlineRowViewer(source: ItemRowModel(itemId: MockData.previewId, typeId: .dice), destination: ItemRowModel(itemId: UUID(), entryId: nil, typeId: .table))
        }
    }

    private func assertPreviewSnapshot<Content: View>(
        _ name: String,
        @ViewBuilder content: () -> Content
    ) async throws {
        let root = DiceRootModel.previewFixture()
        let container = try await DiceRPGGeneratedPreviewSnapshotTestsFixtureCache.modelContainer()
        assertRepositorySnapshot(
            of: content()
                .modifier(MockRootViewModifier(root: root))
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
private enum DiceRPGGeneratedPreviewSnapshotTestsFixtureCache {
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
