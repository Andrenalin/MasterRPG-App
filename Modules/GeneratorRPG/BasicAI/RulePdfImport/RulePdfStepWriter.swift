// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import FoundationModels
import os.log

/// One step of creating a Character or of a level-up.
public struct RulePdfStep: Sendable, Equatable {
    public var title: String
    public var text: String
    /// Indices into the paragraphs of the chapter the step was taken from.
    public var paragraphs: [Int]
    /// Indices into the tables given to the writer that the step refers to.
    public var tables: [Int]

    public init(title: String, text: String, paragraphs: [Int] = [], tables: [Int] = []) {
        self.title = title
        self.text = text
        self.paragraphs = paragraphs
        self.tables = tables
    }
}

/// A table of the book a step can refer to.
public struct RulePdfTableName: Sendable, Equatable {
    public var name: String
    public var page: Int

    public init(name: String, page: Int) {
        self.name = name
        self.page = page
    }
}

public enum RulePdfStepError: Error, Equatable, Sendable {
    /// The chosen model cannot be used on this device now.
    case unavailable
    /// The daily requests of Private Cloud Compute are used up.
    case quotaReached
    /// The model answered, but nothing in the answer could be used.
    case nothingUsable
}

/// The steps a model wrote for a chapter.
public struct RulePdfDraft: Sendable, Equatable {
    public var steps: [RulePdfStep]
    /// The model could not write a part of the chapter: the steps of that part are its text as it stands in the book.
    public var isPartlyPlain: Bool

    public init(steps: [RulePdfStep], isPartlyPlain: Bool = false) {
        self.steps = steps
        self.isPartlyPlain = isPartlyPlain
    }
}

/// Writes the steps of a chapter: with the model the user chose (`write`), or without one from the headings (`plainSteps`).
public enum RulePdfStepWriter {
    static let maximumSteps = 40
    /// The most table names a request lists.
    static let maximumTables = 80
    /// The on-device model has a small context: the chapter goes to it in pieces of this many letters, with few tables.
    static let onDeviceLength = 3_000
    static let onDeviceTables = 20

    /// There is no silent switch from one model to the other.
    public static func write(
        _ chapter: RulePdfChapter, tables: [RulePdfTableName], language: OutputLanguage, model: AdventureWriterModel
    ) async throws -> RulePdfDraft {
        try Task.checkCancellation()
        guard model.isAvailable else { throw RulePdfStepError.unavailable }
        switch model {
        case .onDevice:
            let instructions = instructions(language: language)
            return try await draftInPieces(chapter, tables: tables) { prompt in
                // Permissive: a rulebook speaks of fights and death, which reads as "sensitive" to the default guardrails.
                let session = LanguageModelSession(
                    model: SystemLanguageModel(guardrails: .permissiveContentTransformations), instructions: instructions
                )
                return try await session.respond(to: prompt, generating: GeneratedRuleSteps.self, options: GenerationOptions(temperature: 0.3)).content
            }
        case .privateCloud:
            return try await privateCloudDraft(chapter, tables: tables, language: language)
        }
    }

