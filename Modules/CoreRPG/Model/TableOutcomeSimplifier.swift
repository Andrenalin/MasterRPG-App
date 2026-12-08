// @copyright André Trettin

import Foundation
import NaturalLanguage

/// A finished table generation written without Apple Intelligence: the rolled thing, linking its
/// entry, and its details, one unnamed group each; the tables and the words that only lead from
/// one table to the next are left out (user decision):
/// - "Beutetabelle M: Trank → T: Tränke: Allheilungstrank" is "[Allheilungstrank](…)" with "1";
/// - "Rüstung → R → RE: Schild, Metall-" with "E: Gegenstände → E3: Freiaktion → EA: Waffe
///   aufheben, Nur 1x/Kampf" is "[Metallschild](…)" with "Waffe aufheben, Nur 1x/Kampf";
/// - "Waffe → W → WN → Hammer" with only "E1: Bonus + 1" is "Magischer [Hammer](…)" with "+1".
public struct TableSimpleOutcome: Equatable, Hashable, Sendable {
    public init(thing: String, link: String?, details: [String] = [], language: String? = nil) {
        self.thing = thing
        self.link = link
        self.details = details
        self.language = language
    }

    /// The rolled thing in its spoken order ("Metallschild" for "Schild, Metall-").
    public let thing: String
    /// The address of the thing's entry; `nil` when unknown.
    public let link: String?
    /// The thing's details in roll order: a count ("d20"), what its entry says besides the name,
    /// its bonus ("+1"), one line per effect ("Standhaft +II").
    public let details: [String]
    /// The language code of the entries ("de") when the only detail is a bonus, else `nil`.
    public let language: String?

    /// The words for "magic" put before a lone bonus when the thing has no `magicName`, by
    /// language code; any other language shows the bonus alone.
    static let magicWords = ["de": "magisch", "en": "magic"]

    /// The bonus when it is the only detail: the thing is named magic for it ("+1").
    public var bonus: String? {
        guard details.count == 1, let detail = details.first else { return nil }
        return TableOutcomeSimplifier.bonusValue(detail)
    }

    /// The thing as a link to its entry, or the thing alone without a link.
    public var linkedThing: String {
        guard let link else { return thing }
        return "[\(LinkBuilder.escapedLabel(thing))](\(link))"
    }

    /// The outcome: the linked thing with "1" when nothing else is known, else with one group per
    /// detail. A lone bonus names the thing magic with `magicName` ("Magischer [Hammer](…)",
    /// from `TableOutcomeWriting.magicName(of:)`), used when it contains the thing; without it
    /// the bonus reads "magisch +1".
    public func readableOutcome(magicName: String? = nil) -> TableReadableOutcome {
        if let bonus {
            if let magicName, let range = magicName.range(of: thing, options: .caseInsensitive) {
                return TableReadableOutcome(name: magicName.replacingCharacters(in: range, with: linkedThing), content: bonus)
            }
            let word = language.flatMap { Self.magicWords[$0] }
            return TableReadableOutcome(name: linkedThing, content: word.map { "\($0) \(bonus)" } ?? bonus)
        }
        guard !details.isEmpty else {
            return TableReadableOutcome(name: linkedThing, content: "1")
        }
        return TableReadableOutcome(name: linkedThing, groups: details.map { TableReadableOutcome.Group(name: "", content: $0) })
    }
}

/// Finds the rolls that are written without Apple Intelligence (`TableSimpleOutcome`), and holds
/// the text rules the outcome writer shares with it.
public enum TableOutcomeSimplifier {
    /// Most words of a simple thing; a longer result says more than a name.
    static let maximumThingWords = 4

    /// Most results between the picked entry and its thing: a kind of the thing ("Waffe →
    /// Nahkampfwaffe ohne Klinge → Hammer"). Under two, the thing is a property of what was
    /// picked ("Gegenstände → Talent → +I → Heldenglück").
    static let maximumKinds = 1

