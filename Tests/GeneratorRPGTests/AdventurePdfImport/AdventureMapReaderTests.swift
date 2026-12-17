// @copyright André Trettin

import Foundation
import Testing

@testable import GeneratorRPG

@Suite("Maps of an adventure PDF")
struct AdventureMapReaderTests {
    private func text(_ sections: [(String, String)]) -> AdventureText {
        AdventureText(
            sections: sections.enumerated().map { index, section in
                AdventureTextSection(title: section.0, content: section.1, firstPage: index + 1, lastPage: index + 1)
            },
            report: AdventureTextReport(pages: [], issues: [], language: nil, languageConfidence: 0, removedRunningLines: [], continuedParagraphs: 0, pictureTitleCount: 0)
        )
    }

    private func picture(_ name: String, map: Int, width: Int = 400, height: Int = 300) -> AdventurePicture {
        AdventurePicture(page: 1, name: name, use: .map(map: map), pixelWidth: width, pixelHeight: height, data: Data([1, 2, 3]))
    }

    private let story = "Die Gruppe steht vor dem Eingang der Anlage und hört dumpfe Schläge aus der Tiefe."

    @Test("A level title with numbered rooms after it and a picture is a map; its rooms are the sections")
    func roomsAsSections() {
        let adventure = text([
            ("ERDGESCHOSS", "Die Räume im Erdgeschoss sind feucht und kalt."),
            ("1. Eingangshalle", "Eine hohe Halle mit zwei Säulen."),
            ("2. Wachraum", "Zwei Wachen würfeln um Münzen."),
            ("3. Küche", "Hier riecht es nach altem Fett."),
        ])
        let classification = adventure.classified()
        #expect(classification.maps.count == 1)

        let maps = AdventureMapReader.maps(in: adventure, classification: classification, pictures: [picture("Turm – Erdgeschoss", map: 0)])

        let map = maps.first
        #expect(maps.count == 1)
        #expect(map?.name == "Turm – Erdgeschoss")
        #expect(map?.rooms.map(\.name) == ["1. Eingangshalle", "2. Wachraum", "3. Küche"])
        #expect(map?.rooms.first?.content == "Eine hohe Halle mit zwei Säulen.")
        #expect(map?.description == "Die Räume im Erdgeschoss sind feucht und kalt.")
        #expect(map?.sectionIndex == 0)
        #expect(map?.page == 1)
    }

    @Test("A level without room keys has its text as the entry of one room, not as the description of the map")
    func levelWithoutKeys() {
        let adventure = text([
            ("Erdgeschoss - Empfang", "Die SC stehen in einem gemütlichen Empfangsbereich."),
            ("Erster Stock - Gästequartiere", "Dieses Stockwerk ist den alltäglichen Bedürfnissen gewidmet.\n\nDie Küche ist still."),
        ])
        let classification = adventure.classified()
        #expect(classification.maps.count == 2)

        let maps = AdventureMapReader.maps(
            in: adventure, classification: classification, pictures: [picture("Erdgeschoss", map: 0), picture("1. Stock", map: 1)]
        )

        #expect(maps.count == 2)
        #expect(maps.allSatisfy { $0.description.isEmpty })
        #expect(maps.first?.rooms.map(\.name) == ["Erdgeschoss - Empfang"])
        #expect(maps.first?.rooms.first?.content == "Die SC stehen in einem gemütlichen Empfangsbereich.")
        #expect(maps.last?.rooms.map(\.name) == ["Erster Stock - Gästequartiere"])
        #expect(maps.last?.rooms.first?.content.contains("Die Küche ist still.") == true)
        #expect(maps.first?.rooms.first?.sectionIndex == 0)
    }

    @Test("A level whose rooms are paragraphs gives a room for each paragraph that starts with a key")
    func roomsAsParagraphs() {
        let adventure = text([
            ("KELLER", "Der Keller ist niedrig.\n\n1. Vorratsraum. Fässer und Kisten stehen an den Wänden.\n\nEine Falltür führt weiter.\n\n2. Weinkeller: Hier lagert der Wein."),
        ])
        let maps = AdventureMapReader.maps(in: adventure, classification: adventure.classified(), pictures: [picture("Keller", map: 0)])

        let map = maps.first
        #expect(map?.description == "Der Keller ist niedrig.")
        #expect(map?.rooms.map(\.name) == ["1. Vorratsraum", "2. Weinkeller"])
        #expect(map?.rooms.first?.content == "Fässer und Kisten stehen an den Wänden.\n\nEine Falltür führt weiter.")
        #expect(map?.rooms.last?.content == "Hier lagert der Wein.")
    }

    @Test("A level without a picture is no map; of several pictures the largest is the background")
    func pictures() {
        let adventure = text([
            ("ERDGESCHOSS", story),
            ("1. Eingang", "Tür."), ("2. Halle", "Halle."), ("3. Küche", "Küche."),
        ])
        let classification = adventure.classified()

        #expect(AdventureMapReader.maps(in: adventure, classification: classification, pictures: []).isEmpty)
        // A picture of the story does not make this one a map. A map picture that no group of the text goes with is a map
        // of its own, without rooms: the text of this level stays text.
        let story = AdventurePicture(page: 1, name: "x", use: .adventure, pixelWidth: 400, pixelHeight: 300, data: Data([1]))
        #expect(AdventureMapReader.maps(in: adventure, classification: classification, pictures: [story]).isEmpty)
        let other = AdventureMapReader.maps(in: adventure, classification: classification, pictures: [picture("x", map: 1)])
        #expect(other.count == 1)
        #expect(other.first?.mapIndex == 1)
        #expect(other.first?.rooms.isEmpty == true)

        let maps = AdventureMapReader.maps(
            in: adventure, classification: classification,
            pictures: [picture("Klein", map: 0, width: 100, height: 100), picture("Groß", map: 0, width: 800, height: 600), picture("Mittel", map: 0, width: 300, height: 300)]
        )
        #expect(maps.first?.name == "Groß")
        #expect(maps.first?.pictureIndex == 1)
    }

    @Test("The name of a room ends at the first stop after a word, at the line end or after six words")
    func roomNames() {
        #expect(AdventureMapReader.split(room: "1. Eingang. Der Raum ist leer.").name == "1. Eingang")
        #expect(AdventureMapReader.split(room: "1. Eingang. Der Raum ist leer.").content == "Der Raum ist leer.")
        #expect(AdventureMapReader.split(room: "A1 Haupthöhle: Hier tropft es.").name == "A1 Haupthöhle")
        #expect(AdventureMapReader.split(room: "12 Die Schuppen\nDort liegt Stroh.").name == "12 Die Schuppen")
        #expect(AdventureMapReader.split(room: "4 Die große Halle der alten Könige und Ahnen sieht prächtig aus").name == "4 Die große Halle der alten")
        // Nothing after the name: the content is the paragraph.
        #expect(AdventureMapReader.split(room: "3. Küche").content == "3. Küche")
    }
}
