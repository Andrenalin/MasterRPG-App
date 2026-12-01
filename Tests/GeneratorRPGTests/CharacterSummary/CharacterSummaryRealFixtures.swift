// @copyright André Trettin

#if !os(tvOS)

import Foundation

@testable import GeneratorRPG

// MARK: - Real examples

/// Characters copied from the app with the Debug button "Copy Analysis Input" on the Extract
/// Information screen: the exact text the analysis reads, groups expanded. Real players' names are
/// replaced with invented ones; everything else stays as copied. The expected tags are the user's.
extension CharacterSummaryFixture {
    static let real: [CharacterSummaryFixture] = [adalbertUnheil, aquaterKaempfer, anaja]

    /// A long German sheet in groups (Basiswerte, Kampfwerte, Talente, Zauber …) with formulas,
    /// a culture next to the race ("Volk (Narrländer): Gnom") and an empty portrait description.
    /// Before groups were expanded the analysis only saw the group labels and never "Gnom".
    /// Expected tags: Gnom (or Narrländer), Schwarzmagier, Arkane Explosion, the player.
    static let adalbertUnheil = CharacterSummaryFixture(
        name: "Adalbert Unheil (real, gnome black mage in groups)",
        outputLanguage: "German",
        label: "Charakter",
        characterName: "Adalbert Unheil",
        entries: [
            Entry(name: "Basiswerte", value: ""),
            Entry(name: "Spieler", value: "Torben Albrecht"),
            Entry(name: "Volk (Narrländer)", value: "Gnom"),
            Entry(name: "Klasse", value: "Zauberwirker Schwarzmagier"),
            Entry(name: "Stufe", value: "11"),
            Entry(name: "LP", value: "0"),
            Entry(name: "TP", value: "0"),
            Entry(name: "Erfahrungspunkte", value: "5690"),
            Entry(name: "Kampfwerte", value: ""),
            Entry(name: "Lebenskraft", value: "Körper KÖR+Härte HÄ+10|-5"),
            Entry(name: "Abwehr", value: "Körper KÖR+Härte HÄ+ GesamtPA"),
            Entry(name: "Ini", value: "Agilität  AGI+Bewegung BE"),
            Entry(name: "Laufen", value: "Agilität  AGI/2+1"),
            Entry(name: "Schlagen", value: "Körper KÖR+Stärke ST"),
            Entry(name: "Schiessen", value: "Agilität  AGI+Geschick GE+Schütze"),
            Entry(name: "Zaubern", value: "Geist GEI+Aura AU-PA +Ei-Zaubern"),
            Entry(name: "Zielzauber", value: "Geist GEI+Geschick GE-PA+Schütze"),
            Entry(name: "Waffen", value: ""),
            Entry(name: "Dolch", value: ""),
            Entry(name: "Dolch", value: "Schlagen +WB+mag WB"),
            Entry(name: "Initiative", value: "Ini+1+mag WB"),
            Entry(name: "Gegnerabwehr GA", value: "0-mag WB"),
            Entry(name: "WB", value: "1"),
            Entry(name: "mag WB", value: "0"),
            Entry(name: "Waffenlos", value: "Schlagen"),
            Entry(name: "Dolch mag", value: ""),
            Entry(name: "Dolch", value: "Schlagen+WB+mag WB"),
            Entry(name: "Initiative", value: "Ini+1+mag WB"),
            Entry(name: "Gegnerabwehr GA", value: "0-mag WB"),
            Entry(name: "WB", value: "1"),
            Entry(name: "mag WB", value: "1"),
            Entry(name: "Talente", value: ""),
            Entry(name: "Alchemie", value: "1"),
            Entry(name: "Arkane Explosion", value: "3"),
            Entry(name: "Blitzmacher", value: "2"),
            Entry(name: "Diener der Dunkelheit", value: "2"),
            Entry(name: "Einbetten", value: "1"),
            Entry(name: "Feuermagier", value: "1"),
            Entry(name: "Ich muß weg", value: "1"),
            Entry(name: "Schlachtruf", value: "1"),
            Entry(name: "Schütze", value: "3"),
            Entry(name: "Sensenspötter", value: "0"),
            Entry(name: "Wahrnehmung", value: "1"),
            Entry(name: "Wissensgebiet Allgemein", value: "0"),
            Entry(name: "Wissensgebiet Rel Hefrach", value: "1"),
            Entry(name: "Wissensgebiet Rel Snarrk'Izz", value: "1"),
            Entry(name: "Wissensgebiet Seefahrt", value: "3"),
            Entry(name: "Zaubermacht", value: "3"),
            Entry(name: "Abklingendes Blut", value: "1"),
            Entry(name: "Finanzen", value: ""),
            Entry(name: "Gold GM", value: "0"),
            Entry(name: "Silber SM", value: "0"),
            Entry(name: "Kupfer KM", value: "3"),
            Entry(name: "Edelsteine Wert", value: "0"),
            Entry(name: "Gegenstände", value: ""),
            Entry(name: "Wundersames Ei", value: ""),
            Entry(name: "Ei-KÖR", value: "2"),
            Entry(name: "Ei-Zaubern", value: "2"),
            Entry(name: "Besonderes", value: "Zauberei-Feuerball"),
            Entry(name: "Item", value: "Feuerstein & Zunder"),
            Entry(name: "Item", value: "0 Dietriche"),
            Entry(name: "Item", value: "0 Tagesrationen"),
            Entry(name: "Zauber", value: ""),
            Entry(name: "Blitz", value: "Zielzauber+3"),
            Entry(name: "Feuerstrahl", value: "1+Zielzauber+Feuermagier"),
            Entry(name: "Feuerball", value: "3+Zielzauber+Feuermagier"),
            Entry(name: "Flammenklinge", value: "Zielzauber+Feuermagier"),
            Entry(name: "Kettenblitz", value: "Zielzauber+3"),
            Entry(name: "Öffnen", value: "Zaubern-SW"),
            Entry(name: "Putzteufel", value: "Zaubern"),
            Entry(name: "Stolpern", value: "Zielzauber-(AGI+AU)/2)"),
            Entry(name: "Verlangsamen", value: "Zaubern-(KÖR+AU)/2"),
            Entry(name: "Wächter", value: "Zaubern"),
            Entry(name: "Magische Rüstung", value: "Zaubern"),
            Entry(name: "Aktiver Kampf", value: ""),
            Entry(name: "Gegnergröße", value: "0"),
            Entry(name: "Bonus", value: "0"),
            Entry(name: "Gegnerabwehr", value: "0"),
            Entry(name: "Slayerpunkte", value: ""),
            Entry(name: "1 SP", value: ""),
            Entry(name: "2 SP", value: "I"),
            Entry(name: "3 SP", value: ""),
            Entry(name: "Zauber", value: "Feuerstrahl")
        ],
        portraitDescription: "Charakterbild von Adalbert",
        portraitTags: ["Character", "CHARAKTER", "DS"],
        expectation: CharacterSummaryExpectation(
            race: ["gnom", "narrländer", "narrlaender"],
            occupation: ["schwarzmagier", "zauberwirker", "magier", "zauberer", "hexer"],
            playerName: "Torben Albrecht",
            traitConcepts: ["arkan", "explosion", "feuer", "flamm", "blitz", "zaubermacht", "dunkel", "schütze", "seefahrt", "alchemie"],
            descriptionConcepts: ["gnom", "magier", "zauber", "feuer", "blitz", "dunkel", "arkan"],
            forbiddenTerms: ["wizard", "black mage", "dark mage", "sorcerer", "player"]
        )
    )

