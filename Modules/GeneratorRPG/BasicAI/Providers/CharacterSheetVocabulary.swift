// @copyright André Trettin

#if !os(tvOS)

import Foundation

/// The kinds of group a character sheet's values fall into.
public enum CharacterSheetGroupKind: String, Sendable, CaseIterable, Comparable {
    // The order is the order of the groups on a Character.
    case profile
    case attributes
    case battle
    case traits
    case weapons
    case armor
    case skills
    case talents
    case spells
    case equipment
    case currency

    public static func < (lhs: Self, rhs: Self) -> Bool {
        (allCases.firstIndex(of: lhs) ?? 0) < (allCases.firstIndex(of: rhs) ?? 0)
    }

    /// The group's name in the sheet's language.
    public func title(in language: CharacterSheetLanguage) -> String {
        switch (self, language) {
        case (.profile, .german): "Profil"
        case (.profile, .english): "Profile"
        case (.attributes, .german): "Attribute"
        case (.attributes, .english): "Attributes"
        case (.battle, .german): "Kampfwerte"
        case (.battle, .english): "Battle Values"
        case (.traits, .german): "Wesenszüge"
        case (.traits, .english): "Traits"
        case (.weapons, .german): "Waffen"
        case (.weapons, .english): "Weapons"
        case (.armor, .german): "Rüstungen"
        case (.armor, .english): "Armor"
        case (.skills, .german): "Fertigkeiten"
        case (.skills, .english): "Skills"
        case (.talents, .german): "Talente"
        case (.talents, .english): "Talents"
        case (.spells, .german): "Zauber"
        case (.spells, .english): "Spells"
        case (.equipment, .german): "Ausrüstung"
        case (.equipment, .english): "Equipment"
        case (.currency, .german): "Währung"
        case (.currency, .english): "Currency"
        }
    }
}

public enum CharacterSheetLanguage: Sendable, Equatable {
    case german
    case english
}

/// The common words of character sheets, German and English, that say what a label or a table
/// is: the list the grouping uses when it has no reference Character. Entries are folded (no case,
/// no accents, `ß` as `ss`). A reference Character adds its own words on top
/// (`CharacterSheetGrouping`), it does not replace these.
enum CharacterSheetVocabulary {
    /// The kind of a plain label, with the language the word is from.
    static func kind(ofLabel label: String) -> (kind: CharacterSheetGroupKind, language: CharacterSheetLanguage)? {
        let key = key(of: label)
        if let hit = labels[key] { return hit }
        // A skill printed with its base value in percent (`Charme (15%)`).
        if key.contains("%)") { return (.skills, .german) }
        // `Name des Spielers`, `Player name`: the known word is one of the words.
        let words = key.split(separator: " ").map(String.init)
        if words.count > 1 {
            for word in words {
                if let hit = labels[word] { return hit }
            }
        }
        return nil
    }

    /// The kind of a label of a stat block: its abbreviations (`KÖR` is an attribute, `EP` experience and no coin), else the
    /// common word the whole label is. A word within the label does not count: an ability is named in words too.
    static func kind(ofStatLabel label: String) -> (kind: CharacterSheetGroupKind, language: CharacterSheetLanguage)? {
        let key = key(of: label)
        return statLabels[key] ?? labels[key]
    }

    private static let statLabels: [String: (kind: CharacterSheetGroupKind, language: CharacterSheetLanguage)] = {
        let entries = [
            make(.profile, .german, ["EP", "GH", "GK"]),
            make(.attributes, .german, ["KÖR", "AGI", "GEI", "ST", "HÄ", "BE", "GE", "VE", "AU", "MU", "KL", "IN", "CH", "FF", "KO", "KK"]),
            make(.battle, .german, ["LeP", "AsP", "KE", "MR", "INI", "RS", "GS", "AT"]),
            make(.weapons, .german, ["Bewaffnung"]),
            make(.armor, .german, ["Rüstung"]),
            make(.equipment, .german, ["Beute", "Trophäe"]),
            make(.equipment, .english, ["Loot", "Treasure"]),
            make(.profile, .english, ["XP", "Size"]),
            make(.attributes, .english, ["BOD", "MOB", "MND", "CO", "DX", "AG"]),
            make(.battle, .english, ["HP", "DEF", "MAT", "RAT"]),
        ].flatMap { $0 }
        return Dictionary(entries, uniquingKeysWith: { first, _ in first }).mapValues { (kind: $0.0, language: $0.1) }
    }()

