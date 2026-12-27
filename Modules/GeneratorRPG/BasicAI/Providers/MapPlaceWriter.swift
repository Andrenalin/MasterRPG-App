// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import os.log

/// What the writing model is asked about a village, city or landscape: the place and the numbered spots on its map.
public struct MapPlaceWriterRequest: Sendable, Equatable {
    public struct Spot: Sendable, Equatable {
        public var number: Int
        /// What it is, in English ("tavern", "town").
        public var kind: String

        public init(number: Int, kind: String) {
            self.number = number
            self.kind = kind
        }
    }

    /// "village", "city" or the kind of land.
    public var place: String
    /// When the game is set ("the present day").
    public var setting: String
    /// What the game master wrote about the place; may be empty. Untrusted text.
    public var idea: String
    /// The name the game master typed; empty lets the model name the place.
    public var name: String
    /// The English name of the language to write in.
    public var language: String
    public var spots: [Spot]
    public var model: AdventureWriterModel

    public init(
        place: String, setting: String, idea: String, name: String, language: String, spots: [Spot], model: AdventureWriterModel
    ) {
        self.place = place
        self.setting = setting
        self.idea = idea
        self.name = name
        self.language = language
        self.spots = spots
        self.model = model
    }
}

public struct MapPlaceWriterResult: Sendable, Equatable {
    public struct Spot: Sendable, Equatable {
        /// "The Lucky Devil"
        public var name: String
        /// Who runs or leads it; may be empty.
        public var host: String
        /// The host's people or trade ("dwarf"); may be empty.
        public var people: String
        /// What it offers, with a rumour.
        public var text: String

        public init(name: String, host: String = "", people: String = "", text: String) {
            self.name = name
            self.host = host
            self.people = people
            self.text = text
        }
    }

    public var title: String?
    public var summary: String?
    /// By number. A spot the model did not describe well is left out.
    public var spots: [Int: Spot]
    /// The numbers that were asked for and not described: they keep the generator's own words.
    public var missing: [Int]
    /// What the first request that failed said; `nil` when every request got an answer.
    public var failure: String?

    public init(title: String? = nil, summary: String? = nil, spots: [Int: Spot] = [:], missing: [Int] = [], failure: String? = nil) {
        self.title = title
        self.summary = summary
        self.spots = spots
        self.missing = missing
        self.failure = failure
    }
}

/// Names and describes the important places of a generated map with the model the game master chose, and only that one.
/// Nothing here fails: what the model cannot write stays with the generator's own tables.
public struct MapPlaceWriter: Sendable {
    public init() {}

    public func write(_ request: MapPlaceWriterRequest) async throws -> MapPlaceWriterResult {
        var result = MapPlaceWriterResult()
        do {
            // Before the first request: a model that does not write the language would fail every one of them.
            try await request.model.check(languageNamed: request.language)
        } catch {
            result.failure = error.localizedDescription
            result.missing = request.spots.map(\.number)
            return result
        }
        let size = request.model == .onDevice ? 5 : 12
        // A second round for what the first one left out: the small model often skips a line or two.
        rounds: for round in 0..<2 {
            let wanted = request.spots.filter { result.spots[$0.number] == nil }
            if round > 0, wanted.isEmpty { break }
            for start in stride(from: 0, to: wanted.count, by: size) {
                try Task.checkCancellation()
                let chunk = Array(wanted[start..<min(start + size, wanted.count)])
                do {
                    let answer = try await request.model.respond(
                        instructions: Self.instructions(request),
                        prompt: Self.prompt(request, describing: chunk, namesPlace: result.title == nil, taken: result.spots.values.map(\.name))
                    )
                    Self.merge(Self.parse(answer, wanted: Set(chunk.map(\.number))), into: &result)
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    result.failure = result.failure ?? error.localizedDescription
                    Logger.generatorRPG.notice("Map place writer: request failed: \(error.localizedDescription, privacy: .private)")
                    if AdventureWriterFailure(error).stopsTheRun { break rounds }
                }
            }
        }
        try Task.checkCancellation()
        result.missing = request.spots.map(\.number).filter { result.spots[$0] == nil }
        return result
    }

