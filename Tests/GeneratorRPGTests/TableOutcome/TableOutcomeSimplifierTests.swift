// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import Testing

/// The rolls written without Apple Intelligence: the thing, linked, with "1" or its details.
@Suite("Table outcome simplifier")
struct TableOutcomeSimplifierTests {
    private typealias Node = TableOutcomeNode

    static let hammerLink = "RPG://TABLES/0/6462A413-F544-444E-8A57-CC76CD9EA442/F38DA20D-975E-4769-8894-AD789F937F1F"

    /// The user's example: "M: Waffe → W → W1 → WN → Hammer", every table on the way left out.
    private static let hammerChain = Node(title: "W: Waffenart", result: "", children: [
        Node(title: "W1: Nahkampfwaffe", result: "Nahkampfwaffe ohne Klinge", children: [
            Node(title: "WN: Nahkampfwaffeart", result: "", children: [
                Node(title: "Beutetabelle WN2", result: "Hammer", link: hammerLink)
            ])
        ])
    ])

    @Test(
        "Every Beutetabelle M roll gives its expected result in code; a lone bonus asks only for 'magisch'",
        arguments: TableOutcomeGroupFixture.all + [TableOutcomeGroupFixture.shieldWithFreeAction]
    )
    func simpleResult(fixture: TableOutcomeGroupFixture) throws {
        let simple = try #require(TableOutcomeSimplifier.simpleOutcome(fixture.nodes))
        // The model's answer for a lone bonus is the expected name ("Magisches Kurzschwert").
        let outcome = simple.readableOutcome(magicName: simple.bonus == nil ? nil : fixture.expected.name)

        #expect(outcome.name == fixture.expected.name)
        #expect(outcome.groups.map(\.name) == fixture.expected.groups.map(\.name))
        #expect(outcome.groups.map(\.content) == fixture.expected.groups.map(\.content))
    }

    @Test("Rolls without a thing, or with plain results side by side, go to the writer",
          arguments: TableOutcomeFixture.loot + TableOutcomeFixture.others)
    func writesOtherRolls(fixture: TableOutcomeFixture) {
        #expect(TableOutcomeSimplifier.simpleOutcome(fixture.nodes) == nil)
    }

    @Test("The user's roll links the shield; 'Gegenstände' and 'Freiaktion' are left out")
    func shieldWithFreeAction() throws {
        let nodes = TableOutcomeGroupFixture.shieldWithFreeAction.nodes
        let simple = try #require(TableOutcomeSimplifier.simpleOutcome(nodes))

        #expect(simple.thing == "Metallschild")
        #expect(simple.details == ["Waffe aufheben, Nur 1x/Kampf"])
        #expect(simple.bonus == nil, "an effect is no lone bonus: no 'magisch' asked")
    }

