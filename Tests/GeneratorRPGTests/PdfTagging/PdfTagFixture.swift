// @copyright André Trettin

#if !os(tvOS)

import Foundation
import PDFKit
import RPGResourcesDebug
import Testing

/// One PDF the tag evaluation runs on, with the language the tags must be written in.
struct PdfTagFixture: Sendable, CustomTestStringConvertible {
    enum Source: Sendable {
        case generated(pages: [String])
        case file(URL)
    }

    let name: String
    /// Passed to the analyzer as `outputLanguage`, e.g. "English" or "German".
    let outputLanguage: String
    let source: Source
    let expectation: PdfTagExpectation

    var testDescription: String { "\(name) (\(outputLanguage))" }

    func makeDocument() throws -> PDFDocument {
        switch source {
        case .generated(let pages):
            return try PdfTagFixtureRenderer.makeDocument(pages: pages)
        case .file(let url):
            guard let document = PDFDocument(url: url) else {
                throw PdfTagFixtureError.unreadableFile(url.lastPathComponent)
            }
            return document
        }
    }
}

enum PdfTagFixtureError: Error, CustomStringConvertible {
    case unreadableFile(String)

    var description: String {
        switch self {
        case .unreadableFile(let name): "Cannot open PDF fixture \(name)"
        }
    }
}

// MARK: - Generated fixtures

extension PdfTagFixture {
    /// Original texts written for this evaluation, one per genre. They are short on purpose: the
    /// analyzer only sends about 7,000 characters to the model anyway.
    static let generated: [PdfTagFixture] = [
        cryptOfTheAshKing, starlaneProtocol, whispersInBlackmoorFen, derFluchVonRabenstein,
        charakterbogenBrannaEisenfaust, theGildedLadle, sternenstaubGrundregelwerk, kraehenfels
    ]

    static let cryptOfTheAshKing = PdfTagFixture(
        name: "Fantasy dungeon adventure",
        outputLanguage: "English",
        source: .generated(pages: [
            """
            THE CRYPT OF THE ASH KING
            A fantasy dungeon adventure for four to six characters of levels 3 to 5

            Introduction
            Beneath the ruined abbey of Saint Verran lies the tomb of Haldric, the Ash King, a tyrant who \
            burned three villages before his own knights sealed him in stone. Lately the villagers of \
            Greywater hear chanting under the floor, and the dead no longer stay in their graves. The player \
            characters are hired by the village elder to enter the crypt, find the source of the unrest and \
            bring back the Ember Crown before a necromancer wakes the king.

            How to use this adventure
            The adventure is a self-contained dungeon crawl with fourteen keyed rooms, three traps, two \
            optional side vaults and a final confrontation. Read-aloud text is set in italics. Monster \
            statistics are given at the end of each room entry for a medieval fantasy role-playing game.
            """,
            """
            Area 1: The Collapsed Nave
            Rubble blocks the old nave. Four skeletons in rusted mail rise when anyone steps on the sigil in \
            the floor. A successful search reveals a hidden stair leading down to the ossuary.

            Area 4: The Ossuary
            Thousands of bones are stacked in the walls. A poison needle trap guards the lever that opens the \
            sarcophagus hall. Characters who disarm it find a potion of healing and a silver holy symbol.

            Area 9: The Ash Throne
            Haldric sits on a throne of fused cinders, flanked by two wights. The Ember Crown glows on his \
            brow. The necromancer Mirela Dross hides behind a pillar and casts fear on the party. Treasure: \
            the Ember Crown, 600 gold pieces and a +1 longsword. Defeating the Ash King lifts the curse \
            from Greywater and ends the adventure.
            """
        ]),
        expectation: PdfTagExpectation(
            conceptGroups: [
                ["adventure", "dungeon", "module", "scenario"],
                ["fantasy", "medieval"],
                ["undead", "crypt", "tomb", "skeleton", "necromancer", "curse"]
            ],
            minimumMatchedGroups: 2
        )
    )

