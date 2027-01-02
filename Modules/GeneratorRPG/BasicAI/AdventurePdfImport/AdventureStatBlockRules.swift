// @copyright André Trettin

import CoreRPG
import Foundation

/// Finds stat blocks in the paragraphs of an adventure.
///
/// A stat block is a run of paragraphs made of labels and values ("KÖR: 5", "AGI:", "Bewaffnung",
/// "GH: 2"). The reading order and the columns of a stat block cut it into many tiny paragraphs
/// (a label here, its value there), so it is judged by the labels of the whole run, not by one
/// paragraph: a run with at least `minimumLabels` different labels is a stat block.
enum AdventureStatBlockRules {
    /// A run needs this many different labels.
    static let minimumLabels = 4
    /// Paragraphs of a run that are no stat line (a stray word, a misread value) that may lie between two
    /// stat lines.
    static let maximumGap = 1
    /// A paragraph this short may fill a gap.
    static let maximumGapWords = 3
    /// A stat block that starts within this many paragraphs of its section runs to the end of the
    /// section: it is the entry of a creature, and its special abilities follow the numbers.
    static let leadingParagraphs = 2

    /// Short names of values that stand before a colon, folded (lowercase, no diacritics): the
    /// attributes and values of Dungeonslayers, DSA, D&D and Pathfinder, in German and English.
    static let abbreviations: Set<String> = [
        "kor", "st", "ha", "agi", "be", "ge", "gei", "ve", "au", "gh", "gk", "ep", "lp", "mp", "tw", "wb", "pa", "kw", "zw", "ga", "sw", "ww",
        "mu", "kl", "in", "ch", "ff", "ko", "kk", "lep", "asp", "ke", "mr", "at", "ini", "rs", "gs",
        "str", "dex", "con", "int", "wis", "cha", "ac", "hp", "cr", "hd", "bab", "rk", "tp", "sg", "ab",
        // The English Dungeonslayers: attributes, traits, combat values and experience.
        "bod", "mob", "mnd", "co", "dx", "ag", "def", "mat", "rat", "xp"
    ]

    /// Words that name a value and stand before a colon.
    static let colonWords: Set<String> = [
        "beute", "trophae", "erfahrungspunkte", "rustungsklasse", "trefferpunkte", "lebenspunkte", "initiative",
        "bewegung", "geschwindigkeit", "fertigkeiten", "talente", "zauber", "sprachen", "sinne", "angriff",
        "verteidigung", "rettungswurfe", "immunitaten", "resistenzen", "schwachen", "herausforderungsgrad",
        "speed", "skills", "feats", "languages", "senses", "challenge", "attacks", "defense", "saves", "loot", "treasure", "size",
        // The values of the icons (`AdventureStatIcons`).
        "lebenskraft", "abwehr", "laufen", "schlagen", "schiessen"
    ]

    /// Words of `colonWords` that have one value, like the abbreviations: what follows it is not part of it.
    static let singleValueWords: Set<String> = ["lebenskraft", "abwehr", "laufen", "schlagen", "schiessen", "size"]

    /// Words that name a value and may stand without a colon (a table header: "Bewaffnung Panzerung").
    static let bareWords: Set<String> = ["bewaffnung", "panzerung", "ruestung"]

    /// Names of two words, found by their text.
    static let phrases = ["armor class:", "hit points:", "saving throws:", "challenge rating:", "hit dice:"]

    /// The different labels in `text`, folded.
    static func labels(in text: String) -> Set<String> {
        var found: Set<String> = []
        let folded = fold(text)
        for phrase in phrases where folded.contains(phrase) { found.insert(phrase) }
        for token in tokens(of: text) {
            if let word = label(of: token) { found.insert(word) }
        }
        return found
    }

    private static func tokens(of text: String) -> [Substring] {
        text.split(whereSeparator: { $0.isWhitespace || $0 == ";" || $0 == "," })
    }

