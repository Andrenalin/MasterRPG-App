// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import AppIntents
import AVFoundation
import CoreRPG
import Foundation
import Testing

@testable import AdventureRPG
@testable import AudioRPG
@testable import CharacterRPG
@testable import DiceRPG
@testable import GameRPG
@testable import GeneratorRPG
@testable import MapRPG
@testable import PdfRPG
@testable import PhotoRPG
@testable import RuleRPG
@testable import SpaceRPG
@testable import TableRPG
@testable import WeatherRPG

/// What the Siri and Shortcuts intents that change data do, run as the system runs them: `perform()` on a root with the
/// parameters set. The create, open, add, delete and search intents have UI tests.
@Suite("Module intents", .serialized)
@MainActor
final class ModuleIntentPerformTests {
    /// Kept for the length of a test: a released `GameRoot` releases its module roots' managers.
    private var games: [GameRoot] = []

    private func makeGame() async throws -> GameRoot {
        let game = try await MockRoot.createGameRoot()
        games.append(game)
        // Every intent waits for the database; a test root is ready.
        DatabaseReadiness.markReady()
        return game
    }

    private func child<Value>(_ label: String, of result: some Any, as type: Value.Type = Value.self) -> Value? {
        Mirror(reflecting: result).children.first { $0.label == label }?.value as? Value
    }

