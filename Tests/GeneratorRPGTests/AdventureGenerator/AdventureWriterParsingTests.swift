// @copyright André Trettin

#if !os(tvOS)

import Foundation
import Testing

@testable import GeneratorRPG

/// The answers of the adventure writers are plain lines; only lines that look right become part of the adventure.
@Suite("Adventure writers")
struct AdventureWriterParsingTests {
    private let places = [
        AdventurePlaceChoice(name: "house", blurb: "a home"),
        AdventurePlaceChoice(name: "manor house", blurb: "a noble home"),
        AdventurePlaceChoice(name: "tavern with an inn", blurb: "food and beds"),
        AdventurePlaceChoice(name: "temple", blurb: "a holy place"),
        AdventurePlaceChoice(name: "crypt", blurb: "tombs below")
    ]

    private func request(count: Int = 3) -> AdventureOutlineRequest {
        AdventureOutlineRequest(
            type: "mystery", tone: "eerie", danger: "dangerous", locationCount: count, startPlace: "tavern with an inn",
            places: places, idea: "", language: "English", model: .onDevice
        )
    }

    // MARK: - Outline

    @Test("A good answer gives the title, the hook, the places and the ending")
    func readsAnOutline() throws {
        let answer = """
        Title: The Silent Bells
        Hook: A bell rings at night and a priest vanishes.
        1 | tavern with an inn | The Gilded Tankard | The party hears of the vanished priest. | drunk locals, a nervous innkeeper | a torn page of a prayer book
        2 | temple | Temple of Saint Verel | Strange chanting from below. | cultists | a rusted key
        3 | crypt | The Lower Crypt | The priest is held by the cult. | undead, cult leader | -
        Ending: Free the priest and break the cult's ritual.
        """
        let outline = try #require(AdventureOutlineWriter.parse(answer, request: request()))
        #expect(outline.title == "The Silent Bells")
        #expect(outline.hook == "A bell rings at night and a priest vanishes.")
        #expect(outline.locations.map(\.place) == ["tavern with an inn", "temple", "crypt"])
        #expect(outline.locations[1].foes == "cultists")
        #expect(outline.locations[1].clue == "a rusted key")
        #expect(outline.locations[2].clue == "")
        #expect(outline.ending == "Free the priest and break the cult's ritual.")
    }

    @Test("A place that is not allowed is dropped, and the longest name wins")
    func checksThePlace() throws {
        let answer = """
        Title: Haunted Halls
        Hook: A noble family is cursed.
        1 | spaceship | The Ship | Not allowed. | a | b
        2 | a manor house | Ravenhall | The family lives here. | servants | -
        """
        let outline = try #require(AdventureOutlineWriter.parse(answer, request: request()))
        #expect(outline.locations.count == 1)
        #expect(outline.locations[0].place == "manor house")
    }

    @Test("A line closed by a bar is read, and \"building\" is the place the party starts in or the first one built so")
    func readsWhatTheSmallModelWrites() throws {
        let built = [
            AdventurePlaceChoice(name: "house", blurb: "a building"),
            AdventurePlaceChoice(name: "tavern with an inn", blurb: "a building"),
            AdventurePlaceChoice(name: "crypt", blurb: "a dungeon"),
        ]
        let asked = AdventureOutlineRequest(
            type: "haunting", tone: "grim", danger: "moderate", locationCount: 3, startPlace: "tavern with an inn",
            places: built, idea: "", language: "German", model: .onDevice
        )
        let answer = """
        Title: Die Geister des Herrenhauses
        Hook: Ein Fluch sucht das Haus heim.
        1 | building | Herrenhaus | Der Verwalter schweigt. | Verwalter, Heilerin | Ein zerbrochener Spiegel |
        2 | building | Der Turm | Schritte in der Nacht. | Geist | -
        3 | Verlies | Der Keller | Hier endet es. | Schatten | - | |
        """

        let outline = try #require(AdventureOutlineWriter.parse(answer, request: asked))

        #expect(outline.locations.map(\.place) == ["tavern with an inn", "house", "crypt"])
        #expect(outline.locations[0].clue == "Ein zerbrochener Spiegel")
    }

