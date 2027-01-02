// @copyright André Trettin

import Foundation
import Testing

@testable import GeneratorRPG

@Suite("Adventure PDF text kinds")
struct AdventureTextClassifierTests {
    private func text(_ sections: [(String, [String])]) -> AdventureText {
        AdventureText(
            sections: sections.enumerated().map { index, section in
                AdventureTextSection(title: section.0, content: section.1.joined(separator: "\n\n"), firstPage: index + 1, lastPage: index + 1)
            },
            report: AdventureTextReport(pages: [], issues: [], language: nil, languageConfidence: 0, removedRunningLines: [], continuedParagraphs: 0, pictureTitleCount: 0)
        )
    }

    private let story = "Die SC betreten den Turm über eine steinerne Treppe und finden einen Empfangsraum."

    // MARK: - Stat blocks

    /// The stat block of "Luftelementardiener" as the reader gives it: a label here, its value there.
    private let fragments = [
        "5", "2", "2", "AGI: 5", "BE:", "GE:", "GEI:", "2", "VE: AU:",
        "Bewaffnung Luftstoß (WB+12-1/2m)", "Panzerung Keine feste Gestalt (PA+8)",
        "Anfällig: Erhält doppelten Schaden durch Erd-, Fels und Steinangriffe.", "GH:", "GK:"
    ]

    @Test("A stat block cut into labels and values is one character, named by its section")
    func fragmentedStatBlock() {
        let result = text([("ZWEITE ETAGE", [story]), ("LUFTELEMENTARDIENER", fragments)]).classified()

        let characters = result.segments(of: .character)
        #expect(characters.count == 1)
        #expect(characters.first?.name == "LUFTELEMENTARDIENER")
        #expect(characters.first?.text.contains("Anfällig: Erhält doppelten Schaden") == true)
    }

    @Test("Each paragraph of each section knows its segment, so a part of a section can be told from the rest")
    func paragraphSegments() throws {
        let input = text([("ZWEITE ETAGE", [story]), ("LUFTELEMENTARDIENER", fragments)])
        let result = input.classified()

        #expect(result.paragraphSegments.count == input.sections.count)
        for (index, section) in input.sections.enumerated() {
            #expect(result.paragraphSegments[index].count == section.paragraphs.count)
            let paragraphs = result.paragraphs(ofSection: index, in: input)
            #expect(paragraphs.map(\.text) == section.paragraphs)
            // The paragraph is part of the text of its segment.
            for paragraph in paragraphs {
                #expect(result.segments[paragraph.segmentIndex].text.contains(paragraph.text))
            }
        }
        let character = try #require(result.segments.firstIndex { $0.kind == .character })
        #expect(result.paragraphSegments[0].allSatisfy { $0 != character })
        #expect(result.paragraphSegments[1].allSatisfy { $0 == character })
        // Text that is not the text the classification was made from has no paragraphs.
        #expect(result.paragraphs(ofSection: 5, in: input).isEmpty)
    }

    @Test("A stat block that starts in the section before the name of the creature is one character")
    func statBlockAcrossSections() {
        let result = text([
            ("ZWEITE ETAGE", [story, "KÖR:", "ST:", "HÄ:"]),
            ("LUFTELEMENTARDIENER", fragments)
        ]).classified()

        let characters = result.segments(of: .character)
        #expect(characters.count == 1)
        #expect(characters.first?.sectionRange == 0...1)
        #expect(characters.first?.name == "LUFTELEMENTARDIENER")
        #expect(characters.first?.text.hasPrefix("KÖR:") == true)
        // The text before the labels stays what its section is: the key of a level.
        #expect(result.segments.first?.kind == .map)
    }

