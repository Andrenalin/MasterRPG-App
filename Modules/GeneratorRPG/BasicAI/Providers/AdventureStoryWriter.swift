// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import NaturalLanguage
import os.log

/// What the writer of a conversation is asked: who the party talks to, and what the talk may give away.
public struct AdventureTalkRequest: Sendable, Equatable {
    public var adventureTitle: String
    public var hook: String
    public var tone: String
    public var villageName: String
    /// Who is talked to ("the host of the inn Red Stag").
    public var role: String
    /// The place the story leads to from this village, with what happens there.
    public var placeName: String
    public var placeSummary: String
    public var clue: String
    public var language: String
    public var model: AdventureWriterModel

    public init(
        adventureTitle: String, hook: String, tone: String, villageName: String, role: String, placeName: String, placeSummary: String,
        clue: String, language: String, model: AdventureWriterModel
    ) {
        self.adventureTitle = adventureTitle
        self.hook = hook
        self.tone = tone
        self.villageName = villageName
        self.role = role
        self.placeName = placeName
        self.placeSummary = placeSummary
        self.clue = clue
        self.language = language
        self.model = model
    }
}

/// A conversation with ready questions. What the model did not give is `nil` or missing; the adventure then uses its own words.
public struct AdventureTalk: Sendable, Equatable {
    public struct Exchange: Sendable, Equatable {
        public var question: String
        public var answer: String

        public init(question: String, answer: String) {
            self.question = question
            self.answer = answer
        }
    }

    public var person: String?
    public var greeting: String?
    public var exchanges: [Exchange] = []
    /// What is only told when the party persuades the person.
    public var secret: String?
    /// What the person says when it does not.
    public var refusal: String?

    public init() {}
}

/// What the writer of a place's scenes is asked.
public struct AdventureSceneRequest: Sendable, Equatable {
    public var adventureTitle: String
    public var hook: String
    public var tone: String
    public var villageName: String
    public var placeName: String
    /// The kind of place ("crypt").
    public var place: String
    public var placeSummary: String
    public var foes: String
    public var clue: String
    public var language: String
    public var model: AdventureWriterModel

    public init(
        adventureTitle: String, hook: String, tone: String, villageName: String, placeName: String, place: String, placeSummary: String,
        foes: String, clue: String, language: String, model: AdventureWriterModel
    ) {
        self.adventureTitle = adventureTitle
        self.hook = hook
        self.tone = tone
        self.villageName = villageName
        self.placeName = placeName
        self.place = place
        self.placeSummary = placeSummary
        self.foes = foes
        self.clue = clue
        self.language = language
        self.model = model
    }
}

/// The scenes around one place of a story: the way there, something beside it, something in the village, the entrance and what
/// is hidden. A field the model did not give is `nil`.
public struct AdventureScenes: Sendable, Equatable {
    public var road: String?
    public var roadSuccess: String?
    public var roadFailure: String?
    public var detourName: String?
    public var detour: String?
    public var clueName: String?
    public var clueText: String?
    public var approach: String?
    public var trapFound: String?
    public var trapSprung: String?
    public var quietEntry: String?
    public var noticed: String?
    public var hiddenFound: String?
    public var hiddenMissed: String?

    public init() {}

    /// The fields the model gave.
    public var written: [String] {
        [
            road, roadSuccess, roadFailure, detourName, detour, clueName, clueText, approach, trapFound, trapSprung, quietEntry,
            noticed, hiddenFound, hiddenMissed
        ].compactMap(\.self)
    }
}

/// Writes the conversations and scenes of a Solo Game. The structure of the story, and every check with its difficulty, is
/// the generator's: the writer only gives the words. A request that fails throws an `AdventureWriterFailure`.
public struct AdventureStoryWriter: Sendable {
    public init() {}

    /// The small model now and then answers in English or in a form nothing can be read from: it is asked once more. What is
    /// in another language than the story's is never taken; the story has plain words then.
    public func talk(_ request: AdventureTalkRequest) async throws -> AdventureTalk {
        var best = AdventureTalk()
        for _ in 0..<2 {
            let talk = Self.parseTalk(try await answer(
                instructions: Self.instructions(request.language), prompt: Self.prompt(request), model: request.model
            ))
            let text = talk.exchanges.map { "\($0.question) \($0.answer)" }.joined(separator: " ")
            guard Self.isWritten(text, in: request.language) else { continue }
            if talk.exchanges.count >= 3, talk.person != nil { return talk }
            if talk.exchanges.count > best.exchanges.count { best = talk }
        }
        return best
    }