    @Test("More places than asked for are cut, bullets and bold marks are ignored")
    func cutsToTheCount() throws {
        let answer = """
        **Title:** The Silent Bells
        **Hook:** A bell rings.
        - 1 | crypt | One | Text one. | x | y
        - 2 | crypt | Two | Text two. | x | y
        - 3 | crypt | Three | Text three. | x | y
        """
        let outline = try #require(AdventureOutlineWriter.parse(answer, request: request(count: 2)))
        #expect(outline.locations.map(\.name) == ["One", "Two"])
    }

    @Test("Without a title or a hook the answer is not an outline, except when only a place is rewritten")
    func needsTheStory() {
        let answer = "1 | crypt | The Crypt | Dark and cold. | ghouls | -"
        #expect(AdventureOutlineWriter.parse(answer, request: request()) == nil)
        #expect(AdventureOutlineWriter.parse(answer, request: request(), allowsMissingStory: true)?.locations.count == 1)
        #expect(AdventureOutlineWriter.parse("nothing useful", request: request(), allowsMissingStory: true) == nil)
    }

    // MARK: - Encounters

    private let candidates = [
        CreatureCandidate(id: UUID(), name: "Skeleton", kind: "monster"),
        CreatureCandidate(id: UUID(), name: "Cult Leader", kind: "character"),
        CreatureCandidate(id: UUID(), name: "Giant Rat", kind: "monster")
    ]