    static let starlaneProtocol = PdfTagFixture(
        name: "Science fiction rulebook",
        outputLanguage: "English",
        source: .generated(pages: [
            """
            STARLANE PROTOCOL
            Core Rulebook - a tabletop role-playing game of smugglers, mercenaries and rogue AIs

            Chapter 1: Playing the Game
            In Starlane Protocol the players take the roles of a freighter crew working the lawless edge of \
            the Outer Colonies. One player is the Director and describes the galaxy; the others play crew \
            members. Whenever the outcome of an action is uncertain, roll percentile dice (d100) and try \
            to roll equal to or under your skill rating.

            Chapter 2: Creating a Crew Member
            Choose an origin (Spacer, Corporate, Colonist or Synthetic), distribute points between the \
            attributes Reflex, Intellect, Presence and Grit, and pick three skills such as Piloting, \
            Hacking or Firearms. Characters may install cyberware at the cost of Humanity.
            """,
            """
            Chapter 5: Starship Combat
            Ship combat is played in rounds. Each round the pilot, gunner and engineer take one action: \
            evade, fire weapons or reroute power. Shields absorb damage first, then hull points. A ship \
            reduced to zero hull is adrift and its reactor may breach.

            Chapter 7: The Director's Toolkit
            Advice for running sessions, a table for generating alien planets, rules for faction reputation \
            and a bestiary of void predators, mercenary androids and hostile corporate security drones. \
            Appendix: character sheet, ship sheet and a quick-reference page for all d100 modifiers.
            """
        ]),
        expectation: PdfTagExpectation(
            conceptGroups: [
                ["rulebook", "rules", "core rules", "system", "game system"],
                ["sci-fi", "science fiction", "space", "starship", "futuristic"],
                ["d100", "percentile", "dice", "skill", "combat"]
            ],
            minimumMatchedGroups: 2
        )
    )

    static let whispersInBlackmoorFen = PdfTagFixture(
        name: "Gothic horror investigation",
        outputLanguage: "English",
        source: .generated(pages: [
            """
            WHISPERS IN BLACKMOOR FEN
            A gothic horror investigation scenario for three to five investigators, set in 1893

            Background
            The village of Blackmoor Fen has lost eleven children in one winter. The constable calls it \
            wolves; the vicar will not leave his church. The investigators arrive by the evening train \
            to examine the disappearances for a London newspaper. What they uncover is an ancient cult \
            that feeds a sleeping thing beneath the peat bog.

            Running the horror
            Each investigator has a Sanity score. Witnessing the unnatural forces a Sanity check; failure \
            causes fear, nightmares and eventually madness. Clues are found by questioning villagers, \
            searching the vicarage and reading the diary of Doctor Ambrose Pell.
            """,
            """
            The Investigation
            Clue 1: muddy handprints on the inside of the vicarage windows. Clue 2: a hymn book whose \
            pages are filled with a language no scholar can read. Clue 3: the church bells ring at night \
            without a ringer. Each clue lowers the cult's hold on the village and raises the dread.

            The Finale
            In the crypt under the bog chapel the investigators face the cult's high priest and the \
            thing he serves. They can banish it with the ritual from the diary, flee, or gain forbidden \
            power at the price of their sanity. Several endings are provided.
            """
        ]),
        expectation: PdfTagExpectation(
            conceptGroups: [
                ["horror", "gothic", "cosmic", "cthulhu", "occult", "cult"],
                ["investigation", "mystery", "detective", "investigator"],
                ["sanity", "madness", "fear", "victorian", "1890s"]
            ],
            minimumMatchedGroups: 2
        )
    )