    /// A short stat block (Dungeonslayers) with only numbers and gear, a name that is race plus
    /// class and no portrait description. User's decisions (2026-11-27):
    /// - the class in the name counts as named: occupation Kämpfer;
    /// - nothing on the sheet says sea or water, so no trait from world knowledge ("Meerbewohner");
    /// - traits are the highest value and the special feature, in the sheet's word: Schiessen and
    ///   Schuppen (not "Schuppenhaut"), not the ordinary weapons Speer or Dolch.
    static let aquaterKaempfer = CharacterSummaryFixture(
        name: "Aquater Kämpfer (real, short stat block)",
        outputLanguage: "German",
        label: "Charakter",
        characterName: "Aquater Kämpfer",
        entries: [
            Entry(name: "Ini", value: "12"),
            Entry(name: "Lebenskraft", value: "21"),
            Entry(name: "Abwehr", value: "12"),
            Entry(name: "Schlagen", value: "11"),
            Entry(name: "Schiessen", value: "14"),
            Entry(name: "Andere Werte", value: ""),
            Entry(name: "Laufen", value: "5,5"),
            Entry(name: "Speer (WB+1)", value: ""),
            Entry(name: "(Wurf-) Dolch (WB+1)", value: ""),
            Entry(name: "Schuppen (PA +1)", value: "")
        ],
        portraitTags: ["Character", "SEETEUFEL"],
        expectation: CharacterSummaryExpectation(
            race: ["aquater"],
            occupation: ["kämpfer", "krieger"],
            traitConcepts: ["schiessen", "schießen", "schuppen"],
            descriptionConcepts: ["aquater", "kämpfer", "speer", "schuppen", "schiess", "schieß", "dolch"],
            forbiddenTerms: ["fighter", "warrior", "spear", "scale", "player"],
            forbiddenTraitTerms: ["meer", "ozean", "wasser", "schuppenhaut", "speer", "dolch"]
        )
    )

