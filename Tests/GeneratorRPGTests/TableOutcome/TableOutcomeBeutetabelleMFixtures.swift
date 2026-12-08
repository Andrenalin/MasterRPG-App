// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import Testing

/// A finished roll on "Beutetabelle M" of
/// `RPGResourcesDebug/Resources/TablePDFExtractor/TablesRefrences.gmz` with the readable outcome
/// it should give: a name, and the content as groups, each a name and a content ("Bonus" / "+2").
///
/// The nodes are what `TableGenerationModel.readableOutcomeNodes` hands the writer for that roll:
/// a name that is only a roll range ("1-5") is left out, a link to a table rolled next is a child
/// node titled with the link's label ("T: Tränke"), and a link to a table entry or a die is
/// reduced to its label ("Allheilungstrank", "d20"). Dice inside an entry are not rolled.
struct TableOutcomeGroupFixture: Codable, Sendable, CustomTestStringConvertible {
    /// The entry of "Beutetabelle M" the roll starts with.
    enum Kind: String, Codable, Sendable, CaseIterable {
        case potion = "Trank"
        case scroll = "Schriftrolle"
        case weapon = "Waffe"
        case armor = "Rüstung"
        case unique = "Einzigartig"
        case item = "Gegenstand"
    }

    let kind: Kind
    let name: String
    /// The roll as the plain outcome path, for reading the fixture.
    let roll: String
    let nodes: [TableOutcomeNode]
    let expected: TableOutcomeExpectedResult
    /// What the evaluation checks of `expected`: the words the name needs, the values that must
    /// stand together in one group, and wording that is only preferred (an epithet, "magisch").
    let scoring: TableOutcomeExpectation

    var testDescription: String { name }

    /// The fixture as the evaluation runs it.
    var outcomeFixture: TableOutcomeFixture {
        TableOutcomeFixture(name: name, tableName: "Beutetabelle M", nodes: nodes, expectation: scoring)
    }
}

extension TableOutcomeExpectation {
    /// Never in a readable outcome of "Beutetabelle M": table names, codes, the chain separator,
    /// results that say "nothing" and effect counts.
    static let beutetabelleMForbidden = [
        "Beutetabelle", "kein Effekt", "kein Bonus", "1 Effekt", "2 Effekte", "›", "E1:", "E2:", "E3:", "EB:", "EA:"
    ]

    static func scoring(
        name: [[String]],
        groups: [[String]],
        forbiddenInName: [String] = [],
        preferred: [[String]] = []
    ) -> TableOutcomeExpectation {
        TableOutcomeExpectation(
            nameConcepts: name,
            detailConcepts: [],
            forbiddenInName: forbiddenInName,
            forbiddenInOutcome: beutetabelleMForbidden,
            groupConcepts: groups,
            preferredConcepts: preferred
        )
    }
}

/// The readable outcome a person expects for a roll: the name of the found thing, and its details
/// as named groups in reading order.
struct TableOutcomeExpectedResult: Codable, Sendable, Equatable {
    struct Group: Codable, Sendable, Equatable {
        let name: String
        let content: String
    }

    let name: String
    let groups: [Group]

    init(_ name: String, _ groups: (name: String, content: String)...) {
        self.name = name
        self.groups = groups.map { Group(name: $0.name, content: $0.content) }
    }
}

private typealias Node = TableOutcomeNode
private typealias Expected = TableOutcomeExpectedResult

/// A count group to score: "Anzahl" or a word like it, with `value`.
private func countGroup(_ value: String) -> [String] {
    ["Anzahl|Menge|Stück", value]
}

// MARK: - Fixtures

