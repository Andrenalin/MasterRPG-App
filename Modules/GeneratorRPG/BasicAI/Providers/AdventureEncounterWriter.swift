// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import os.log

/// What the encounter writer is asked for one location: the story so far, the rooms of the map, and the Characters it may use.
public struct AdventureEncounterRequest: Sendable, Equatable {
    public struct Room: Sendable, Equatable {
        public var number: Int
        /// What the room is for, in English ("common room").
        public var kind: String
        /// The name the map gave the room.
        public var name: String
        /// Halls, stairs and the like: a place to pass, not to stay.
        public var isPassage: Bool

        public init(number: Int, kind: String, name: String, isPassage: Bool = false) {
            self.number = number
            self.kind = kind
            self.name = name
            self.isPassage = isPassage
        }
    }

    public var adventureTitle: String
    public var hook: String
    public var type: String
    public var tone: String
    public var danger: String
    public var locationName: String
    public var place: String
    public var locationSummary: String
    public var foes: String
    /// The clue or item of this location that leads on; may be empty.
    public var clue: String
    public var rooms: [Room]
    /// The Characters the library offers (a selection; the numbers in the answer are positions in this list, from 1).
    public var candidates: [CreatureCandidate]
    public var language: String
    public var model: AdventureWriterModel
    /// The level of the party's characters, so the creatures fit them.
    public var partyLevel: Int

    public init(
        adventureTitle: String, hook: String, type: String, tone: String, danger: String, locationName: String, place: String,
        locationSummary: String, foes: String, clue: String, rooms: [Room], candidates: [CreatureCandidate], language: String,
        model: AdventureWriterModel, partyLevel: Int = 1
    ) {
        self.partyLevel = partyLevel
        self.adventureTitle = adventureTitle
        self.hook = hook
        self.type = type
        self.tone = tone
        self.danger = danger
        self.locationName = locationName
        self.place = place
        self.locationSummary = locationSummary
        self.foes = foes
        self.clue = clue
        self.rooms = rooms
        self.candidates = candidates
        self.language = language
        self.model = model
    }
}

/// What lives in the rooms of one location.
public struct AdventureEncounterResult: Sendable, Equatable {
    /// One kind of creature in a room.
    public struct Creature: Sendable, Equatable {
        public enum Source: Sendable, Equatable {
            /// A Character of the library, by its id.
            case library(UUID)
            /// A creature the library has no Character for, by its name; `AdventureEncounterResult.newCreatures` describes it.
            case new(String)
        }

        public var source: Source
        public var count: Int

        public init(source: Source, count: Int) {
            self.source = source
            self.count = count
        }
    }

    public struct Room: Sendable, Equatable {
        public var creatures: [Creature] = []
        /// The loot lying there, in a few words; empty when there is none.
        public var loot = ""
        /// An item or clue the party needs to go on, which lies here; empty when there is none.
        public var plot = ""

        public init(creatures: [Creature] = [], loot: String = "", plot: String = "") {
            self.creatures = creatures
            self.loot = loot
            self.plot = plot
        }

        var isEmpty: Bool { creatures.isEmpty && loot.isEmpty && plot.isEmpty }
    }

    /// By room number. A room the model left out has no entry.
    public var rooms: [Int: Room] = [:]
    /// The creatures that are no Character of the library yet, by name, with a one-sentence description.
    public var newCreatures: [String: String] = [:]
    /// The numbers of the rooms no request wrote, because it failed.
    public var failedRooms: [Int] = []
    /// Which of the new creatures are people, by name: they are made from the character Rules.
    public var people: [String: AdventurePerson] = [:]
    /// The level the story needs of a new creature, by name; only those it demands one of.
    public var newLevels: [String: Int] = [:]

    public init(
        rooms: [Int: Room] = [:], newCreatures: [String: String] = [:], failedRooms: [Int] = [],
        people: [String: AdventurePerson] = [:], newLevels: [String: Int] = [:]
    ) {
        self.newLevels = newLevels
        self.rooms = rooms
        self.newCreatures = newCreatures
        self.failedRooms = failedRooms
        self.people = people
    }
}

/// What a story says about a new person: a foe or not, how much it matters, and the level the story needs.
public struct AdventurePerson: Sendable, Equatable {
    public enum Importance: String, Sendable, Equatable, CaseIterable {
        case minor, notable, key
    }

    public var isFoe: Bool
    public var importance: Importance
    /// `nil` when the story demands none: the rule of `level` decides.
    public var level: Int?