    /// The simple outcome of `nodes` (`TableGenerationModel.readableOutcomeNodes`), or `nil` when
    /// the roll needs the outcome writer.
    ///
    /// The thing is where the first table the picked entry rolls ends: its last result ("R →
    /// RE: Schild, Metall-"), or the result whose further tables are only effects ("G: Ring →
    /// E: Gegenstände → …"). On the way at most `maximumKinds` results name its kind. An entry
    /// the next table completes takes its result into the thing ("Zauberstab mit" + "Feuerlanze");
    /// a label before a colon makes it a detail ("Elementar herbeirufen Element:" + "Wasser").
    /// From the thing's text come a count ("d20 Bogenpfeile"), the text in brackets or after a
    /// comma ("Gift (PW: 20, keine Abwehr)!") and a bonus ("Schutzring +2") as details.
    ///
    /// The other tables the picked entry rolls, and the effect tables under the thing, give one
    /// detail per chain of results (`effectDetails`). A table rolled straight by the picked entry
    /// must be a chain or a bonus: two plain results beside each other ("Race: Dwarf",
    /// "Occupation: Blacksmith") are no thing with details.
    public static func simpleOutcome(_ nodes: [TableOutcomeNode]) -> TableSimpleOutcome? {
        guard nodes.count == 1, let root = nodes.first, let first = root.children.first else { return nil }
        let rootWords = words(root.result)
        // "Waffen" under "Waffe", or an entry that only links the next tables ("Gegenstände").
        func isRouting(_ node: TableOutcomeNode) -> Bool {
            guard !node.children.isEmpty else { return false }
            let resultWords = words(node.result)
            return node.onlyLinksTables || (resultWords.count == 1 && rootWords.count == 1
                && isForm(resultWords[0], of: rootWords[0], compounds: false))
        }

        // The thing: down the first table while one table goes on.
        var node = first
        var kinds = 0
        var effects: [TableOutcomeNode] = []
        var thingText: String?
        while thingText == nil {
            let result = trimmed(node.result)
            guard !isRouting(node), !isNothing(result) else { return nil }
            let rest = node.children.filter { !isRouting($0) }
            effects += node.children.filter(isRouting)
            if rest.isEmpty {
                thingText = result
            } else if isCompletedByNextTable(result) {
                guard rest.count == 1, let completion = completedThing(result, by: rest[0]) else { return nil }
                thingText = completion
            } else {
                guard rest.count == 1, !isLeadIn(result), !repeatsChildTitle(node) else { return nil }
                if !result.isEmpty { kinds += 1 }
                node = rest[0]
            }
        }
        // A bonus is no thing: "Bonus +2" first is a roll on the effect tables alone.
        guard kinds <= maximumKinds, let thingText, bonusValue(thingText) == nil,
              let parsed = parsedThing(thingText) else { return nil }

        var details = parsed.details
        for branch in root.children.dropFirst() {
            if branch.children.isEmpty {
                let result = trimmed(branch.result)
                if result.isEmpty || isNothing(result) { continue }
                guard let bonus = bonusValue(result) else { return nil }
                details.append(bonus)
            } else {
                details += effectDetails(branch, isRouting: isRouting)
            }
        }
        for effect in effects {
            details += effectDetails(effect, isRouting: isRouting)
        }

        let outcome = TableSimpleOutcome(thing: parsed.thing, link: node.link, details: details)
        guard outcome.bonus != nil else { return outcome }
        return TableSimpleOutcome(thing: parsed.thing, link: node.link, details: details, language: language(of: nodes))
    }

    // MARK: - Thing

    /// The thing of an entry the next table completes, through the empty results under it:
    /// "Zauberstab mit" + "Feuerlanze" is "Zauberstab mit Feuerlanze"; "Elementar herbeirufen
    /// Element:" + "Wasser" is "Elementar herbeirufen (Element: Wasser)", read by `parsedThing`.
    static func completedThing(_ result: String, by child: TableOutcomeNode) -> String? {
        var leaf = child
        while trimmed(leaf.result).isEmpty, leaf.children.count == 1 {
            leaf = leaf.children[0]
        }
        let completion = trimmed(leaf.result)
        guard leaf.children.isEmpty, !completion.isEmpty else { return nil }
        guard result.hasSuffix(":") else { return "\(result) \(completion)" }
        var thingWords = result.dropLast().split(whereSeparator: \.isWhitespace)
        guard thingWords.count >= 2, let label = thingWords.popLast() else { return completion }
        return "\(thingWords.joined(separator: " ")) (\(label): \(completion))"
    }

    /// The thing's name and the details in its text, or `nil` when the name is no name
    /// (`isSimpleThing`): "d20 Bogenpfeile, nach 1. Treffer erlischt die Magie" is "Bogenpfeile"
    /// with "d20" and "nach 1. Treffer erlischt die Magie"; "Gift (PW: 20, keine Abwehr)!" is
    /// "Gift" with "PW: 20, keine Abwehr"; "Schutzring +2" is "Schutzring" with "+2".
    public static func parsedThing(_ text: String) -> (thing: String, details: [String])? {
        var thing = uninverted(trimmed(text))
        var details: [String] = []
        if let match = thing.wholeMatch(of: #/(\d*[dDwW]\d+|\d+)\s+(.+)/#) {
            details.append(String(match.output.1))
            thing = String(match.output.2)
        }
        if let match = thing.wholeMatch(of: #/(.+?)\s*\((.+)\)\s*!?/#) {
            thing = String(match.output.1)
            details.append(trimmed(String(match.output.2)))
        } else if let comma = thing.firstRange(of: ", ") {
            details.append(trimmed(String(thing[comma.upperBound...])))
            thing = String(thing[..<comma.lowerBound])
        }
        if let match = thing.wholeMatch(of: #/(.+?)\s+([+-]\d+)/#) {
            thing = String(match.output.1)
            details.append(String(match.output.2))
        }
        thing = trimmed(thing)
        guard isSimpleThing(thing), bonusValue(thing) == nil else { return nil }
        return (thing, details)
    }