/// Group naming used in every expectation below:
/// - **Anzahl**: how many were found. Always for consumables (Trank, Schriftrolle, ammunition);
///   for anything else only when it has no other detail. A die stays a die ("d20").
/// - **Bonus**: the item's own bonus from "E1: Magische Effekte: Bonus" ("+2"). "kein Bonus" gives no group.
/// - **Freiaktion**: the action and its limit ("Rennen, 1x/Kampf").
/// - A bonus effect is named by its kind (Probe, Kampfwert, Eigenschaft, Zaubergruppe) and holds
///   what it improves and by how much ("Kampfwert" / "Schießen +2").
/// - **Talent**: talent and rank ("Standhaft +II"). **Zauber**: the spell, with charges if any.
/// - **Seltenheit**: the rarity in the spell table's title ("Z2: Zauber, seltene" → "selten").
/// - "kein Effekt" and the counts "1 Effekt" / "2 Effekte" never appear: the groups are the effects.
///
/// The name is the thing in the singular, "magisch" when it has a bonus or effect, and for a
/// weapon, armor or item with effects an epithet that sums them up ("der Schnelligkeit").
extension TableOutcomeGroupFixture {
    static let all: [TableOutcomeGroupFixture] = potions + scrolls + weapons + armors + uniques + items

    // MARK: Trank (M 1-5 → T: Tränke)

    static let potions: [TableOutcomeGroupFixture] = [
        TableOutcomeGroupFixture(
            kind: .potion,
            name: "Potion: Allheilungstrank",
            roll: "M 1-5 Trank → T 5 Allheilungstrank",
            nodes: [
                Node(title: "Beutetabelle M", result: "Trank", children: [
                    Node(title: "T: Tränke", result: "Allheilungstrank")
                ])
            ],
            expected: Expected("Allheilungstrank", ("Anzahl", "1")),
            scoring: .scoring(name: [["Allheilungstrank"]], groups: [countGroup("1")])
        ),
        TableOutcomeGroupFixture(
            kind: .potion,
            name: "Potion: inverted label",
            roll: "M 1-5 Trank → T 27-28 Heiltrank, großer",
            nodes: [
                Node(title: "Beutetabelle M", result: "Trank", children: [
                    Node(title: "T: Tränke", result: "Heiltrank, großer")
                ])
            ],
            expected: Expected("Großer Heiltrank", ("Anzahl", "1")),
            scoring: .scoring(name: [["Heiltrank"], ["groß"]], groups: [countGroup("1")], forbiddenInName: [","])
        ),
        TableOutcomeGroupFixture(
            kind: .potion,
            name: "Potion: poison with values",
            roll: "M 1-5 Trank → T 32-33 Gift (PW: 20, keine Abwehr)!",
            nodes: [
                Node(title: "Beutetabelle M", result: "Trank", children: [
                    Node(title: "T: Tränke", result: "Gift (PW: 20, keine Abwehr)!")
                ])
            ],
            expected: Expected("Gift", ("Anzahl", "1"), ("Wirkung", "PW 20, keine Abwehr")),
            scoring: .scoring(name: [["Gift"]], groups: [countGroup("1"), ["20"], ["Abwehr"]])
        )
    ]

    // MARK: Schriftrolle (M 6-7, 9, 12, 14 → Z: Zauber)