    public init(isFoe: Bool, importance: Importance = .minor, level: Int? = nil) {
        self.isFoe = isFoe
        self.importance = importance
        self.level = level
    }

    /// The fields behind the description of a "New:" line: kind, foe or importance, level. `nil` for a monster or an
    /// animal, and for a line that does not say "person".
    init?(fields: some Sequence<String>) {
        let fields = fields.map { $0.lowercased() }
        guard fields.first?.contains("person") == true else { return nil }
        let role = fields.dropFirst().first ?? ""
        isFoe = role.contains("foe") || role.contains("enemy")
        importance = Importance.allCases.last { role.contains($0.rawValue) } ?? .minor
        level = fields.dropFirst(2).first.flatMap { $0.firstMatch(of: #/\d+/#).flatMap { Int($0.output) } }
    }

    /// The level of this person in a story for a party of `partyLevel`: what the story demands, else a foe about as strong
    /// as the party or a little stronger, and others by how much they matter.
    public func level(partyLevel: Int, using generator: inout some RandomNumberGenerator) -> Int {
        let party = max(1, partyLevel)
        if let level { return min(max(level, 1), Self.highestLevel) }
        if isFoe { return min(party + Int.random(in: 0...2, using: &generator), Self.highestLevel) }
        return switch importance {
        case .minor: 1
        case .notable: party
        case .key: min(party + 2, Self.highestLevel)
        }
    }

    public static let highestLevel = 30
}

/// Decides who and what is in the rooms of a location. The library's Characters come first; a creature the library does not
/// have is named as new, with a one-sentence description, and made a simple Character later. The model chooses by number, the
/// code checks every number against the list it offered.
public struct AdventureEncounterWriter: Sendable {
    public init() {}

    /// The most creatures of one kind in a room, and the most kinds.
    static let maximumCount = 8
    static let maximumKinds = 3

    public func write(_ request: AdventureEncounterRequest) async throws -> AdventureEncounterResult {
        var result = AdventureEncounterResult()
        let candidates = Array(request.candidates.prefix(request.model.candidatesPerRequest))
        try await AdventureRoomChunks.write(request.rooms, perRequest: request.model.roomsPerRequest, writer: "encounter") { chunk in
            let answer = try await request.model.respond(
                instructions: Self.instructions(request), prompt: Self.prompt(request, chunk: chunk, candidates: candidates)
            )
            Self.merge(Self.parse(answer, wanted: Set(chunk.map(\.number)), candidates: candidates), into: &result)
        } failed: { chunk in
            result.failedRooms += chunk.map(\.number)
        }
        Self.emptyPassages(request, in: &result)
        Self.ensureClue(request, in: &result)
        return result
    }

    // MARK: - Wording

    static func instructions(_ request: AdventureEncounterRequest) -> String {
        """
        You help a game master stock the rooms of a place in a tabletop role-playing adventure. For each room you decide which \
        creatures or people are there, what loot lies there and whether an item or clue the party needs lies there. Fit the \
        story, the tone and the danger. Rooms to pass through (halls, stairs) mostly stay empty; the end of the place holds the \
        strongest foes and the best loot. Use the numbered creatures when one fits; name a new creature only when none fits. \
        Write in \(request.language). Keep the labels of the lines (Room, Creatures, Loot, Needed, New) in English.
        \(UntrustedPromptText.instruction)
        """
    }

    static func prompt(_ request: AdventureEncounterRequest, chunk: [AdventureEncounterRequest.Room], candidates: [CreatureCandidate]) -> String {
        var lines = [
            "Adventure: \(request.adventureTitle) (\(request.type), tone: \(request.tone), danger for the party: \(request.danger)).",
            "The party's characters are level \(request.partyLevel). Choose creatures whose level fits them.",
            "Story: \(request.hook)",
            "Place: \(request.locationName), a \(request.place). \(request.locationSummary)"
        ]
        if !request.foes.isEmpty { lines.append("Foes and people here: \(request.foes)") }
        if !request.clue.isEmpty { lines.append("The party must find this here: \(request.clue)") }
        lines.append("")
        lines.append("All rooms of the place:")
        for room in request.rooms {
            lines.append("\(room.number): \(room.kind)\(room.isPassage ? " (passage)" : "")")
        }
        lines.append("")
        if candidates.isEmpty {
            lines.append("No creatures are offered: name every creature as new.")
        } else {
            lines.append("Creatures you may use:")
            var list = candidates.enumerated().map { index, candidate in
                var line = "#\(index + 1) \(candidate.name)"
                let traits = [candidate.kind, candidate.level.map { "level \($0)" } ?? ""].filter { !$0.isEmpty }
                if !traits.isEmpty { line += " (\(traits.joined(separator: ", ")))" }
                if !candidate.summary.isEmpty { line += ": \(candidate.summary.prefix(70))" }
                return line
            }.joined(separator: "\n")
            list = UntrustedPromptText.fenced(list)
            lines.append(list)
        }
        lines.append("")
        let numbers = chunk.map { String($0.number) }.joined(separator: ", ")
        lines.append("Write only for the rooms with these numbers: \(numbers).")
        lines.append("Answer with one block per room, in exactly this layout and nothing else:")
        lines.append("Room <number>")
        lines.append("Creatures: <#number xcount; +new name xcount; or none>")
        lines.append("Loot: <a few words, or none>")
        lines.append("Needed: <an item or clue the party needs, in a few words, or none>")
        lines.append("A library creature is written as #<number> x<count>, for example #3 x2. A creature the list does not have is written as +<name> x<count>, for example +Cult acolyte x3. Separate several kinds with a semicolon.")
        lines.append("After the rooms, one line for every new creature: New: <name> | <one sentence describing it> | <monster, animal or person> | <foe, or for others how important: minor, notable or key> | <the level the story needs, or none>")
        lines.append("Keep the words monster, animal, person, foe, minor, notable and key in English.")
        return lines.joined(separator: "\n")
    }

    // MARK: - Reading the answer

    /// The rooms and new creatures of an answer. A room is kept only when its number was asked for; a creature only when its
    /// number is on the offered list. The small models write the labels in many ways ("Room 2", "<2>", "2.", all on one line
    /// with bars between), so a room starts at a line that begins with its number and the labels are read wherever they are.
    static func parse(_ answer: String, wanted: Set<Int>, candidates: [CreatureCandidate]) -> AdventureEncounterResult {
        var result = AdventureEncounterResult()
        var described: [String: String] = [:]
        var people: [String: AdventurePerson] = [:]
        var levels: [String: Int] = [:]
        var usedNew: Set<String> = []
        var current: Int?
        for rawLine in answer.split(whereSeparator: \.isNewline) {
            var line = AdventureAnswerText.cleanedLine(rawLine)
            if let value = AdventureAnswerText.value(of: line, label: "new") {
                let parts = value.split(separator: "|", omittingEmptySubsequences: false).map {
                    AdventureAnswerText.field(String($0))
                }
                if let name = parts.first, isCreatureName(name), parts.count >= 2, !parts[1].isEmpty, parts[1].count <= 300 {
                    described[name.lowercased()] = parts[1]
                    if let person = AdventurePerson(fields: parts.dropFirst(2)) { people[name.lowercased()] = person }
                    if parts.count > 4, let match = parts[4].firstMatch(of: #/\d+/#), let level = Int(match.output) {
                        levels[name.lowercased()] = min(max(level, 1), AdventurePerson.highestLevel)
                    }
                }
                continue
            }
            if let header = line.wholeMatch(of: #/[<\[(]?\s*(?:room\s*)?(\d{1,2})\s*[>\])]?\s*[:.\-–—]?\s*(.*)/#.ignoresCase()) {
                let number = Int(header.output.1) ?? 0
                current = wanted.contains(number) && result.rooms[number] == nil ? number : nil
                if let current { result.rooms[current] = AdventureEncounterResult.Room() }
                line = String(header.output.2)
            }
            guard let number = current else { continue }
            for segment in line.split(separator: "|") {
                let text = segment.trimmingCharacters(in: .whitespacesAndNewlines)
                if let value = AdventureAnswerText.value(of: text, label: "creatures") {
                    result.rooms[number]?.creatures = creatures(in: value, candidates: candidates, usedNew: &usedNew)
                } else if let value = AdventureAnswerText.value(of: text, label: "loot") {
                    result.rooms[number]?.loot = detail(value)
                } else if let value = ["needed", "plot", "clue", "item", "needed item"].lazy.compactMap({ AdventureAnswerText.value(of: text, label: $0) }).first {
                    result.rooms[number]?.plot = detail(value)
                }
            }
        }
        // A new creature is kept with its description; one the model used but did not describe is kept with none.
        for key in usedNew {
            let name = result.rooms.values.flatMap(\.creatures).compactMap { creature -> String? in
                if case let .new(name) = creature.source, name.lowercased() == key { return name }
                return nil
            }.first ?? key
            result.newCreatures[name] = described[key] ?? ""
            result.people[name] = people[key]
            result.newLevels[name] = levels[key]
        }
        return result
    }

    /// The creatures of the second field: `#3 x2; +Cult acolyte x3`.
    private static func creatures(in field: String, candidates: [CreatureCandidate], usedNew: inout Set<String>) -> [AdventureEncounterResult.Creature] {
        guard !AdventureAnswerText.isNothing(field) else { return [] }
        var result: [AdventureEncounterResult.Creature] = []
        for item in field.split(whereSeparator: { ";,\n".contains($0) }) {
            var text = item.trimmingCharacters(in: .whitespacesAndNewlines)
            var count = 1
            if let match = text.firstMatch(of: #/\s*[x×*]\s*(\d{1,2})\s*$/#.ignoresCase()) {
                count = min(max(Int(match.output.1) ?? 1, 1), maximumCount)
                text = String(text[..<match.range.lowerBound]).trimmingCharacters(in: .whitespaces)
            } else if let match = text.firstMatch(of: #/^(\d{1,2})\s*[x×*]\s*/#.ignoresCase()) {
                count = min(max(Int(match.output.1) ?? 1, 1), maximumCount)
                text = String(text[match.range.upperBound...]).trimmingCharacters(in: .whitespaces)
            }
            if text.hasPrefix("#") {
                let digits = text.dropFirst().prefix(while: \.isNumber)
                guard let number = Int(digits), candidates.indices.contains(number - 1) else { continue }
                result.append(.init(source: .library(candidates[number - 1].id), count: count))
            } else if text.hasPrefix("+") {
                let name = AdventureAnswerText.capitalizingFirstLetter(AdventureAnswerText.field(String(text.dropFirst())))
                if let known = candidate(named: name, among: candidates) {
                    result.append(.init(source: .library(known.id), count: count))
                } else if isCreatureName(name) {
                    usedNew.insert(name.lowercased())
                    result.append(.init(source: .new(name), count: count))
                }
            } else if let known = candidate(named: AdventureAnswerText.field(text), among: candidates) {
                // A creature of the list written by its name instead of its number.
                result.append(.init(source: .library(known.id), count: count))
            }
        }
        // One kind once, the most kinds capped.
        var seen: [AdventureEncounterResult.Creature.Source] = []
        let unique = result.filter { creature in
            guard !seen.contains(creature.source) else { return false }
            seen.append(creature.source)
            return true
        }
        return Array(unique.prefix(maximumKinds))
    }

    private static func candidate(named name: String, among candidates: [CreatureCandidate]) -> CreatureCandidate? {
        candidates.first { $0.name.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
    }

    static func isCreatureName(_ name: String) -> Bool {
        (1...5).contains(AdventureAnswerText.wordCount(name)) && name.count <= 48 && !name.contains("|") && !name.contains("#")
    }

    private static func detail(_ field: String) -> String {
        let text = AdventureAnswerText.field(field)
        guard !AdventureAnswerText.isNothing(text), text.count <= 200 else { return "" }
        return AdventureAnswerText.capitalizingFirstLetter(text)
    }

    private static func merge(_ part: AdventureEncounterResult, into result: inout AdventureEncounterResult) {
        for (number, room) in part.rooms where result.rooms[number] == nil { result.rooms[number] = room }
        for (name, text) in part.newCreatures where result.newCreatures[name] == nil { result.newCreatures[name] = text }
        for (name, person) in part.people where result.people[name] == nil { result.people[name] = person }
        for (name, level) in part.newLevels where result.newLevels[name] == nil { result.newLevels[name] = level }
    }

    /// Halls and stairs are passed through: no creature waits there, whatever the model wrote.
    static func emptyPassages(_ request: AdventureEncounterRequest, in result: inout AdventureEncounterResult) {
        for room in request.rooms where room.isPassage {
            result.rooms[room.number]?.creatures = []
        }
    }

    /// The location's clue lies somewhere: when no room holds a needed item or clue, the deepest room that is no passage gets
    /// it, so the story can be solved.
    static func ensureClue(_ request: AdventureEncounterRequest, in result: inout AdventureEncounterResult) {
        let clue = request.clue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clue.isEmpty, !result.rooms.values.contains(where: { !$0.plot.isEmpty }) else { return }
        guard let room = request.rooms.last(where: { !$0.isPassage }) ?? request.rooms.last else { return }
        result.rooms[room.number, default: .init()].plot = AdventureAnswerText.capitalizingFirstLetter(clue)
    }
}

#endif