    /// The localization key of a dialog, or its whole reflection for a text that has none.
    private func dialog(of result: some ProvidesDialog) -> String {
        guard let dialog = child("dialog", of: result, as: IntentDialog.self) else { return "no dialog" }
        let reflection = String(reflecting: dialog)
        return reflection.firstMatch(of: /key: "([^"]+)"/)?.1.description ?? reflection
    }

    private func value<Value>(of result: some Any) -> Value? {
        child("value", of: result) ?? Mirror(reflecting: result).children.first { $0.label == "value" }.flatMap {
            Mirror(reflecting: $0.value).children.first?.value as? Value
        }
    }

    // MARK: - Update intents

    enum Module: String, CaseIterable, Sendable {
        case adventure, audio, character, dice, generator, map, pdf, photo, rule, space, table, weather
    }

    @Test("Every Update intent renames, tags, keeps what is left empty, and refuses what it cannot change", arguments: Module.allCases)
    func updates(module: Module) async throws {
        let game = try await makeGame()
        switch module {
        case .adventure: try await check(UpdateAdventureIntent.self, in: game.adventureRoot)
        case .audio: try await check(UpdateAudioIntent.self, in: game.audioRoot)
        case .character: try await check(UpdateCharacterIntent.self, in: game.characterRoot)
        case .dice: try await check(UpdateDiceIntent.self, in: game.diceRoot)
        case .generator: try await check(UpdateGeneratorIntent.self, in: GeneratorRootModel.testRoot())
        case .map: try await check(UpdateMapIntent.self, in: game.mapRoot)
        case .pdf: try await check(UpdatePdfIntent.self, in: game.pdfRoot)
        case .photo: try await check(UpdatePhotoIntent.self, in: game.photoRoot)
        case .rule: try await check(UpdateRuleIntent.self, in: RuleRootModel.testRoot())
        case .space: try await check(UpdateSpaceIntent.self, in: game.spaceRoot)
        case .table: try await check(UpdateTableIntent.self, in: game.tableRoot)
        case .weather: try await check(UpdateWeatherIntent.self, in: game.weatherRoot)
        }
    }

    private func check<Intent: TestedUpdateIntent>(_ type: Intent.Type, in root: Intent.Root) async throws {
        let id = await root.itemControllable.addNew(type: .item, forceSave: false)
        root.editControllable.reset(name: "Old Name", itemId: id, forceSave: false)

        func library() throws -> Intent.Model {
            try #require(root.itemControllable.itemSync(for: id, noGame: true) as? Intent.Model)
        }
        func intent() throws -> Intent {
            var intent = Intent()
            intent.root = root
            intent.target = try Intent.entity(for: library(), in: root)
            return intent
        }

        var rename = try intent()
        rename.name = "New Name"
        rename.addTags = ["gold"]
        _ = try await rename.perform()
        #expect(try library().name == "New Name")
        #expect(try library().tags == ["gold"])

        let version = NetworkPackageVersion.of(try library())
        _ = try await intent().perform()
        #expect(NetworkPackageVersion.of(try library()) == version, "nothing given, nothing changed")

        // An item the running game uses.
        var inGame = try intent()
        inGame.name = "In Game"
        let data = root.itemControllable.itemDataModel
        data.isGameMode = true
        data.gameItemData[id] = try #require(root.itemControllable.itemSync(for: id, noGame: true)).copy()
        await #expect(throws: ItemInGameError.self) { _ = try await inGame.perform() }
        data.gameItemData[id] = nil
        data.isGameMode = false
        #expect(try library().name == "New Name")

        // Deleted since Siri cached it.
        var deleted = try intent()
        deleted.name = "Ghost"
        await root.itemControllable.delete(itemId: id)
        await #expect(throws: (any Error).self) { _ = try await deleted.perform() }
        #expect((root.itemControllable.itemSync(for: id, noGame: true) as? Intent.Model)?.name != "Ghost")
    }

    // MARK: - Character values

    private func character(_ root: CharacterRootModel, entries: [ValueEntryModel]) throws -> CharacterEntity {
        let model = ValueModel(id: UUID(), name: "Goblin", entries: entries)
        root.itemController.replace(model: model, isInsert: true)
        return CharacterEntity(root: root, model: model)
    }

    @Test("A value is added to, subtracted from and set", arguments: [
        (CharacterValueChange.add, 27.0), (.subtract, 13.0), (.set, 7.0)
    ])
    func changeValue(mode: CharacterValueChange, expected: Double) async throws {
        let root = try await makeGame().characterRoot
        let entry = ValueEntryModel(id: UUID(), name: "Hit Points", type: .number, value: "20")
        let intent = ChangeCharacterValueIntent()
        intent.root = root
        intent.target = try character(root, entries: [entry])
        intent.valueName = "hit points"
        intent.mode = mode
        intent.amount = 7

        let result = try await intent.perform()

        #expect(value(of: result) == expected)
        #expect(root.editController.entryValueAsNumber(itemId: intent.target.id, entryId: entry.id) == Int(expected))
    }

    @Test("A value the sheet does not have is asked for again, and nothing changes")
    func changeUnknownValue() async throws {
        let root = try await makeGame().characterRoot
        let entry = ValueEntryModel(id: UUID(), name: "Hit Points", type: .number, value: "20")
        let intent = ChangeCharacterValueIntent()
        intent.root = root
        intent.target = try character(root, entries: [entry])
        intent.valueName = "Mana"
        intent.amount = 7

        await #expect(throws: (any Error).self) { _ = try await intent.perform() }
        #expect(root.editController.entryValueAsNumber(itemId: intent.target.id, entryId: entry.id) == 20)

        await root.itemController.delete(itemId: intent.target.id)
        intent.valueName = "Hit Points"
        await #expect(throws: (any Error).self) { _ = try await intent.perform() }
    }

    // MARK: - Tables

    @Test("Rolling a table says its entry, and an empty table says that it is empty")
    func rollTable() async throws {
        let root = try await makeGame().tableRoot
        let table = TableModel(id: UUID(), name: "Loot", entries: [TableEntryModel(id: UUID(), name: "1", content: "Ruby")])
        let empty = TableModel(id: UUID(), name: "Empty", entries: [])
        root.itemController.replace(model: table, isInsert: true)
        root.itemController.replace(model: empty, isInsert: true)

        let roll = RollTableIntent(target: TableEntity(root: root, model: table))
        roll.root = root
        let rolled: String? = value(of: try await roll.perform())
        #expect(rolled == "1 — Ruby")

        let rollEmpty = RollTableIntent(target: TableEntity(root: root, model: empty))
        rollEmpty.root = root
        let nothing: String? = value(of: try await rollEmpty.perform())
        #expect(nothing == "")

        await root.itemController.delete(itemId: table.id)
        await #expect(throws: (any Error).self) { _ = try await roll.perform() }
    }

    @Test("A random table gets its trimmed rows, and is not created without any")
    @available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
    func createRandomTable() async throws {
        let root = try await makeGame().tableRoot
        let row = TableRowDraft()
        row.name = "  Wolf Pack "
        row.text = " Three wolves. "
        let blank = TableRowDraft()
        blank.name = "  "
        let intent = CreateRandomTableIntent()
        intent.root = root
        intent.name = " Forest "
        intent.details = " Encounters "
        intent.rows = [row, blank]

        _ = try await intent.perform()

        let table = try #require(root.itemController.itemDataModel.items.compactMap { root.itemController.itemSync(for: $0) as TableModel? }.first { $0.name == "Forest" })
        #expect(table.description == "Encounters")
        #expect(table.entries.map(\.name) == ["Wolf Pack"])
        #expect(table.entries.map(\.content) == ["Three wolves."])

        let count = root.itemController.itemDataModel.items.count
        intent.rows = [blank]
        await #expect(throws: (any Error).self) { _ = try await intent.perform() }
        intent.rows = Array(repeating: row, count: CreateRandomTableIntent.maximumRows + 1)
        await #expect(throws: (any Error).self) { _ = try await intent.perform() }
        #expect(root.itemController.itemDataModel.items.count == count)
    }

    @Test("A character gets its traits, and is not created without any")
    @available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
    func createCharacter() async throws {
        let root = try await makeGame().characterRoot
        let trait = CharacterEntryDraft()
        trait.name = " Personality "
        trait.text = " Grumpy. "
        let intent = CreateCharacterWithEntriesIntent()
        intent.root = root
        intent.name = " Innkeeper "
        intent.details = " Runs the Boar. "
        intent.entries = [trait]

        _ = try await intent.perform()

        let model = try #require(root.itemController.itemDataModel.items.compactMap { root.itemController.itemSync(for: $0) as ValueModel? }.first { $0.name == "Innkeeper" })
        #expect(model.description == "Runs the Boar.")
        #expect(model.entries.map(\.name) == ["Personality"])
        #expect(model.entries.map(\.value) == ["Grumpy."])

        let count = root.itemController.itemDataModel.items.count
        intent.entries = []
        await #expect(throws: (any Error).self) { _ = try await intent.perform() }
        intent.entries = [trait]
        intent.name = "   "
        await #expect(throws: (any Error).self) { _ = try await intent.perform() }
        #expect(root.itemController.itemDataModel.items.count == count)
    }

    @Test("An adventure outline gets its story and sections, and is not created without a section")
    @available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
    func createAdventureOutline() async throws {
        let root = try await makeGame().adventureRoot
        let section = AdventureSectionDraft()
        section.title = " The Brawl "
        section.text = " A fight breaks out. "
        let intent = CreateAdventureOutlineIntent()
        intent.root = root
        intent.name = " Black Boar "
        intent.story = " An inn. "
        intent.sections = [section]

        _ = try await intent.perform()

        let model = try #require(root.itemController.itemDataModel.items.compactMap { root.itemController.itemSync(for: $0) as AdventureModel? }.first { $0.name == "Black Boar" })
        #expect(model.description == "An inn.")
        #expect(model.entries.map(\.name) == ["The Brawl"])

        let count = root.itemController.itemDataModel.items.count
        intent.sections = []
        await #expect(throws: (any Error).self) { _ = try await intent.perform() }
        #expect(root.itemController.itemDataModel.items.count == count)
    }

    // MARK: - Generators

    @Test("A note is appended to a generator, an empty one changes nothing")
    func generatorNote() async throws {
        _ = try await makeGame()
        let root = GeneratorRootModel.testRoot()
        let id = await root.itemController.addNew(type: .item)
        root.editController.reset(name: "Taverns", itemId: id, forceSave: false)
        let model = try #require(root.itemController.itemSync(for: id))
        let intent = AddGeneratorNoteIntent()
        intent.root = root
        intent.target = GeneratorEntity(root: root, model: model)

        intent.note = AttributedString("Near the river.")
        _ = try await intent.perform()
        #expect(root.itemController.itemSync(for: id)?.description == "Near the river.")

        intent.note = AttributedString("")
        _ = try await intent.perform()
        #expect(root.itemController.itemSync(for: id)?.description == "Near the river.")
    }

    @Test("Running a deleted generator asks for another one")
    func runDeletedGenerator() async throws {
        _ = try await makeGame()
        let root = GeneratorRootModel.testRoot()
        let id = await root.itemController.addNew(type: .item)
        let model = try #require(root.itemController.itemSync(for: id))
        let intent = RunGeneratorIntent()
        intent.root = root
        intent.target = GeneratorEntity(root: root, model: model)
        await root.itemController.delete(itemId: id)

        await #expect(throws: (any Error).self) { _ = try await intent.perform() }
    }

    // MARK: - Join and playback

    @Test("Joining needs four digits, no running game and a chosen character")
    func joinGuards() async throws {
        let game = try await makeGame()
        let intent = JoinGameIntent()
        intent.root = game

        intent.code = "12"
        await #expect(throws: (any Error).self) { _ = try await intent.perform() }

        intent.code = "1234"
        game.gameModel.selectedCharacter = nil
        #expect(dialog(of: try await intent.perform()) == "Choose your character on the game screen first.")

        game.gameModel.gameConfig.state = .started
        #expect(dialog(of: try await intent.perform()) == "A game is already running.")
    }

    @Test("Resume and Next Track say when there is nothing to play, and Next Track moves on")
    func playbackIntents() async throws {
        let root = try await makeGame().audioRoot
        let resume = ResumeAudioIntent()
        resume.root = root
        let next = NextTrackIntent()
        next.root = root
        #expect(dialog(of: try await resume.perform()) == "There is no audio to resume.")
        #expect(dialog(of: try await next.perform()) == "There is no audio playing.")

        let tracks = ["First", "Second"].map {
            PlaylistItem(id: UUID(), url: URL.temporaryDirectory.appending(path: "\(UUID().uuidString).m4a"), title: $0, subtitle: "", duration: CMTime(seconds: 30, preferredTimescale: 1))
        }
        root.audioPlayerModel.playList = tracks
        root.audioPlayerModel.currentItem = tracks[0]

        _ = try await next.perform()
        #expect(root.audioPlayerModel.currentItem?.id == tracks[1].id)

        #expect(dialog(of: try await next.perform()) == "This is the last track.")
        #expect(root.audioPlayerModel.currentItem?.id == tracks[1].id)
    }
}