    @Test("Creatures are checked against the offered list; new ones keep their description")
    func readsEncounters() {
        let answer = """
        Room 1
        Creatures: none
        Loot: -
        Needed: none

        Room 2
        Creatures: #1 x3; #3 x2
        Loot: a silver coin
        Needed: -

        **Room 3:**
        Creatures: #2, +Cult acolyte x4
        Loot: an altar candlestick
        Needed: a rusted key
        New: Cult acolyte | A robed believer with a knife.
        """
        let result = AdventureEncounterWriter.parse(answer, wanted: [1, 2, 3], candidates: candidates)
        #expect(result.rooms[1]?.creatures.isEmpty == true)
        #expect(result.rooms[2]?.creatures == [
            .init(source: .library(candidates[0].id), count: 3), .init(source: .library(candidates[2].id), count: 2)
        ])
        #expect(result.rooms[2]?.loot == "A silver coin")
        #expect(result.rooms[3]?.plot == "A rusted key")
        #expect(result.rooms[3]?.creatures.last == .init(source: .new("Cult acolyte"), count: 4))
        #expect(result.newCreatures == ["Cult acolyte": "A robed believer with a knife."])
    }

    @Test("A number outside the list, a room not asked for and a double room are ignored; counts are capped")
    func rejectsBadNumbers() {
        let answer = """
        Room 1
        Creatures: #9 x2; #1 x30
        Room 7
        Creatures: #1
        Room 1
        Creatures: #2
        """
        let result = AdventureEncounterWriter.parse(answer, wanted: [1, 2], candidates: candidates)
        #expect(result.rooms[7] == nil)
        #expect(result.rooms[1]?.creatures == [.init(source: .library(candidates[0].id), count: AdventureEncounterWriter.maximumCount)])
    }

    @Test("A room holds at most three kinds of creature, each once")
    func capsTheKinds() {
        let answer = "<1> | Creatures: #1; #1 x2; #2; #3; +Ghost; +Wisp | Loot: none | Needed: none"
        let result = AdventureEncounterWriter.parse(answer, wanted: [1], candidates: candidates)
        #expect(result.rooms[1]?.creatures.count == AdventureEncounterWriter.maximumKinds)
        #expect(result.rooms[1]?.creatures.first?.count == 1)
    }

    @Test("The labels may stand on one line, and the layout of a small model is read: numbers in brackets, names after the number")
    func readsALooseAnswer() {
        let answer = """
        <1> | Creatures: #1 Skeleton; - | Loot: rusted bone shard | Needed: clue to the priest's fate
        <2> | Creatures: #1 Skeleton x2; #3 Giant Rat x3
        """
        let result = AdventureEncounterWriter.parse(answer, wanted: [1, 2], candidates: candidates)
        #expect(result.rooms[1]?.creatures == [.init(source: .library(candidates[0].id), count: 1)])
        #expect(result.rooms[1]?.loot == "Rusted bone shard")
        #expect(result.rooms[1]?.plot == "Clue to the priest's fate")
        #expect(result.rooms[2]?.creatures.count == 2)
    }

    @Test("A clue no room holds goes to the deepest room that is no passage")
    func placesTheClue() {
        let rooms = [
            AdventureEncounterRequest.Room(number: 1, kind: "hall", name: "Hall", isPassage: true),
            AdventureEncounterRequest.Room(number: 2, kind: "vault", name: "Vault"),
            AdventureEncounterRequest.Room(number: 3, kind: "stairs up", name: "Stairs", isPassage: true)
        ]
        let request = AdventureEncounterRequest(
            adventureTitle: "A", hook: "B", type: "t", tone: "t", danger: "d", locationName: "L", place: "crypt",
            locationSummary: "S", foes: "", clue: "a golden key", rooms: rooms, candidates: [], language: "English", model: .onDevice
        )
        var result = AdventureEncounterResult(rooms: [1: .init(loot: "Coins")])
        var guarded = AdventureEncounterResult(rooms: [1: .init(creatures: [.init(source: .new("Rat"), count: 2)], loot: "Coins"), 2: .init(creatures: [.init(source: .new("Rat"), count: 1)])])
        AdventureEncounterWriter.emptyPassages(request, in: &guarded)
        #expect(guarded.rooms[1]?.creatures.isEmpty == true)
        #expect(guarded.rooms[1]?.loot == "Coins")
        #expect(guarded.rooms[2]?.creatures.count == 1)
        AdventureEncounterWriter.ensureClue(request, in: &result)
        #expect(result.rooms[2]?.plot == "A golden key")
        // A clue a room already holds is left alone.
        var held = AdventureEncounterResult(rooms: [1: .init(plot: "A map")])
        AdventureEncounterWriter.ensureClue(request, in: &held)
        #expect(held.rooms[2] == nil)
    }

    // MARK: - Loot

    @Test("Loot lines lose their numbers and bullets, doubles and long lines are dropped")
    func readsLoot() {
        let answer = """
        Here is the table:
        1. A handful of copper coins
        2) A tarnished silver ring.
        - A cracked lantern
        - a cracked lantern
        \(String(repeating: "word ", count: 30))
        """
        #expect(AdventureLootWriter.parse(answer, limit: 12) == ["A handful of copper coins", "A tarnished silver ring", "A cracked lantern"])
        #expect(AdventureLootWriter.parse(answer, limit: 2).count == 2)
    }

    // MARK: - Ranking

    @Test("Creatures that share words with the theme come first, the rest is a seeded sample")
    func ranksByTheme() {
        var many = (0..<40).map { CreatureCandidate(id: UUID(), name: "Beast \($0)", kind: "monster", summary: "Lives in the woods") }
        many.append(CreatureCandidate(id: UUID(), name: "Crypt Skeleton", kind: "monster", tags: ["undead"], summary: "Bones in a crypt"))
        many.append(CreatureCandidate(id: UUID(), name: "Cult Acolytes", kind: "character", summary: "Servants of the cult"))
        let theme = "crypt undead skeletons and cult acolytes"
        let ranked = CreatureCandidateRanker.rank(many, theme: theme, limit: 10, seed: 7)
        #expect(ranked.count == 10)
        #expect(Set(ranked.prefix(2).map(\.name)) == ["Crypt Skeleton", "Cult Acolytes"])
        #expect(CreatureCandidateRanker.rank(many, theme: theme, limit: 10, seed: 7).map(\.id) == ranked.map(\.id))
        #expect(CreatureCandidateRanker.rank(many, theme: "", limit: 10, seed: 8).map(\.id) != CreatureCandidateRanker.rank(many, theme: "", limit: 10, seed: 9).map(\.id))
    }

    @Test("A short list is returned whole, by name")
    func keepsAShortList() {
        let ranked = CreatureCandidateRanker.rank(candidates, theme: "anything", limit: 10, seed: 1)
        #expect(ranked.map(\.name) == ["Cult Leader", "Giant Rat", "Skeleton"])
    }

    @Test("An ending asked for on its own is read with and without its label")
    func endingAnswer() {
        #expect(AdventureOutlineWriter.ending(fromAnswer: "**Ending:** The bell is rung.") == "The bell is rung.")
        #expect(AdventureOutlineWriter.ending(fromAnswer: "The bell is rung.") == "The bell is rung.")
        #expect(AdventureOutlineWriter.ending(fromAnswer: "1 | crypt | Vault | Dark.\n\n") == nil)
        #expect(AdventureOutlineWriter.ending(fromAnswer: "") == nil)
    }
}