    /// Checks that the output language is respected for a non-English source and request.
    static let derFluchVonRabenstein = PdfTagFixture(
        name: "German fantasy adventure",
        outputLanguage: "German",
        source: .generated(pages: [
            """
            DER FLUCH VON RABENSTEIN
            Ein Fantasy-Abenteuer für drei bis fünf Helden der Stufen 2 bis 4

            Einleitung
            Die Burg Rabenstein thront seit Jahrhunderten über dem Dorf Eschenau. Seit dem Tod der alten \
            Gräfin geht dort ein Geist um, und die Bauern verlieren Vieh und Kinder an die Nacht. Der \
            Bürgermeister bittet die Helden, die Burg zu betreten, das Geheimnis der Gräfin zu lüften und \
            den Fluch zu brechen, bevor der Winter beginnt.

            Hinweise für den Spielleiter
            Das Abenteuer besteht aus zwölf Räumen, zwei Fallen und einem Rätsel. Die Werte aller Gegner \
            sind für ein klassisches Mittelalter-Rollenspiel angegeben.
            """,
            """
            Die Burg
            Im Torhaus lauern zwei Skelettwachen. Im Rittersaal erscheint der Geist der Gräfin und stellt \
            ein Rätsel; wer es löst, erhält den Schlüssel zum Verlies. Im Verlies wartet ein Vampir, der \
            die Gräfin einst verriet. Schatz: ein silberner Dolch, 300 Goldstücke und ein Zaubertrank.

            Das Ende
            Zerstören die Helden das Medaillon der Gräfin, ist der Fluch gebrochen und das Dorf Eschenau \
            wieder sicher.
            """
        ]),
        expectation: PdfTagExpectation(
            conceptGroups: [
                ["abenteuer", "szenario", "modul"],
                ["fantasy", "mittelalter"],
                ["fluch", "burg", "geist", "vampir", "untot", "spuk"]
            ],
            minimumMatchedGroups: 2,
            forbiddenTerms: ["adventure", "curse", "castle", "ghost", "dungeon"]
        )
    )

    // MARK: Real-world failure patterns (PDF tag eval 2026-11, Docu/PDF_TAG_EVAL_STATE.md)

    /// A character sheet: field labels, number grids and only a short biography. Real sheets were
    /// tagged "Abenteuer" or "Regelwerk" instead of a character sheet.
    static let charakterbogenBrannaEisenfaust = PdfTagFixture(
        name: "German character sheet",
        outputLanguage: "German",
        source: .generated(pages: [
            """
            CHARAKTERBOGEN
            Name: Branna Eisenfaust      Gespielt von: ____________
            Volk: Zwergin      Klasse: Kriegerin      Stufe: 3
            Alter: 87      Größe: 1,32 m      Heimat: Feuerklamm
            STÄRKE 16   GESCHICK 11   KONSTITUTION 15   VERSTAND 10   WEISHEIT 12   CHARISMA 8
            Lebenspunkte
            01 02 03 04 05 06 07 08 09 10 11 12 13 14 15 16 17 18 19 20
            21 22 23 24 25 26 27 28 29 30 31 32 33 34 35 36 37 38 39 40
            Ausdauer
            01 02 03 04 05 06 07 08 09 10 11 12 13 14 15 16 17 18 19 20
            Fertigkeiten: Athletik (+5), Einschüchtern (+1), Handwerk Schmied (+4), Wahrnehmung (+3)
            Waffe Angriff Schaden Reichweite
            Streitaxt +5 1W10+3 Nahkampf
            Wurfhammer +3 1W6+3 6 m
            Rüstung: Kettenhemd, Schild (RK 18)
            Bewegung 7 m   Initiative +0   Rettungswürfe: Stärke, Konstitution
            """,
            """
            HINTERGRUND
            Branna wuchs in der Schmiede ihres Vaters in Feuerklamm auf, bis ein Drache die \
            Zwergenstadt niederbrannte. Seitdem zieht sie mit der Streitaxt ihres Clans durch die \
            Lande und sucht den roten Wyrm, der ihre Familie tötete. Sie misstraut Elfen, schuldet \
            einem Händler aus Hafenstein noch 40 Goldstücke und spricht Zwergisch und die \
            Handelssprache.
            Ausrüstung: Rucksack, Seil (15 m), Schmiedehammer, 3 Fackeln, Proviant für 5 Tage, \
            Heiltrank, Amulett des Clans Eisenfaust
            Notizen: Persönlichkeitsmerkmal: stur und loyal. Ideal: Ehre. Bindung: der Clan. \
            Makel: Sie hält nie den Mund, wenn jemand Zwerge beleidigt.
            Erfahrungspunkte: 900 / 2700
            """
        ]),
        expectation: PdfTagExpectation(
            conceptGroups: [
                ["charakterbogen", "charakter", "bogen", "heldenbogen", "spielfigur"],
                ["zwerg", "kriegerin", "krieger", "eisenfaust"],
                ["fantasy", "drache", "feuerklamm"]
            ],
            minimumMatchedGroups: 2,
            forbiddenTerms: ["character sheet", "dwarf"]
        )
    )