// MARK: - The Update intents

/// What the twelve Update intents have in common.
@MainActor
private protocol TestedUpdateIntent: AppIntent {
    associatedtype Root: ItemRootControllable
    associatedtype Model: ItemDataAccessible & ItemDiffComparable
    associatedtype Target: AppEntity

    var root: Root { get set }
    var target: Target { get set }
    var name: String? { get set }
    var addTags: [String]? { get set }

    static func entity(for model: Model, in root: Root) -> Target
}

extension UpdateAdventureIntent: TestedUpdateIntent {
    fileprivate static func entity(for model: AdventureModel, in root: AdventureRootModel) -> AdventureEntity { .init(root: root, model: model) }
}
extension UpdateAudioIntent: TestedUpdateIntent {
    fileprivate static func entity(for model: AudioModel, in root: AudioRootModel) -> AudioEntity { .init(root: root, model: model) }
}
extension UpdateCharacterIntent: TestedUpdateIntent {
    fileprivate static func entity(for model: ValueModel, in root: CharacterRootModel) -> CharacterEntity { .init(root: root, model: model) }
}
extension UpdateDiceIntent: TestedUpdateIntent {
    fileprivate static func entity(for model: DiceModel, in root: DiceRootModel) -> DiceEntity { .init(root: root, model: model) }
}
extension UpdateGeneratorIntent: TestedUpdateIntent {
    fileprivate static func entity(for model: GeneratorModel, in root: GeneratorRootModel) -> GeneratorEntity { .init(root: root, model: model) }
}
extension UpdateMapIntent: TestedUpdateIntent {
    fileprivate static func entity(for model: MapModel, in root: MapRootModel) -> MapEntity { .init(root: root, model: model) }
}
extension UpdatePdfIntent: TestedUpdateIntent {
    fileprivate static func entity(for model: PdfModel, in root: PdfRootModel) -> PdfEntity { .init(root: root, model: model) }
}
extension UpdatePhotoIntent: TestedUpdateIntent {
    fileprivate static func entity(for model: PhotoModel, in root: PhotoRootModel) -> PhotoEntity { .init(root: root, model: model) }
}
extension UpdateRuleIntent: TestedUpdateIntent {
    fileprivate static func entity(for model: RuleModel, in root: RuleRootModel) -> RuleEntity { .init(root: root, model: model) }
}
extension UpdateSpaceIntent: TestedUpdateIntent {
    fileprivate static func entity(for model: SpaceModel, in root: SpaceRootModel) -> SpaceEntity { .init(root: root, model: model) }
}
extension UpdateTableIntent: TestedUpdateIntent {
    fileprivate static func entity(for model: TableModel, in root: TableRootModel) -> TableEntity { .init(root: root, model: model) }
}
extension UpdateWeatherIntent: TestedUpdateIntent {
    fileprivate static func entity(for model: WeatherModel, in root: WeatherRootModel) -> WeatherEntity { .init(root: root, model: model) }
}
#endif