    /// The chapter in pieces the small model can take, each written on its own. A piece that is still too long is halved, and
    /// one the model fails on is kept as it is written.
    static func draftInPieces(
        _ chapter: RulePdfChapter, tables: [RulePdfTableName], respond: (String) async throws -> GeneratedRuleSteps
    ) async throws -> RulePdfDraft {
        var waiting = pieces(of: chapter.paragraphs, length: onDeviceLength)
        var written: [RulePdfStep] = []
        var answered = 0
        var isPartlyPlain = false
        while !waiting.isEmpty {
            try Task.checkCancellation()
            let numbers = waiting.removeFirst()
            var part = chapter
            part.paragraphs = numbers.map { chapter.paragraphs[$0] }
            do {
                let answer = try await respond(prompt(part, tables: tables, numbers: numbers, maximumTables: onDeviceTables))
                written += steps(
                    from: answer, paragraphs: Set(numbers), tables: Set(listedTables(tables, in: part, maximum: onDeviceTables))
                )
                answered += 1
            } catch is CancellationError {
                throw CancellationError()
            } catch where numbers.count > 1 && ConversationEngine.isContextOverflow(error) {
                let half = numbers.count / 2
                waiting.insert(contentsOf: [Array(numbers[..<half]), Array(numbers[half...])], at: 0)
            } catch {
                try Task.checkCancellation()
                Logger.generatorRPG.notice("Rule steps: on-device request failed: \(String(describing: error), privacy: .public)")
                written += plainSteps(part, tables: tables).map { step in
                    var step = step
                    step.paragraphs = step.paragraphs.map { numbers[$0] }
                    return step
                }
                isPartlyPlain = true
            }
        }
        guard answered > 0, !written.isEmpty else { throw RulePdfStepError.nothingUsable }
        return RulePdfDraft(steps: written, isPartlyPlain: isPartlyPlain)
    }

    /// The numbers of the paragraphs in pieces of at most `length` letters, cut before a heading where that is possible.
    static func pieces(of paragraphs: [RulePdfParagraph], length: Int) -> [[Int]] {
        // A heading (or several in a row) with the text under it.
        var sections: [[Int]] = []
        for (index, paragraph) in paragraphs.enumerated() {
            if sections.isEmpty || (paragraph.isTitle && !paragraphs[index - 1].isTitle) {
                sections.append([index])
            } else {
                sections[sections.count - 1].append(index)
            }
        }
        func letters(_ numbers: [Int]) -> Int { numbers.reduce(0) { $0 + paragraphs[$1].text.count } }
        var pieces: [[Int]] = []
        var piece: [Int] = []
        func add(_ numbers: [Int]) {
            if !piece.isEmpty, letters(piece) + letters(numbers) > length {
                pieces.append(piece)
                piece = []
            }
            piece += numbers
        }
        for section in sections {
            if letters(section) > length {
                for number in section { add([number]) }
            } else {
                add(section)
            }
        }
        if !piece.isEmpty { pieces.append(piece) }
        return pieces
    }

    private static func privateCloudDraft(
        _ chapter: RulePdfChapter, tables: [RulePdfTableName], language: OutputLanguage
    ) async throws -> RulePdfDraft {
        guard #available(anyAppleOS 27.0, *) else { throw RulePdfStepError.unavailable }
        let model = PrivateCloudComputeLanguageModel()
        guard model.availability == .available else { throw RulePdfStepError.unavailable }
        guard !model.quotaUsage.isLimitReached else { throw RulePdfStepError.quotaReached }
        let prompt = prompt(chapter, tables: tables)
        let answer: GeneratedRuleSteps
        do {
            answer = try await respond(model, instructions: instructions(language: language), prompt: prompt)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // The model refuses an answer that repeats too much of the book ("recitation"): one more try, in keywords.
            try Task.checkCancellation()
            answer = try await respond(model, instructions: instructions(language: language, keywordsOnly: true), prompt: prompt)
        }
        let steps = steps(from: answer, paragraphs: Set(chapter.paragraphs.indices), tables: Set(listedTables(tables, in: chapter)))
        guard !steps.isEmpty else { throw RulePdfStepError.nothingUsable }
        return RulePdfDraft(steps: steps)
    }

    @available(anyAppleOS 27.0, *)
    private static func respond(
        _ model: PrivateCloudComputeLanguageModel, instructions: String, prompt: String
    ) async throws -> GeneratedRuleSteps {
        let session = LanguageModelSession(model: model, instructions: instructions)
        do {
            return try await session.respond(to: prompt, generating: GeneratedRuleSteps.self, options: GenerationOptions(temperature: 0.5)).content
        } catch {
            Logger.generatorRPG.notice("Rule steps: Private Cloud Compute request failed: \(String(describing: error), privacy: .public)")
            throw error
        }
    }