    /// A mage whose sheet and portrait name no race; the class is only in the portrait tag
    /// "MAGIERIN". The model sometimes made her an Elf, so a common race the text never names is
    /// replaced with Human in code (`verifiedRace`).
    /// User's tags: Mensch, Magierin, Magieresistent, Kettenblitz.
    static let anaja = CharacterSummaryFixture(
        name: "Anaja (real, mage without a race)",
        outputLanguage: "German",
        label: "Charakter",
        characterName: "Anaja",
        entries: [
            Entry(name: "Attribute", value: ""),
            Entry(name: "KÖR", value: "8"),
            Entry(name: "AGI", value: "5"),
            Entry(name: "GEI", value: "7"),
            Entry(name: "ST", value: "0"),
            Entry(name: "HÄ", value: "2"),
            Entry(name: "BE", value: "0"),
            Entry(name: "GE", value: "4"),
            Entry(name: "VE", value: "5"),
            Entry(name: "AU", value: "6"),
            Entry(name: "Kampfwerte", value: ""),
            Entry(name: "Lebenskraft", value: "KÖR+HÄ+10+80"),
            Entry(name: "Abwehr", value: "KÖR+HÄ+Gesamt PA+2"),
            Entry(name: "Ini", value: "AGI+BE"),
            Entry(name: "Laufen", value: "AGI/2+1-0.5"),
            Entry(name: "Schlagen", value: "KÖR+ST+Kämpfer"),
            Entry(name: "Schiessen", value: "AGI+GE+Schütze"),
            Entry(name: "Zauber", value: "GEI+VE+1"),
            Entry(name: "Zielzauber", value: "GEI+GE+Schütze-Gesamt nicht mag. PA+Zielzauber+Vertrauter+2"),
            Entry(name: "Rüstung", value: ""),
            Entry(name: "Gesamt PA", value: "Gesamt nicht mag. PA+Gesamt mag. PA"),
            Entry(name: "Gesamt nicht mag. PA", value: "Robe, runenbestickt"),
            Entry(name: "Gesamt mag. PA", value: "R Mag. PA+Schutzring"),
            Entry(name: "Magische Rüstung", value: ""),
            Entry(name: "Robe, runenbestickt", value: "0"),
            Entry(name: "R Mag. PA", value: "1"),
            Entry(name: "R Ini Malus", value: "0+R Mag. PA"),
            Entry(name: "R Laufen Malus", value: "0+R Mag. PA/2"),
            Entry(name: "Schutzring", value: "2"),
            Entry(name: "Waffen", value: ""),
            Entry(name: "Waffenlos", value: "Schlagen"),
            Entry(name: "Kampfstab", value: ""),
            Entry(name: "Kampfstab", value: "Schlagen+N WB+N mag WB"),
            Entry(name: "N WB", value: "1"),
            Entry(name: "N mag WB", value: "3"),
            Entry(name: "W Ini Bonus", value: "0+N mag WB"),
            Entry(name: "W GA Bonus", value: "0-N mag WB"),
            Entry(name: "Zielzauber", value: "4"),
            Entry(name: "Talente", value: ""),
            Entry(name: "Alchemie", value: "1"),
            Entry(name: "Bildung", value: "2"),
            Entry(name: "Heldenglück", value: "1"),
            Entry(name: "Instrument", value: "2"),
            Entry(name: "Kämpfer", value: "0"),
            Entry(name: "Magieresistent", value: "3"),
            Entry(name: "Schütze", value: "3"),
            Entry(name: "Verheerer", value: "2"),
            Entry(name: "Vertrauter", value: "1"),
            Entry(name: "Wechsler", value: "2"),
            Entry(name: "Zaubermacht", value: "2"),
            Entry(name: "Zauber", value: ""),
            Entry(name: "Duftnote", value: "Zauber"),
            Entry(name: "Frostwaffe", value: "Zielzauber"),
            Entry(name: "Giftschutz", value: "Zauber"),
            Entry(name: "Kettenblitz", value: "Zielzauber+3"),
            Entry(name: "Lichtpfeil", value: "Zielzauber+2"),
            Entry(name: "Netz", value: "Zielzauber"),
            Entry(name: "Rost", value: "Zielzauber"),
            Entry(name: "Schattenpfeil", value: "Zielzauber+2"),
            Entry(name: "Verborgenes sehen", value: "Zauber"),
            Entry(name: "Kampf", value: ""),
            Entry(name: "Allgemeiner Bonus", value: "0"),
            Entry(name: "Aktuelle LK", value: "Lebenskraft"),
            Entry(name: "Aktuelle Abwehr", value: "Abwehr+Allgemeiner Bonus"),
            Entry(name: "Anzahl Brutaler Hieb", value: "0"),
            Entry(name: "Kampfstab", value: "KÖR*Anzahl Brutaler Hieb+Allgemeiner BonusKampfstab"),
            Entry(name: "Anzahl Zaubermacht", value: "0"),
            Entry(name: "Giftschutz", value: "Giftschutz+GEI*Anzahl Zaubermacht+Allgemeiner Bonus"),
            Entry(name: "Kettenblitz", value: "GEI*Anzahl Zaubermacht+Allgemeiner BonusKettenblitz"),
            Entry(name: "Standard Abwehr", value: "Aktuelle Abwehr")
        ],
        portraitDescription: "Kampagne Die Hallen von Barcamar",
        portraitTags: ["BARCAMAR", "Character", "MAGIERIN"],
        expectation: CharacterSummaryExpectation(
            race: ["mensch"],
            occupation: ["magier"],
            traitConcepts: ["magieresist", "kettenblitz"],
            descriptionConcepts: ["magier", "zauber", "barcamar"],
            forbiddenTerms: ["wizard", "mage", "player"]
        )
    )
}