    // MARK: - Wording

    static func instructions(_ request: MapPlaceWriterRequest) -> String {
        """
        You help a game master prepare a tabletop role-playing game. You name the important places on a map and say who runs \
        each and what it offers. Every place keeps its kind. Give each a memorable proper name, a host or leader with a \
        fitting personal name and their people or trade, and one or two sentences with what it is known for and a rumor the \
        game master can use. No two places or hosts have the same name. Never write numbers into names or descriptions. \
        Write in \(request.language).
        \(UntrustedPromptText.instruction)
        """
    }

    static func prompt(
        _ request: MapPlaceWriterRequest, describing chunk: [MapPlaceWriterRequest.Spot], namesPlace: Bool, taken: [String]
    ) -> String {
        var lines = ["The map shows a \(request.place). The game is set in \(request.setting)."]
        let name = request.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let idea = UntrustedPromptText.withoutOrders(request.idea).trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty || !idea.isEmpty {
            lines.append("What the game master says about it:")
            lines.append(UntrustedPromptText.fenced(String([name, idea].filter { !$0.isEmpty }.joined(separator: ". ").prefix(300))))
        }
        lines.append("")
        lines.append("The places to write about:")
        lines += chunk.map { "\($0.number): \($0.kind)" }
        if !taken.isEmpty { lines.append("Names already used, do not repeat them: " + taken.sorted().joined(separator: ", ")) }
        lines.append("")
        lines.append("Answer in exactly this layout and nothing else:")
        if namesPlace {
            lines.append("Title: <a proper name for the whole \(request.place)>")
            lines.append("Summary: <one sentence about it>")
        }
        lines.append("<number> | <name of the place> | <name of the host or leader> | <their people or trade> | <one or two sentences>")
        lines.append("One line for each number.")
        return lines.joined(separator: "\n")
    }

    // MARK: - Reading the answer

    /// The title, summary and place lines of an answer. A line is kept only when its number was asked for and its name and
    /// text look like a name and a description.
    static func parse(_ answer: String, wanted: Set<Int>) -> MapPlaceWriterResult {
        var result = MapPlaceWriterResult()
        for rawLine in answer.split(whereSeparator: \.isNewline) {
            let line = AdventureAnswerText.cleanedLine(rawLine)
            if let value = AdventureAnswerText.value(of: line, label: "title") {
                let title = AdventureAnswerText.field(value)
                if (1...6).contains(AdventureAnswerText.wordCount(title)), result.title == nil { result.title = title }
                continue
            }
            if let value = AdventureAnswerText.value(of: line, label: "summary") {
                let summary = AdventureAnswerText.field(value)
                if !summary.isEmpty, summary.count <= 300, result.summary == nil { result.summary = summary }
                continue
            }
            let parts = line.split(separator: "|", maxSplits: 4, omittingEmptySubsequences: false).map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            // The small model often copies the angle brackets of the layout: "<6>".
            guard parts.count == 5, let number = Int(parts[0].trimmingCharacters(in: .punctuationCharacters.union(.symbols))),
                  wanted.contains(number) else { continue }
            let name = AdventureAnswerText.capitalizingFirstLetter(AdventureAnswerText.field(parts[1]))
            let host = AdventureAnswerText.field(parts[2])
            let people = AdventureAnswerText.field(parts[3])
            let text = AdventureAnswerText.field(parts[4])
            guard (1...7).contains(AdventureAnswerText.wordCount(name)), name.count <= 56, !text.isEmpty, text.count <= 500,
                  result.spots[number] == nil else { continue }
            result.spots[number] = MapPlaceWriterResult.Spot(
                name: name,
                host: AdventureAnswerText.isNothing(host) || host.count > 60 ? "" : host,
                people: AdventureAnswerText.isNothing(people) || people.count > 60 ? "" : people,
                text: text
            )
        }
        return result
    }

    private static func merge(_ part: MapPlaceWriterResult, into result: inout MapPlaceWriterResult) {
        if result.title == nil { result.title = part.title }
        if result.summary == nil { result.summary = part.summary }
        for (number, spot) in part.spots where result.spots[number] == nil { result.spots[number] = spot }
    }
}

#endif