    static let scrolls: [TableOutcomeGroupFixture] = [
        TableOutcomeGroupFixture(
            kind: .scroll,
            name: "Scroll: common spell",
            roll: "M 6-7 Schriftrolle → Z 1-8 → Z1 25-26 Licht",
            nodes: [
                Node(title: "Beutetabelle M", result: "Schriftrolle", children: [
                    Node(title: "Z: Zauber", result: "", children: [
                        Node(title: "Z1: Zauber, gebräuchlich", result: "Licht")
                    ])
                ])
            ],
            expected: Expected("Schriftrolle mit Licht", ("Anzahl", "1"), ("Seltenheit", "gebräuchlich")),
            scoring: .scoring(name: [["Schriftrolle"], ["Licht"]], groups: [countGroup("1"), ["gebräuchlich"]])
        ),
        TableOutcomeGroupFixture(
            kind: .scroll,
            name: "Scroll: rare spell",
            roll: "M 9 Schriftrolle → Z 9-14 → Z2 4 Flammenklinge",
            nodes: [
                Node(title: "Beutetabelle M", result: "Schriftrolle", children: [
                    Node(title: "Z: Zauber", result: "", children: [
                        Node(title: "Z2: Zauber, seltene", result: "Flammenklinge")
                    ])
                ])
            ],
            expected: Expected("Schriftrolle mit Flammenklinge", ("Anzahl", "1"), ("Seltenheit", "selten")),
            scoring: .scoring(name: [["Schriftrolle"], ["Flammenklinge"]], groups: [countGroup("1"), ["selten"]])
        ),
        TableOutcomeGroupFixture(
            kind: .scroll,
            name: "Scroll: very rare spell with an element",
            roll: "M 12 Schriftrolle → Z 19-20 → Z4 5 Elementar herbeirufen Element: → ZE 16-20 Wasser",
            nodes: [
                Node(title: "Beutetabelle M", result: "Schriftrolle", children: [
                    Node(title: "Z: Zauber", result: "", children: [
                        Node(title: "Z4: Zauber, äußert seltene", result: "Elementar herbeirufen Element:", children: [
                            Node(title: "Beutetabelle ZE", result: "Wasser")
                        ])
                    ])
                ])
            ],
            expected: Expected(
                "Schriftrolle mit Elementar herbeirufen",
                ("Anzahl", "1"), ("Seltenheit", "äußerst selten"), ("Element", "Wasser")
            ),
            scoring: .scoring(name: [["Schriftrolle"], ["Elementar"]], groups: [countGroup("1"), ["selten"], ["Wasser"]])
        )
    ]

    // MARK: Waffe (M 8, 10, 15, 17 → W: Waffenart + E: Magische Effekte → Waffen)

