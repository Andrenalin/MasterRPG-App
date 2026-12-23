// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
@testable import CoreRPG
import CoreGraphics
import Foundation
import PDFKit
import Testing

@testable import AdventureRPG
@testable import CharacterRPG
@testable import GeneratorRPG
import MapRPG
import PdfRPG
import PhotoRPG
import TableRPG

/// "New Adventure from PDF" imported again: what the library had stays as it was, whatever the review does.
@MainActor
@Suite("Adventure PDF re-import review")
struct AdventurePdfReuseReviewTests {
    /// The content of `AdventurePdfReviewTests`, taken from the library where it can be.
    private func content(sections extra: [AdventureTextSection] = []) -> PdfAdventureContent {
        let base = AdventurePdfReviewTests.tableContent()
        var content = PdfAdventureContent(
            name: base.name,
            text: AdventureText(sections: base.text.sections + extra, report: base.text.report),
            tables: base.tables
        )
        content.reusesExisting = true
        return content
    }

    private func model(of result: AdventurePdfImportResult, root: AdventureRootModel) -> AdventurePdfReviewModel {
        let session = AdventurePdfReviewSession(
            adventureId: result.adventureId, pdfId: UUID(), name: "Der Turm", items: result.items, reuse: result.reuse,
            repointedLinks: result.repointedLinks
        )
        return AdventurePdfReviewModel(session: session, controller: AdventurePdfReviewController(root: root), loadPage: { _ in nil })
    }

    /// What an entry says. Its models also compare when each was written, so a text put back would count as another one.
    private struct Entry: Equatable {
        var id: UUID
        var name: String
        var content: String
    }

    private func entries(_ adventureId: UUID, root: AdventureRootModel) throws -> [Entry] {
        try #require(root.itemController.itemSync(for: adventureId, noGame: true)).entries
            .map { Entry(id: $0.id, name: $0.name, content: $0.content) }
    }

    @Test("Removing a reused Table in the review leaves it and the library Adventure as they were")
    func removingReusedItem() async throws {
        let root = try await MockRoot.importTestData()
        let first = await root.importAdventure(content())
        let before = try entries(first.adventureId, root: root)
        let second = await root.importAdventure(content())
        let review = model(of: second, root: root)
        let table = try #require(review.items.first { $0.kind == .table })

        review.setRemoved(true, for: table)
        await review.removeMarked()
        review.cleanLinks()

        #expect(try entries(first.adventureId, root: root) == before)
        #expect(root.tableRoot.itemControllable.itemSync(for: try #require(table.itemId)) != nil)
    }

    @Test("Making a reused Table text leaves the library Adventure as it was")
    func retypingReusedItem() async throws {
        let root = try await MockRoot.importTestData()
        let first = await root.importAdventure(content())
        let before = try entries(first.adventureId, root: root)
        let second = await root.importAdventure(content())
        let review = model(of: second, root: root)
        let table = try #require(review.items.first { $0.kind == .table })

        await review.retype(table, to: .text)

        #expect(try entries(first.adventureId, root: root) == before)
    }

    @Test("A deleted Table imported again is linked by the library Adventure; Discard puts the old link back")
    func repointedLinkAndDiscard() async throws {
        let root = try await MockRoot.importTestData()
        let first = await root.importAdventure(content())
        let oldTableId = try #require(first.items.first { $0.kind == .table }?.itemId)
        await root.tableRoot.editControllable.delete(itemId: oldTableId)
        let before = try entries(first.adventureId, root: root)

        let second = await root.importAdventure(content())

        let newTableId = try #require(second.items.first { $0.kind == .table }?.itemId)
        #expect(second.adventureId == first.adventureId)
        #expect(second.repointedLinks.map(\.newItemId) == [newTableId])
        let repointed = try entries(first.adventureId, root: root)
        #expect(repointed.contains { $0.content.contains(newTableId.uuidString) })
        #expect(!repointed.contains { $0.content.contains(oldTableId.uuidString) })

        await model(of: second, root: root).discardAll()

        #expect(root.tableRoot.itemControllable.itemSync(for: newTableId) == nil)
        #expect(try entries(first.adventureId, root: root) == before)
    }

    @Test("Removing the new Table of a repointed link restores the link and adds no entry")
    func removingRepointedItem() async throws {
        let root = try await MockRoot.importTestData()
        let first = await root.importAdventure(content())
        let oldTableId = try #require(first.items.first { $0.kind == .table }?.itemId)
        await root.tableRoot.editControllable.delete(itemId: oldTableId)
        let before = try entries(first.adventureId, root: root)
        let second = await root.importAdventure(content())
        let review = model(of: second, root: root)
        let table = try #require(review.items.first { $0.kind == .table })

        review.setRemoved(true, for: table)
        await review.removeMarked()

        #expect(try entries(first.adventureId, root: root) == before)
    }