    @Test("A stat block inside a room is a character without a name, the room stays")
    func statBlockInRoom() {
        let block = ["KÖR: 5", "AGI: 4", "GEI: 2", "Bewaffnung Panzerung", "Keule (WB+2) Lederhaut (PA+1)", "Beute: Trophäe (BW 2A: W20+10)"]
        let result = text([("1. DIE HÖHLE", [story, story] + block + [story])]).classified()

        #expect(result.segments(of: .character).count == 1)
        #expect(result.segments(of: .character).first?.name == nil)
        #expect(result.segments.map(\.kind).first == .adventure)
    }

    @Test("A label in the middle of a sentence is no stat line")
    func inlineLabel() {
        #expect(!AdventureStatBlockRules.isStatLine("Die verstärkte Tür zum Keller ist verschlossen (SW: 8) und kann mit einem Schlüssel geöffnet werden."))
        #expect(!AdventureStatBlockRules.isStatLine("Knochenhelm (PA: +1 ohne INI-Malus). Magieanwender erhalten eine ähnliche Kopfbedeckung."))
        #expect(AdventureStatBlockRules.isStatLine("KÖR: 5"))
        #expect(AdventureStatBlockRules.isStatLine("5 GEI:"))
        #expect(AdventureStatBlockRules.isStatLine("Bewaffnung Luftstoß (WB+12-1/2m)"))
        #expect(AdventureStatBlockRules.isStatLine("2 2 2"))
        #expect(!AdventureStatBlockRules.isStatLine("Anfällig: Erhält doppelten Schaden durch Erd-, Fels und Steinangriffe."))
    }

    @Test("A stat block goes on in the untitled section after a page break, and the section before it is not part of it")
    func statBlockContinues() {
        let result = text([
            ("BELOHNUNG", ["Außerdem erhalten die SC einen Knochenhelm (PA: +1 ohne INI-Malus), wenn sie den Kampf gewinnen."]),
            ("LEBENDE WURZEL", ["KÖR: 9 AGI: 8 GEI: 0", "ST: 4 BE: 2 VE: 0", "HÄ: 2 GE: 0 AU: 0"]),
            ("", ["Bewaffnung Panzerung", "Wurzel (WB+2)", "GH: 5 GK: gr EP: 98", "Erfahrungspunkte: Pro Raum 1 EP"])
        ]).classified()

        let characters = result.segments(of: .character)
        #expect(characters.count == 1)
        #expect(characters.first?.name == "LEBENDE WURZEL")
        #expect(characters.first?.sectionRange == 1...2)
        #expect(characters.first?.text.hasPrefix("KÖR: 9") == true)
    }

    /// The stat block "Sternenirrlicht" of the Magierturm: the numbers, abilities that no label starts, and the line of the closing
    /// values; the box "Erfahrungspunkte" stands next to it, in the same section.
    private let irrlicht = [
        "KÖR: 4 AGI: 6 GEI: 8", "ST: 0 BE: 2 VE: 2", "HA: 2 GE: 3 AU: 0", "Bewaffnung Panzerung Keine feste Gestalt (PA+8)",
        "Angst II: Kann einmal pro Kampf auf Sicht aktionsfrei Angst erzeugen und der Kampf beginnt mit einem Schrecken.",
        "Zauber: Kettenblitz (+3), Schock (+1) GH: 19 GK: no EP: 582",
        "Erfahrungspunkte:", "Pro Kampf EP/SC Turmsteiger – Turm von oben betreten 10 EP Pro Stockwerk je 10 EP"
    ]

    @Test("A stat block ends with its line of closing values: the box after it is no part of the character")
    func statBlockEndsAtItsLastLine() {
        let result = text([("STERNENIRRLICHT", irrlicht)]).classified()

        let characters = result.segments(of: .character)
        #expect(characters.count == 1)
        #expect(characters.first?.text.hasSuffix("GH: 19 GK: no EP: 582") == true)
        #expect(!(characters.first?.text.contains("Erfahrungspunkte") ?? true))
        let rest = result.segments(of: .adventure).map(\.text).joined(separator: "\n")
        #expect(rest.contains("Erfahrungspunkte:") && rest.contains("Pro Kampf EP/SC"))
    }