    /// An inn with a menu. A real inn description was tagged "Erlebnis" and lost either the inn
    /// or the food concept.
    static let theGildedLadle = PdfTagFixture(
        name: "Gourmet inn description",
        outputLanguage: "English",
        source: .generated(pages: [
            """
            THE GILDED LADLE
            A gourmet inn for any harbor town, with menu, staff and rumors

            The Gilded Ladle stands at the end of Salt Street in the harbor town of Marrowby. Its \
            owner, the halfling chef Pell Thistlewick, cooks for nobles, smugglers and adventurers \
            alike, and every guest who finishes the tasting menu receives a small gilded spoon. The \
            inn has six rooms upstairs (5 silver pieces per night) and a common room with a fire \
            pit where a whole boar turns on the spit every evening.

            Staff
            Pell Thistlewick, chef and owner, knows every rumor of the docks. Ama Drel, a retired \
            sailor, keeps the bar and the peace. Two kitchen boys run errands for a copper piece.
            """,
            """
            The Menu (served after sunset)
            1. Smoked eel on rye bread with pickled onions - 3 sp
            2. Kraken ink soup with saffron - 5 sp
            3. Roast boar with honey glaze and root vegetables - 8 sp
            4. Griffon egg omelet (only on market days) - 2 gp
            5. Plum pie with clotted cream - 2 sp
            Drinks: dark harbor ale, spiced wine, and a green liqueur that grants darkvision for \
            one hour (and a headache for one day).

            Rumors at the bar
            - A noble paid Pell to poison a rival's dish; Pell refused and now fears for his life.
            - The cellar connects to the old smuggler tunnels below Marrowby.
            - Pell needs fresh griffon eggs and pays adventurers well to fetch them from the cliffs.
            """
        ]),
        expectation: PdfTagExpectation(
            conceptGroups: [
                ["inn", "tavern", "restaurant", "eatery"],
                ["food", "menu", "dish", "meal", "cuisine", "feast", "culinary", "gourmet", "cook"]
            ]
        )
    )

