// @copyright André Trettin

import Foundation

/// A section the PDF has, as a person reads it off the rendered pages.
struct AdventureExpectedSection: Sendable {
    /// The title as printed. Compared word by word, so case, punctuation and a letter or two that
    /// Vision reads wrong do not matter.
    var title: String
    /// The page the section starts on.
    var page: Int
    /// The first words of the text under the title, if it has running text.
    var startsWith: String?
    /// Phrases the section must have (stat blocks have no running text to start with).
    var contains: [String] = []
}

/// What a PDF must give: the sections in order and sentences that must be in the text.
///
/// Written from the rendered pages, not from what the reader returned. A wrong or missing entry
/// here would hide a fault of the reader, so each one is checked against the page.
struct AdventureGroundTruth: Sendable {
    enum Source: Sendable {
        /// A `.gmz` of the `AbenteuerPDFextractor` fixtures.
        case adventureFixture
        /// A PDF of the `TestPdfs` folder.
        case testPdf
    }

    var name: String
    var source: Source = .adventureFixture
    /// The truth covers the pages up to this one; titles after it are not judged. `nil`: all pages.
    var lastPage: Int?
    var sections: [AdventureExpectedSection]
    /// Sentences of running text (the text layer has them): all must be in the text, word for word.
    var sentinels: [String]
    /// Sentences of text the PDF draws as outlines or pictures (stat blocks): Vision reads them, so
    /// a few letters may differ.
    var imageSentinels: [String]
}

extension AdventureGroundTruth {
    /// "Der Turm des Sturmrufers" (Dungeon2Go, 4 pages). Titles and stat blocks are outlines.
    static let sturmrufer = AdventureGroundTruth(
        name: "Der Turm des Sturmrufer",
        sections: [
            AdventureExpectedSection(title: "Der Turm des Sturmrufers", page: 1, startsWith: "Der Turm des Sturmrufers ist dazu gedacht"),
            AdventureExpectedSection(title: "Hintergrund", page: 1, startsWith: "Der Elementarist und Sturmrufer Anarioth"),
            AdventureExpectedSection(title: "Abenteuerbeginn", page: 1, startsWith: "Als Einstieg in die Kampagne"),
            AdventureExpectedSection(title: "Erdgeschoss", page: 1, startsWith: "Die SC betreten den Turm über eine steinerne Treppe"),
            AdventureExpectedSection(title: "Erste Etage", page: 2, startsWith: "Am Rand der Badewanne"),
            AdventureExpectedSection(title: "Zweite Etage", page: 2, startsWith: "Im ausgedehnten, ziemlich unordentlichen Arbeitszimmer"),
            AdventureExpectedSection(title: "Luftelementardiener", page: 2, contains: ["Bewaffnung", "Panzerung", "doppelten Schaden durch"]),
            AdventureExpectedSection(title: "Erkenntnisse aus den Unterlagen", page: 3, startsWith: "Im Spinnensumpf lebt ein Einsiedler"),
            AdventureExpectedSection(title: "Dachgeschoss", page: 3, startsWith: "Jeder, der das mit blitzförmigen"),
            AdventureExpectedSection(title: "Dach", page: 3, startsWith: "Betritt man das Dach"),
            AdventureExpectedSection(title: "Keller", page: 4, startsWith: "Hier hielt Anarioth seine bemitleidenswerten"),
            AdventureExpectedSection(title: "Der Endkampf", page: 4, startsWith: "Der Endkampf hat drei Phasen"),
            AdventureExpectedSection(title: "Der Abriss", page: 4, startsWith: "Eine Woche nach Zustellung der Depesche"),
            AdventureExpectedSection(title: "Deformierter Drachenwelpe", page: 4, contains: ["Elementare Aufzehrung", "Dunkelsicht", "Mehrere Angriffe"])
        ],
        sentinels: [
            "Doch Anarioths Dienerschaft und Versuchsobjekte bewohnen noch immer die Gemäuer",
            "Jeder anständige Coladri würde den SC davon abraten",
            "Wenn man lauscht, hört man teils klagende, teils aggressive Laute",
            "Mit einer halbstündigen Suche (2 Proben) kann man 2x Heiltrank",
            "Intensive Studien der Unterlagen offenbaren nach mindestens 10-VE Stunden Anarioths aktuelle Einblicke",
            "Jeder auf dem Dach muss pro Runde auf GEI+HÄ +Einstecker (1) würfeln, um keine Höhenangst zu erleiden",
            "Er klagt lauthals sein Leid und schreit wie am Spieß",
            "Dieser wird die SC nicht sofort angreifen, sondern zuerst Elementare Aufzehrung wirken",
            "Zudem muss der eventuell entlaufene Welpe wieder eingefangen werden"
        ],
        imageSentinels: [
            "Erhält doppelten Schaden durch Erd-, Fels- und Steinangriffe",
            "Kann selbst in völliger Dunkelheit noch sehen",
            "Kann pro Runde ein Elementar aufzehren (sofortiger Tod)",
            "Gilt in den meisten Settings als ein Wesen der Dunkelheit"
        ]
    )