    // MARK: - Wording

    static func instructions(language: OutputLanguage, keywordsOnly: Bool = false) -> String {
        let length = keywordsOnly
            ? "Write each step as a short note of at most twenty words: keywords, numbers and limits only."
            : "A step says in one or two short sentences what to do, with every number and limit the book gives for it."
        return """
        You read a chapter of the rulebook of a tabletop role-playing game and note its procedure as the steps a game master \
        follows, in the order of the book. \(length) Say everything in your own words and never repeat a sentence of the book. \
        Never copy the rows of a table or a list into a step: refer to the table by its number, and only to a table that the \
        step really uses. Write only what the chapter says and invent nothing. Leave out examples, descriptions, background, \
        advice and the fields of a form to fill in, which are no steps. Never write the number of a paragraph or of a table into \
        a title or a step. Write in \(language.englishName).
        \(UntrustedPromptText.instruction)
        """
    }

    /// - Parameter numbers: what each paragraph is called, for a piece of a chapter; its own place when `nil`.
    static func prompt(
        _ chapter: RulePdfChapter, tables: [RulePdfTableName], numbers: [Int]? = nil, maximumTables: Int = maximumTables
    ) -> String {
        var lines = [
            chapter.kind == .creation
                ? "The chapter is about creating a new character."
                : "The chapter is about experience and what a character gains with a new level.",
        ]
        let listed = listedTables(tables, in: chapter, maximum: maximumTables)
        if !listed.isEmpty {
            lines.append("")
            lines.append("Tables of the book (number, name, page):")
            lines.append(UntrustedPromptText.fenced(listed.map { "\($0): \(tables[$0].name), page \(tables[$0].page)" }.joined(separator: "\n")))
        }
        lines.append("")
        lines.append("The paragraphs of the chapter, each with its number in brackets:")
        lines.append(UntrustedPromptText.fenced(
            chapter.paragraphs.indices.map { "[\(numbers?[$0] ?? $0)] \(chapter.paragraphs[$0].text)" }.joined(separator: "\n")
        ))
        lines.append("")
        lines.append("Write the steps of this chapter.")
        return lines.joined(separator: "\n")
    }

    /// The tables a step of the chapter can use: those on its pages first, then those its text names that share their name
    /// with none on its pages (a price list further back), up to `maximumTables`. A table from elsewhere in the book is no
    /// choice of this chapter.
    static func listedTables(_ tables: [RulePdfTableName], in chapter: RulePdfChapter, maximum: Int = maximumTables) -> [Int] {
        let pages = chapter.firstPage...max(chapter.firstPage, chapter.lastPage)
        let near = tables.indices.filter { pages.contains(tables[$0].page) }
        let nearNames = Set(near.map { tables[$0].name.lowercased() })
        let words = chapter.paragraphs.map(\.text).joined(separator: "\n")
        let named = tables.indices.filter {
            !pages.contains(tables[$0].page) && !nearNames.contains(tables[$0].name.lowercased()) && isNamed(tables[$0].name, in: words)
        }
        return Array((near + named).prefix(maximum))
    }

    /// Whether `text` has `name` as words of its own. A short name ("LP") stands in too many places to mean a table.
    static func isNamed(_ name: String, in text: String) -> Bool {
        guard name.count >= 4 else { return false }
        var start = text.startIndex
        while let range = text.range(of: name, options: [.caseInsensitive], range: start..<text.endIndex) {
            let before = range.lowerBound == text.startIndex ? nil : text[text.index(before: range.lowerBound)]
            let after = range.upperBound < text.endIndex ? text[range.upperBound] : nil
            if before?.isLetter != true, after?.isLetter != true { return true }
            start = range.upperBound
        }
        return false
    }