    /// A rulebook whose first pages are imprint and license text. Real books spent most of the
    /// analyzed text on credits, so the model never saw the game.
    static let sternenstaubGrundregelwerk = PdfTagFixture(
        name: "German rulebook after imprint pages",
        outputLanguage: "German",
        source: .generated(pages: [
            """
            IMPRESSUM
            Autor: Jana Feldkamp
            Herausgeber: Tobias Reinhold
            Redaktion: Jana Feldkamp, Murat Yilmaz, Clara Vogt
            Lektorat: Henrik Sauer, Paula Brandt
            Covermotiv: Lena Ostrowski
            Innenillustrationen: Lena Ostrowski, David Kern, Ines Hartmann
            Satz und Layout: Murat Yilmaz
            Spieletests und Betatest: \(sternenstaubPlaytesters)
            Besonderer Dank geht an die Forumgemeinde und an alle, die auf Conventions mitgespielt haben.
            Copyright © 2026 by Jana Feldkamp und Reinhold Spieleverlag. Alle Rechte vorbehalten. \
            Nachdruck, auch auszugsweise, oder Verarbeitung und Verbreitung des Werkes in jedweder \
            Form, insbesondere zu Zwecken der Vervielfältigung auf elektronischem, photomechanischem \
            oder ähnlichem Wege nur mit schriftlicher Genehmigung des Verlages.
            ISBN 978-3-00-000000-0
            """,
            """
            DIE LIZENZ
            Die Texte und Regelmechaniken dieses Buches - nicht aber die Grafiken, das Covermotiv, \
            die Illustrationen und Logos - stehen unter folgender Creative Common Lizenz: \
            Namensnennung - Keine kommerzielle Nutzung - Weitergabe unter gleichen Bedingungen 4.0 \
            International (creativecommons.org/licenses/by-nc-sa/4.0). Du darfst das Material in \
            jedwedem Format oder Medium vervielfältigen und weiterverbreiten sowie remixen, \
            verändern und darauf aufbauen, solange du angemessene Urheber- und Rechteangaben \
            machst, einen Link zur Lizenz beifügst und angibst, ob Änderungen vorgenommen wurden. \
            Du darfst das Material nicht für kommerzielle Zwecke nutzen. Wenn du das Material \
            remixt, veränderst oder anderweitig direkt darauf aufbaust, darfst du deine Beiträge nur \
            unter derselben Lizenz wie das Original verbreiten. Du darfst keine zusätzlichen \
            Klauseln oder technischen Verfahren einsetzen, die anderen rechtlich irgendetwas \
            untersagen, was die Lizenz erlaubt. Alle Rechte vorbehalten, soweit sie nicht durch \
            diese Lizenz eingeräumt werden. Copyright © 2026 by Jana Feldkamp.
            """,
            """
            STERNENSTAUB - GRUNDREGELWERK
            Kapitel 1: Willkommen an Bord
            Sternenstaub ist ein Rollenspiel über die Crew eines alten Frachtraumschiffs, die \
            zwischen den Kolonien des Orionbundes Fracht, Passagiere und Geheimnisse transportiert. \
            Eine Person übernimmt die Rolle der Spielleitung, alle anderen spielen Crewmitglieder: \
            Pilotinnen, Mechaniker, Ärztinnen, Händler oder ehemalige Soldaten der Flotte.

            Kapitel 2: Die Probe
            Für jede unsichere Handlung würfelst du zwei zehnseitige Würfel (2W10) und addierst \
            deinen Fertigkeitswert. Erreichst du 15 oder mehr, gelingt die Handlung. Bei einem \
            Pasch passiert etwas Unerwartetes: ein Triebwerk fällt aus, ein Funkspruch kommt herein.

            Kapitel 3: Raumschiffe
            Jedes Schiff hat Werte für Antrieb, Schilde, Laderaum und Hülle. Im Raumkampf handeln \
            Pilot, Schütze und Technik nacheinander; Schilde fangen Treffer ab, danach sinkt die Hülle.
            """
        ]),
        expectation: PdfTagExpectation(
            conceptGroups: [
                ["regelwerk", "regeln", "grundregel", "regelbuch"],
                ["science-fiction", "science fiction", "sci-fi", "weltraum", "raumschiff", "raumfahrt", "space"],
                ["frachter", "orionbund", "crew", "raumkampf"]
            ],
            minimumMatchedGroups: 2,
            forbiddenTerms: ["rulebook", "spaceship"]
        )
    )

    /// Many playtester names, so the imprint page is as long as a real one.
    private static let sternenstaubPlaytesters: String = {
        let firstNames = ["Anna", "Ben", "Carla", "Dennis", "Eva", "Felix", "Greta", "Hannes", "Ida", "Jonas"]
        let lastNames = ["Albers", "Böhm", "Claassen", "Dietrich", "Engel", "Fuchs", "Groß", "Haas"]
        return lastNames.flatMap { last in firstNames.map { "\($0) \(last)" } }.joined(separator: ", ")
    }()

