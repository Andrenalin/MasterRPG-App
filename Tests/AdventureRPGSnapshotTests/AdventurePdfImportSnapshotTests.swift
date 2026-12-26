// @copyright André Trettin

#if os(iOS)

import CharacterRPG
import CoreRPG
import PdfRPG
import SnapshotTesting
import SwiftData
import SwiftUI
import Testing
@testable import AdventureRPG
@testable import GeneratorRPG
@testable import MapRPG
@testable import PhotoRPG
@testable import TableRPG

/// The screens of "New Adventure from PDF", from choosing the PDF to the review of what was made.
@MainActor
@Suite(.serialized, .snapshots, .tags(.snapshot))
struct AdventurePdfImportSnapshotTests {
    // snapshot-root: AdventureRPG::AdventurePdfImportWindowContent
    @Test("New Adventure from PDF, choosing")
    func choosing() async throws {
        let root = AdventureRootModel.previewFixture()
        root.pdfImport.begin()

        try await assertImport("Choosing", root: root) {
            AdventurePdfImportWindowContent(root: root)
        }
    }

    // snapshot-root: AdventureRPG::AdventurePdfImportFlowView
    @Test("New Adventure from PDF, preparing, in German")
    func preparing() async throws {
        let model = importModel()
        model.begin()
        model.choosePdf(UUID())
        try await wait { !model.isDetectingLanguage }
        let root = AdventureRootModel.previewFixture()

        try await assertImport("PreparingGerman", root: root, locale: Locale(identifier: "de_DE")) {
            AdventurePdfImportFlowView(root: root, model: model)
        }
    }

    // snapshot-root: AdventureRPG::AdventurePdfExtractionView
    @Test("New Adventure from PDF, reading")
    func reading() async throws {
        let picture = try #require(Self.picture.pngData())
        let model = importModel(readProgress: [
            AdventurePdfProgress(step: .readingText, completed: 12, total: 12, highlight: .words(4200)),
            AdventurePdfProgress(step: .findingPictures, completed: 12, total: 12, highlight: .pictures(9)),
            AdventurePdfProgress(step: .extractingPictures, completed: 1, total: 9, highlight: .picture(picture)),
            AdventurePdfProgress(
                step: .readingImageText, completed: 3, total: 12, page: 3, highlight: .recognized("The Hall of the Sentries")
            )
        ])
        model.start(pdfId: UUID())
        try await wait { !model.thumbnails.isEmpty && model.recognizedText != nil }

        try await assertImport("Reading", root: AdventureRootModel.previewFixture()) {
            AdventurePdfExtractionView(model: model)
        }
        model.cancel()
    }

    @Test("New Adventure from PDF, saving")
    func saving() async throws {
        let model = importModel(madeItems: [
            AdventureReviewItem(kind: .photo, itemId: UUID(), name: "Tower at Night", page: 1),
            AdventureReviewItem(kind: .table, itemId: UUID(), name: "Random Encounters", page: 4),
            AdventureReviewItem(kind: .character, itemId: UUID(), name: "Goblin Sentry", page: 6),
            AdventureReviewItem(kind: .map, itemId: UUID(), name: "Ground Floor", page: 7)
        ])
        model.start(pdfId: UUID())
        try await wait { model.madeItems.count == 4 }

        try await assertImport("Saving", root: AdventureRootModel.previewFixture()) {
            AdventurePdfExtractionView(model: model)
        }
        model.cancel()
    }

    // snapshot-root: AdventureRPG::AdventurePdfReviewView
    @Test("Review of an imported Adventure, with a warning")
    func review() async throws {
        let root = AdventureRootModel.previewFixture()
        let model = reviewModel(root: root, items: Self.reviewItems)

        try await assertImport("Review", root: root) {
            ManagedNavigationStack {
                AdventurePdfReviewView(model: model, root: root, hasWarnings: true)
            }
            .environment(model)
        }
    }

    @Test("Review of an import that made nothing")
    func emptyReview() async throws {
        let root = AdventureRootModel.previewFixture()
        let model = reviewModel(root: root, items: [])

        try await assertImport("ReviewEmpty", root: root) {
            AdventurePdfReviewView(model: model, root: root)
        }
    }

    // snapshot-root: AdventureRPG::AdventureReviewRouteView
    @Test("Review of one text of an imported Adventure")
    func reviewEntry() async throws {
        let root = AdventureRootModel.previewFixture()
        let item = AdventureReviewItem(kind: .entry, entryId: UUID(), name: "The Hall", page: 5)
        let model = reviewModel(root: root, items: [item])

        try await assertImport("ReviewEntry", root: root) {
            ManagedNavigationStack {
                AdventureReviewRouteView(itemId: item.id)
            }
            .environment(model)
        }
    }