    @Test("Only the thing is left of the tables, linking its entry, with 1")
    func hammer() throws {
        let simple = try #require(TableOutcomeSimplifier.simpleOutcome([
            Node(title: "Beutetabelle M", result: "Waffe", children: [Self.hammerChain])
        ]))

        #expect(simple == TableSimpleOutcome(thing: "Hammer", link: Self.hammerLink))
        #expect(simple.readableOutcome() == TableReadableOutcome(name: "[Hammer](\(Self.hammerLink))", content: "1"))
    }

    @Test("A lone bonus makes it magic: the writer's word, else 'magisch' before the bonus")
    func magicHammer() throws {
        let simple = try #require(TableOutcomeSimplifier.simpleOutcome([
            Node(title: "Beutetabelle M", result: "Waffe", children: [
                Self.hammerChain,
                Node(title: "E: Magische Effekte", result: "Waffen", children: [
                    Node(title: "E1: Magische Effekte: Bonus", result: "Bonus + 1"),
                    Node(title: "E2: Magische Effekte: Sonstige Effekte", result: "kein Effekt")
                ])
            ])
        ]))
        let linked = "[Hammer](\(Self.hammerLink))"

        #expect(simple.bonus == "+1")
        #expect(simple.language == "de")
        #expect(simple.readableOutcome(magicName: "Magischer Hammer") == TableReadableOutcome(name: "Magischer \(linked)", content: "+1"))
        #expect(simple.readableOutcome() == TableReadableOutcome(name: linked, content: "magisch +1"), "without Apple Intelligence")
        #expect(simple.readableOutcome(magicName: "Magische Waffe") == TableReadableOutcome(name: linked, content: "magisch +1"),
                "an answer without the thing is not used")
    }

    @Test("An English bonus reads 'magic', another language shows the bonus alone")
    func magicWords() {
        #expect(TableSimpleOutcome(thing: "Mace", link: nil, details: ["+2"], language: "en").readableOutcome()
            == TableReadableOutcome(name: "Mace", content: "magic +2"))
        #expect(TableSimpleOutcome(thing: "Masse", link: nil, details: ["+2"], language: "fr").readableOutcome()
            == TableReadableOutcome(name: "Masse", content: "+2"))
    }

    @Test("A link label is escaped")
    func escapesLabel() {
        #expect(TableSimpleOutcome(thing: "Dolch [alt]", link: "RPG://TABLES/0/x/y").linkedThing
            == #"[Dolch \[alt\]](RPG://TABLES/0/x/y)"#)
    }

    @Test("A bonus as the thing, plain results side by side, a thing under two kinds or two picks need the writer")
    func notSimple() {
        let bonusUnderThing = Node(title: "Beutetabelle M", result: "Gegenstand", children: [
            Node(title: "G: Magische Gegenstände", result: "Ring", children: [
                Node(title: "E1: Magische Effekte: Bonus", result: "Bonus + 1")
            ])
        ])
        let twoThings = Node(title: "NPC", result: "Townsfolk", children: [
            Node(title: "Race", result: "Dwarf"), Node(title: "Occupation", result: "Blacksmith")
        ])
        let twoKinds = Node(title: "Beutetabelle M", result: "Waffe", children: [
            Node(title: "W", result: "Nahkampfwaffe", children: [
                Node(title: "WN", result: "ohne Klinge", children: [Node(title: "WN2", result: "Hammer")])
            ])
        ])

        #expect(TableOutcomeSimplifier.simpleOutcome([bonusUnderThing]) == nil)
        #expect(TableOutcomeSimplifier.simpleOutcome([twoThings]) == nil)
        #expect(TableOutcomeSimplifier.simpleOutcome([twoKinds]) == nil)
        #expect(TableOutcomeSimplifier.simpleOutcome([Self.hammerChain, Self.hammerChain]) == nil, "two picks")
    }

    @Test("The thing's text gives a count, the text in brackets or after a comma, and a bonus as details", arguments: [
        ("d20 Bogenpfeile, nach 1. Treffer erlischt die Magie", "Bogenpfeile", ["d20", "nach 1. Treffer erlischt die Magie"]),
        ("Gift (PW: 20, keine Abwehr)!", "Gift", ["PW: 20, keine Abwehr"]),
        ("Schutzring +2", "Schutzring", ["+2"]),
        ("Schild, Metall-", "Metallschild", []),
        ("3 Heiltränke", "Heiltränke", ["3"])
    ])
    func parsesThing(text: String, thing: String, details: [String]) throws {
        let parsed = try #require(TableOutcomeSimplifier.parsedThing(text))
        #expect(parsed.thing == thing)
        #expect(parsed.details == details)
    }

    @Test("A text that is no name gives no thing", arguments: ["Healing restores 2d4 hit points now", "PW: 20", ""])
    func rejectsThing(text: String) {
        #expect(TableOutcomeSimplifier.parsedThing(text) == nil)
    }

    @Test("An effect leaves out the results that only lead on and ends with its bonus or rank")
    func effectDetails() {
        let effects = Node(title: "E: Magische Effekte", result: "Gegenstände", children: [
            Node(title: "E2", result: "2 Effekte", children: [
                Node(title: "E3: Art des Effekts", result: "Talent", children: [
                    Node(title: "ET: Talente", result: "+II", children: [Node(title: "ET1: Talente", result: "Standhaft")])
                ]),
                Node(title: "E3: Art des Effekts", result: "Bonus", children: [
                    Node(title: "EB: Bonus", result: "Kampfwert", children: [
                        Node(title: "EB3: Kampfwert", result: "Schießen"), Node(title: "EBB1: Bonushöhe", result: "+2 Bonus")
                    ])
                ])
            ])
        ], onlyLinksTables: true)

        #expect(TableOutcomeSimplifier.effectDetails(effects, isRouting: \.onlyLinksTables) == ["Standhaft +II", "Schießen +2"])
    }

    @Test("A result that repeats the next table's title leads nowhere", arguments: [
        ("Freiaktion", "EA: Freiaktion", true), ("Talent", "ET: Talente", true), ("Bonus", "EB: Bonus", true),
        ("Zauber normal eingebettet", "Z: Zauber", false), ("Nahkampfwaffe mit Klinge", "Beutetabelle WN1", false)
    ])
    func repeatsChildTitle(result: String, childTitle: String, repeats: Bool) {
        let node = Node(title: "E3", result: result, children: [Node(title: childTitle, result: "x")])
        #expect(TableOutcomeSimplifier.repeatsChildTitle(node) == repeats)
    }

    @Test("A bonus is read in any spacing", arguments: [
        ("Bonus + 1", "+1"), ("Bonus +2", "+2"), ("+3", "+3"), ("bonus - 1", "-1"), ("+1 Bonus", "+1"),
        ("Bonus", nil), ("1 Effekt", nil), ("Schutzring +2", nil), ("+II", nil)
    ] as [(String, String?)])
    func bonusValues(result: String, bonus: String?) {
        #expect(TableOutcomeSimplifier.bonusValue(result) == bonus)
    }

    @Test("A result ending with a colon or a linking word is completed by the next table", arguments: [
        ("Zauberstab mit", true), ("Elementar herbeirufen Element:", true), ("Trank für", true),
        ("Nahkampfwaffe mit Klinge", false), ("Waffe", false), ("", false)
    ])
    func completedResults(result: String, isCompleted: Bool) {
        #expect(TableOutcomeSimplifier.isCompletedByNextTable(result) == isCompleted)
    }
}

#endif
