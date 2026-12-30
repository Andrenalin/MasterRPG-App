// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import os.log

/// What the choice writer is asked: the story, and where the party starts.
public struct AdventureChoiceRequest: Sendable, Equatable {
    public var adventureTitle: String
    public var hook: String
    public var type: String
    public var tone: String
    /// Where the party starts ("tavern with an inn").
    public var startPlace: String
    /// The first place the story leads to, with what happens there.
    public var firstPlaceName: String
    public var firstPlaceSummary: String
    public var language: String
    public var model: AdventureWriterModel

    public init(
        adventureTitle: String, hook: String, type: String, tone: String, startPlace: String, firstPlaceName: String,
        firstPlaceSummary: String, language: String, model: AdventureWriterModel
    ) {
        self.adventureTitle = adventureTitle
        self.hook = hook
        self.type = type
        self.tone = tone
        self.startPlace = startPlace
        self.firstPlaceName = firstPlaceName
        self.firstPlaceSummary = firstPlaceSummary
        self.language = language
        self.model = model
    }
}

/// The words of the first decision of a story. A field the model did not give is `nil`; the adventure then uses its own plain words.
public struct AdventureChoiceTexts: Sendable, Equatable {
    /// The three choices of the first decision: straight to the first place, look around first, give up.
    public var choices: [String?] = [nil, nil, nil]
    /// What the party learns when it looks around first.
    public var scene: String?
    /// The two choices after it: to the first place, give up.
    public var answers: [String?] = [nil, nil]
    /// The ending of a party that gives up.
    public var walkAway: String?
    /// The ending of a party that flees from a fight.
    public var flee: String?

    public init() {}

    public var isEmpty: Bool {
        choices.allSatisfy { $0 == nil } && scene == nil && answers.allSatisfy { $0 == nil } && walkAway == nil && flee == nil
    }
}

/// Writes what is said at the first decision of a Co-Master story: the choices where the party starts ("order food", "speak to the
/// host", "run away"), a short scene when it looks around, and the endings of a party that gives up or flees. Everything else of
/// the story's tree is built from the outline. When the model gives nothing usable the result is empty (no error): the story
/// has plain words for every field. A request that fails throws an `AdventureWriterFailure`.
public struct AdventureChoiceWriter: Sendable {
    public init() {}

    public func write(_ request: AdventureChoiceRequest) async throws -> AdventureChoiceTexts {
        do {
            let answer = try await request.model.respond(instructions: Self.instructions(request), prompt: Self.prompt(request))
            return Self.parse(answer)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            Logger.generatorRPG.notice("Adventure choice writer: request failed: \(error.localizedDescription, privacy: .private)")
            throw AdventureWriterFailure(error)
        }
    }

    static func instructions(_ request: AdventureChoiceRequest) -> String {
        """
        You help prepare a solo adventure that is played like a gamebook: the reader chooses what happens next. You write the \
        first decision of the story, short and vivid, in the second person. Write in \(request.language). Keep the labels of the \
        lines (Choice 1, Scene, …) in English.
        \(UntrustedPromptText.instruction)
        """
    }

    static func prompt(_ request: AdventureChoiceRequest) -> String {
        let place = request.startPlace.isEmpty ? "the starting place" : "a \(request.startPlace)"
        let story = UntrustedPromptText.storyBlock([
            "Adventure: \(request.adventureTitle) (\(request.type), \(request.tone)).",
            "Story: \(request.hook)",
            "The party starts in \(place). Next it can go to \"\(request.firstPlaceName)\": \(request.firstPlaceSummary)"
        ])
        return """
        \(story)

        Write the first decision, one line each, exactly in this form and nothing else:
        Choice 1: <what the party does to go straight to \(request.firstPlaceName), at most 8 words>
        Choice 2: <something to do first in \(place), like talking to someone or ordering something, at most 8 words>
        Choice 3: <giving up and leaving, at most 8 words>
        Scene: <two sentences: what the party learns when it does choice 2>
        Answer 1: <a choice after the scene that leads to \(request.firstPlaceName), at most 8 words>
        Answer 2: <a choice after the scene that gives up, at most 8 words>
        Walk away: <two sentences: the ending of a party that gives up>
        Flee: <two sentences: the ending of a party that runs away from a fight>
        """
    }

    private static let labels = ["Choice 1", "Choice 2", "Choice 3", "Scene", "Answer 1", "Answer 2", "Walk away", "Flee"]

    /// The fields of the answer. A field may run over several lines: a line without a label belongs to the field before it.
    static func parse(_ answer: String) -> AdventureChoiceTexts {
        var fields: [(label: String, value: String)] = []
        for rawLine in answer.split(whereSeparator: \.isNewline) {
            let line = AdventureAnswerText.cleanedLine(rawLine)
            if let label = labels.first(where: { AdventureAnswerText.value(of: line, label: $0) != nil }),
               let value = AdventureAnswerText.value(of: line, label: label) {
                fields.append((label, value))
            } else if !fields.isEmpty, !line.isEmpty {
                fields[fields.count - 1].value += " " + line
            }
        }
        func text(_ label: String, limit: Int) -> String? {
            guard let value = fields.first(where: { $0.label == label })?.value else { return nil }
            let text = AdventureAnswerText.field(value.trimmingCharacters(in: .whitespacesAndNewlines))
            guard !AdventureAnswerText.isNothing(text), text.count <= limit else { return nil }
            return AdventureAnswerText.capitalizingFirstLetter(text)
        }
        func choice(_ label: String) -> String? {
            text(label, limit: 90).map(short)?.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        }
        var texts = AdventureChoiceTexts()
        texts.choices = [choice("Choice 1"), choice("Choice 2"), choice("Choice 3")]
        texts.answers = [choice("Answer 1"), choice("Answer 2")]
        // The small model often goes on counting "Choice" after the scene instead of writing the two answers: the first
        // of those leads on, the last gives up.
        let afterScene = fields.drop { $0.label != "Scene" }.filter { $0.label.hasPrefix("Choice") }
        if texts.answers.allSatisfy({ $0 == nil }), afterScene.count >= 2 {
            texts.answers = [afterScene.first, afterScene.last].map { field in
                let text = AdventureAnswerText.field(field?.value.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
                guard !AdventureAnswerText.isNothing(text), text.count <= 90 else { return nil }
                return AdventureAnswerText.capitalizingFirstLetter(short(text)).trimmingCharacters(in: CharacterSet(charactersIn: "."))
            }
        }
        texts.scene = text("Scene", limit: 700)
        texts.walkAway = text("Walk away", limit: 700)
        texts.flee = text("Flee", limit: 700)
        return texts
    }

    /// A choice of more than ten words without what follows its first clause ("…, to calm down").
    private static func short(_ choice: String) -> String {
        guard AdventureAnswerText.wordCount(choice) > 10,
              let clause = choice.firstMatch(of: #/,\s|;\s|\s[–-]\s|\s?—/#) else { return choice }
        let head = String(choice[..<clause.range.lowerBound])
        return AdventureAnswerText.wordCount(head) >= 3 ? head : choice
    }
}

#endif
