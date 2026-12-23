// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import os.log

/// A kind of place the map generator can build, as the outline writer is told about it.
public struct AdventurePlaceChoice: Sendable, Equatable, Hashable {
    /// The English name the model writes in its answer ("tavern with an inn").
    public var name: String
    /// A few words on what the place is, to help the model choose.
    public var blurb: String

    public init(name: String, blurb: String) {
        self.name = name
        self.blurb = blurb
    }
}

/// What the outline writer is asked: the kind of adventure and the game master's wishes. All words are English; only the
/// language of the answer follows the app.
public struct AdventureOutlineRequest: Sendable, Equatable {
    /// "mystery investigation"
    public var type: String
    /// "dark and eerie"
    public var tone: String
    /// "deadly"
    public var danger: String
    public var locationCount: Int
    /// The place the adventure starts in ("tavern with an inn"); empty when the model may choose. It is always the first
    /// location.
    public var startPlace: String
    /// The places the locations may be.
    public var places: [AdventurePlaceChoice]
    /// What the game master wrote; may be empty. Untrusted text.
    public var idea: String
    /// The English name of the language to write in.
    public var language: String
    public var model: AdventureWriterModel

    public init(
        type: String, tone: String, danger: String, locationCount: Int, startPlace: String, places: [AdventurePlaceChoice],
        idea: String, language: String, model: AdventureWriterModel
    ) {
        self.type = type
        self.tone = tone
        self.danger = danger
        self.locationCount = locationCount
        self.startPlace = startPlace
        self.places = places
        self.idea = idea
        self.language = language
        self.model = model
    }
}

/// The outline of an adventure: its story and the places it leads through, before any map is made.
public struct AdventureOutline: Sendable, Equatable {
    public struct Location: Sendable, Equatable, Identifiable {
        public var id: UUID
        /// One of the request's places (`AdventurePlaceChoice.name`).
        public var place: String
        public var name: String
        /// What happens here.
        public var summary: String
        /// The enemies and people met here, in a few words; what the creatures are chosen by.
        public var foes: String
        /// The clue or item found here that leads on; may be empty.
        public var clue: String

        public init(id: UUID = UUID(), place: String, name: String, summary: String, foes: String = "", clue: String = "") {
            self.id = id
            self.place = place
            self.name = name
            self.summary = summary
            self.foes = foes
            self.clue = clue
        }
    }

    public var title: String
    /// The hook: what draws the party in.
    public var hook: String
    public var locations: [Location]
    /// How the adventure can be solved.
    public var ending: String

    public init(title: String, hook: String, locations: [Location], ending: String) {
        self.title = title
        self.hook = hook
        self.locations = locations
        self.ending = ending
    }
}

/// Writes the outline of an adventure with the model the game master chose. It asks twice at most; when the model gives no
/// usable location, it throws `AdventureWriterError.nothingUsable`.
public struct AdventureOutlineWriter: Sendable {
    public init() {}

    private static let attempts = 2

    public func write(_ request: AdventureOutlineRequest) async throws -> AdventureOutline {
        // Before the first request: a model that does not write the language would fail every one of them.
        try await request.model.check(languageNamed: request.language)
        for _ in 0..<Self.attempts {
            do {
                let answer = try await request.model.respond(
                    instructions: Self.instructions(request), prompt: Self.prompt(request)
                )
                if let outline = Self.parse(answer, request: request) { return outline }
            } catch is CancellationError {
                throw CancellationError()
            } catch AdventureWriterError.unavailable {
                throw AdventureWriterError.unavailable
            } catch {
                Logger.generatorRPG.notice("Adventure outline writer: request failed: \(error.localizedDescription, privacy: .private)")
                let failure = AdventureWriterFailure(error)
                if failure.stopsTheRun { throw failure }
            }
        }
        throw AdventureWriterError.nothingUsable
    }

    /// A new location for the place `index` of `outline`, in the same story. `nil` when the model gave nothing usable.
    public func rewrite(location index: Int, of outline: AdventureOutline, request: AdventureOutlineRequest) async throws -> AdventureOutline.Location? {
        guard outline.locations.indices.contains(index) else { return nil }
        let prompt = Self.prompt(request, rewriting: index, in: outline)
        var changed = request
        changed.locationCount = outline.locations.count
        for _ in 0..<Self.attempts {
            do {
                let answer = try await request.model.respond(instructions: Self.instructions(changed), prompt: prompt, temperature: 1.0)
                let parsed = Self.parse(answer, request: changed, allowsMissingStory: true)
                if let location = parsed?.locations.first { return location }
            } catch is CancellationError {
                throw CancellationError()
            } catch AdventureWriterError.unavailable {
                throw AdventureWriterError.unavailable
            } catch {
                Logger.generatorRPG.notice("Adventure outline writer: rewrite failed: \(error.localizedDescription, privacy: .private)")
                let failure = AdventureWriterFailure(error)
                if failure.stopsTheRun { throw failure }
            }
        }
        return nil
    }

    // MARK: - Wording

    static func instructions(_ request: AdventureOutlineRequest) -> String {
        """
        You help a game master prepare a tabletop role-playing adventure. You plan the story and the places the party visits. \
        Every place is one of the allowed kinds of place, so that a map can be drawn for it. Give each place a short name, say \
        what happens there, who or what the party meets there and what clue or item leads them to the next place. The clues \
        connect the places into one story that can be solved. Write in \(request.language). Keep the labels of the lines (Title, \
        Hook, Ending) and the kinds of place in English, as they are given.
        \(UntrustedPromptText.instruction)
        """
    }