    /// The Gargyl of the rule book: the abilities between the numbers and the closing line are cut into paragraphs that no
    /// label starts ("Geistesimmun:" and its text in the next one).
    private let gargyl = [
        "KÖR: 7 AGI: 7 GEI: 1", "ST: 2 BE: 1 VE: 0 HÄ: 2 GE: 2 AU: 1",
        "10 13 8 4,5 11 Bewaffnung Panzerung Steinklaue (WB+2) Steinwesen (PA+4) Anfällig: Erhält doppelten Schaden durch Blitz-, Sturm- und Windangriffe.",
        "Dunkelsicht: Kann selbst in völliger Dunkelheit noch sehen.",
        "Geistesimmun:", "Effekte (Bezauberungen, Einschläferung, Hypnose usw.) und Zauber, die mit gekennzeichnet sind.",
        "Sturzangriff:", "noch ein Angriff mit Schlagen + KÖR erfolgen, während der Bewegung, also nicht nur davor oder danach.",
        "Beute: Trophäe (BW 1A:8)", "GH: 6 GK: kl EP: 91"
    ]

    @Test("The abilities between the numbers and the closing line are part of the stat block")
    func abilitiesBeforeClosingLine() {
        let result = text([("FLIEGENDES SCHWERT", ["Ein Schwert fliegt durch den Raum und greift an."]), ("GARGYL", gargyl)]).classified()

        let characters = result.segments(of: .character)
        #expect(characters.count == 1)
        #expect(characters.first?.name == "GARGYL")
        #expect(characters.first?.text.hasSuffix("GH: 6 GK: kl EP: 91") == true)
        #expect(characters.first?.text.contains("Sturzangriff") == true)
    }

    @Test("Abilities after the line of closing values stay with the stat block")
    func abilitiesAfterClosingLine() {
        let block = ["KÖR: 5 AGI: 4 GEI: 2 ST: 1", "BE: 2 VE: 1 HÄ: 1 GE: 0", "GH: 5 GK: kl EP: 40", "Dunkelsicht: Kann selbst im Dunkeln sehen und jagen."]
        let characters = text([("KOBOLD", block)]).classified().segments(of: .character)

        #expect(characters.count == 1)
        #expect(characters.first?.text.contains("Dunkelsicht") == true)
    }

    @Test("The text of a level that goes on after a stat block between its columns is a paragraph of the level")
    func levelTextAfterStatBlock() throws {
        let level = ("VIERTER STOCK - LABORATORIUM", ["Dieser Raum beherbergt ein Labor mit diversen Apparaturen und Phiolen."])
        let creature = ("BÜCHERSCHWARM", Array(irrlicht.prefix(6)) + ["2 Kristallgolems (DS4 S. 114) sind unter zwei Bodenplatten verborgen und greifen die SC an."])
        let result = text([level, creature, ("FÜNFTER STOCK - OBSERVATORIUM", [story])]).classified()

        let group = try #require(result.maps.first)
        let extra = try #require(group.extra.first)
        #expect(group.extra.count == 1)
        #expect(extra.text.hasPrefix("2 Kristallgolems"))
        #expect(extra.sectionIndex == 1)
        #expect(result.segments(of: .character).first?.text.contains("Kristallgolems") == false)
        #expect(result.segments[extra.segmentIndex].kind == .map)
    }

    @Test("A box with a label after the stat block is not the text of the level before it")
    func boxAfterStatBlockIsNoLevelText() {
        let level = ("FÜNFTER STOCK - OBSERVATORIUM", [story])
        let result = text([level, ("STERNENIRRLICHT", irrlicht)]).classified()

        #expect(result.maps.first?.extra.isEmpty == true)
    }

