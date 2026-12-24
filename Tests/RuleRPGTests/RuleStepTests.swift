// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CoreData
import CoreRPG
import Foundation
import GeneratorRPG
import Testing

@testable import RuleRPG

/// The typed step of a Rule entry: how it is stored, sent, merged, linked and read from the lines Rules once held.
@MainActor
@Suite("Rule steps")
struct RuleStepTests {
    private static let link = "[Volk](RPG://TABLES/0/25321D0A-CBAC-4A6C-944C-C8916049FC45)"

    private static let step = RuleStep(
        kind: .choice, name: "Volk", tables: [RuleStepTable(link: link)],
        conditions: [RuleStepCondition(name: "Stufe", comparison: .atLeast, value: "2")], fromLevel: 2
    )

    @Test("A Rule tagged by hand has its tag in capitals and is still a creation or level-up Rule")
    func kindTags() {
        #expect(RulePdfChapterKind.creation.isTagged(in: ["CHARACTER-CREATION"]))
        #expect(RulePdfChapterKind.creation.isTagged(in: ["character-creation"]))
        #expect(RulePdfChapterKind.levelUp.isTagged(in: ["DS4", "LEVEL-UP"]))
        #expect(!RulePdfChapterKind.creation.isTagged(in: ["LEVEL-UP"]))
    }