// MARK: - Failure patterns of the real examples

/// Original characters that repeat the failure patterns found in the evaluation of 2026-12-01
/// with other words, so a fix that only learned the first examples' words is caught:
/// - pieces of a long ability text taken as traits ("60 ft cone", "recharges on 5 or") and an
///   occupation that only repeats a monster's race ("Huge dragon");
/// - weapons and armor written as items with their bonus in parentheses ("Speer (WB+1)") taken
///   as traits, or cut to "Speer (WB";
/// - a race the sheet never names (the model copied a world race from the prompt's example) and
///   a named weapon of more than three words taken as a trait.
extension CharacterSummaryFixture {
    static let patterns: [CharacterSummaryFixture] = [webSpinner, gnomeHunter, sisterOdile]

    /// A monster stat block whose abilities are long rule texts with distances, dice and a
    /// recharge, and whose sheet names no role.
    static let webSpinner = CharacterSummaryFixture(
        name: "Veilspinner (pattern: monster with long ability texts)",
        outputLanguage: "English",
        label: "Character",
        characterName: "Veilspinner",
        entries: [
            Entry(name: "Type", value: "Huge spider"),
            Entry(name: "Challenge", value: "7"),
            Entry(name: "Armor Class", value: "16"),
            Entry(name: "Hit Points", value: "120"),
            Entry(name: "Web Spray", value: "A 30 ft line of sticky webbing; each creature in the line is restrained, DC 15 Strength to escape, recharges on a 6."),
            Entry(name: "Poison Bite", value: "+7 to hit, 2d8+4 piercing plus 3d6 poison damage"),
            Entry(name: "Spider Climb", value: "Climbs walls and ceilings without a check."),
            Entry(name: "Lair", value: "A collapsed temple wrapped in grey silk.")
        ],
        expectation: CharacterSummaryExpectation(
            race: ["spider"],
            occupation: [],
            traitConcepts: ["web", "poison", "venom", "bite", "climb", "restrain", "sticky", "silk", "armor"],
            descriptionConcepts: ["spider", "web", "poison", "venom", "temple", "silk"],
            forbiddenTraitTerms: ["30 ft", "recharge", "dc 15", "line of"]
        )
    )