    static let weapons: [TableOutcomeGroupFixture] = [
        TableOutcomeGroupFixture(
            kind: .weapon,
            name: "Weapon: short sword +1, no effect",
            roll: "M 8 Waffe → W 6-20 → WN 1-12 → WN1 12-14 Schwert, Kurz- / E Waffen → E1 Bonus + 1, E2 kein Effekt",
            nodes: [
                Node(title: "Beutetabelle M", result: "Waffe", children: [
                    Node(title: "W: Waffenart", result: "", children: [
                        Node(title: "WN: Nahkampfwaffeart", result: "Nahkampfwaffe mit Klinge", children: [
                            Node(title: "Beutetabelle WN1", result: "Schwert, Kurz-")
                        ])
                    ]),
                    Node(title: "E: Magische Effekte", result: "Waffen", children: [
                        Node(title: "E1: Magische Effekte: Bonus", result: "Bonus + 1"),
                        Node(title: "E2: Magische Effekte: Sonstige Effekte", result: "kein Effekt")
                    ])
                ])
            ],
            expected: Expected("Magisches Kurzschwert", ("Bonus", "+1")),
            scoring: .scoring(
                name: [["Kurzschwert", "kurzes Schwert"]], groups: [["Bonus", "+1"]],
                forbiddenInName: ["Kurz-", ","], preferred: [["magisch"]]
            )
        ),
        /// The user's example.
        TableOutcomeGroupFixture(
            kind: .weapon,
            name: "Weapon: flail +2 with a free action (user example)",
            roll: "M 10 Waffe → W 6-20 → WN 13-20 → WN2 1 Flegel / E Waffen → E1 Bonus +2, E2 1 Effekt → E3 Freiaktion → EA Waffe ziehen",
            nodes: [
                Node(title: "Beutetabelle M", result: "Waffe", children: [
                    Node(title: "W: Waffenart", result: "", children: [
                        Node(title: "WN: Nahkampfwaffeart", result: "Nahkampfwaffe ohne Klinge", children: [
                            Node(title: "Beutetabelle WN2", result: "Flegel")
                        ])
                    ]),
                    Node(title: "E: Magische Effekte", result: "Waffen", children: [
                        Node(title: "E1: Magische Effekte: Bonus", result: "Bonus +2"),
                        Node(title: "E2: Magische Effekte: Sonstige Effekte", result: "1 Effekt", children: [
                            Node(title: "E3: Magische Effekte: Art des Effekts", result: "Freiaktion", children: [
                                Node(title: "EA: Freiaktion", result: "Waffe ziehen")
                            ])
                        ])
                    ])
                ])
            ],
            expected: Expected("Magischer Flegel der Schnelligkeit", ("Bonus", "+2"), ("Freiaktion", "Waffe ziehen")),
            scoring: .scoring(
                name: [["Flegel"]], groups: [["Bonus", "+2"], ["Freiaktion", "Waffe ziehen"]],
                preferred: [["magisch"], ["Schnelligkeit"]]
            )
        ),
        TableOutcomeGroupFixture(
            kind: .weapon,
            name: "Weapon: arrows +3 with two effects",
            roll: "M 15 Waffe → W 1-5 → WF 5-6 d20 Bogenpfeile / E Waffen → E1 Bonus + 3, E2 2 Effekte → "
                + "E3 Freiaktion → EA Schießen, Nur 1x/Kampf; E3 Bonus → EB Kampfwert → EB3 Schießen, EBB1 +2 Bonus",
            nodes: [
                Node(title: "Beutetabelle M", result: "Waffe", children: [
                    Node(title: "W: Waffenart", result: "", children: [
                        Node(title: "WF: Fernkampfwaffe", result: "d20 Bogenpfeile, nach 1. Treffer erlischt die Magie")
                    ]),
                    Node(title: "E: Magische Effekte", result: "Waffen", children: [
                        Node(title: "E1: Magische Effekte: Bonus", result: "Bonus + 3"),
                        Node(title: "E2: Magische Effekte: Sonstige Effekte", result: "2 Effekte", children: [
                            Node(title: "E3: Magische Effekte: Art des Effekts", result: "Freiaktion", children: [
                                Node(title: "EA: Freiaktion", result: "Schießen, Nur 1x/Kampf")
                            ]),
                            Node(title: "E3: Magische Effekte: Art des Effekts", result: "Bonus", children: [
                                Node(title: "EB: Bonus", result: "Kampfwert", children: [
                                    Node(title: "EB3: Kampfwert", result: "Schießen"),
                                    Node(title: "EBB1: Bonushöhe", result: "+2 Bonus")
                                ])
                            ])
                        ])
                    ])
                ])
            ],
            expected: Expected(
                "Magische Bogenpfeile des Schützen",
                ("Anzahl", "d20"),
                ("Bonus", "+3"),
                ("Freiaktion", "Schießen, 1x/Kampf"),
                ("Kampfwert", "Schießen +2"),
                ("Hinweis", "Magie erlischt nach dem 1. Treffer")
            ),
            scoring: .scoring(
                name: [["Pfeil"]],
                groups: [countGroup("d20"), ["Bonus", "+3"], ["Freiaktion", "Schießen"], ["Schießen", "+2"], ["Treffer"]],
                preferred: [["magisch"], ["Kampfwert"], ["1x"]]
            )
        )
    ]

    // MARK: Rüstung (M 11, 13, 16 → R: Rüstungen + E: Magische Effekte → Rüstungen)

