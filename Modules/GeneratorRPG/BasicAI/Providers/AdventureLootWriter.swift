// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import os.log

/// What the loot writer is asked: the adventure, and how many things the table holds.
public struct AdventureLootRequest: Sendable, Equatable {
    public var adventureTitle: String
    public var hook: String
    public var tone: String
    /// The names of the places of the adventure.
    public var places: [String]
    public var count: Int
    public var language: String
    public var model: AdventureWriterModel

    public init(adventureTitle: String, hook: String, tone: String, places: [String], count: Int = 12, language: String, model: AdventureWriterModel) {
        self.adventureTitle = adventureTitle
        self.hook = hook
        self.tone = tone
        self.places = places
        self.count = count
        self.language = language
        self.model = model
    }
}

/// Writes the entries of the adventure's loot Table: small finds, coins and the odd treasure that fit the story. The loot a
/// room needs for the plot is not in it: that is the encounter writer's.
public struct AdventureLootWriter: Sendable {
    public init() {}

    static let fewest = 6

    /// The loot entries; empty when the model gave too few usable lines (the table is an extra, so this is no error). A request
    /// that fails throws an `AdventureWriterFailure`, so the caller can say what is missing.
    public func write(_ request: AdventureLootRequest) async throws -> [String] {
        do {
            let answer = try await request.model.respond(instructions: Self.instructions(request), prompt: Self.prompt(request))
            let entries = Self.parse(answer, limit: request.count)
            return entries.count >= Self.fewest ? entries : []
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            Logger.generatorRPG.notice("Adventure loot writer: request failed: \(error.localizedDescription, privacy: .private)")
            throw AdventureWriterFailure(error)
        }
    }

    static func instructions(_ request: AdventureLootRequest) -> String {
        """
        You help a game master prepare a tabletop role-playing adventure. You write a table of loot the party can find: small \
        finds, coins, useful things and now and then a treasure, all fitting the story. Every entry is one short line with no \
        numbers of game rules. Write in \(request.language).
        \(UntrustedPromptText.instruction)
        """
    }

    static func prompt(_ request: AdventureLootRequest) -> String {
        var story = [
            "Adventure: \(request.adventureTitle). Tone: \(request.tone).",
            "Story: \(request.hook)"
        ]
        if !request.places.isEmpty { story.append("Places: " + request.places.joined(separator: ", ")) }
        var lines = [UntrustedPromptText.storyBlock(story), ""]
        lines.append("Write \(request.count) different loot entries, from poor to rich, one per line, nothing else.")
        return lines.joined(separator: "\n")
    }

    /// One entry per line, without bullets and numbers; lines that are no short entry are dropped, and so are doubles.
    static func parse(_ answer: String, limit: Int) -> [String] {
        var entries: [String] = []
        var seen: Set<String> = []
        for rawLine in answer.split(whereSeparator: \.isNewline) {
            var line = AdventureAnswerText.cleanedLine(rawLine)
            if let match = line.prefixMatch(of: #/\d{1,2}\s*[.):]\s*/#) { line = String(line[match.range.upperBound...]) }
            line = AdventureAnswerText.field(line).trimmingCharacters(in: CharacterSet(charactersIn: ". "))
            guard !line.isEmpty, line.count <= 120, (1...16).contains(AdventureAnswerText.wordCount(line)),
                  !line.hasSuffix(":"), seen.insert(line.lowercased()).inserted else { continue }
            entries.append(AdventureAnswerText.capitalizingFirstLetter(line))
            if entries.count == limit { break }
        }
        return entries
    }
}

#endif