    // snapshot-root: AdventureRPG::AdventureReviewOwnerSheet
    @Test("Who gets the Photo")
    func ownerSheet() async throws {
        let root = AdventureRootModel.previewFixture()
        let model = reviewModel(root: root, items: [
            AdventureReviewItem(kind: .photo, itemId: PhotoModel.previewId, name: "Photo", page: 2),
            AdventureReviewItem(kind: .entry, entryId: UUID(), name: "The Hall", page: 2)
        ])

        try await assertImport("OwnerSheet", root: root) {
            AdventureReviewOwnerSheet(model: model, target: .map)
        }
    }

    // snapshot-root: AdventureRPG::AdventureReviewTextTargetSheet
    @Test("Where the text goes")
    func textTargetSheet() async throws {
        let root = AdventureRootModel.previewFixture()
        let model = reviewModel(root: root, items: [
            AdventureReviewItem(kind: .entry, entryId: UUID(), name: "The Hall", page: 5),
            AdventureReviewItem(kind: .table, itemId: TableModel.previewId, name: "Table", page: 3)
        ])

        try await assertImport("TextTargetSheet", root: root) {
            AdventureReviewTextTargetSheet(model: model, target: .table)
        }
    }

    // MARK: - Fixtures

    private static var reviewItems: [AdventureReviewItem] {
        [
            AdventureReviewItem(kind: .photo, itemId: PhotoModel.previewId, name: "Photo", page: 2),
            AdventureReviewItem(kind: .table, itemId: TableModel.previewId, name: "Table", page: 3),
            AdventureReviewItem(kind: .entry, entryId: UUID(), name: "The Hall", page: 5),
            AdventureReviewItem(kind: .entry, entryId: UUID(), name: "The Cellar", page: 6)
        ]
    }

    private static var picture: UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64), format: format).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        }
    }

    private func reviewModel(root: AdventureRootModel, items: [AdventureReviewItem]) -> AdventurePdfReviewModel {
        AdventurePdfReviewModel(
            session: AdventurePdfReviewSession(
                adventureId: AdventureModel.previewId, pdfId: UUID(), name: "The Tower", items: items
            ),
            controller: AdventurePdfReviewController(root: root),
            loadPage: { _ in nil }
        )
    }

    /// An import that stays where it is: in the reading, or, with `madeItems`, in the saving.
    private func importModel(
        readProgress: [AdventurePdfProgress] = [],
        madeItems: [AdventureReviewItem] = []
    ) -> AdventurePdfImportModel {
        let content = PdfAdventureContent(
            name: "The Tower",
            text: AdventureText(
                sections: [AdventureTextSection(title: "The Hall", content: "A great hall.", firstPage: 1, lastPage: 1)],
                report: AdventureTextReport(
                    pages: [], issues: [], language: "en", languageConfidence: 1, removedRunningLines: [],
                    continuedParagraphs: 0, pictureTitleCount: 0
                )
            )
        )
        return AdventurePdfImportModel(steps: AdventurePdfImportSteps(
            read: { _, _, progress in
                for report in readProgress { progress(report) }
                if madeItems.isEmpty { try await Task.sleep(for: .seconds(3600)) }
                return content
            },
            save: { _, reporter in
                reporter(AdventurePdfProgress(step: .savingPictures, completed: 4, total: 9))
                for item in madeItems { reporter.made(item) }
                try? await Task.sleep(for: .seconds(3600))
                return AdventurePdfImportResult(adventureId: UUID())
            },
            name: { _ in "The Tower" },
            title: { _ in "The Tower" }
        ))
    }

    /// Lets the import's tasks run until `condition` holds. The snapshot targets do not compile `TestSupport`.
    private func wait(until condition: () -> Bool) async throws {
        for _ in 0..<3000 where !condition() {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(condition())
    }

    private func assertImport<Content: View>(
        _ name: String,
        root: AdventureRootModel,
        locale: Locale = SnapshotTestEnvironment.locale,
        testName: String = #function,
        @ViewBuilder content: () -> Content
    ) async throws {
        let container = try await AdventureRPG.MockData.makeSharedContext()
        let gameState = AppGameStateModel()
        assertRepositorySnapshot(
            of: content()
                .environment(root)
                .environment(gameState)
                .environment(AppNavigationModel(appGameStateModel: gameState))
                .environment(AppWindowSizeModel())
                .environment(CacheItemListModel())
                .environment(AppFocusModel())
                .environment(SearchBarVisibleModel())
                .environment(ScenesManager())
                .environment(root.characterRoot)
                .environment(root.mapRoot)
                .environment(root.pdfRoot)
                .environment(root.photoRoot)
                .environment(root.tableRoot)
                .modifier(MockRootViewModifier())
                .modelContainer(container)
                .moduleTint(root.configurable.module)
                .environment(\.locale, locale)
                .environment(\.horizontalSizeClass, .compact)
                .deterministicSnapshotEnvironment()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.white),
            as: .screen(),
            named: name,
            testName: testName
        )
    }
}

#endif