/// The first decision of a Co-Master story as the model writes it.
@Suite("Adventure choice writer parsing")
struct AdventureChoiceParsingTests {
    @Test("Labeled lines give the choices, the scene, the answers and the two endings")
    func readsAnAnswer() {
        let answer = """
        Choice 1: Search the cellar.
        Choice 2: **Speak to the host**
        - Choice 3: "Run away"
        Scene: The host whispers about a bell. He pales.
        Answer 1: Go down to the cellar
        Answer 2: Leave
        Walk away: You never learn the truth.
        Flee: You run into the night.
        """
        let texts = AdventureChoiceWriter.parse(answer)
        #expect(texts.choices == ["Search the cellar", "Speak to the host", "Run away"])
        #expect(texts.answers == ["Go down to the cellar", "Leave"])
        #expect(texts.scene == "The host whispers about a bell. He pales.")
        #expect(texts.walkAway == "You never learn the truth.")
        #expect(texts.flee == "You run into the night.")
        #expect(!texts.isEmpty)
    }

    @Test("A field that runs over several lines is read whole")
    func readsLongFields() {
        let answer = """
        Choice 1: Search the cellar
        Scene:
        The host whispers about a bell.
        He pales and looks at the door.
        Answer 1: Go down
        """
        let texts = AdventureChoiceWriter.parse(answer)
        #expect(texts.scene == "The host whispers about a bell. He pales and looks at the door.")
        #expect(texts.answers == ["Go down", nil])
    }

    @Test("Choices counted on after the scene are the answers, and a long choice loses its last clause")
    func readsCountedAnswers() {
        let answer = """
        Choice 1: Go to the lighthouse
        Choice 2: Order a drink at the bar and ask about the ships, to calm your nerves
        Choice 3: Leave
        Scene: The host whispers.
        Choice 1: Follow the map.
        Choice 2: Ask again
        Choice 3: Go home.
        """
        let texts = AdventureChoiceWriter.parse(answer)
        #expect(texts.choices == ["Go to the lighthouse", "Order a drink at the bar and ask about the ships", "Leave"])
        #expect(texts.answers == ["Follow the map", "Go home"])
    }

    @Test("Missing, empty and too long fields stay nil")
    func keepsGapsEmpty() {
        let answer = """
        Choice 1: none
        Choice 2:
        Scene: \(String(repeating: "x", count: 800))
        Something else entirely.
        """
        let texts = AdventureChoiceWriter.parse(answer)
        #expect(texts.isEmpty)
        #expect(AdventureChoiceWriter.parse("").isEmpty)
    }