    /// A one-word title. The real adventure "Wurzelnest" got the tag "Wurzelnest" in every run.
    static let kraehenfels = PdfTagFixture(
        name: "German adventure with a one-word title",
        outputLanguage: "German",
        source: .generated(pages: [
            """
            KRÄHENFELS
            Ein kurzes Abenteuer für vier Helden der Stufen 1 bis 3

            Einleitung
            Auf dem Krähenfels über dem Dorf Mooshain steht ein verlassener Wachturm. Seit drei \
            Nächten sehen die Bauern dort Feuer, und aus den Ställen verschwinden Schafe. Der \
            Dorfschulze bittet die Helden nachzusehen. Im Turm hat sich eine Goblinbande unter ihrem \
            Häuptling Grizzak eingenistet, die einen verletzten Greifen gefangen hält und ihn an \
            einen Händler verkaufen will.

            Der Aufstieg
            Ein schmaler Pfad führt den Fels hinauf. Zwei Goblinwachen werfen Steine auf alle, die \
            sich nähern, und läuten eine rostige Glocke, sobald sie Fremde sehen.
            """,
            """
            Der Wachturm
            Erdgeschoss: Die Goblins schlafen auf Stroh zwischen gestohlenen Säcken und Fässern. \
            Erster Stock: In einem Käfig liegt der Greif; wer ihn befreit und heilt, gewinnt einen \
            treuen Verbündeten. Turmspitze: Häuptling Grizzak und sein Wolf verteidigen die Beute, \
            darunter 120 Silberstücke und eine Karte zu einem alten Grabhügel.

            Ausklang
            Vertreiben die Helden die Goblins, schenkt ihnen das Dorf Mooshain ein Pferd. Die Karte \
            zum Grabhügel führt zum nächsten Abenteuer.
            """
        ]),
        expectation: PdfTagExpectation(
            conceptGroups: [
                ["abenteuer", "szenario", "kurzabenteuer"],
                ["goblin", "greif", "wachturm", "turm", "mooshain"]
            ],
            forbiddenTerms: ["adventure", "tower"]
        )
    )
}

// MARK: - Bundled PDFs

extension PdfTagFixture {
    /// Real PDFs from the `TestPdfs` folder of `RPGResourcesDebug`, so they are in the test bundle
    /// on CI too. Expectations are written from what the analyzer actually reads: roughly the first
    /// 7,000 characters. A PDF in the folder without an entry here is not evaluated; an entry
    /// without a PDF fails `PdfTagEvaluatorTests.bundledPdfsArePresent`.
    static let bundled: [PdfTagFixture] = bundledExpectations.compactMap { entry in
        guard let url = bundledPdfUrl(named: entry.file) else {
            return nil
        }
        return PdfTagFixture(
            name: entry.file,
            outputLanguage: entry.outputLanguage,
            source: .file(url),
            expectation: entry.expectation
        )
    }

    struct BundledExpectation {
        let file: String
        let outputLanguage: String
        let expectation: PdfTagExpectation
    }

