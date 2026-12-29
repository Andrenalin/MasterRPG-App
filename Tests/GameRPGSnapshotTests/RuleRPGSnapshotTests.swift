// @copyright André Trettin

#if os(iOS)

import CharacterRPG
import CoreRPG
import GeneratorRPG
import PhotoRPG
import SnapshotTesting
import SwiftUI
import TableRPG
import Testing
@testable import RuleRPG

/// The screens of the Rule module: light iPhone screens, plus a few in dark mode, in German and at
/// the width of an iPad.
@MainActor
@Suite(.serialized, .snapshots, .tags(.snapshot))
struct RuleRPGSnapshotTests {
    // snapshot-root: RuleRPG::DetailRootView
    @Test("Rule detail")
    func detail() {
        assertRule("Detail") { root in
            ManagedNavigationStack {
                DetailRootView(root: root, model: .preview)
            }
        }
    }

    @Test("Rule detail in dark mode")
    func darkDetail() {
        assertRule("DetailDark", colorScheme: .dark) { root in
            ManagedNavigationStack {
                DetailRootView(root: root, model: .preview)
            }
        }
    }

    // snapshot-root: RuleRPG::ViewerRootView
    @Test("Rule viewer")
    func viewer() {
        assertRule("Viewer") { _ in
            ManagedNavigationStack {
                ViewerRootView(model: .preview, configuration: ViewerConfiguration())
            }
        }
    }

    // snapshot-root: RuleRPG::RuleRootView
    @Test("Rule list at the width of an iPad")
    func regularWidthRoot() {
        assertRule("RootRegular", size: CGSize(width: 1024, height: 768), sizeClass: .regular) { _ in
            ManagedNavigationStack {
                RuleRootView(restoresState: false)
            }
        }
    }

    // snapshot-root: RuleRPG::LinkRootView
    @Test("Rule link list")
    func linkList() {
        assertRule("Link") { _ in
            ManagedNavigationStack {
                LinkRootView(
                    type: .inspector,
                    itemSelectionModel: ItemSelectionModel(allowCollections: true, allowEntrySelection: true)
                )
            }
        }
    }

    // snapshot-root: RuleRPG::DetailListView
    @Test("Rule list")
    func list() {
        assertRule("List") { root in
            DetailListView(root: root, model: .preview, folderListController: root.folderListController)
        }
    }

    // snapshot-root: RuleRPG::DetailFolderListView
    @Test("Rule folder list")
    func folderList() {
        assertRule("FolderList") { root in
            DetailFolderListView(root: root, model: .preview, folderListController: root.folderListController)
        }
    }

    // snapshot-root: RuleRPG::DetailEditorView
    // snapshot-root: RuleRPG::RuleMetadataEditor
    @Test("Rule editor")
    func editor() {
        assertRule("Editor") { root in
            DetailEditorView(root: root, model: .preview)
        }
    }

    // snapshot-root: RuleRPG::RuleStepsSection
    @Test("Rule steps")
    func steps() {
        // The section is shown only with a root that can save the Characters of a blueprint.
        let stepsRoot = RuleRootModel(tagController: .preview, characterRoot: CharacterRootModel.preview)
        let model = RuleModel(
            id: UUID(),
            name: "Character Creation",
            tags: [RulePdfChapterKind.creation.tag],
            entries: [
                RuleEntryModel(
                    id: UUID(), name: "Choose a People", content: "",
                    step: RuleStep(kind: .choice, options: ["Human", "Elf", "Dwarf"])
                ),
                RuleEntryModel(
                    id: UUID(), name: "Spread the Attributes", content: "",
                    step: RuleStep(kind: .spread, options: ["Body", "Mobility", "Mind"], amount: 20, maximum: 8)
                ),
                RuleEntryModel(
                    id: UUID(), name: "Hit Points", content: "",
                    step: RuleStep(kind: .formula, name: "Hit Points", expression: "Body + 10")
                )
            ]
        )
        assertRule("Steps") { _ in
            Form {
                RuleStepsSection(root: stepsRoot, model: model, editing: .constant(nil))
            }
        }
    }

    // snapshot-root: RuleRPG::RuleSourceDisclosureView
    @Test("Rule source")
    func source() {
        assertRule("Source") { _ in
            Form {
                RuleSourceDisclosureView(metadata: RuleModel.preview.sourceMetadata)
            }
        }
    }

    @Test("Rule detail at the width of an iPad")
    func regularWidthDetail() {
        assertRule("DetailRegular", size: CGSize(width: 1024, height: 768), sizeClass: .regular) { root in
            ManagedNavigationStack {
                DetailRootView(root: root, model: .preview)
            }
        }
    }