    @Test("A reused item gets no text of the review and is not moved into the folder of the PDF")
    func reusedItemIsNoTarget() async throws {
        let root = try await MockRoot.importTestData()
        let first = await root.importAdventure(content())
        let reusedId = try #require(first.items.first { $0.kind == .table }?.itemId)
        let before = try entries(first.adventureId, root: root)
        let cellar = AdventureTextSection(title: "Der Keller", content: "Ein dunkler Keller.", firstPage: 5, lastPage: 5)
        let second = await root.importAdventure(content(sections: [cellar]))
        let review = model(of: second, root: root)
        let entry = try #require(review.items.first { $0.kind == .entry })

        #expect(review.textTargets(for: .table).isEmpty)
        await review.retype(entry, to: .table)

        let made = try #require(review.items.first { $0.kind == .table && $0.itemId != reusedId })
        #expect(root.tableRoot.itemControllable.itemSync(for: reusedId)?.parentId == nil)
        await review.discardAll()
        #expect(root.tableRoot.itemControllable.itemSync(for: try #require(made.itemId)) == nil)
        #expect(root.tableRoot.itemControllable.itemSync(for: reusedId) != nil)
        #expect(try entries(first.adventureId, root: root) == before)
    }

    @Test("The picture of a creature whose Character of the library has no portrait becomes a Photo")
    func portraitOfReusedCharacter() async throws {
        let root = try await MockRoot.importTestData()
        let text = AdventureText(
            sections: [AdventurePdfImportTests.section("Der Wolf", "Ein grauer Wolf lauert.\n\n" + AdventurePdfImportTests.wolfStats)],
            report: AdventurePdfImportTests.report()
        )
        _ = await root.importAdventure(PdfAdventureContent(name: "Der Turm", text: text))
        let segment = try #require(text.classified().segments.firstIndex { $0.kind == .character })
        var content = PdfAdventureContent(
            name: "Der Turm", text: text,
            pictures: [AdventurePdfImportTests.picture(
                "Der Turm – Wolf", section: 0, use: .character(segment: segment), data: try AdventurePdfImportTests.jpegData()
            )]
        )
        content.reusesExisting = true
        let photos = root.photoRoot.itemControllable.itemDataModel.items.count

        let result = await root.importAdventure(content)

        let wolf = try #require(result.items.first { $0.kind == .character })
        #expect(result.reuse.keeps(try #require(wolf.itemId)))
        #expect(root.photoRoot.itemControllable.itemDataModel.items.count == photos + 1)
    }

    @Test("The saved Adventure is in the link register of what it links")
    func adventureRegistersItsLinks() async throws {
        let root = try await MockRoot.importTestData()
        let result = await root.importAdventure(content())
        let tableId = try #require(result.items.first { $0.kind == .table }?.itemId)

        #expect(!root.linkRegisterController.used(for: ItemRowModel(itemId: tableId, typeId: .table)).isEmpty)
    }

    @Test("A description the user changed in the review is known, so a Photo given to the item keeps it")
    func changedDescriptionIsKnown() async throws {
        let root = try await MockRoot.importTestData()
        let text = AdventureText(
            sections: [AdventurePdfImportTests.section("Der Wolf", "Ein grauer Wolf lauert.\n\n" + AdventurePdfImportTests.wolfStats)],
            report: AdventurePdfImportTests.report()
        )
        let result = await root.importAdventure(PdfAdventureContent(name: "Der Turm", text: text))
        let review = model(of: result, root: root)
        let wolf = try #require(review.items.first { $0.kind == .character })
        #expect(!review.hasChangedDescription(wolf))

        root.characterRoot.editControllable.reset(
            name: nil, description: "Mein Wolf.", tags: nil, itemId: try #require(wolf.itemId), forceSave: true
        )

        #expect(review.hasChangedDescription(wolf))
    }

    // MARK: - Runs

    @MainActor
    private final class Gate {
        var pageCalls = 0
        var release: CheckedContinuation<Void, Never>?
        var holdsRead = true
    }

    private nonisolated static func snapshotter() throws -> PdfPageSnapshotter {
        let data = NSMutableData()
        let consumer = try #require(CGDataConsumer(data: data))
        var box = CGRect(x: 0, y: 0, width: 100, height: 100)
        let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
        context.beginPDFPage(nil)
        context.endPDFPage()
        context.closePDF()
        return PdfPageSnapshotter(document: try #require(PDFDocument(data: data as Data)))
    }

    @Test("A run that was cancelled while its PDF opened hands its pages to no later run")
    func cancelledRunKeepsItsPages() async throws {
        let gate = Gate()
        let old = try Self.snapshotter()
        var steps = AdventurePdfImportTests.steps(recorder: AdventurePdfImportTests.Recorder())
        steps.pages = { _ in
            gate.pageCalls += 1
            guard gate.pageCalls == 1 else { return nil }
            await withCheckedContinuation { gate.release = $0 }
            return old
        }
        steps.read = { _, _, progress in
            while gate.holdsRead { await Task.yield() }
            progress(AdventurePdfProgress(step: .readingText, completed: 1, total: 1, page: 1))
            try await Task.sleep(for: .seconds(30))
            throw CancellationError()
        }
        let model = AdventurePdfImportModel(steps: steps)

        model.start(pdfId: UUID())
        try #require(await awaitCondition { gate.release != nil })
        model.cancel()
        model.start(pdfId: UUID())
        try #require(await awaitCondition { gate.pageCalls == 2 })
        gate.release?.resume()
        gate.holdsRead = false
        try #require(await awaitCondition { model.progress?.page == 1 })
        #expect(await conditionHolds(for: .milliseconds(500)) { model.scanPage == nil })
        model.close()
    }
}

#endif