    @Test("Values of a stat block that were read as a heading do not cut it, and do not name it")
    func numericHeading() {
        let result = text([
            ("Kapitän Braniu", ["KÖR: 7 AGI: 7 GEI: 6", "ST: 9 BE: 9 VE: 2", "HÄ: 3 GE: 1 AU: 2"]),
            ("15 18", ["Talente: Ausweichen II, Magieresistent II", "GH: 3", "GK: no", "EP: 120"])
        ]).classified()

        let characters = result.segments(of: .character)
        #expect(characters.count == 1)
        #expect(characters.first?.name == "Kapitän Braniu")
        #expect(characters.first?.sectionRange == 0...1)
    }

    @Test("A section with no name after a creature is the rest of its entry")
    func unnamedSectionContinues() {
        let result = text([
            ("Goblin-Späher", ["KÖR: 7 AGI: 5 GEI: 3", "ST: 3 BE: 1 VE: 1", "HÄ: 2 GE: 1 AU: 0", "Gewandt: Wenn er flieht, trifft ihn kein Angriff der Gelegenheit."]),
            ("12 19", ["Talente: Ausweichen I, Einstecker I", "GH: 3", "GK: no", "EP: 40"]),
            ("DAS ENDE", [story])
        ]).classified()

        #expect(result.segments(of: .character).count == 1)
        #expect(result.segments.map(\.kind) == [.character, .adventure])
        #expect(result.segments.first?.text.hasSuffix("EP: 40") == true)
    }

    @Test("The headings of a contents list that were joined are no name")
    func joinedHeadingsNoName() {
        let title = "Piratentabelle Glossar Neue Zauber Gegner und Monster Ende des Abenteuers Die Piratenfestung"
        let result = text([(title, ["KÖR: 5 AGI: 7 GEI: 8", "ST: 0 BE: 0 VE: 8", "HÄ: 2 GE: 4 AU: 7"])]).classified()

        #expect(result.segments(of: .character).count == 1)
        #expect(result.segments(of: .character).first?.name == nil)
    }

    @Test("A line of experience points is no stat block")
    func experiencePoints() {
        let result = text([("DAS ENDE", [story, "EP: Pro Kampf (besiegte EP/SC)EP; Alle vier Kerzen entzünden 50EP; Geheimgang finden 20EP"])]).classified()

        #expect(result.segments(of: .character).isEmpty)
    }

    // MARK: - Tables

    @Test("Ranges of a die in one paragraph are a table")
    func ranges() {
        let result = text([("DER BRUNNEN", [story, "1-12: gut (Brunnen o.ä.). 13-20: schlecht (Skorpione etc.)"])]).classified()

        #expect(result.segments(of: .table).count == 1)
        #expect(result.segments(of: .table).first?.text.hasPrefix("1-12") == true)
    }

    @Test("Paragraphs that each start with a range are a table")
    func rangeRows() {
        let result = text([("ZUFALLSBEGEGNUNGEN", [story, "1-4: Er ist erschöpft und durstig.", "5-9: Er ist bewusstlos.", "10-14: Sein Kamel hat einen gebrochenen Huf."])]).classified()

        #expect(result.segments(of: .table).count == 1)
        #expect(result.segments(of: .table).first?.text.contains("10-14") == true)
    }

    @Test("A list of names with running numbers inside one paragraph is a table")
    func indexRun() {
        let names = "1 Abbas Fuluj Kalil Rami 2 Abdullah Faris Kamil Raschid 3 Abu Fath Karim Rayhan 4 Ahmed Funsani Kemal Rufatil 5 Amir Hadschi Khalid Saad"
        let result = text([("NAMEN", [names])]).classified()

        #expect(result.segments(of: .table).count == 1)
    }