    /// The answer without empty steps and without numbers that stand for nothing; `tables` are the ones it was offered.
    static func steps(from answer: GeneratedRuleSteps, paragraphs: Set<Int>, tables: Set<Int>) -> [RulePdfStep] {
        answer.steps.prefix(maximumSteps).compactMap { step in
            let title = step.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let (text, cited) = withoutNumbers(step.instruction.trimmingCharacters(in: .whitespacesAndNewlines), of: paragraphs)
            guard !title.isEmpty || !text.isEmpty else { return nil }
            return RulePdfStep(
                title: title,
                text: text,
                paragraphs: unique(step.paragraphs.filter { paragraphs.contains($0) } + cited),
                tables: unique(step.tables.filter { tables.contains($0) })
            )
        }
    }

    /// The small model writes the numbers of the paragraphs into the step ("… kostet 1 TP. (113)"). Numbers in brackets at
    /// the end that are all paragraphs it was given are taken out and count as the source of the step.
    static func withoutNumbers(_ text: String, of paragraphs: Set<Int>) -> (text: String, numbers: [Int]) {
        var text = text
        var numbers: [Int] = []
        while let match = text.firstMatch(of: #/\s*[\(\[]\s*(\d+(?:\s*,\s*\d+)*)\s*[\)\]](\.?)$/#) {
            let found = match.1.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            guard !found.isEmpty, found.allSatisfy(paragraphs.contains) else { break }
            numbers = found + numbers
            let end = match.2
            text = String(text[..<match.range.lowerBound])
            if !end.isEmpty, !text.hasSuffix(".") { text += end }
        }
        return (text, numbers)
    }

    private static func unique(_ numbers: [Int]) -> [Int] {
        var seen = Set<Int>()
        return numbers.filter { seen.insert($0).inserted }
    }

    // MARK: - Without a model

    /// The chapter as it is written: a step for each heading with the text under it, and the tables that text names.
    public static func plainSteps(_ chapter: RulePdfChapter, tables: [RulePdfTableName]) -> [RulePdfStep] {
        var steps: [RulePdfStep] = []
        for (index, paragraph) in chapter.paragraphs.enumerated() {
            if paragraph.isTitle {
                // A heading with nothing under it yet goes on in the next one.
                if let last = steps.last, last.text.isEmpty {
                    // A running header repeats the title of the page: it is said once.
                    if last.title.localizedCaseInsensitiveCompare(paragraph.text) != .orderedSame {
                        steps[steps.count - 1].title = [last.title, paragraph.text].filter { !$0.isEmpty }.joined(separator: " – ")
                    }
                    steps[steps.count - 1].paragraphs.append(index)
                } else {
                    steps.append(RulePdfStep(title: paragraph.text, text: "", paragraphs: [index]))
                }
            } else {
                if steps.isEmpty { steps.append(RulePdfStep(title: chapter.title, text: "")) }
                let last = steps.count - 1
                steps[last].text = [steps[last].text, paragraph.text].filter { !$0.isEmpty }.joined(separator: "\n\n")
                steps[last].paragraphs.append(index)
            }
        }
        let listed = listedTables(tables, in: chapter).sorted()
        for index in steps.indices {
            let words = steps[index].title + "\n" + steps[index].text
            steps[index].tables = listed.filter { isNamed(tables[$0].name, in: words) }
        }
        return steps
    }
}

@Generable
struct GeneratedRuleSteps {
    @Guide(description: "The steps in the order of the book")
    var steps: [GeneratedRuleStep]
}

@Generable
struct GeneratedRuleStep {
    @Guide(description: "A short name of the step, two to five words")
    var title: String
    @Guide(description: "What to do, with the numbers and limits of the book")
    var instruction: String
    @Guide(description: "The numbers of the paragraphs the step is taken from")
    var paragraphs: [Int]
    @Guide(description: "The numbers of the tables the step rolls or chooses on, empty when none")
    var tables: [Int]
}

#endif
