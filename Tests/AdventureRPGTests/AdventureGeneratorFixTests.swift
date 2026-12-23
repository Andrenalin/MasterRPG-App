// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CoreRPG
import Foundation
import PhotoRPG
import Testing

@testable import AdventureRPG
@testable import CharacterRPG
@testable import GeneratorRPG
@testable import MapRPG
@testable import TableRPG

/// What a build that does not finish leaves behind, and what a build says is missing.
@MainActor
@Suite("Adventure generator: fixes")
struct AdventureGeneratorFixTests {
    private struct Counts: Equatable {
        var adventures: Int
        var characters: Int
        var tables: Int
        var maps: Int
        var photos: Int

        @MainActor
        init(_ root: AdventureRootModel) {
            adventures = root.itemController.itemDataModel.items.count
            characters = root.characterRoot.itemController.itemDataModel.items.count
            tables = root.tableRoot.itemController.itemDataModel.items.count
            maps = root.mapRoot.itemController.itemDataModel.items.count
            photos = root.photoRoot.itemControllable.itemDataModel.items.count
        }
    }

    private func settings() -> AdventureGeneratorSettings {
        var settings = AdventureGeneratorSettings()
        settings.size = .small
        return settings
    }

    @Test("Cancelled while the loot is written, nothing is saved")
    func cancelledWhileWritingLoot() async throws {
        let root = try await MockRoot.importTestData()
        let before = Counts(root)
        var writers = AdventureGeneratorTests.writers()
        writers.loot = { _ in throw CancellationError() }

        await #expect(throws: CancellationError.self) {
            try await root.generateAdventure(outline: AdventureGeneratorTests.outline(), settings: settings(), writers: writers) { _ in }
        }

        #expect(Counts(root) == before)
    }

    @Test("Cancelled while saving, what was saved is taken out again")
    func cancelledWhileSaving() async throws {
        let root = try await MockRoot.importTestData()
        let before = Counts(root)

        await #expect(throws: CancellationError.self) {
            try await Task { @MainActor in
                try await root.generateAdventure(
                    outline: AdventureGeneratorTests.outline(), settings: settings(), writers: AdventureGeneratorTests.writers()
                ) { progress in
                    // After the first place is saved.
                    if progress.step == .saving, progress.completed == 1 {
                        withUnsafeCurrentTask { $0?.cancel() }
                    }
                }
            }.value
        }

        #expect(Counts(root) == before)
        #expect(root.characterRoot.folderChoices().allSatisfy { !$0.name.contains("Silent Bells") })
    }

    @Test("A part the model failed on is named; a failure that would repeat ends the run with nothing saved")
    func failedRequests() async throws {
        let root = try await MockRoot.importTestData()
        var writers = AdventureGeneratorTests.writers()
        let encounters = writers.encounters
        writers.encounters = { request in
            var result = try await encounters(request)
            result.failedRooms = [2]
            return result
        }
        writers.loot = { _ in throw AdventureWriterFailure.other }

        let outcome = try await root.generateAdventure(
            outline: AdventureGeneratorTests.outline(), settings: settings(), writers: writers
        ) { _ in }

        #expect(outcome.incompletePlaces == ["Place 1", "Place 2"])
        #expect(outcome.isLootMissing)
        #expect(!outcome.isStoryMissing)
        #expect(outcome.missingParts != nil)

        let before = Counts(root)
        writers.loot = { _ in throw AdventureWriterFailure.rateLimited }
        await #expect(throws: AdventureWriterFailure.rateLimited) {
            try await root.generateAdventure(outline: AdventureGeneratorTests.outline(), settings: settings(), writers: writers) { _ in }
        }
        #expect(Counts(root) == before)
    }

    @Test("A monster of the library is used for a new creature of its name")
    func newCreatureFromTheLibrary() async throws {
        let root = try await MockRoot.importTestData()
        let existing = try #require(root.characterRoot.addGeneratedCreatures(["cult acolyte": "Here already."], folderName: "Cult")["cult acolyte"])
        let before = root.characterRoot.itemController.itemDataModel.items.count

        _ = try await root.generateAdventure(
            outline: AdventureGeneratorTests.outline(), settings: settings(), writers: AdventureGeneratorTests.writers()
        ) { _ in }

        #expect(root.characterRoot.itemController.itemDataModel.items.count == before)
        #expect(root.characterRoot.monsterIds(named: ["Cult Acolyte"]) == ["Cult Acolyte": existing])
    }

    @Test("A line break typed into a name of the outline does not break the story")
    func lineBreakInAName() {
        var outline = AdventureGeneratorTests.outline()
        outline.title = "The Silent\nBells"
        outline.locations[0].name = "The\n\nOld  Inn"

        let normalized = AdventureGeneratorAssembler.normalized(outline)

        #expect(normalized.title == "The Silent Bells")
        #expect(normalized.locations[0].name == "The Old Inn")
    }

    // MARK: - Model

    @Test("A changed outline can be gone back to; what is missing is read before the Adventure opens")
    func outlineEditsAndMissingParts() async {
        let id = UUID()
        var steps = AdventureGeneratorTests.steps()
        steps.build = { _, _, _ in AdventureGeneratorOutcome(adventureId: id, isLootMissing: true) }
        let model = AdventureGeneratorModel(steps: steps)
        model.begin()
        model.createOutline()
        await AdventureGeneratorTests.settle(model) { $0 == .reviewing }
        #expect(!model.hasOutlineEdits)

        model.outline?.title = "Mine"
        #expect(model.hasOutlineEdits)
        model.backToQuestions()
        model.returnToOutline()
        #expect(model.phase == .reviewing)
        #expect(model.outline?.title == "Mine")

        model.create()
        await AdventureGeneratorTests.settle(model) { $0 == .finished(id) }
        #expect(model.missingParts != nil)
        model.acknowledgeMissingParts()
        #expect(model.missingParts == nil)
    }

    @Test("Leaving the outline ends a place being written again")
    func leavingEndsARewrite() async {
        var steps = AdventureGeneratorTests.steps()
        steps.rewrite = { _, _, _ in
            try await Task.sleep(for: .seconds(60))
            return nil
        }
        let model = AdventureGeneratorModel(steps: steps)
        model.begin()
        model.createOutline()
        await AdventureGeneratorTests.settle(model) { $0 == .reviewing }

        model.rewriteLocation(at: 0)
        #expect(model.rewritingIndex == 0)
        model.backToQuestions()

        #expect(model.rewritingIndex == nil)
        #expect(!model.rewriteFailed)
    }

    // MARK: - Gamebook and Solo Game texts

    @Test("Each reference of a sentence becomes a choice")
    func twoReferencesInOneSentence() {
        let split = AdventureGamebook.split("If you win, turn to 12, otherwise turn to 40.", knownNumbers: [12, 40])
        #expect(split.references.map(\.number) == [12, 40])
        #expect(split.references.map(\.label) == ["If you win", "Otherwise"])
        #expect(split.text.isEmpty)
    }

    @Test("Markers typed as emoji are read")
    func emojiMarkers() {
        let actions = CoMasterRoomActions(content: "🔍\u{FE0F} You find a lamp.")
        #expect(actions.search == "You find a lamp.")

        let target = UUID()
        let link = LinkBuilder.markdown(name: "Run", module: .adventure, itemId: UUID(), entryId: target)
        let node = CoMasterTree.node(from: AdventureEntryModel(id: UUID(), name: "Step", content: "↩\u{FE0F} \(link)"))
        #expect(node.options == [CoMasterTree.Option(label: "Run", targetId: target, kind: .retreat)])
    }
}

#endif