    // snapshot-root: RuleRPG::RulePdfImportFlowView
    // snapshot-root: RuleRPG::RulePdfImportWindowContent
    @Test("New Rule from PDF, choosing")
    func importChoosing() {
        let model = importModel()
        model.begin()
        assertRule("ImportChoosing") { root in
            RulePdfImportFlowView(root: root, model: model)
        }
    }

    @Test("New Rule from PDF, preparing, in German")
    func importPreparing() async throws {
        let model = importModel()
        model.begin()
        model.choosePdf(UUID())
        try await wait { !model.isDetectingLanguage }
        assertRule("ImportPreparingGerman", locale: Locale(identifier: "de_DE")) { root in
            RulePdfImportFlowView(root: root, model: model)
        }
    }

    // snapshot-root: RuleRPG::RulePdfExtractionView
    @Test("New Rule from PDF, reading")
    func importReading() async throws {
        let model = importModel()
        model.start(pdfId: UUID())
        try await wait { model.phase == .running }
        assertRule("ImportReading") { _ in
            RulePdfExtractionView(model: model)
        }
        model.cancel()
    }

    // snapshot-root: RuleRPG::RulePdfReviewView
    @Test("Review of an imported Rule")
    func review() {
        assertRule("Review") { root in
            ManagedNavigationStack {
                reviewView(root: root)
            }
        }
    }

    @Test("Review of an imported Rule in German")
    func germanReview() {
        assertRule("ReviewGerman", locale: Locale(identifier: "de_DE")) { root in
            ManagedNavigationStack {
                reviewView(root: root)
            }
        }
    }

    private func reviewView(root: RuleRootModel) -> some View {
        let model = RulePdfReviewModel(
            session: RulePdfReviewSession(
                pdfId: UUID(),
                name: "Rule Book",
                items: [
                    RuleReviewItem(kind: .rule, itemId: RuleModel.preview.id, name: "Character Creation", page: 4),
                    RuleReviewItem(kind: .character, itemId: UUID(), name: "Goblin", page: 12),
                    RuleReviewItem(kind: .table, itemId: UUID(), name: "Random Encounters", page: 30)
                ]
            ),
            controller: RulePdfReviewController(
                ruleRoot: root,
                tableRoot: TableRootModel.preview,
                characterRoot: CharacterRootModel.preview,
                photoRoot: PhotoRootModel.preview
            ),
            loadPage: { _ in nil }
        )
        return RulePdfReviewView(model: model, root: root, notes: [.missingChapter(.levelUp), .textWarnings])
    }

    /// Lets the import's tasks run until `condition` holds. The snapshot targets do not compile `TestSupport`.
    private func wait(until condition: () -> Bool) async throws {
        for _ in 0..<3000 where !condition() {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(condition())
    }

    /// An import whose reading never ends, so that its screens stay as they are.
    private func importModel() -> RulePdfImportModel {
        RulePdfImportModel(steps: RulePdfImportSteps(
            read: { _, _, _ in
                try await Task.sleep(for: .seconds(3600))
                throw CancellationError()
            },
            write: { _, _, _, _ in throw CancellationError() },
            availableModels: { [.onDevice, .privateCloud] },
            save: { _, _, _, _ in RulePdfSavedRules() },
            finish: { saved, _, _, _ in saved.result },
            title: { _ in "Rule Book" }
        ))
    }

    private func assertRule<Content: View>(
        _ name: String,
        size: CGSize = CGSize(width: 390, height: 844),
        sizeClass: UserInterfaceSizeClass = .compact,
        colorScheme: ColorScheme = .light,
        locale: Locale = SnapshotTestEnvironment.locale,
        testName: String = #function,
        @ViewBuilder content: (RuleRootModel) -> Content
    ) {
        let root = RuleRootModel.preview
        let gameState = AppGameStateModel()
        assertRepositorySnapshot(
            of: content(root)
                .environment(root)
                .environment(gameState)
                .environment(AppNavigationModel(appGameStateModel: gameState))
                .environment(SearchBarVisibleModel())
                .environment(AppWindowSizeModel())
                .environment(CacheItemListModel())
                .environment(ScenesManager())
                .environment(AppFocusModel())
                .tint(NetworkModules.rule.tint)
                .environment(\.locale, locale)
                .environment(\.colorScheme, colorScheme)
                .environment(\.horizontalSizeClass, sizeClass)
                .deterministicSnapshotEnvironment()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(colorScheme == .dark ? Color.black : Color.white),
            as: .screen(
                width: size.width,
                height: size.height,
                traits: UITraitCollection(userInterfaceStyle: colorScheme == .dark ? .dark : .light)
            ),
            named: name,
            testName: testName
        )
    }
}

#endif