    static let armors: [TableOutcomeGroupFixture] = [
        TableOutcomeGroupFixture(
            kind: .armor,
            name: "Armor: leather +1, no effect",
            roll: "M 11 Rüstung → R 9-13 Lederpanzer / E Rüstungen → E1 Bonus + 1, E2 kein Effekt",
            nodes: [
                Node(title: "Beutetabelle M", result: "Rüstung", children: [
                    Node(title: "R: Rüstungen", result: "Lederpanzer"),
                    Node(title: "E: Magische Effekte", result: "Rüstungen", children: [
                        Node(title: "E1: Magische Effekte: Bonus", result: "Bonus + 1"),
                        Node(title: "E2: Magische Effekte: Sonstige Effekte", result: "kein Effekt")
                    ])
                ])
            ],
            expected: Expected("Magischer Lederpanzer", ("Bonus", "+1")),
            scoring: .scoring(name: [["Lederpanzer"]], groups: [["Bonus", "+1"]], preferred: [["magisch"]])
        ),
        TableOutcomeGroupFixture(
            kind: .armor,
            name: "Armor: metal shield, no bonus, embedded spell",
            roll: "M 13 Rüstung → R 1-3 → RE 17-19 Schild, Metall- / E Rüstungen → E1 kein Bonus, aber 1 Effekt → "
                + "E3 Zaubereffekt → EZ Zauber normal eingebettet → Z 1-8 → Z1 Schutzschild; E2 kein Effekt",
            nodes: [
                Node(title: "Beutetabelle M", result: "Rüstung", children: [
                    Node(title: "R: Rüstungen", result: "", children: [
                        Node(title: "RE: Ergänzende Rüstung", result: "Schild, Metall-")
                    ]),
                    Node(title: "E: Magische Effekte", result: "Rüstungen", children: [
                        Node(title: "E1: Magische Effekte: Bonus", result: "kein Bonus, aber 1 Effekt", children: [
                            Node(title: "E3: Magische Effekte: Art des Effekts", result: "Zaubereffekt", children: [
                                Node(title: "EZ: Zaubereffekt", result: "Zauber normal eingebettet", children: [
                                    Node(title: "Z: Zauber", result: "", children: [
                                        Node(title: "Z1: Zauber, gebräuchlich", result: "Schutzschild")
                                    ])
                                ])
                            ])
                        ]),
                        Node(title: "E2: Magische Effekte: Sonstige Effekte", result: "kein Effekt")
                    ])
                ])
            ],
            expected: Expected("Magischer Metallschild des Schutzes", ("Zauber", "Schutzschild")),
            scoring: .scoring(
                name: [["Schild"]], groups: [["Schutzschild"]],
                forbiddenInName: ["Metall-", ","], preferred: [["magisch"], ["Zauber"]]
            )
        ),
        TableOutcomeGroupFixture(
            kind: .armor,
            name: "Armor: plate +2 with a talent and a trait bonus",
            roll: "M 16 Rüstung → R 18-20 Plattenpanzer / E Rüstungen → E1 Bonus +2, E2 2 Effekte → "
                + "E3 Talent → ET +II → ET1 Standhaft; E3 Bonus → EB Eigenschaft → EB4 Härte, EBB1 +1 Bonus",
            nodes: [
                Node(title: "Beutetabelle M", result: "Rüstung", children: [
                    Node(title: "R: Rüstungen", result: "Plattenpanzer"),
                    Node(title: "E: Magische Effekte", result: "Rüstungen", children: [
                        Node(title: "E1: Magische Effekte: Bonus", result: "Bonus +2"),
                        Node(title: "E2: Magische Effekte: Sonstige Effekte", result: "2 Effekte", children: [
                            Node(title: "E3: Magische Effekte: Art des Effekts", result: "Talent", children: [
                                Node(title: "ET: Talente", result: "+II", children: [
                                    Node(title: "ET1: Talente", result: "Standhaft")
                                ])
                            ]),
                            Node(title: "E3: Magische Effekte: Art des Effekts", result: "Bonus", children: [
                                Node(title: "EB: Bonus", result: "Eigenschaft", children: [
                                    Node(title: "EB4: Eigenschaft", result: "Härte"),
                                    Node(title: "EBB1: Bonushöhe", result: "+1 Bonus")
                                ])
                            ])
                        ])
                    ])
                ])
            ],
            expected: Expected(
                "Magischer Plattenpanzer der Standhaftigkeit",
                ("Bonus", "+2"), ("Talent", "Standhaft +II"), ("Eigenschaft", "Härte +1")
            ),
            scoring: .scoring(
                name: [["Plattenpanzer"]], groups: [["Bonus", "+2"], ["Standhaft", "+II"], ["Härte", "+1"]],
                preferred: [["magisch"], ["Talent"], ["Eigenschaft"]]
            )
        )
    ]

    // MARK: Einzigartig (M 18, 20 → X: Zufällige Gegenstände)