    /// The label a token is, folded. "KÖR:5" and "KÖR:" are the label KÖR.
    static func label(of token: Substring) -> String? {
        let hasColon = token.contains(":")
        let core = token.prefix { $0 != ":" }.trimmingCharacters(in: CharacterSet(charactersIn: "•·-–()*"))
        guard let first = core.first, first.isUppercase, core.count >= 2 else { return nil }
        let word = fold(core)
        if hasColon, abbreviations.contains(word) || colonWords.contains(word) { return word }
        if bareWords.contains(word) { return word }
        return nil
    }

    static func isValue(_ token: Substring) -> Bool {
        token.wholeMatch(of: #/[+\-–]?\d+(?:[/.,]\d+)?%?|\d*[WwDd]\d+(?:[+\-]\d+)?|[-–—]/#) != nil
    }

    /// Labels that make a paragraph a stat line wherever they stand.
    static let labelsAnywhere = 3

    /// A paragraph that belongs to a run: a fragment of numbers and labels ("5", "2 2 2", "+1 (W6)"),
    /// or a paragraph that starts with a label or a value ("KÖR: 5", "5 GEI:", "Bewaffnung …"). One
    /// label in the middle of a sentence ("… Tür (SW: 8) …") is no stat line.
    static func isStatLine(_ text: String) -> Bool {
        let tokens = tokens(of: text)
        guard let first = tokens.first else { return false }
        let found = labels(in: text)
        if !found.isEmpty, found.count >= labelsAnywhere || label(of: first) != nil || isValue(first) { return true }
        return tokens.count <= 6 && tokens.allSatisfy { isValue($0) || label(of: $0) != nil }
    }

    /// A line of a special ability of a creature ("Dunkelsicht: Kann selbst …").
    static func isAbility(_ text: String) -> Bool {
        text.prefix(60).contains { $0 == ":" } && (text.first?.isUppercase ?? false) && text.count <= 600
    }

    static func fold(_ text: some StringProtocol) -> String {
        text.foldedKey
    }

    struct Run: Equatable {
        /// Indices of the paragraphs.
        var range: ClosedRange<Int>
        var labels: Set<String>
    }

    /// The line that ends a stat block of Dungeonslayers: hit dice, size and experience points ("GH: 5 GK: kl EP: 93", in
    /// English "FF: 3 Size: S XP: 60"). What follows it besides abilities (a box next to the stat block, text of the room) is
    /// no part of it.
    static func closesStatBlock(_ labels: Set<String>) -> Bool {
        labels.isSuperset(of: ["gh", "ep"]) || labels.isSuperset(of: ["ff", "xp"])
    }

    /// The runs of stat lines that have enough labels.
    /// - Parameters:
    ///   - paragraphs: the text of the paragraphs, in order.
    ///   - sections: the section index of each paragraph.
    ///   - canCross: whether a run with that many labels so far may go on in this section: the
    ///     section has no title (a stat block cut by a page or column break), or a short one (the
    ///     name of a creature, which the reading order put between its labels and their values),
    ///     and then only while the run has too few labels to be a stat block of its own.
    static func runs(in paragraphs: [String], sections: [Int], canCross: (_ section: Int, _ labelCount: Int) -> Bool) -> [Run] {
        var runs: [Run] = []
        var index = 0
        while index < paragraphs.count {
            guard isStatLine(paragraphs[index]) else {
                index += 1
                continue
            }
            let start = index
            var end = index
            var labels: Set<String> = []
            var gaps = 0
            var cursor = index
            while cursor < paragraphs.count {
                if cursor > start, sections[cursor] != sections[cursor - 1], !canCross(sections[cursor], labels.count) { break }
                if isStatLine(paragraphs[cursor]) {
                    labels.formUnion(Self.labels(in: paragraphs[cursor]))
                    end = cursor
                    gaps = 0
                } else if gaps < maximumGap, paragraphs[cursor].split(whereSeparator: \.isWhitespace).count <= maximumGapWords {
                    gaps += 1
                } else {
                    break
                }
                cursor += 1
            }
            if labels.count >= minimumLabels {
                runs.append(Run(range: start...end, labels: labels))
            }
            index = end + 1
        }
        return runs
    }
}