    public func scenes(_ request: AdventureSceneRequest) async throws -> AdventureScenes {
        var best = AdventureScenes()
        for _ in 0..<2 {
            let scenes = Self.parseScenes(try await answer(
                instructions: Self.instructions(request.language), prompt: Self.prompt(request), model: request.model
            ))
            guard Self.isWritten(scenes.written.joined(separator: " "), in: request.language) else { continue }
            if scenes.written.count >= 10 { return scenes }
            if scenes.written.count > best.written.count { best = scenes }
        }
        return best
    }

    /// Whether `text` reads as the language with the English name `language`; a language not known here counts as yes.
    static func isWritten(_ text: String, in language: String) -> Bool {
        guard !text.isEmpty else { return false }
        guard let wanted = OutputLanguage.named(language)?.locale.language.languageCode?.identifier else { return true }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard let found = recognizer.dominantLanguage?.rawValue else { return true }
        return found.hasPrefix(wanted)
    }

    private func answer(instructions: String, prompt: String, model: AdventureWriterModel) async throws -> String {
        do {
            return try await model.respond(instructions: instructions, prompt: prompt)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            Logger.generatorRPG.notice("Adventure story writer: request failed: \(error.localizedDescription, privacy: .private)")
            throw AdventureWriterFailure(error)
        }
    }

    static func instructions(_ language: String) -> String {
        """
        You help prepare a solo adventure that is played like a gamebook. You write short, concrete and vivid sentences. The party \
        is a group: speak to it as "you" in the plural ("ihr" in German). Write in \(language). Keep the labels of the lines \
        (Person, Road, …) in English. Never ask for a dice roll and never name a difficulty: the game does that.
        \(UntrustedPromptText.instruction)
        """
    }

    static func prompt(_ request: AdventureTalkRequest) -> String {
        let story = UntrustedPromptText.storyBlock([
            "Adventure: \(request.adventureTitle) (\(request.tone)).",
            "Story: \(request.hook)",
            "In \(request.villageName) the party talks to \(request.role). The story leads to \"\(request.placeName)\": "
                + "\(request.placeSummary) Clue: \(request.clue)"
        ])
        return """
        \(story)

        Write the conversation, one line each, exactly in this form and nothing else:
        Person: <the person's name and trade, at most 6 words>
        Greeting: <one sentence: how the person receives the party, with what they say>
        Question 1: <a question the party asks, at most 10 words>
        Answer 1: <the person's answer, one or two sentences>
        Question 2: <another question, at most 10 words>
        Answer 2: <one or two sentences>
        Question 3: <another question, at most 10 words>
        Answer 3: <one or two sentences>
        Question 4: <another question, at most 10 words>
        Answer 4: <one or two sentences>
        Secret: <what the person only tells when persuaded: useful for "\(request.placeName)", two sentences>
        Refusal: <what the person says when the party fails to persuade them, one sentence>

        \(languageReminder(request.language))
        """
    }

    static func prompt(_ request: AdventureSceneRequest) -> String {
        let story = UntrustedPromptText.storyBlock([
            "Adventure: \(request.adventureTitle) (\(request.tone)).",
            "Story: \(request.hook)",
            "The party travels to \(request.villageName), where \"\(request.placeName)\" (a \(request.place)) is: \(request.placeSummary)",
            "Foes there: \(request.foes) Clue: \(request.clue)"
        ])
        return """
        \(story)

        Write these scenes, one line each, exactly in this form and nothing else:
        Road: <two sentences: something that happens on the way to \(request.villageName)>
        Road success: <one sentence: the party handles it well>
        Road failure: <one sentence: it goes badly, the journey goes on>
        Detour name: <something beside the road worth a look, at most 5 words>
        Detour: <two sentences: what the party finds there>
        Clue name: <something in \(request.villageName) worth a look, at most 5 words>
        Clue text: <two sentences: what the party learns from it>
        Approach: <two sentences: the party reaches \(request.placeName) and sees the way in>
        Trap found: <one sentence: a hidden trap the party notices>
        Trap sprung: <one sentence: the trap the party did not notice goes off>
        Quiet entry: <one sentence: the lock or bar opens without a sound>
        Noticed: <one sentence: getting in makes noise and someone inside hears it>
        Hidden found: <one sentence: a hidden stash the party finds after the fight>
        Hidden missed: <one sentence: the party finds nothing more>

        \(languageReminder(request.language))
        """
    }