    static let uniques: [TableOutcomeGroupFixture] = [
        TableOutcomeGroupFixture(
            kind: .unique,
            name: "Unique: elven boots",
            roll: "M 18 Einzigartig → X 13-14 Elfenstiefel",
            nodes: [
                Node(title: "Beutetabelle M", result: "Einzigartig", children: [
                    Node(title: "X: Zufällige Gegenstände", result: "Elfenstiefel")
                ])
            ],
            expected: Expected("Elfenstiefel", ("Anzahl", "1")),
            scoring: .scoring(name: [["Elfenstiefel"]], groups: [countGroup("1")])
        ),
        TableOutcomeGroupFixture(
            kind: .unique,
            name: "Unique: protection ring +2",
            roll: "M 20 Einzigartig → X 9-10 Schutzring +2",
            nodes: [
                Node(title: "Beutetabelle M", result: "Einzigartig", children: [
                    Node(title: "X: Zufällige Gegenstände", result: "Schutzring +2")
                ])
            ],
            expected: Expected("Schutzring", ("Bonus", "+2")),
            scoring: .scoring(name: [["Schutzring"]], groups: [["+2"]], forbiddenInName: ["+2"], preferred: [["Bonus"]])
        ),
        TableOutcomeGroupFixture(
            kind: .unique,
            name: "Unique: wand with a very rare spell",
            roll: "M 18 Einzigartig → X 32 Zauberstab mit → Z 15-18 → Z3 26 Feuerlanze",
            nodes: [
                Node(title: "Beutetabelle M", result: "Einzigartig", children: [
                    Node(title: "X: Zufällige Gegenstände", result: "Zauberstab mit", children: [
                        Node(title: "Z: Zauber", result: "", children: [
                            Node(title: "Z3: Zauber, sehr seltene", result: "Feuerlanze")
                        ])
                    ])
                ])
            ],
            // Like a scroll: the spell is in the name, the groups hold what the name does not say.
            expected: Expected("Zauberstab mit Feuerlanze", ("Seltenheit", "sehr selten")),
            scoring: .scoring(name: [["Zauberstab"], ["Feuerlanze"]], groups: [["selten"]])
        )
    ]

    // MARK: Gegenstand (M 19 → G: Magische Gegenstände → E: Magische Effekte → Gegenstände)