    @Test("Numbered steps with a full stop are no table, unless a die or a table is named")
    func numberedList() {
        let steps = ["1. Das Relief hat nur drei Steine im Kronreif.", "2. Das Relief mit den Skarabäen zeigt den Pharao.", "3. Der Sarkophag ist leer und still."]
        let list = text([("HINWEISE", steps)]).classified()
        let table = text([("HINWEISE", ["Würfle W6, um zu sehen, was die SC finden:"] + steps)]).classified()

        #expect(list.segments(of: .table).isEmpty)
        #expect(table.segments(of: .table).count == 1)
    }

    @Test("Years, pages and one range are no table")
    func noTable() {
        let result = text([("GESCHICHTE", ["In den Jahren 1200-1250: Krieg zwischen den Reichen, der erst endete, als die Drachen kamen.", "Siehe Seite 12-14 für mehr."])]).classified()

        #expect(result.segments(of: .table).isEmpty)
    }

    // MARK: - Maps

    @Test("Rooms whose numbering the columns split are one map, listed by number")
    func interleavedRooms() {
        let adventure = text(
            ["7. Kammer", "8. Garten", "9. Turm", "Die Höhlen", "1. Halle", "2. Gruft", "3. Rüstkammer", "4. Vorhalle", "10. Schatzkammer"]
                .map { ($0, ["Text"]) }
        )
        let groups = AdventureMapRules.groups(in: adventure.sections)
        #expect(groups.map(\.sectionIndices) == [[0, 1, 2, 4, 5, 6, 7, 8]])
        #expect(groups.first?.isInterleaved == true)
        let rooms = groups.first.map { AdventureMapReader.rooms(of: $0, in: adventure).rooms.map(\.name) }
        #expect(rooms == ["1. Halle", "2. Gruft", "3. Rüstkammer", "4. Vorhalle", "7. Kammer", "8. Garten", "9. Turm", "10. Schatzkammer"])
    }

    @Test("A first room read behind the others belongs to their map, a second numbering does not")
    func splitOffRoom() {
        let titles = ["2. Lager", "3. Aufzug", "4. Quartier", "1. Eingang"]
        #expect(AdventureMapRules.groups(in: text(titles.map { ($0, ["Text"]) }).sections).map(\.sectionIndices) == [[0, 1, 2, 3]])

        let twice = ["1. Halle", "2. Gruft", "3. Turm", "1. Tor", "2. Hof", "3. Saal"]
        #expect(AdventureMapRules.groups(in: text(twice.map { ($0, ["Text"]) }).sections).map(\.sectionIndices) == [[0, 1, 2], [3, 4, 5]])
    }

    @Test("A level label of the map read as a heading between two rooms does not split their key")
    func mapLabelAsHeading() {
        let adventure = text(["1. Eingang", "2. Brunnen", "3. Kammer", "Level 1", "4. Labor", "5. Bibliothek"].map { ($0, ["Text \($0)"]) })
        let groups = AdventureMapRules.groups(in: adventure.sections)
        #expect(groups.map(\.sectionIndices) == [[0, 1, 2, 3, 4, 5]])
        let rooms = groups.first.map { AdventureMapReader.rooms(of: $0, in: adventure).rooms }
        #expect(rooms?.map(\.name) == ["1. Eingang", "2. Brunnen", "3. Kammer", "4. Labor", "5. Bibliothek"])
        #expect(rooms?[2].content == "Text 3. Kammer\n\nText Level 1")
    }

    @Test("The scale and the arrows of a map are no rooms", arguments: ["1 Feld = 1 Meter", "9 runter zu Level 2"])
    func mapCaptions(title: String) {
        #expect(AdventureMapRules.role(of: title) != .room(prefix: "", number: 1))
        #expect(AdventureMapRules.role(of: title) != .room(prefix: "", number: 9))
    }

    @Test("A room's name may begin with a small word")
    func roomNamedInSmallLetters() {
        #expect(AdventureMapRules.role(of: "6 verwüstetes Gästezimmer") == .room(prefix: "", number: 6))
    }