    /// A short German stat block in the style of the real Aquater example: only numbers, the race
    /// and class in the name, and the gear as items with a weapon or armor bonus in parentheses.
    /// The traits are the highest value and the talent, not the ordinary weapons.
    static let gnomeHunter = CharacterSummaryFixture(
        name: "Gnom Jägerin (pattern: gear as items with bonus)",
        outputLanguage: "German",
        label: "Charakter",
        characterName: "Gnom Jägerin",
        entries: [
            Entry(name: "Ini", value: "10"),
            Entry(name: "Lebenskraft", value: "15"),
            Entry(name: "Abwehr", value: "9"),
            Entry(name: "Schlagen", value: "8"),
            Entry(name: "Schiessen", value: "15"),
            Entry(name: "Andere Werte", value: ""),
            Entry(name: "Laufen", value: "4"),
            Entry(name: "Kurzbogen (WB+2)", value: ""),
            Entry(name: "Jagdmesser (WB+0)", value: ""),
            Entry(name: "Lederwams (PA +1)", value: ""),
            Entry(name: "Talent Tarnung", value: "3")
        ],
        portraitTags: ["Character", "WALD"],
        expectation: CharacterSummaryExpectation(
            race: ["gnom"],
            occupation: ["jäger"],
            traitConcepts: ["schiessen", "schießen", "tarnung", "getarnt", "schütz"],
            descriptionConcepts: ["gnom", "jäger", "schiess", "schieß", "tarnung", "bogen", "wald"],
            forbiddenTerms: ["hunter", "gnome", "player"],
            forbiddenTraitTerms: ["bogen", "messer", "wams", "(wb", "(pa"]
        )
    )

    /// An English sheet that names no race: the class is only in the portrait tags, and the weapon
    /// has a long name of its own.
    static let sisterOdile = CharacterSummaryFixture(
        name: "Sister Odile (pattern: no race, class in portrait, named weapon)",
        outputLanguage: "English",
        label: "Character",
        characterName: "Sister Odile",
        entries: [
            Entry(name: "Faith", value: "17"),
            Entry(name: "Wisdom", value: "15"),
            Entry(name: "Strength", value: "10"),
            Entry(name: "Dexterity", value: "9"),
            Entry(name: "Weapon", value: "Mace of the Silent Dawn, 1d6+1"),
            Entry(name: "Healing Word", value: "Heals an ally within 60 ft for 1d4+3."),
            Entry(name: "Vow", value: "Never lies, not even to her enemies.")
        ],
        portraitDescription: "A woman in a grey habit holding a lantern in a dark chapel.",
        portraitTags: ["PRIEST", "Chapel"],
        expectation: CharacterSummaryExpectation(
            race: ["human"],
            occupation: ["priest", "cleric", "nun", "sister"],
            traitConcepts: ["faith", "devout", "pious", "wisdom", "wise", "heal", "vow", "honest", "truth"],
            descriptionConcepts: ["priest", "cleric", "nun", "sister", "faith", "heal", "chapel", "vow"],
            forbiddenTraitTerms: ["mace", "silent dawn", "60 ft"]
        )
    )
}

#endif
