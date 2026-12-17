// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import Testing

/// One finished table generation, as `TableGenerationModel.readableOutcomeNodes` hands it to the
/// writer, with what the readable outcome must contain.
struct TableOutcomeFixture: Codable, Sendable, CustomTestStringConvertible {
    let name: String
    let tableName: String
    let nodes: [TableOutcomeNode]
    let expectation: TableOutcomeExpectation

    var testDescription: String { name }
}

private typealias Node = TableOutcomeNode

// MARK: - Fixtures

extension TableOutcomeFixture {
    /// The rolls the outcome writer gets. "Beutetabelle M" (`TableOutcomeGroupFixture`) is written
    /// in code (`TableOutcomeSimplifier`).
    static let all: [TableOutcomeFixture] = loot + others

    /// Rolls on "Beutetabelle E" of `Tests/PdfExtractionTests/Fixtures/TablePDFExtractor/TablesRefrences.gmz`
    /// (Dungeonslayers 4 magic loot), from the user's screenshot up to deep chains: the more
    /// tables a roll goes through, the more details the content must keep.
    static let loot: [TableOutcomeFixture] = [
        armorBonusOne, weaponBonusTwoWithSkill, itemWithTalent, armorSpellNoBonus, weaponBonusThreeTwoEffects
    ]

    /// Other tables and languages, so the prompt does not fit only the loot table.
    static let others: [TableOutcomeFixture] = [
        treasureHoardWeapon, townsfolkNpc, potionOfHealing, edelsteinFund
    ]

    /// The user's screenshot: "Beutetabelle E: E1: Magische Effekte: Bonus, E2: Magische Effekte:
    /// Sonstige Effekte / Bonus + 1 / kein Effekt" should read "Rüstung" / "magisch +1".
    static let armorBonusOne = TableOutcomeFixture(
        name: "Armor +1, no effect (screenshot)",
        tableName: "Beutetabelle E",
        nodes: [
            Node(title: "Beutetabelle E", result: "Rüstungen", children: [
                Node(title: "E1: Magische Effekte: Bonus", result: "Bonus + 1"),
                Node(title: "E2: Magische Effekte: Sonstige Effekte", result: "kein Effekt")
            ])
        ],
        expectation: TableOutcomeExpectation(
            nameConcepts: [["Rüstung"]],
            detailConcepts: [["+1", "+ 1"]],
            forbiddenInName: ["Rüstungen", "Beutetabelle"],
            forbiddenInOutcome: ["kein Effekt", "Beutetabelle", "E1:", "E2:", "Sonstige Effekte"],
            preferredConcepts: [["magisch"]]
        )
    )

    static let weaponBonusTwoWithSkill = TableOutcomeFixture(
        name: "Weapon +2 with a skill bonus",
        tableName: "Beutetabelle E",
        nodes: [
            Node(title: "Beutetabelle E", result: "Waffen", children: [
                Node(title: "E1: Magische Effekte: Bonus", result: "Bonus +2"),
                Node(title: "E2: Magische Effekte: Sonstige Effekte", result: "1 Effekt", children: [
                    Node(title: "E3: Magische Effekte: Art des Effekts", result: "Bonus", children: [
                        Node(title: "EB: Bonus", result: "einzelne Probe", children: [
                            Node(title: "EB1: Einzelne Probe", result: "Schleichen"),
                            Node(title: "EBB1: Bonushöhe", result: "+1 Bonus")
                        ])
                    ])
                ])
            ])
        ],
        expectation: TableOutcomeExpectation(
            nameConcepts: [["Waffe"]],
            detailConcepts: [["+2", "+ 2"], ["Schleichen"]],
            forbiddenInName: ["Waffen", "Beutetabelle"],
            forbiddenInOutcome: ["Beutetabelle", "E1:", "E2:", "E3:", "EB1", "EBB1"],
            preferredConcepts: [["magisch"]]
        )
    )

    static let itemWithTalent = TableOutcomeFixture(
        name: "Item with a talent, no further effect",
        tableName: "Beutetabelle E",
        nodes: [
            Node(title: "Beutetabelle E", result: "Gegenstände", children: [
                Node(title: "E3: Magische Effekte: Art des Effekts", result: "Talent", children: [
                    Node(title: "ET: Talente", result: "+I", children: [
                        Node(title: "ET1: Talente", result: "Heldenglück")
                    ])
                ]),
                Node(title: "E2: Magische Effekte: Sonstige Effekte", result: "kein Effekt")
            ])
        ],
        expectation: TableOutcomeExpectation(
            nameConcepts: [["Gegenstand"]],
            detailConcepts: [["Heldenglück"]],
            forbiddenInName: ["Gegenstände", "Beutetabelle"],
            forbiddenInOutcome: ["kein Effekt", "Beutetabelle", "ET1", "E3:"],
            preferredConcepts: [["+I"]]
        )
    )