    /// "Angriff auf das Wurzelnest" (Dungeon2Go, pages 1 and 2 of 3). Three columns, and the titles
    /// stand in the first line of their text ("EINLEITUNG Findet ein Akolyth …"). The page numbers
    /// of the dungeon rooms are partly wrong in the print ("5. Die Geheimkammer"), so titles are
    /// compared without numbers.
    static let wurzelnest = AdventureGroundTruth(
        name: "Angriff auf das Wurzelnest.pdf",
        source: .testPdf,
        lastPage: 2,
        sections: [
            AdventureExpectedSection(title: "Angriff auf das Wurzelnest", page: 1),
            AdventureExpectedSection(title: "Einleitung", page: 1, startsWith: "Findet ein Akolyth des Kultes in den Straßen"),
            AdventureExpectedSection(title: "Das Wurzelnest", page: 1, startsWith: "Unter einem uralten, toten Riesenbaumes"),
            AdventureExpectedSection(title: "Aufbau und Besonderheiten", page: 1, startsWith: "im Wurzelnest Die Wände wurden aus löchrigen"),
            AdventureExpectedSection(title: "Die Große Halle", page: 1, startsWith: "In diesem Raum, welcher groß genug ist"),
            AdventureExpectedSection(title: "Der Pferch (A)", page: 1, startsWith: "Ein Teil der Höhle ist mit feuchtem, stinkendem Stroh"),
            AdventureExpectedSection(title: "Der Tümpel (B)", page: 1, startsWith: "Im südöstlichen Teil der Höhle befindet sich ein natürlicher Tümpel"),
            AdventureExpectedSection(title: "Die Kapelle", page: 2, startsWith: "Dieser geweihte Ort wurde erst kürzlich verwüstet"),
            AdventureExpectedSection(title: "Durchgang zu Ebene 2", page: 2, startsWith: "Diese beiden Gänge führen tiefer hinein"),
            AdventureExpectedSection(title: "Die kleine Bibliothek", page: 2, startsWith: "Hier wüteten die Kobolde bereits"),
            AdventureExpectedSection(title: "Der Raum von Ausbilder Tatitzik", page: 2, startsWith: "Wenn sich die SC dieser Türe nähern"),
            AdventureExpectedSection(title: "Die Waffenkammer", page: 2, startsWith: "In diesen verschlossenen Raum (SW: 0) konnten die Kobolde"),
            AdventureExpectedSection(title: "Die Geheimkammer", page: 2, startsWith: "Diese Kammer ist zusätzlich durch eine tödliche Fallgrube"),
            AdventureExpectedSection(title: "Das Lager und die Werkstatt", page: 2, startsWith: "Diese Türe ist verschlossen (SW: 0) und wurde von den Kobolden"),
            AdventureExpectedSection(title: "Der Übungsraum", page: 2, startsWith: "Hier befinden sich mehrere Zielscheiben")
        ],
        sentinels: [
            "Findet ein Akolyth des Kultes in den Straßen und Gassen von Vestrach die Überreste einer toten Ratte",
            "Doch als sie die dunkle Rauchsäule bemerken, die aus dem Wald emporsteigt, überkommt sie ein höchst ungutes Gefühl",
            "In einer der Satteltasche kann man eine Karte von Caera (MapToBuy) finden",
            "Eine mit aufwändigen Schnitzereien und mit Eisen verstärkte, doppelflügelige Holztüre führt weiter ins Innere des Wurzelnestes",
            "Den Kobolden gelang es, hier 2 Riesenratten (GRW: S.120) in die Falle zu locken und einzusperren",
            "Die Grube ist 4m tief und mit rostigen alten Speeren bestückt"
        ],
        imageSentinels: []
    )