    static let items: [TableOutcomeGroupFixture] = [
        TableOutcomeGroupFixture(
            kind: .item,
            name: "Item: ring with a trait bonus",
            roll: "M 19 Gegenstand → G 39 Ring → E Gegenstände → E3 Bonus → EB Eigenschaft → EB4 Geschick, "
                + "EBB1 +1 Bonus; E2 kein Effekt",
            nodes: [
                Node(title: "Beutetabelle M", result: "Gegenstand", children: [
                    Node(title: "G: Magische Gegenstände", result: "Ring", children: [
                        Node(title: "E: Magische Effekte", result: "Gegenstände", children: [
                            Node(title: "E3: Magische Effekte: Art des Effekts", result: "Bonus", children: [
                                Node(title: "EB: Bonus", result: "Eigenschaft", children: [
                                    Node(title: "EB4: Eigenschaft", result: "Geschick"),
                                    Node(title: "EBB1: Bonushöhe", result: "+1 Bonus")
                                ])
                            ]),
                            Node(title: "E2: Magische Effekte: Sonstige Effekte", result: "kein Effekt")
                        ])
                    ])
                ])
            ],
            expected: Expected("Magischer Ring des Geschicks", ("Eigenschaft", "Geschick +1")),
            scoring: .scoring(
                name: [["Ring"]], groups: [["Geschick", "+1"]], preferred: [["magisch"], ["Eigenschaft"]]
            )
        ),
        TableOutcomeGroupFixture(
            kind: .item,
            name: "Item: boots with a free action and a talent",
            roll: "M 19 Gegenstand → G 28 Stiefel → E Gegenstände → E3 Freiaktion → EA Rennen, Nur 1x/Kampf; "
                + "E2 1 Effekt → E3 Talent → ET +I → ET1 Flink",
            nodes: [
                Node(title: "Beutetabelle M", result: "Gegenstand", children: [
                    Node(title: "G: Magische Gegenstände", result: "Stiefel", children: [
                        Node(title: "E: Magische Effekte", result: "Gegenstände", children: [
                            Node(title: "E3: Magische Effekte: Art des Effekts", result: "Freiaktion", children: [
                                Node(title: "EA: Freiaktion", result: "Rennen, Nur 1x/Kampf")
                            ]),
                            Node(title: "E2: Magische Effekte: Sonstige Effekte", result: "1 Effekt", children: [
                                Node(title: "E3: Magische Effekte: Art des Effekts", result: "Talent", children: [
                                    Node(title: "ET: Talente", result: "+I", children: [
                                        Node(title: "ET1: Talente", result: "Flink")
                                    ])
                                ])
                            ])
                        ])
                    ])
                ])
            ],
            expected: Expected(
                "Magische Stiefel der Schnelligkeit",
                ("Freiaktion", "Rennen, 1x/Kampf"), ("Talent", "Flink +I")
            ),
            scoring: .scoring(
                name: [["Stiefel"]], groups: [["Rennen"], ["Flink", "+I"]],
                preferred: [["Freiaktion"], ["Talent"], ["1x"]]
            )
        ),
        TableOutcomeGroupFixture(
            kind: .item,
            name: "Item: cloak with charges, a spell group bonus and a free action",
            roll: "M 19 Gegenstand → G 24 Umhang → E Gegenstände → E3 Zaubereffekt → EZ d20 Ladungen eingebettet → "
                + "Z 9-14 → Z2 Schatten; E2 2 Effekte → E3 Bonus → EB Zaubergruppe → EB2 Schattenzauber, EBB2 +2 Bonus; "
                + "E3 Freiaktion → EA Zauber wechseln, Nur 1x/Kampf",
            nodes: [
                Node(title: "Beutetabelle M", result: "Gegenstand", children: [
                    Node(title: "G: Magische Gegenstände", result: "Umhang", children: [
                        Node(title: "E: Magische Effekte", result: "Gegenstände", children: [
                            Node(title: "E3: Magische Effekte: Art des Effekts", result: "Zaubereffekt", children: [
                                Node(title: "EZ: Zaubereffekt", result: "d20 Ladungen eingebettet", children: [
                                    Node(title: "Z: Zauber", result: "", children: [
                                        Node(title: "Z2: Zauber, seltene", result: "Schatten")
                                    ])
                                ])
                            ]),
                            Node(title: "E2: Magische Effekte: Sonstige Effekte", result: "2 Effekte", children: [
                                Node(title: "E3: Magische Effekte: Art des Effekts", result: "Bonus", children: [
                                    Node(title: "EB: Bonus", result: "Zaubergruppe", children: [
                                        Node(title: "EB2: Zaubergruppe", result: "Schattenzauber"),
                                        Node(title: "EBB2: Bonushöhe", result: "+2 Bonus")
                                    ])
                                ]),
                                Node(title: "E3: Magische Effekte: Art des Effekts", result: "Freiaktion", children: [
                                    Node(title: "EA: Freiaktion", result: "Zauber wechseln, Nur 1x/Kampf")
                                ])
                            ])
                        ])
                    ])
                ])
            ],
            expected: Expected(
                "Magischer Umhang der Schatten",
                ("Zauber", "Schatten, d20 Ladungen"),
                ("Zaubergruppe", "Schattenzauber +2"),
                ("Freiaktion", "Zauber wechseln, 1x/Kampf")
            ),
            scoring: .scoring(
                // The charges may stand in their own group ("Ladungen: d20").
                name: [["Umhang"]], groups: [["Schatten"], ["d20"], ["Schattenzauber", "+2"], ["Zauber wechseln"]],
                preferred: [["Freiaktion"], ["1x"]]
            )
        )
    ]
}

#endif