    static let armorSpellNoBonus = TableOutcomeFixture(
        name: "Armor without bonus but an embedded spell",
        tableName: "Beutetabelle E",
        nodes: [
            Node(title: "Beutetabelle E", result: "Rüstungen", children: [
                Node(title: "E1: Magische Effekte: Bonus", result: "kein Bonus, aber 1 Effekt", children: [
                    Node(title: "E3: Magische Effekte: Art des Effekts", result: "Zaubereffekt", children: [
                        Node(title: "EZ: Zaubereffekt", result: "Zauber normal eingebettet", children: [
                            Node(title: "Z: Zauber", result: "Feuerstrahl")
                        ])
                    ])
                ]),
                Node(title: "E2: Magische Effekte: Sonstige Effekte", result: "kein Effekt")
            ])
        ],
        expectation: TableOutcomeExpectation(
            nameConcepts: [["Rüstung"]],
            detailConcepts: [["Feuerstrahl"]],
            forbiddenInName: ["Rüstungen", "Beutetabelle"],
            forbiddenInOutcome: ["kein Effekt", "Beutetabelle", "E1:", "EZ:"],
            preferredConcepts: [["eingebettet", "Zauber"]]
        )
    )

    /// The deepest chain: a +3 weapon with two effects, one a free action, one a combat value bonus.
    static let weaponBonusThreeTwoEffects = TableOutcomeFixture(
        name: "Weapon +3 with two effects",
        tableName: "Beutetabelle E",
        nodes: [
            Node(title: "Beutetabelle E", result: "Waffen", children: [
                Node(title: "E1: Magische Effekte: Bonus", result: "Bonus + 3"),
                Node(title: "E2: Magische Effekte: Sonstige Effekte", result: "2 Effekte", children: [
                    Node(title: "E3: Magische Effekte: Art des Effekts", result: "Freiaktion", children: [
                        Node(title: "EA: Freiaktion", result: "Rennen, Nur 1x/Kampf")
                    ]),
                    Node(title: "E3: Magische Effekte: Art des Effekts", result: "Bonus", children: [
                        Node(title: "EB: Bonus", result: "Kampfwert", children: [
                            Node(title: "EB3: Kampfwert", result: "Initiative"),
                            Node(title: "EBB1: Bonushöhe", result: "+2 Bonus")
                        ])
                    ])
                ])
            ])
        ],
        expectation: TableOutcomeExpectation(
            nameConcepts: [["Waffe"]],
            detailConcepts: [["+3", "+ 3"], ["Rennen"], ["Initiative"]],
            forbiddenInName: ["Waffen", "Beutetabelle"],
            forbiddenInOutcome: ["Beutetabelle", "E2:", "E3:", "EB3", "EBB1"],
            preferredConcepts: [["magisch"]]
        )
    )

    static let treasureHoardWeapon = TableOutcomeFixture(
        name: "English treasure weapon",
        tableName: "Treasure Hoard",
        nodes: [
            Node(title: "Treasure Hoard", result: "Weapons", children: [
                Node(title: "W1: Weapon Kind", result: "Longsword"),
                Node(title: "W2: Magic Bonus", result: "+1"),
                Node(title: "W3: Special Property", result: "glows blue when orcs are near")
            ])
        ],
        expectation: TableOutcomeExpectation(
            nameConcepts: [["Longsword", "Sword"]],
            detailConcepts: [["+1", "+ 1"], ["glow"]],
            forbiddenInName: ["Weapons", "Treasure Hoard"],
            forbiddenInOutcome: ["Treasure Hoard", "W1:", "W2:", "W3:"],
            preferredConcepts: [["orc"]]
        )
    )

    static let townsfolkNpc = TableOutcomeFixture(
        name: "English NPC from three tables",
        tableName: "NPC Generator",
        nodes: [
            Node(title: "NPC Generator", result: "Townsfolk", children: [
                Node(title: "Race", result: "Dwarf"),
                Node(title: "Occupation", result: "Blacksmith"),
                Node(title: "Quirk", result: "hums old war songs while working")
            ])
        ],
        expectation: TableOutcomeExpectation(
            // The rolled thing is "Townsfolk"; a name from the details ("Dwarf Blacksmith") is fine too.
            nameConcepts: [["Dwarf", "Blacksmith", "Smith", "Towns"]],
            detailConcepts: [["Dwarf"], ["Blacksmith", "Smith"], ["hum", "song"]],
            forbiddenInName: ["NPC Generator"],
            forbiddenInOutcome: ["NPC Generator"]
        )
    )

    static let potionOfHealing = TableOutcomeFixture(
        name: "English potion without side effect",
        tableName: "Potions",
        nodes: [
            Node(title: "Potions", result: "Potions", children: [
                Node(title: "P1: Effect", result: "Healing, restores 2d4 hit points"),
                Node(title: "P2: Side Effect", result: "none"),
                Node(title: "P3: Color", result: "bright red")
            ])
        ],
        expectation: TableOutcomeExpectation(
            nameConcepts: [["Potion"]],
            detailConcepts: [["heal"], ["2d4"], ["red"]],
            forbiddenInName: ["Potions"],
            forbiddenInOutcome: ["P1:", "P2:", "none", "Side Effect"]
        )
    )

    static let edelsteinFund = TableOutcomeFixture(
        name: "German gem with value",
        tableName: "Schatzfund",
        nodes: [
            Node(title: "Schatzfund", result: "Edelsteine", children: [
                Node(title: "Art des Edelsteins", result: "Rubin"),
                Node(title: "Wert", result: "50 Goldmünzen"),
                Node(title: "Besonderheit", result: "keine")
            ])
        ],
        expectation: TableOutcomeExpectation(
            nameConcepts: [["Rubin", "Edelstein"]],
            detailConcepts: [["50"]],
            forbiddenInName: ["Edelsteine", "Schatzfund"],
            forbiddenInOutcome: ["Schatzfund", "keine", "Besonderheit"],
            preferredConcepts: [["Gold", "GM"]]
        )
    )
}

#endif