    /// "Der verlassene Magierturm" (Dungeon2Go, pages 40–43 of a magazine). Titles are pictures,
    /// stat blocks are outlines, the text runs in three columns.
    static let magierturm = AdventureGroundTruth(
        name: "Der verlassen Magierturm",
        sections: [
            AdventureExpectedSection(title: "Der verlassene Magierturm", page: 1),
            AdventureExpectedSection(title: "Das Abenteuer", page: 1, startsWith: "Die SC werden angeheuert, einen Turm"),
            AdventureExpectedSection(title: "Die Turmumgebung", page: 1, startsWith: "Der Turm ist 6 Stockwerke hoch"),
            AdventureExpectedSection(title: "Der Turm – Eingang", page: 1, startsWith: "Eine Treppe führt zur doppelflügeligen"),
            AdventureExpectedSection(title: "Erdgeschoss – Empfang", page: 1, startsWith: "Die SC stehen in einem gemütlichen Empfangsbereich"),
            AdventureExpectedSection(title: "Erster Stock – Gästequartiere", page: 2, startsWith: "Dieses Stockwerk ist den alltäglichen Bedürfnissen"),
            AdventureExpectedSection(title: "Zweiter Stock – Magiergemächer", page: 2, startsWith: "Ein großer Raum voller kurioser Gegenstände"),
            AdventureExpectedSection(title: "Dritter Stock – Bibliothek", page: 2, startsWith: "In diesem Stockwerk hat der Zauberer"),
            AdventureExpectedSection(title: "Vierter Stock – Laboratorium", page: 3, startsWith: "Dieser Raum beherbergt ein Labor"),
            AdventureExpectedSection(title: "Bücherschwarm", page: 3, contains: ["Schwarmwert", "Fliegen", "Geistesimmun"]),
            AdventureExpectedSection(title: "Fünfter Stock – Observatorium", page: 3, startsWith: "Das oberste Geschoss ist als Sternwarte ausgebaut"),
            AdventureExpectedSection(title: "Sternenirrlicht", page: 4, contains: ["Antimagie", "Körperlos", "Sonar"])
        ],
        sentinels: [
            "Die Umgebung des Turms mutet bizarr an: Keine Tierstimmen sind zu hören",
            "Der Kamin wird von zwei Ritterrüstungen mit Langschwertern flankiert",
            "Die beiden Rüstungen am Kamin erwachen als Lebende Rüstungen",
            "Ein Wasserfass steht in einer Ecke",
            "Schlägt der Zauber einer Fallen-Schriftrolle fehl, wird sie zu einer normalen Schriftrolle",
            "Dieser Raum beherbergt ein Labor mit diversen Apparaturen, Phiolen, Reagenzien",
            "Das oberste Geschoss ist als Sternwarte ausgebaut",
            "Sind beide Sternenirrlichter besiegt, so beginnen sie wild zu lachen"
        ],
        imageSentinels: [
            "Kann, statt zu laufen, mit doppeltem Laufen-Wert fliegen",
            "Immun gegen geistesbeeinflussende Effekte",
            "Sämtliche Magie in einem Radius von 10m Metern um das Sternenirrlicht herum ist wirkungslos",
            "Kann, statt zu laufen, auch schweben"
        ]
    )
}