    /// Whether `thing` is a name: at most `maximumThingWords` words of letters, hyphens and
    /// apostrophes.
    static func isSimpleThing(_ thing: String) -> Bool {
        let words = thing.split(whereSeparator: \.isWhitespace)
        return !words.isEmpty && words.count <= maximumThingWords
            && words.allSatisfy { $0.allSatisfy { $0.isLetter || "-'’".contains($0) } }
    }

    // MARK: - Effects

    /// One detail per chain of results under `node`, leaving out the results that only lead on:
    /// results that say there is nothing ("kein Effekt"), lead-ins (`isLeadIn`: "2 Effekte"),
    /// entries that only choose the next tables (`isRouting`: "Gegenstände") and results that
    /// repeat the next table's title (`repeatsChildTitle`: "Freiaktion" for "EA: Freiaktion").
    /// The results of tables rolled side by side end one detail ("Kampfwert" → "Schießen", "+2
    /// Bonus" is "Schießen +2"); what is left before them leads it ("Zauber normal eingebettet:
    /// Schutzschild"). A bonus or rank comes last ("Standhaft +II").
    public static func effectDetails(_ node: TableOutcomeNode, isRouting: (TableOutcomeNode) -> Bool) -> [String] {
        func details(_ node: TableOutcomeNode, kept: [String]) -> [String] {
            let result = trimmed(node.result)
            if node.children.isEmpty {
                guard !result.isEmpty, !isNothing(result) else { return [] }
                return [detail(kept: kept, values: [result])]
            }
            var kept = kept
            if !result.isEmpty, !isNothing(result), !isLeadIn(result), !isRouting(node), !repeatsChildTitle(node) {
                kept.append(result)
            }
            if !isRouting(node), node.children.allSatisfy(\.children.isEmpty) {
                let values = node.children.map { trimmed($0.result) }.filter { !$0.isEmpty && !isNothing($0) }
                return values.isEmpty ? [] : [detail(kept: kept, values: values)]
            }
            return node.children.flatMap { details($0, kept: kept) }
        }
        return details(node, kept: [])
    }