    static func prompt(_ request: AdventureOutlineRequest) -> String {
        var lines = [
            "Plan an adventure of this type: \(request.type).",
            "Tone: \(request.tone). Danger for the party: \(request.danger).",
            "It has exactly \(request.locationCount) places."
        ]
        if request.startPlace.isEmpty {
            lines.append("The first place is where the party starts.")
        } else {
            lines.append("The first place is where the party starts, and it is a \(request.startPlace).")
        }
        lines.append(contentsOf: placeLines(request))
        let idea = request.idea.trimmingCharacters(in: .whitespacesAndNewlines)
        if !idea.isEmpty {
            lines.append("What the game master has in mind:")
            lines.append(UntrustedPromptText.fenced(String(idea.prefix(400))))
        }
        lines.append("")
        lines.append(contentsOf: layoutLines)
        return lines.joined(separator: "\n")
    }

    private static func prompt(_ request: AdventureOutlineRequest, rewriting index: Int, in outline: AdventureOutline) -> String {
        var lines = [
            "An adventure of this type is planned: \(request.type). Tone: \(request.tone). Danger for the party: \(request.danger).",
            "Title: \(outline.title)",
            "Hook: \(outline.hook)",
            "Its places:"
        ]
        for (position, location) in outline.locations.enumerated() {
            let marker = position == index ? " (this one is replaced)" : ""
            lines.append("\(position + 1) | \(location.place) | \(location.name) | \(location.summary)\(marker)")
        }
        lines.append(contentsOf: placeLines(request))
        lines.append("")
        lines.append("Write a different place \(index + 1) that fits the story and leads on to the next place.")
        lines.append("Answer with exactly one line and nothing else:")
        lines.append("<number> | <kind of place> | <name of the place> | <what happens here> | <foes and people met here> | <clue or item that leads on>")
        return lines.joined(separator: "\n")
    }

    private static func placeLines(_ request: AdventureOutlineRequest) -> [String] {
        var lines = ["The kind of place must be one of these, written as given:"]
        for place in request.places { lines.append("- \(place.name): \(place.blurb)") }
        return lines
    }

    private static var layoutLines: [String] {
        [
            "Answer in exactly this layout and nothing else:",
            "Title: <a short title for the adventure>",
            "Hook: <two or three sentences: what draws the party in>",
            "<number> | <kind of place> | <name of the place> | <what happens here, one or two sentences> | <foes and people met here, in a few words> | <clue or item that leads on, in a few words>",
            "Ending: <one or two sentences: how the adventure is solved>",
            "One line per place, numbered from 1. Use a dash when a field has nothing."
        ]
    }

    // MARK: - Reading the answer

    /// The outline of an answer, or `nil` when no location is usable. A location line is kept only when its place is one the
    /// request allowed and its name and text look like a name and a text. Locations beyond the number asked for are dropped.
    static func parse(_ answer: String, request: AdventureOutlineRequest, allowsMissingStory: Bool = false) -> AdventureOutline? {
        var title: String?
        var hook: String?
        var ending: String?
        var locations: [AdventureOutline.Location] = []
        for rawLine in answer.split(whereSeparator: \.isNewline) {
            let line = AdventureAnswerText.cleanedLine(rawLine)
            if let value = AdventureAnswerText.value(of: line, label: "title") {
                let text = AdventureAnswerText.field(value)
                if (1...10).contains(AdventureAnswerText.wordCount(text)), title == nil { title = text }
                continue
            }
            if let value = AdventureAnswerText.value(of: line, label: "hook") {
                let text = AdventureAnswerText.field(value)
                if !text.isEmpty, text.count <= 600, hook == nil { hook = text }
                continue
            }
            if let value = AdventureAnswerText.value(of: line, label: "ending") {
                let text = AdventureAnswerText.field(value)
                if !text.isEmpty, text.count <= 600, ending == nil { ending = text }
                continue
            }
            let parts = line.split(separator: "|", omittingEmptySubsequences: false).map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard parts.count >= 4, parts.count <= 6, Int(parts[0].trimmingCharacters(in: .punctuationCharacters)) != nil,
                  let place = allowedPlace(parts[1], in: request.places) else { continue }
            let name = AdventureAnswerText.capitalizingFirstLetter(AdventureAnswerText.field(parts[2]))
            let summary = AdventureAnswerText.field(parts[3])
            guard (1...8).contains(AdventureAnswerText.wordCount(name)), name.count <= 64,
                  !summary.isEmpty, summary.count <= 500 else { continue }
            let foes = parts.count > 4 ? AdventureAnswerText.field(parts[4]) : ""
            let clue = parts.count > 5 ? AdventureAnswerText.field(parts[5]) : ""
            locations.append(AdventureOutline.Location(
                place: place, name: name, summary: summary,
                foes: AdventureAnswerText.isNothing(foes) || foes.count > 160 ? "" : foes,
                clue: AdventureAnswerText.isNothing(clue) || clue.count > 160 ? "" : clue
            ))
        }
        guard !locations.isEmpty else { return nil }
        if !allowsMissingStory, title == nil || hook == nil { return nil }
        return AdventureOutline(
            title: title ?? "", hook: hook ?? "", locations: Array(locations.prefix(request.locationCount)), ending: ending ?? ""
        )
    }

    /// The allowed place a field names: the same words, or a field that has the place's name in it.
    static func allowedPlace(_ field: String, in places: [AdventurePlaceChoice]) -> String? {
        let text = AdventureAnswerText.field(field).lowercased()
        if let exact = places.first(where: { $0.name.lowercased() == text }) { return exact.name }
        // The longest name wins: "manor house" is no "house".
        return places.sorted { $0.name.count > $1.name.count }
            .first(where: { !text.isEmpty && text.contains($0.name.lowercased()) })?.name
    }
}

#endif
