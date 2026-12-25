// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import Testing

@testable import GeneratorRPG

/// The people of a generated story and the level each gets.
@Suite("Adventure people")
struct AdventurePersonTests {
    /// Different numbers each time: Swift's ranges reject some, so a generator that repeats one can loop for ever.
    private struct Counting: RandomNumberGenerator {
        var state: UInt64 = 1
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            return state
        }
    }

    @Test("A New line tells a person from a monster, with its role and the level the story needs")
    func parsing() {
        let answer = """
        Room 1
        Creatures: +Old Marn x1; +Cult acolyte x2; +Cave rat x3
        New: Old Marn | The keeper of the bells. | person | key | 7
        New: Cult acolyte | A robed believer. | person | foe | none
        New: Cave rat | A large rat. | animal | none | none
        """

        let result = AdventureEncounterWriter.parse(answer, wanted: [1], candidates: [])

        #expect(result.people["Old Marn"] == AdventurePerson(isFoe: false, importance: .key, level: 7))
        #expect(result.people["Cult acolyte"] == AdventurePerson(isFoe: true))
        #expect(result.people["Cave rat"] == nil)
        #expect(result.newCreatures["Cave rat"] == "A large rat.")
    }

    @Test("A kind written into the description, or only an importance, still makes a person")
    func kindInTheDescription() {
        let answer = """
        Room 1
        Creatures: +Shadowy figure x1; +Cult acolyte x2; +Blood monk x1; +Lone hound x1
        New: Shadowy figure | A gaunt figure cloaked in soot; monster, person | minor | 1
        New: Cult acolyte | A robed zealot; minor | 2
        New: Blood monk | A trembling monk; holding a relic; person | notable | 3
        New: Lone hound | A starved dog. | animal | foe | none
        """

        let result = AdventureEncounterWriter.parse(answer, wanted: [1], candidates: [])

        // "monster, person" and no kind at all leave it open; the writer then asks.
        #expect(result.unclearPeople["Shadowy figure"] == AdventurePerson(isFoe: false, importance: .minor, level: 1))
        #expect(result.unclearPeople["Cult acolyte"] == AdventurePerson(isFoe: false, importance: .minor, level: 2))
        #expect(result.people["Shadowy figure"] == nil)
        #expect(result.people["Cult acolyte"] == nil)
        #expect(result.people["Blood monk"] == AdventurePerson(isFoe: false, importance: .notable, level: 3))
        #expect(result.people["Lone hound"] == nil)
        #expect(result.unclearPeople["Lone hound"] == nil)
        #expect(AdventureEncounterWriter.peopleAreFoes(in: "1: creature\n**2:** friend\n3. Foe\n4: person") == [2: false, 3: true, 4: false])
        #expect(AdventureEncounterWriter.peopleAreFoes(in: "<1>: friend\n<2>: <enemy>\n<3>: monster") == [1: false, 2: true])
        #expect(AdventureEncounterWriter.monsterNumbers(in: "<1>: friend\n2: Monster\n<3>: <creature>") == [2, 3])
        #expect(AdventureEncounterWriter.namedPeople(in: "Die Diebin Kora und ihr Hehler, a nervous innkeeper; -")
            == ["Diebin Kora", "Hehler", "Nervous innkeeper"])
        #expect(AdventureEncounterWriter.namedPeople(in: "Kora, Hehler sind bereits tot") == ["Kora"])
        #expect(AdventureEncounterWriter.namedPeople(in: "Heilerin (eins), Verwalter (1)") == ["Heilerin", "Verwalter"])
        #expect(result.newCreatures["Shadowy figure"] == "A gaunt figure cloaked in soot")
        #expect(result.newCreatures["Blood monk"] == "A trembling monk; holding a relic")
        #expect(result.newLevels["Blood monk"] == 3)
    }

    @Test("A New line in the old layout still describes the creature")
    func oldLayout() {
        let answer = """
        Room 1
        Creatures: +Cult acolyte x2
        New: Cult acolyte | A robed believer.
        """

        let result = AdventureEncounterWriter.parse(answer, wanted: [1], candidates: [])

        #expect(result.newCreatures["Cult acolyte"] == "A robed believer.")
        #expect(result.people.isEmpty)
    }

    @Test("The story's level wins; a foe is about the party's level; others by how much they matter")
    func levels() {
        var random = Counting()

        #expect(AdventurePerson(isFoe: true, level: 9).level(partyLevel: 3, using: &random) == 9)
        #expect((3...5).contains(AdventurePerson(isFoe: true).level(partyLevel: 3, using: &random)))
        #expect(AdventurePerson(isFoe: false, importance: .minor).level(partyLevel: 3, using: &random) == 1)
        #expect(AdventurePerson(isFoe: false, importance: .notable).level(partyLevel: 3, using: &random) == 3)
        #expect(AdventurePerson(isFoe: false, importance: .key).level(partyLevel: 3, using: &random) == 5)
    }
}
#endif
