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
    /// Private Cloud Compute cannot be used on this device now.
    case unavailable
    /// The daily requests are used up.
    case quotaReached
    /// The model answered, but nothing in the answer could be used.
    case nothingUsable
}

/// Writes the steps of a chapter: with Private Cloud Compute (`write`), or without a model from the headings (`plainSteps`).
public enum RulePdfStepWriter {
    static let maximumSteps = 40
    /// The most table names a request lists.
    static let maximumTables = 80

    public static var isAvailable: Bool {
        if #available(anyAppleOS 27.0, *) {
            return PrivateCloudComputeLanguageModel().availability == .available
        }
        return false
    }

    public static func write(_ chapter: RulePdfChapter, tables: [RulePdfTableName], language: OutputLanguage) async throws -> [RulePdfStep] {
        try Task.checkCancellation()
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
        let steps = steps(from: answer, paragraphCount: chapter.paragraphs.count, tables: Set(listedTables(tables, in: chapter)))
        guard !steps.isEmpty else { throw RulePdfStepError.nothingUsable }
        return steps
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
        step really uses. Write only what the chapter says and invent nothing. Leave out examples, descriptions, background and \
        advice that are no step. Write in \(language.englishName).
        \(UntrustedPromptText.instruction)
        """
    }

    static func prompt(_ chapter: RulePdfChapter, tables: [RulePdfTableName]) -> String {
        var lines = [
            chapter.kind == .creation
                ? "The chapter is about creating a new character."
                : "The chapter is about experience and what a character gains with a new level.",
        ]
        let listed = listedTables(tables, in: chapter)
        if !listed.isEmpty {
            lines.append("")
            lines.append("Tables of the book (number, name, page):")
            lines.append(UntrustedPromptText.fenced(listed.map { "\($0): \(tables[$0].name), page \(tables[$0].page)" }.joined(separator: "\n")))
        }
        lines.append("")
        lines.append("The paragraphs of the chapter, each with its number in brackets:")
        lines.append(UntrustedPromptText.fenced(
            chapter.paragraphs.indices.map { "[\($0)] \(chapter.paragraphs[$0].text)" }.joined(separator: "\n")
        ))
        lines.append("")
        lines.append("Write the steps of this chapter.")
        return lines.joined(separator: "\n")
    }

    /// The tables a step of the chapter can use: those on its pages first, then those its text names that share their name
    /// with none on its pages (a price list further back), up to `maximumTables`. A table from elsewhere in the book is no
    /// choice of this chapter.
    static func listedTables(_ tables: [RulePdfTableName], in chapter: RulePdfChapter) -> [Int] {
        let pages = chapter.firstPage...max(chapter.firstPage, chapter.lastPage)
        let near = tables.indices.filter { pages.contains(tables[$0].page) }
        let nearNames = Set(near.map { tables[$0].name.lowercased() })
        let words = chapter.paragraphs.map(\.text).joined(separator: "\n")
        let named = tables.indices.filter {
            !pages.contains(tables[$0].page) && !nearNames.contains(tables[$0].name.lowercased()) && isNamed(tables[$0].name, in: words)
        }
        return Array((near + named).prefix(maximumTables))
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
    static func steps(from answer: GeneratedRuleSteps, paragraphCount: Int, tables: Set<Int>) -> [RulePdfStep] {
        answer.steps.prefix(maximumSteps).compactMap { step in
            let title = step.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let text = step.instruction.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty || !text.isEmpty else { return nil }
            return RulePdfStep(
                title: title,
                text: text,
                paragraphs: unique(step.paragraphs.filter { (0..<paragraphCount).contains($0) }),
                tables: unique(step.tables.filter { tables.contains($0) })
            )
        }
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