    @Test("A sum of money among the rooms is no room")
    func moneyIsNoRoom() {
        let titles = ["9. Supply Room", "200 Gold", "10. Chamber", "11. Treasury"]
        let groups = AdventureMapRules.groups(in: text(titles.map { ($0, ["Text"]) }).sections)
        #expect(groups.map(\.sectionIndices) == [[0, 2, 3]])
    }

    @Test("Titles of levels and rooms are told apart")
    func roles() {
        #expect(AdventureMapRules.role(of: "ERDGESCHOSS") == .level)
        #expect(AdventureMapRules.role(of: "ERSTE ETAGE") == .level)
        #expect(AdventureMapRules.role(of: "5. STOCK") == .level)
        #expect(AdventureMapRules.role(of: "ZWEITER STOCK - MAGIERGEMÄCHER") == .level)
        #expect(AdventureMapRules.role(of: "HAUPTDECK") == .level)
        #expect(AdventureMapRules.role(of: "1. EINGANGSHALLE") == .room(prefix: "", number: 1))
        #expect(AdventureMapRules.role(of: "12 DIE SCHUPPEN DER DRACHEN") == .room(prefix: "", number: 12))
        #expect(AdventureMapRules.role(of: "A1 HAUPTHÖHLE") == .room(prefix: "A", number: 1))
        #expect(AdventureMapRules.role(of: "Raum 5") == .room(prefix: "raum", number: 5))
        #expect(AdventureMapRules.role(of: "9+10. DIE UNTERRICHTSRÄUME") == .room(prefix: "", number: 9))
        #expect(AdventureMapRules.role(of: "Durchgang zu Ebene 2") == .other)
        #expect(AdventureMapRules.role(of: "Treppe zum Keller") == .other)
        // The cover and the labels of a map read as a title are no level.
        #expect(AdventureMapRules.role(of: "VON SINTHOLOS – DER VERLASSENE MAGIERTURM – DUNGEON – SECHS STOCKWERKE FÜR UNERSCHROCKENE ABENTEURER") == .other)
        #expect(AdventureMapRules.role(of: "DAS WURZELNEST EBENE 1 – 4 5 – g – 3 – zu 7 zu 7 – 2 – a B 1") == .other)
        #expect(AdventureMapRules.role(of: "HINTERGRUND") == .other)
        #expect(AdventureMapRules.role(of: "13-14") == .other)
        #expect(AdventureMapRules.role(of: "DER ENDKAMPF") == .other)
    }

    @Test("Rooms in a row are the key of one map, the story around them is not")
    func roomsAreAMap() {
        let result = text([
            ("HINTERGRUND", [story]), ("1. EINGANG", [story]), ("2. KAMMER", [story]), ("3. GRUFT", [story]), ("DAS ENDE", [story])
        ]).classified()

        #expect(result.maps.count == 1)
        #expect(result.maps.first?.sectionIndices == [1, 2, 3])
        #expect(result.segments.map(\.kind) == [.adventure, .map, .map, .map, .adventure])
        #expect(result.segments(of: .map).allSatisfy { $0.mapIndex == 0 })
    }

    @Test("Two rooms are no map, and numbers that start again are the next map")
    func mapBoundaries() {
        let two = text([("1. EINGANG", [story]), ("2. KAMMER", [story])]).classified()
        let restart = text([
            ("1. EINGANG", [story]), ("2. KAMMER", [story]), ("3. GRUFT", [story]),
            ("1. KELLER", [story]), ("2. VERLIES", [story]), ("3. FOLTERKAMMER", [story])
        ]).classified()

        #expect(two.maps.isEmpty)
        #expect(restart.maps.count == 2)
    }

    @Test("A room number read twice (a misread) does not start a new map")
    func repeatedNumber() {
        let result = text([("5. WAFFENKAMMER", [story]), ("5. GEHEIMKAMMER", [story]), ("7. LAGER", [story]), ("8. ÜBUNGSRAUM", [story])]).classified()

        #expect(result.maps.count == 1)
        #expect(result.maps.first?.sectionIndices == [0, 1, 2, 3])
    }

