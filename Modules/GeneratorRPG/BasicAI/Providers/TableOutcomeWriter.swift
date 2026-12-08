// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import FoundationModels
import NaturalLanguage
import os.log

/// Writes the result of a finished table generation for people with the on-device model: a short
/// name for what was generated and its details. A nested loot table gives "Beutetabelle E:
/// Rüstungen / Bonus + 1 / kein Effekt" in code; written, it reads "Rüstung" and "magisch +1".
public struct TableOutcomeWriter: TableOutcomeWriting {
    public init() {}

    /// Low, like the table summary: the same roll should read the same in every run.
    static let generationOptions = GenerationOptions(temperature: 0.3)

    /// Least probability of the dominant language before the entries count as written in it.
    static let minimumLanguageConfidence = 0.5

    /// Longest name kept. A longer one is a sentence or a list, not a name.
    static let maximumNameWords = 6

    public var isAvailable: Bool {
        SystemLanguageModel.default.availability == .available
    }

    public func readableOutcome(tableName: String, nodes: [TableOutcomeNode]) async throws -> TableReadableOutcome? {
        try AnalyzerRunner.requireModel()
        let material = Self.materialText(tableName: tableName, nodes: nodes)
        guard !material.isEmpty else { return nil }
        let language = await Self.language(of: material)
        let instructions = Self.instructions(language: language)
        let prompt = Self.prompt(material: material, language: language)

        let generation = try await AnalyzerRunner.run(subject: .table) {
            do {
                let session = LanguageModelSession(instructions: instructions)
                return try await session.respond(
                    to: prompt,
                    generating: TableOutcomeGeneration.self,
                    options: Self.generationOptions
                ).content
            } catch where FoundationModelsErrorHandler.Kind(error) == .guardrailViolation {
                // Measured: an NPC roll (Townsfolk, Dwarf, Blacksmith, a humming quirk) hit the
                // output guardrail in 5 of 5 runs, with or without "war" and "Race" in it; a
                // retry under the default guardrails did not help. Only the permissive mode lets
                // it through, and it covers plain-text answers only.
                Logger.generatorRPG.notice("Table outcome hit the guardrail, writing it as text under permissive guardrails")
                return try await Self.permissiveGeneration(instructions: instructions, prompt: prompt)
            }
        }
        guard let outcome = Self.cleaned(name: generation.name, content: generation.content) else {
            Logger.generatorRPG.notice("Table outcome writer returned no usable name, keeping the plain outcome")
            return nil
        }
        let things = Self.rolledThings(nodes)
        guard !Self.isGrounded(name: outcome.name, in: things + Self.directResults(nodes)) else {
            return outcome
        }
        // The name is about something else ("Magischer Schatz" for "Gegenstände"): the rolled thing
        // in the singular names the result, as the user asked ("Rüstungen" → "Rüstung").
        let name = try await singularName(of: things, language: language) ?? things.joined(separator: ", ")
        Logger.generatorRPG.debug("Table outcome name not grounded, using the rolled thing: \(outcome.name, privacy: .private) → \(name, privacy: .private)")
        return TableReadableOutcome(name: name, content: outcome.content)
    }

    // MARK: - Permissive text answer

    /// The answer layout of `permissiveGeneration`.
    static let textLayout = """
    Answer with exactly two lines and nothing else:
    Name: <the rolled thing in the singular>
    Content: <the details, joined by commas>
    """

    /// The outcome as two text lines under `.permissiveContentTransformations`, read back by
    /// `textOutcome(from:)`. Throws `declinedByModel` when the lines are missing, which is how a
    /// refusal reads.
    static func permissiveGeneration(instructions: String, prompt: String) async throws -> TableOutcomeGeneration {
        let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
        let session = LanguageModelSession(model: model, instructions: instructions)
        let text = try await session.respond(to: prompt + "\n\n" + textLayout, options: generationOptions).content
        guard let generation = textOutcome(from: text) else {
            throw PhotoSummaryAnalysisError.declinedByModel
        }
        return generation
    }