    @Test("A step keeps its values through the package format; a missing value is its default")
    func coding() throws {
        let entry = RuleEntryModel(id: UUID(), name: "Volk", content: "Wähle.", step: Self.step)
        let decoded = try JSONDecoder().decode(RuleEntryModel.self, from: JSONEncoder().encode(entry))
        #expect(decoded.step == Self.step)
        #expect(decoded.isSame(entry))

        let short = try JSONDecoder().decode(RuleStep.self, from: Data(#"{"kind":"add","options":["TP"],"amount":1}"#.utf8))
        #expect(short == RuleStep(kind: .add, options: ["TP"], amount: 1))
    }

    @Test("An entry without a step encodes as before, and one of an older package has none")
    func olderPackages() throws {
        let plain = RuleEntryModel(id: UUID(), name: "Volk", content: "Wähle.")
        let data = try JSONEncoder().encode(plain)
        #expect(try !#require(String(data: data, encoding: .utf8)).contains("\"step\""))
        #expect(try JSONDecoder().decode(RuleEntryModel.self, from: data).step == nil)
    }

    @Test("A step of a kind this version does not know is left out, not the entry")
    func unknownKind() throws {
        let entry = RuleEntryModel(id: UUID(), name: "Volk", content: "Wähle.", step: Self.step)
        let data = try JSONEncoder().encode(entry)
        let changed = try #require(String(data: data, encoding: .utf8)).replacing("\"choice\"", with: "\"telepathy\"")

        let decoded = try JSONDecoder().decode(RuleEntryModel.self, from: Data(changed.utf8))

        #expect(decoded.step == nil)
        #expect(decoded.name == "Volk")
    }

    @Test("A set step wins a merge over an entry that never had one, and a later change over an earlier one")
    func merge() {
        let id = UUID()
        let set = RuleEntryModel(id: id, name: "Volk", content: "", step: Self.step)
        let older = RuleEntryModel(id: id, name: "Volk", content: "")
        #expect(set.merge(older).step == Self.step)
        #expect(older.merge(set).step == Self.step)

        var changed = set
        changed.step = RuleStep(kind: .group)
        #expect(set.merge(changed).step?.kind == .group)
        #expect(changed.merge(set).step?.kind == .group)

        var removed = set
        removed.step = nil
        #expect(set.merge(removed).step == nil)
    }

    @Test("A copy of a Rule keeps its steps and their sub-steps")
    func duplicate() {
        let parent = RuleEntryModel(id: UUID(), name: "Kit", content: "", kind: .group, step: RuleStep(kind: .take, name: "Kit"))
        let child = RuleEntryModel(id: UUID(), name: "Each", content: "", parentId: parent.id, step: Self.step)
        let copy = RuleModel(id: UUID(), name: "Rule", entries: [parent, child]).duplicate()

        #expect(copy.entries.map(\.step) == [parent.step, child.step])
        #expect(copy.entries.last?.parentId == copy.entries.first?.id)
    }

    @Test("The Tables of a step are links of the Rule")
    func links() {
        let entry = RuleEntryModel(id: UUID(), name: "Volk", content: "Wähle.", step: Self.step)
        let rule = RuleModel(id: UUID(), name: "Rule", entries: [entry])

        #expect(rule.linkRegisterModels.map(\.destination.itemId) == [UUID(uuidString: "25321D0A-CBAC-4A6C-944C-C8916049FC45")])
    }

    @Test("Core Data keeps the step of an entry")
    func coreData() async throws {
        let model = try #require(NSManagedObjectModel.mergedModel(from: [CoreRPG.Resources.bundle, RuleRPG.Resources.bundle]))
        let container = NSPersistentContainer(name: "RuleStepTests", managedObjectModel: model)
        let description = NSPersistentStoreDescription()
        description.type = NSInMemoryStoreType
        description.shouldAddStoreAsynchronously = false
        container.persistentStoreDescriptions = [description]
        var loadError: (any Error)?
        container.loadPersistentStores { _, error in loadError = error }
        #expect(loadError == nil)
        let controller = DataController(context: container.newBackgroundContext(), token: NetworkModules.rule.token)
        let id = UUID()
        let lines = RuleEntryModel(id: UUID(), name: "Old", content: "⚙ set Stufe = 1")
        let entry = RuleEntryModel(id: UUID(), name: "Volk", content: "Wähle.", step: Self.step)

        try controller.replaceSync(id: id, with: RuleModel(id: id, name: "Rule", entries: [entry, lines]))
        try await controller.save()
        let fetched = try #require(try await controller.fetch(id: id) as? RuleModel)

        #expect(fetched.entries.map(\.step) == [Self.step, nil])
        #expect(try await controller.idsWithStepLines() == [id])
    }

    @Test("A line of an older Rule becomes the step of its entry; its words stay")
    func migrationOfOneLine() throws {
        let entry = RuleEntryModel(id: UUID(), name: "Stufe", content: "Du beginnst auf Stufe 1.\n⚙ set Stufe = 1")

        let migrated = try #require(RuleStepMigration.migrated([entry]))

        #expect(migrated.map(\.id) == [entry.id])
        #expect(migrated[0].content == "Du beginnst auf Stufe 1.")
        #expect(migrated[0].step == RuleStep(kind: .set, name: "Stufe", expression: "1"))
        #expect(RuleStepMigration.migrated(migrated) == nil)
    }

    @Test("Several lines become sub-steps with the same ids on every device; a line not understood stays in the text")
    func migrationOfSeveralLines() throws {
        let entry = RuleEntryModel(
            id: UUID(), name: "Boni",
            content: "Bonus.\n⚙ add 1 to Aura if Volk = Elf\n⚙ add 1 to Härte if Volk = Zwerg\n⚙ tanze wild"
        )

        let migrated = try #require(RuleStepMigration.migrated([entry]))
        let again = try #require(RuleStepMigration.migrated([entry]))

        #expect(migrated.count == 3)
        #expect(migrated[0].content == "Bonus.\n⚙ tanze wild")
        #expect(migrated[0].kind == .group)
        #expect(migrated[0].step == nil)
        #expect(migrated.dropFirst().allSatisfy { $0.parentId == entry.id && $0.content.isEmpty })
        #expect(migrated.dropFirst().compactMap(\.step?.options) == [["Aura"], ["Härte"]])
        #expect(migrated.map(\.id) == again.map(\.id))
    }

    @Test("A step follows a renamed Table of the import review and goes with a removed one")
    func reviewLinks() {
        let renamed = "[Völker](RPG://TABLES/0/25321D0A-CBAC-4A6C-944C-C8916049FC45)"

        #expect(RulePdfLinks.replacing(Self.link, with: renamed, in: Self.step)?.tables.map(\.link) == [renamed])
        #expect(RulePdfLinks.replacing(Self.link, with: nil, in: Self.step) == nil)
        #expect(RulePdfLinks.replacing("[Other](RPG://X)", with: nil, in: Self.step) == Self.step)
    }
}
#endif