    static let bundledExpectations: [BundledExpectation] = [
        BundledExpectation(
            file: "Angriff auf das Wurzelnest.pdf",
            outputLanguage: "German",
            expectation: PdfTagExpectation(
                conceptGroups: [
                    ["abenteuer", "dungeon", "szenario"],
                    ["ratte", "ratten", "kult", "knochen"]
                ],
                forbiddenTerms: ["adventure", "rats"]
            )
        ),
        BundledExpectation(
            file: "Botho Phillip zu Eulenburg.pdf",
            outputLanguage: "German",
            expectation: PdfTagExpectation(
                conceptGroups: [
                    ["cthulhu", "lovecraft", "horror"],
                    ["charakterbogen", "charakter", "spielerbogen", "bogen"]
                ],
                forbiddenTerms: ["character sheet"]
            )
        ),
        BundledExpectation(
            file: "Brigands of Lyrkenfenn - D2G1.pdf",
            outputLanguage: "English",
            expectation: PdfTagExpectation(
                conceptGroups: [
                    ["adventure", "dungeon", "scenario"],
                    ["brigand", "bandit", "outlaw"],
                    ["tower", "ruin", "marsh", "swamp"]
                ],
                minimumMatchedGroups: 2
            )
        ),
        BundledExpectation(
            file: "Caera Krautwerk.pdf",
            outputLanguage: "German",
            expectation: PdfTagExpectation(
                conceptGroups: [
                    ["kräuter", "kraut", "pflanzen", "alchemie"],
                    ["gift", "heil", "trank", "wirkung"]
                ],
                forbiddenTerms: ["herbs"]
            )
        ),
        BundledExpectation(
            file: "Der Rostige Schüssel.pdf",
            outputLanguage: "German",
            expectation: PdfTagExpectation(
                conceptGroups: [
                    ["postapokalyp", "apokalyp", "endzeit", "gammaslayers", "strahl"],
                    ["abenteuer", "szenario", "vorschau"],
                    ["rasthof", "gasthaus", "schlüssel"]
                ],
                minimumMatchedGroups: 2,
                forbiddenTerms: ["adventure", "post-apocalyptic"]
            )
        ),
        BundledExpectation(
            file: "Die Räuber von Lyrkenfenn.pdf",
            outputLanguage: "German",
            expectation: PdfTagExpectation(
                conceptGroups: [
                    ["abenteuer", "dungeon", "szenario"],
                    ["räuber", "bande", "banditen"],
                    ["turm", "ruine", "sumpf"]
                ],
                minimumMatchedGroups: 2,
                forbiddenTerms: ["adventure", "brigand"]
            )
        ),
        BundledExpectation(
            file: "Gammaslayers.pdf",
            outputLanguage: "German",
            expectation: PdfTagExpectation(
                conceptGroups: [
                    ["rollenspiel", "regelwerk", "regeln", "grundregel"],
                    ["gammaslayers", "postapokalyp", "apokalyp", "science", "mutant", "endzeit"]
                ],
                minimumMatchedGroups: 1
            )
        ),
        BundledExpectation(
            file: "Regeln von Caera.pdf",
            outputLanguage: "German",
            expectation: PdfTagExpectation(
                conceptGroups: [
                    ["regel", "regelwerk", "regeln", "spielregeln"],
                    ["caera", "dungeonslayers", "fantasy"]
                ],
                minimumMatchedGroups: 1
            )
        ),
        BundledExpectation(
            file: "Sturmelfen.pdf",
            outputLanguage: "German",
            expectation: PdfTagExpectation(
                conceptGroups: [
                    ["elf", "elfen", "volk", "coladri"],
                    ["sturm", "hefrach", "insel", "valen coladris"]
                ],
                forbiddenTerms: ["elves", "storm"]
            )
        ),
        BundledExpectation(
            file: "Valen Coladris.pdf",
            outputLanguage: "German",
            expectation: PdfTagExpectation(
                conceptGroups: [
                    ["stadt", "viertel", "hafen"],
                    ["valen coladris", "coladri", "sturmelfen", "insel"]
                ],
                forbiddenTerms: ["city", "island"]
            )
        ),
        BundledExpectation(
            file: "Zum blauen Wunder - Feinschmecker Gasthaus.pdf",
            outputLanguage: "German",
            expectation: PdfTagExpectation(
                conceptGroups: [
                    ["gasthaus", "gaststätte", "wirtshaus", "taverne", "restaurant", "feinschmecker"],
                    ["essen", "menü", "speise", "küche", "kulinar", "gastronom", "köstlich", "gericht"]
                ],
                forbiddenTerms: ["inn", "restaurant menu"]
            )
        )
    ]

    /// Finds a bundled PDF by file name. Names are compared in composed Unicode form because the
    /// bundle can store "Schüssel" decomposed.
    static func bundledPdfUrl(named file: String) -> URL? {
        let wanted = file.precomposedStringWithCanonicalMapping
        return ResourcesDebug.testPdfUrls.first {
            $0.lastPathComponent.precomposedStringWithCanonicalMapping == wanted
        }
    }
}

#endif