    /// One detail from the results `kept` on the way and the `values` that end it.
    static func detail(kept: [String], values: [String]) -> String {
        let kept = kept.map(normalized)
        let values = values.map(normalized)
        let trailing = (kept + values).filter(isRankOrBonus)
        var text = values.filter { !isRankOrBonus($0) }.joined(separator: ", ")
        let lead = kept.filter { !isRankOrBonus($0) }
        if !lead.isEmpty {
            text = lead.joined(separator: " ") + (text.isEmpty ? "" : ": \(text)")
        }
        return ([text] + trailing).filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// A bonus as "+2" ("+2 Bonus", "Bonus + 2"), a list label in spoken order, else `text`.
    private static func normalized(_ text: String) -> String {
        bonusValue(text) ?? uninverted(text)
    }

    /// Whether `text` is a bonus ("+2") or a rank ("+II").
    static func isRankOrBonus(_ text: String) -> Bool {
        bonusValue(text) != nil || text.wholeMatch(of: #/[+-]\s*[IVX]+/#) != nil
    }

    /// Whether a result only leads to the tables it rolled: it counts them ("2 Effekte") or
    /// starts with a word for nothing ("kein Bonus, aber 1 Effekt").
    public static func isLeadIn(_ result: String) -> Bool {
        if result.wholeMatch(of: #/\d+\s+\p{L}+/#) != nil { return true }
        guard let first = result.lowercased().split(whereSeparator: { $0.isWhitespace || $0 == "," }).first else { return false }
        return nothingWords.contains(String(first))
    }

    /// Whether every word of the result of `node` is in the title of a table it rolled:
    /// "Freiaktion" for "EA: Freiaktion", "Talent" for "ET: Talente". The table says it again.
    public static func repeatsChildTitle(_ node: TableOutcomeNode) -> Bool {
        let resultWords = words(node.result)
        guard !resultWords.isEmpty else { return false }
        return node.children.contains { child in
            let titleWords = words(strippedTitle(child.title))
            return resultWords.allSatisfy { word in titleWords.contains { isForm(word, of: $0, compounds: false) } }
        }
    }

    // MARK: - Bonus, completion, language

    /// The bonus a result gives, written as "+1": "Bonus + 1", "Bonus +2", "+3", "+2 Bonus",
    /// "-1". `nil` for anything else.
    public static func bonusValue(_ result: String) -> String? {
        guard let match = trimmed(result).wholeMatch(of: #/(?i)(?:bonus\s*)?([+-])\s*(\d+)(?:\s*bonus)?/#) else { return nil }
        return "\(match.output.1)\(match.output.2)"
    }

    /// Whether the table a result rolls completes it: it ends with a colon ("Element:") or a
    /// `linkingWords` word ("Zauberstab mit").
    public static func isCompletedByNextTable(_ result: String) -> Bool {
        if result.hasSuffix(":") { return true }
        guard let last = result.split(whereSeparator: \.isWhitespace).last else { return false }
        return linkingWords.contains(last.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil))
    }

    /// The language code ("de") of the titles and results of `nodes`, or `nil` when it is not
    /// clear. The titles count too: the results alone are a few words.
    static func language(of nodes: [TableOutcomeNode]) -> String? {
        func texts(_ node: TableOutcomeNode) -> [String] {
            [node.title, node.result] + node.children.flatMap(texts)
        }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(nodes.flatMap(texts).joined(separator: "\n"))
        guard let best = recognizer.languageHypotheses(withMaximum: 2).max(by: { $0.value < $1.value }),
              best.value >= 0.5 else { return nil }
        return best.key.rawValue
    }

    // MARK: - Shared text rules

    /// Words an entry ends with when the table it links completes it ("Zauberstab mit [Z: Zauber]"),
    /// folded ("für" is "fur").
    public static let linkingWords: Set<String> = ["mit", "von", "aus", "gegen", "fur", "with", "of", "for", "against"]

    /// Words a result starts with when it says there is nothing ("kein Effekt", "none", "—").
    public static let nothingWords: Set<String> = [
        "kein", "keine", "keiner", "keinen", "nichts", "none", "no", "nothing", "nil", "-", "–", "—"
    ]

    /// Whether `result` only says there is nothing: at most three words, the first a
    /// `nothingWords` word. "kein Bonus, aber 1 Effekt" says more and stays.
    public static func isNothing(_ result: String) -> Bool {
        let words = result.lowercased().split { $0.isWhitespace || $0 == "," }
        guard let first = words.first, words.count <= 3 else { return false }
        return nothingWords.contains(String(first))
    }

    /// A list label in its spoken order: "Schwert, Kurz-" → "Kurzschwert", "Heiltrank, großer" →
    /// "Großer Heiltrank". Measured: the model copied "Schild, Metall-" into the name in every run.
    /// Only a single noun with a hyphenated prefix or an inflected adjective is turned; anything
    /// longer stays as written.
    public static func uninverted(_ text: String) -> String {
        if let match = text.wholeMatch(of: #/(\p{Lu}\p{L}+),\s*(\p{Lu}\p{L}+)-/#) {
            return "\(match.output.2)\(match.output.1.lowercased())"
        }
        if let match = text.wholeMatch(of: #/(\p{Lu}\p{L}+),\s*(\p{Ll}\p{L}+(?:er|es|en|e))/#) {
            let adjective = String(match.output.2)
            return "\(adjective.prefix(1).uppercased())\(adjective.dropFirst()) \(match.output.1)"
        }
        return text
    }

    /// A table title without its leading code: "EA: Freiaktion" → "Freiaktion".
    static func strippedTitle(_ title: String) -> String {
        trimmed(title.replacing(#/^\s*[A-ZÄÖÜ]{1,4}[0-9]{0,3}\s*:\s+/#, with: ""))
    }

    /// The words of `text`, folded ("Rüstungen" → "rustungen").
    public static func words(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split { !$0.isLetter }
            .map(String.init)
    }

    /// Whether `word` is `source` or a form of it: the same start for the length of the shorter
    /// word (at least three letters) and at most three letters longer or shorter ("Rüstung" /
    /// "Rüstungen"). With `compounds`, a compound ending in `source` counts too ("Kurzschwert" /
    /// "Schwert"). Both folded (`words`).
    public static func isForm(_ word: String, of source: String, compounds: Bool) -> Bool {
        let shorter = min(word.count, source.count)
        if shorter >= 3, abs(word.count - source.count) <= 3, word.prefix(shorter) == source.prefix(shorter) {
            return true
        }
        return compounds && source.count >= 4 && word.count > source.count && word.hasSuffix(source)
    }

    private static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