    /// The name and content in a "Name: … / Content: …" answer; labels also in German, any
    /// casing, Markdown bold cut. `nil` without a name line.
    static func textOutcome(from text: String) -> TableOutcomeGeneration? {
        var name: String?
        var content = ""
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.replacing("*", with: "").trimmingCharacters(in: .whitespaces)
            guard let colon = line.firstIndex(of: ":") else { continue }
            let label = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            switch label {
            case "name": name = value
            case "content", "inhalt", "details": content = value
            default: continue
            }
        }
        guard let name, !name.isEmpty else { return nil }
        return TableOutcomeGeneration(name: name, content: content)
    }

    // MARK: - Name grounding

    /// The results of the top table, which the name is about ("Rüstungen"); a top result left
    /// empty counts by its table title.
    static func rolledThings(_ nodes: [TableOutcomeNode]) -> [String] {
        nodes
            .map { clean($0.result).isEmpty ? strippedTitle($0.title) : clean($0.result) }
            .filter { !$0.isEmpty }
    }

    /// The results rolled directly for the rolled thing: a name may be more exact than the
    /// rolled thing with one of them ("Longsword" for "Weapons", "Rubin" for "Edelsteine").
    static func directResults(_ nodes: [TableOutcomeNode]) -> [String] {
        nodes.flatMap(\.children).map { clean($0.result) }.filter { !$0.isEmpty && !isNothing($0) }
    }

    /// Whether a word of `name` is a word of one of `sources` or a form of it: the same start
    /// for the length of the shorter word (at least three letters) and at most three letters
    /// longer or shorter ("Rüstung" / "Rüstungen", "Gegenstand" / "Gegenstände"). A compound
    /// that only starts with a source word ("Talentschatz" / "Talent") is no form of it.
    /// Measured: the model named "Gegenstände" with talent details "Magischer Schatz",
    /// "Magischer Effekt" or "Magischer Talentschatz" in every run.
    static func isGrounded(name: String, in sources: [String]) -> Bool {
        let sourceWords = sources.flatMap(words)
        return words(name).contains { word in
            sourceWords.contains { source in
                let shorter = min(word.count, source.count)
                guard shorter >= 3, abs(word.count - source.count) <= 3 else { return false }
                return word.prefix(shorter) == source.prefix(shorter)
            }
        }
    }

    private static func words(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split { !$0.isLetter }
            .map(String.init)
    }

    /// Greedy: a singular has one right answer.
    static let singularOptions = GenerationOptions(samplingMode: .greedy)

    /// `things` in the singular from a second, small generation ("Gegenstände" → "Gegenstand").
    /// `nil` when the generation fails or its answer is no form of `things`; only a cancellation
    /// is thrown.
    func singularName(of things: [String], language: String?) async throws -> String? {
        guard !things.isEmpty else { return nil }
        let phrase = things.joined(separator: ", ")
        let session = LanguageModelSession(instructions: """
        You give the singular of a word or phrase from a table of a tabletop role-playing game. \
        Keep its language and its words; only change a plural into the singular.
        \(UntrustedPromptText.instruction)
        """)
        let prompt = """
        \(UntrustedPromptText.fenced(phrase))

        Give the singular of this phrase\(language.map { " in \($0)" } ?? "").
        """
        do {
            let answer = try await session.respond(
                to: prompt, generating: TableOutcomeSingular.self, options: Self.singularOptions
            ).content.singular
            guard let singular = Self.cleaned(name: answer, content: "")?.name,
                  Self.isGrounded(name: singular, in: things) else { return nil }
            return singular
        } catch {
            try Task.checkCancellation()
            Logger.generatorRPG.notice("Table outcome singular failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    // MARK: - Prompt

    /// The roll as the model reads it best: the rolled thing (the results of the top table) with
    /// the kinds of its details (the titles of the tables below, codes like "E1:" cut, each kind
    /// once), then every result rolled below it as a flat list, depth first. Measured on the
    /// evaluation:
    /// - given the nested tree as indented "table → result" lines, the model named the result
    ///   after the deepest table ("Schleichen" for a +2 weapon with a sneaking bonus) and dropped
    ///   the shallow details in every run;
    /// - given the details as "- kind: result" lines, it copied the lines into the content;
    /// - with the kinds after the details, it dropped the first detail ("+2") and copied the kinds.
    /// Results that only say there is nothing (`isNothing`) are left out: the instruction alone
    /// kept "kein Effekt" in every run.
    static func materialText(tableName: String, nodes: [TableOutcomeNode]) -> String {
        let things = rolledThings(nodes)
        var kinds: [String] = []
        var details: [String] = []
        func appendDetails(of node: TableOutcomeNode) {
            for child in node.children {
                let kind = strippedTitle(child.title)
                let result = clean(child.result)
                if !result.isEmpty, !isNothing(result) {
                    details.append("- \(result)")
                    if !kind.isEmpty, !kinds.contains(where: { $0.caseInsensitiveCompare(kind) == .orderedSame }) {
                        kinds.append(kind)
                    }
                }
                appendDetails(of: child)
            }
        }
        nodes.forEach(appendDetails)

        var lines: [String] = []
        if !things.isEmpty {
            lines.append("Rolled: \(things.joined(separator: ", "))")
        }
        if !kinds.isEmpty {
            lines.append("Kinds of details: \(kinds.joined(separator: ", "))")
        }
        if !details.isEmpty {
            lines.append("Details:")
            lines.append(contentsOf: details)
        }
        return lines.joined(separator: "\n")
    }

    /// Words a result starts with when it says there is nothing ("kein Effekt", "none", "—").
    static let nothingWords: Set<String> = [
        "kein", "keine", "keiner", "keinen", "nichts", "none", "no", "nothing", "nil", "-", "–", "—"
    ]

    /// Whether `result` only says there is nothing: at most three words, the first a
    /// `nothingWords` word. "kein Bonus, aber 1 Effekt" says more and stays.
    static func isNothing(_ result: String) -> Bool {
        let words = result.lowercased().split { $0.isWhitespace || $0 == "," }
        guard let first = words.first, words.count <= 3 else { return false }
        return nothingWords.contains(String(first))
    }

    /// A table title without its leading code: "E1: Magische Effekte: Bonus" → "Magische
    /// Effekte: Bonus", "EBB1: Bonushöhe" → "Bonushöhe". Codes are 1 to 4 capitals with up to
    /// three digits; they mean nothing to the model and came back in the content.
    static func strippedTitle(_ title: String) -> String {
        clean(title.replacing(#/^\s*[A-ZÄÖÜ]{1,4}[0-9]{0,3}\s*:\s+/#, with: ""))
    }

    static func instructions(language: String?) -> String {
        """
        You write the result of a roll on random tables of a tabletop role-playing game as one \
        short item for the game master.
        The material names the rolled thing, the kinds of its details and the details rolled for \
        it.
        Give:
        - name: the rolled thing in the singular, in 1 to 4 words.
        - content: the details in a few short words, joined by commas. Keep every number, die and \
        bonus as written. Do not repeat the name, the kinds or the word "Details".
        \(languageRule(language))
        \(UntrustedPromptText.instruction)
        """
    }

    static func prompt(material: String, language: String?) -> String {
        """
        One roll:
        \(UntrustedPromptText.fenced(material))

        \(languageRule(language))
        """
    }

    /// Written in the language of the entries (user decision), named when the recognizer is sure
    /// of it: "the language of the material" alone made the model answer in English.
    static func languageRule(_ language: String?) -> String {
        if let language {
            "Write the name and the content in \(language), the language of the material."
        } else {
            "Write the name and the content in the language of the material."
        }
    }

    /// The English name ("German") of the language the material is written in, or nil when it is
    /// not clear. Off the caller's actor: the recognizer reads the whole text.
    @concurrent
    static func language(of text: String) async -> String? {
        let recognizer = NLLanguageRecognizer()
        // The English labels of `materialText` are not part of the entries.
        recognizer.processString(
            text.replacing("Rolled:", with: " ").replacing("Kinds of details:", with: " ").replacing("Details:", with: " ")
        )
        guard let best = recognizer.languageHypotheses(withMaximum: 2).max(by: { $0.value < $1.value }),
              best.value >= minimumLanguageConfidence else {
            return nil
        }
        return Locale(identifier: "en").localizedString(forLanguageCode: best.key.rawValue)
    }

    // MARK: - Output

    /// The generation as stored: quotes, labels ("Name:") and a final period cut, whitespace
    /// collapsed. `nil` without a name or with one longer than `maximumNameWords` words; an empty
    /// content is kept (every detail said "nothing").
    static func cleaned(name: String, content: String) -> TableReadableOutcome? {
        let name = clean(stripLabel(name, labels: ["name"]))
        let content = clean(stripLabel(content, labels: ["content", "inhalt", "details"]))
        guard !name.isEmpty,
              name.split(whereSeparator: \.isWhitespace).count <= maximumNameWords else {
            return nil
        }
        return TableReadableOutcome(name: name, content: content)
    }

    private static func stripLabel(_ text: String, labels: [String]) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for label in labels {
            let prefix = label + ":"
            if trimmed.lowercased().hasPrefix(prefix) {
                return String(trimmed.dropFirst(prefix.count))
            }
        }
        return trimmed
    }

    private static let quotes = CharacterSet(charactersIn: "\"'„“”‚‘’«»")

    private static func clean(_ text: String) -> String {
        var result = text
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
            .trimmingCharacters(in: quotes.union(.whitespaces))
        while result.hasSuffix(".") {
            result.removeLast()
        }
        return result.trimmingCharacters(in: quotes.union(.whitespaces))
    }
}

/// What the model writes for a finished table generation (`TableOutcomeWriter`).
@Generable(description: "A finished random table roll written as one short item")
struct TableOutcomeGeneration: Equatable, Sendable {
    @Guide(description: "The rolled thing in the singular, 1 to 4 words")
    var name: String
    @Guide(description: "The details in a few short words joined by commas")
    var content: String
}

/// A word or phrase in the singular (`TableOutcomeWriter.singularName`).
@Generable(description: "The singular of a word or phrase")
struct TableOutcomeSingular: Equatable, Sendable {
    @Guide(description: "The same word or phrase in the singular, in its language")
    var singular: String
}

#endif