    /// The kind of a table by its title.
    static func kind(ofTable title: String) -> (kind: CharacterSheetGroupKind, language: CharacterSheetLanguage)? {
        let key = key(of: title)
        if let hit = tables[key] { return hit }
        for word in key.split(whereSeparator: { !$0.isLetter }).map(String.init) {
            if let hit = tables[word] { return hit }
        }
        return nil
    }

    static func key(of text: String) -> String {
        let folded = CharacterSheetPairVerifier.folded(CharacterSheetPairVerifier.trimmedLabel(text))
        return folded.replacing(#/\s*\(\s*\d+\s*%\s*\)/#, with: " (%)").split(separator: " ").joined(separator: " ")
    }

    private static func make(_ kind: CharacterSheetGroupKind, _ language: CharacterSheetLanguage, _ words: [String]) -> [(String, (CharacterSheetGroupKind, CharacterSheetLanguage))] {
        words.map { (CharacterSheetPairVerifier.folded($0), (kind, language)) }
    }

    private static let labels: [String: (kind: CharacterSheetGroupKind, language: CharacterSheetLanguage)] = {
        let entries = [
            make(.profile, .german, ["Name", "Spieler", "Charakter", "Volk", "Klasse", "Heldenklasse", "Stufe", "Beruf", "Alter", "Geschlecht", "Geburtstag", "Geburtsort", "Wohnort", "Größe", "Gewicht", "Haarfarbe", "Augenfarbe", "Sprachen", "Schriftzeichen", "Volksfähigkeiten", "Erfahrungspunkte", "Gespielt von", "Besonderes", "NSC-Begleiter", "Gesinnung", "Herkunft", "Rasse", "Hintergrundgeschichte", "Name des Charakters"]),
            make(.profile, .english, ["Player", "Player Name", "Character Name", "Character", "Race", "Class", "Level", "Occupation", "Age", "Gender", "Sex", "Birthplace", "Residence", "Height", "Weight", "Hair", "Eyes", "Languages", "Alignment", "Experience", "Experience Points", "XP", "Background", "Species", "Heritage"]),
            make(.attributes, .german, ["Körper", "Agilität", "Geist", "Stärke", "Bewegung", "Verstand", "Härte", "Geschick", "Aura", "Konstitution", "Geschicklichkeit", "Intelligenz", "Weisheit", "Charisma", "Körperkraft", "Gewandtheit", "Mut", "Klugheit", "Intuition", "Fingerfertigkeit", "Erscheinung", "Bildung", "Macht", "Idee", "Größe (GR)"]),
            make(.attributes, .english, ["Strength", "Dexterity", "Constitution", "Intelligence", "Wisdom", "Charisma", "Body", "Mind", "Mobility", "Power", "Size", "Education", "Appearance", "Agility", "Perception", "Willpower", "Presence", "STR", "DEX", "CON", "INT", "WIS", "CHA", "POW", "SIZ", "EDU", "APP", "ST", "GE", "MA", "KO", "ER", "BI", "GR", "IN", "BW"]),
            make(.battle, .german, ["Lebenskraft", "Abwehr", "Initiative", "Laufen", "Schlagen", "Schießen", "Zaubern", "Zielzauber", "Trefferpunkte", "Magiepunkte", "Stabilitätspunkte", "Glück", "Schadensbonus", "Statur", "LP", "TP", "MP", "STA", "Anfangs-STA", "Lebenspunkte", "Rüstungsklasse", "Schwere Wunde", "Im Sterben", "Bewusstlos", "Umnachtet", "Geistesgestört", "Angriffsbonus", "Parade", "Ausdauer", "Geschwindigkeit", "Bewegungsrate", "Max.", "Mana", "Energie"]),
            make(.battle, .english, ["Hit Points", "HP", "Defense", "Defence", "Armor Class", "AC", "Speed", "Movement", "Initiative Bonus", "Damage Bonus", "Build", "Magic Points", "Sanity", "Luck", "Dodge", "Attack Bonus", "Proficiency Bonus", "Saving Throws", "Hit Dice", "Temporary Hit Points", "Wounds", "Stamina", "Mana", "Energy"]),
            make(.armor, .german, ["PA-Summe", "PA", "Panzerung", "Rüstungswert", "Gesamtrüstung"]),
            make(.armor, .english, ["Armor", "Armour", "Armor Value", "Total Armor"]),
            make(.traits, .german, ["Wesenszüge", "Beschreibung", "Hintergrund", "Notizen", "Persönlichkeit", "Ideale", "Bindungen", "Makel", "Charakterzüge", "Eigenschaften", "Aussehen", "Motivation", "Ziele", "Vorgeschichte"]),
            make(.traits, .english, ["Traits", "Personality", "Personality Traits", "Ideals", "Bonds", "Flaws", "Notes", "Description", "Backstory", "Motivation", "Goals", "Appearance Description", "Ideology", "Beliefs"]),
            make(.currency, .german, ["Gold", "Silber", "Kupfer", "Platin", "Geld", "Kronen", "Taler", "Münzen", "Finanzkraft", "Vermögen", "Bargeld", "Dukaten"]),
            make(.currency, .english, ["Silver", "Copper", "Platinum", "Electrum", "Money", "Cash", "Coins", "Wealth", "Gold Pieces", "GP", "SP", "CP", "PP", "EP"]),
            make(.equipment, .german, ["Ausrüstung", "Inventar", "Gegenstände", "Besitz", "Tasche", "Rucksack", "Gepäck"]),
            make(.equipment, .english, ["Equipment", "Gear", "Inventory", "Items", "Possessions", "Belongings", "Backpack", "Pack"]),
            make(.weapons, .german, ["Waffen", "Waffe", "Angriffe", "Nahkampfwaffen", "Fernkampfwaffen"]),
            make(.weapons, .english, ["Weapons", "Weapon", "Attacks", "Melee Weapons", "Ranged Weapons"]),
            make(.skills, .german, ["Fertigkeiten", "Fertigkeit", "Fähigkeiten"]),
            make(.skills, .english, ["Skills", "Skill", "Abilities"]),
            make(.talents, .german, ["Talente", "Talent", "Vorteile", "Nachteile", "Merkmale"]),
            make(.talents, .english, ["Talents", "Talent", "Feats", "Features", "Traits and Features", "Advantages", "Disadvantages", "Perks"]),
            make(.spells, .german, ["Zauber", "Zaubersprüche", "Zaubersprüche und Rituale", "Rituale", "Sprüche"]),
            make(.spells, .english, ["Spells", "Spell", "Cantrips", "Rituals", "Prepared Spells", "Spellbook"]),
        ].flatMap { $0 }
        return Dictionary(entries, uniquingKeysWith: { first, _ in first }).mapValues { (kind: $0.0, language: $0.1) }
    }()

    private static let tables: [String: (kind: CharacterSheetGroupKind, language: CharacterSheetLanguage)] = {
        let entries = [
            make(.weapons, .german, ["Waffen", "Waffe", "Angriffe", "Nahkampf", "Fernkampf"]),
            make(.weapons, .english, ["Weapons", "Weapon", "Attacks", "Melee", "Ranged", "Combat"]),
            make(.armor, .german, ["Rüstungen", "Rüstung", "Panzerung", "Schilde"]),
            make(.armor, .english, ["Armor", "Armour", "Shields"]),
            make(.talents, .german, ["Talent", "Talente", "Vorteile", "Merkmale", "Volksfähigkeiten"]),
            make(.talents, .english, ["Talents", "Talent", "Feats", "Features", "Perks", "Traits"]),
            make(.skills, .german, ["Fertigkeit", "Fertigkeiten", "Fähigkeiten"]),
            make(.skills, .english, ["Skills", "Skill", "Abilities"]),
            make(.spells, .german, ["Zauber", "Zaubersprüche", "Rituale", "Magie", "Sprüche"]),
            make(.spells, .english, ["Spells", "Spell", "Cantrips", "Rituals", "Magic"]),
            make(.equipment, .german, ["Ausrüstung", "Inventar", "Gegenstände", "Besitz", "Kräuter", "Tränke", "Artefakte", "Beute", "Vermögen"]),
            make(.equipment, .english, ["Equipment", "Gear", "Inventory", "Items", "Herbs", "Potions", "Artifacts", "Loot", "Treasure"]),
            make(.currency, .german, ["Währung", "Geld", "Münzen"]),
            make(.currency, .english, ["Currency", "Money", "Coins"]),
        ].flatMap { $0 }
        return Dictionary(entries, uniquingKeysWith: { first, _ in first }).mapValues { (kind: $0.0, language: $0.1) }
    }()
}

#endif
