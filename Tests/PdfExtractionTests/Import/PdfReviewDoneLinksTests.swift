// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
@testable import CoreRPG
import Foundation
import Testing

@testable import AdventureRPG
@testable import CharacterRPG
@testable import GeneratorRPG
import MapRPG
import PdfRPG
import PhotoRPG
import TableRPG

/// The review of a real import, done like the user does it: items are renamed in their editors and marked as removed, then
/// Done. Afterwards every link of every entry of the Adventure is checked against what exists.
@MainActor
@Suite("Done in the review of a real import")
struct PdfReviewDoneLinksTests {
    /// What is wrong with the links of the entries of the Adventure: a link to an item that is gone or in the Trash, a label that
    /// is not the name the item has, an address the app cannot read, or text of a link left behind.
    static func problems(in adventureId: UUID, root: AdventureRootModel) -> [String] {
        guard let adventure = root.itemController.itemSync(for: adventureId, noGame: true) else { return ["the Adventure is gone"] }
        var problems: [String] = []
        for entry in adventure.entries {
            let links = LinkReplaceController.links(for: entry.content)
            for link in links {
                guard let kind = AdventurePdfReviewController.kind(of: link.module),
                      let itemRoot = AdventurePdfReviewController(root: root).itemRoot(of: kind) else {
                    problems.append("\(entry.name): link of module \(link.module) is not one of the review")
                    continue
                }
                guard let target = itemRoot.itemControllable.itemSync(for: link.itemId, noGame: true) else {
                    problems.append("\(entry.name): \(link.name) points at nothing")
                    continue
                }
                if target.isHidden { problems.append("\(entry.name): \(link.name) points into the Trash") }
                let name = link.entryId.flatMap { id in target.entries.first { $0.id == id }?.name } ?? target.name
                if link.entryId != nil, target.entries.first(where: { $0.id == link.entryId }) == nil {
                    problems.append("\(entry.name): \(link.name) points at an entry that is gone")
                } else if name != link.name {
                    problems.append("\(entry.name): label \(link.name) but the item is \(name)")
                }
            }
            // The scheme of a link in the text that is not part of a markdown link is broken.
            let withoutLinks = LinkBuilder.labels(in: entry.content)
            if withoutLinks.contains("\(URL.appScheme)://") { problems.append("\(entry.name): loose address in the text") }
            if entry.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { problems.append("\(entry.name): entry is empty") }
        }
        return problems
    }

    @Test("Done after renames in the editors and removals leaves every link of the Adventure working", arguments: ["Die Schrecken der Drachenfeste", "Asche der Drachen"])
    func done(fixture: String) async throws {
        let root = try await MockRoot.importTestData()
        let pdfId = try await PdfImportRunTests.importPdfItem(named: fixture, into: root)
        let language = await root.pdfImportSteps.language(pdfId)
        let content = try await root.pdfImportSteps.read(pdfId, language) { _ in }
        let result = await root.importAdventure(content)
        let before = Self.problems(in: result.adventureId, root: root)
        print("PROBLEMS before the review: \(before)")

        let session = AdventurePdfReviewSession(adventureId: result.adventureId, pdfId: pdfId, name: content.name, items: result.items)
        let model = root.makePdfReview(session, pages: nil)
        let controller = AdventurePdfReviewController(root: root)
        var counts: [AdventureReviewItem.Kind: Int] = [:]
        for (index, item) in model.items.enumerated() where item.kind != .entry {
            counts[item.kind, default: 0] += 1
            switch index % 3 {
            case 0:
                // Renamed in the editor of its module.
                guard let itemId = item.itemId, let itemRoot = controller.itemRoot(of: item.kind) else { continue }
                itemRoot.editControllable.reset(name: "Neu \(index) (x) [y]", description: nil, tags: nil, itemId: itemId, forceSave: true)
            case 1:
                model.setRemoved(true, for: item)
            default:
                break
            }
        }
        print("ITEMS \(counts), removed \(model.removedCount), entries \(model.items.filter { $0.kind == .entry }.count)")
        // With nothing read, renamed or removed there would be no link to break.
        try #require(model.removedCount > 0)

        await model.removeMarked()
        model.cleanLinks()

        let after = Self.problems(in: result.adventureId, root: root)
        #expect(after.isEmpty, "\(after.count) problems: \(after.prefix(20))")
        let adventure = try #require(root.itemController.itemSync(for: result.adventureId, noGame: true))
        let links = adventure.entries.flatMap { LinkReplaceController.links(for: $0.content) }
        #expect(!links.isEmpty, "The Adventure has no link left")
    }
}

#endif