    // MARK: - Room stories

    @Test("Risks in more than half of the rooms are thinned to every other one")
    func thinsRisks() {
        let risk = AdventureRoomStoryResult.Risk(label: "Door", success: "Open.", failure: "Stuck.")
        var result = AdventureRoomStoryResult(rooms: [
            1: .init(search: "Dust.", risk: risk), 2: .init(risk: risk), 3: .init(risk: risk), 4: .init(search: "Bones.", risk: risk),
        ])
        AdventureRoomStoryWriter.thinRisks(&result, rooms: 4)
        #expect(result.rooms.filter { $0.value.risk != nil }.keys.sorted() == [1, 3])
        #expect(result.rooms[2] == nil)
        #expect(result.rooms[4]?.search == "Bones.")
    }

    private let storyRooms = [
        AdventureRoomStoryRequest.Room(number: 1, kind: "common room", name: "Common Room", foes: "Shadow rat", loot: "Silver coins"),
        AdventureRoomStoryRequest.Room(number: 2, kind: "kitchen", name: "Kitchen", plot: "A rusted key")
    ]

    @Test("A room story answer gives the search, the bodies, the listening and the risk of each room")
    func readsRoomStories() {
        let answer = """
        Room 1
        Search: You find silver coins under the bench.
        Bodies: A rat wears a tiny silver ring.
        Listen: Claws scratch on the other side.
        Risk: Sneak past the nest | You slip by unseen. | The rats wake up.
        Room 2
        Search: The key hangs behind the stove.
        Bodies: none
        Listen: none
        Risk: none
        """
        let result = AdventureRoomStoryWriter.parse(answer, rooms: storyRooms)
        let first = result.rooms[1]
        #expect(first?.search == "You find silver coins under the bench.")
        #expect(first?.bodies == "A rat wears a tiny silver ring.")
        #expect(first?.listen == "Claws scratch on the other side.")
        #expect(first?.risk == AdventureRoomStoryResult.Risk(label: "Sneak past the nest", success: "You slip by unseen.", failure: "The rats wake up."))
        let second = result.rooms[2]
        #expect(second?.search == "The key hangs behind the stove.")
        #expect(second?.risk == nil)
    }

    @Test("A room without creatures gets neither bodies nor listening; rooms that were not asked for and broken risks are dropped")
    func filtersRoomStories() {
        let answer = """
        Room 2
        Search: The key hangs behind the stove.
        Bodies: Bones everywhere.
        Listen: Something growls.
        Risk: Open the hatch | It opens.
        Room 7
        Search: A room nobody asked for.
        """
        let result = AdventureRoomStoryWriter.parse(answer, rooms: storyRooms)
        #expect(result.rooms.keys.sorted() == [2])
        #expect(result.rooms[2]?.bodies == nil)
        #expect(result.rooms[2]?.listen == nil)
        #expect(result.rooms[2]?.risk == nil, "a risk needs a label, a success and a failure")
        #expect(AdventureRoomStoryWriter.parse("", rooms: storyRooms).rooms.isEmpty)
    }

    @Test("Angle brackets of the layout that the model kept are taken out")
    func dropsBrackets() {
        let answer = """
        Room 1
        Search: <You find coins.>
        Risk: <Force the door> | <It opens.> | <It slams shut.>
        """
        let room = AdventureRoomStoryWriter.parse(answer, rooms: storyRooms).rooms[1]
        #expect(room?.search == "You find coins.")
        #expect(room?.risk == AdventureRoomStoryResult.Risk(label: "Force the door", success: "It opens.", failure: "It slams shut."))
    }

    @Test("A text that runs over several lines is read whole")
    func readsLongRoomStories() {
        let answer = """
        Room 1
        Search: You find silver coins
        under the bench.
        """
        #expect(AdventureRoomStoryWriter.parse(answer, rooms: storyRooms).rooms[1]?.search == "You find silver coins under the bench.")
    }
}

#endif