    @Test("The rooms of one area go on after a section that is none of them")
    func areaContinues() {
        let result = text([("A1 HÖHLE", [story]), ("A2 GANG", [story]), ("KAMPF", [story]), ("A3 KAMMER", [story]), ("A4 HALLE", [story])]).classified()

        #expect(result.maps.count == 1)
        #expect(result.maps.first?.name == "A")
        #expect(result.maps.first?.sectionIndices == [0, 1, 3, 4])
        #expect(result.segments.map(\.kind) == [.map, .map, .adventure, .map, .map])
    }

    @Test("A heading inside the key of a level does not end its map when the next room number follows")
    func headingInsideKey() {
        let result = text([
            ("EBENE 1", [story]), ("1 - EINGANG", [story]), ("2 - HALLE", [story]), ("BLUTECHSEN-QUARTIERE", [story]),
            ("3 - FRESSPLATTE", [story]), ("4 - RÜSTKAMMER", [story]), ("ERFAHRUNGSPUNKTE", [story]), ("1 - NOTIZEN", [story])
        ]).classified()

        #expect(result.maps.count == 1)
        #expect(result.maps.first?.sectionIndices == [0, 1, 2, 4, 5])

        // A heading without text joined with the room title after it.
        #expect(AdventureMapRules.role(of: "Blutechsen-Quartiere – 4 - Fressplatte") == .room(prefix: "", number: 4))
        #expect(AdventureMapRules.roomName(of: "Blutechsen-Quartiere – 4 - Fressplatte") == "4 - Fressplatte")
        #expect(AdventureMapRules.roomName(of: "4 - Fressplatte") == "4 - Fressplatte")
        #expect(AdventureMapRules.role(of: "Hintergrund – Die Blutechsen") == .other)
    }

    @Test("Rooms with another letter in front are another map")
    func letterChanges() {
        let result = text([("A1 HÖHLE", [story]), ("A2 GANG", [story]), ("A3 KAMMER", [story]), ("B1 HALLE", [story]), ("B2 KERKER", [story]), ("B3 SCHATZ", [story])]).classified()

        #expect(result.maps.count == 2)
    }

    @Test("Each level is a map of its own, with the rooms after it")
    func levels() {
        let result = text([
            ("HINTERGRUND", [story]), ("ERDGESCHOSS", [story]), ("ERSTE ETAGE", [story]), ("1. ZIMMER", [story]), ("ZWEITE ETAGE", [story]), ("DER ENDKAMPF", [story])
        ]).classified()

        #expect(result.maps.map(\.name) == ["ERDGESCHOSS", "ERSTE ETAGE", "ZWEITE ETAGE"])
        #expect(result.maps[1].sectionIndices == [2, 3])
    }

    @Test("A stat block in a room of a map is a character, not map text")
    func characterInMap() {
        let block = ["KÖR: 5", "AGI: 4", "GEI: 2", "Bewaffnung Panzerung", "Keule (WB+2) Lederhaut (PA+1)", "Beute: nichts"]
        let result = text([("ERDGESCHOSS", [story] + block)]).classified()

        #expect(result.segments.map(\.kind) == [.map, .character])
    }

    // MARK: - Nothing is lost

    @Test("The segments hold exactly the paragraphs of the sections")
    func nothingLost() {
        let sections = [
            ("HINTERGRUND", [story]),
            ("ERDGESCHOSS", [story, "1-12: gut. 13-20: schlecht", story]),
            ("LUFTELEMENTARDIENER", fragments),
            ("DAS ENDE", [story])
        ]
        let result = text(sections).classified()

        #expect(result.segments.map(\.text).joined(separator: "\n\n") == sections.flatMap(\.1).joined(separator: "\n\n"))
    }
}