    /// Said last, where the small model still hears it: an English word about who is talked to made it answer in English.
    private static func languageReminder(_ language: String) -> String {
        "Every text after a label is in \(language), whatever the language of these instructions. The labels stay in English."
    }

    static func parseTalk(_ answer: String) -> AdventureTalk {
        let numbers = 1...4
        let labels = ["Person", "Greeting", "Secret", "Refusal"] + numbers.flatMap { ["Question \($0)", "Answer \($0)"] }
        // The small model translates the labels now and then although it is told not to.
        let german = [
            "Begrüßung": "Greeting", "Geheimnis": "Secret", "Verweigerung": "Refusal", "Ablehnung": "Refusal", "Frage": "Question",
            "Antwort": "Answer"
        ]
        var fields = AdventureAnswerText.fields(
            in: answer,
            labels: labels + german.keys.filter { $0 != "Frage" && $0 != "Antwort" }
                + numbers.flatMap { ["Frage \($0)", "Antwort \($0)"] }
        )
        for (label, english) in german {
            for suffix in [""] + numbers.map({ " \($0)" }) where fields[english + suffix] == nil {
                fields[english + suffix] = fields[label + suffix]
            }
        }
        var talk = AdventureTalk()
        talk.person = Self.person(fields["Person"])
        talk.greeting = AdventureAnswerText.sentence(fields["Greeting"])
        talk.exchanges = numbers.compactMap { number in
            guard let question = AdventureAnswerText.sentence(fields["Question \(number)"], limit: 120),
                  let reply = AdventureAnswerText.sentence(fields["Answer \(number)"]) else { return nil }
            return AdventureTalk.Exchange(question: question, answer: reply)
        }
        talk.secret = AdventureAnswerText.sentence(fields["Secret"])
        talk.refusal = AdventureAnswerText.sentence(fields["Refusal"])
        return talk
    }

    /// Who is talked to, short enough for a button: what follows a comma or a dash tells more about them, and the quotes around
    /// the name of an inn are often left open.
    private static func person(_ field: String?) -> String? {
        guard let field else { return nil }
        let first = field.split(separator: ",").first.map(String.init) ?? field
        let name = (first.components(separatedBy: " – ").first ?? first)
            .filter { !"\"“”„«»".contains($0) }
        return AdventureAnswerText.sentence(name, limit: 60)?.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
    }

    static func parseScenes(_ answer: String) -> AdventureScenes {
        let labels = [
            "Road", "Road success", "Road failure", "Detour name", "Detour", "Clue name", "Clue text", "Approach", "Trap found",
            "Trap sprung", "Quiet entry", "Noticed", "Hidden found", "Hidden missed"
        ]
        let fields = AdventureAnswerText.fields(in: answer, labels: labels)
        func text(_ label: String) -> String? { AdventureAnswerText.sentence(fields[label]) }
        func name(_ label: String) -> String? {
            AdventureAnswerText.sentence(fields[label], limit: 60)?.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        }
        var scenes = AdventureScenes()
        scenes.road = text("Road")
        scenes.roadSuccess = text("Road success")
        scenes.roadFailure = text("Road failure")
        scenes.detourName = name("Detour name")
        scenes.detour = text("Detour")
        scenes.clueName = name("Clue name")
        scenes.clueText = text("Clue text")
        scenes.approach = text("Approach")
        scenes.trapFound = text("Trap found")
        scenes.trapSprung = text("Trap sprung")
        scenes.quietEntry = text("Quiet entry")
        scenes.noticed = text("Noticed")
        scenes.hiddenFound = text("Hidden found")
        scenes.hiddenMissed = text("Hidden missed")
        return scenes
    }
}

#endif
