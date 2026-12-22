// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import os.log

/// What the room story writer is asked for one place of a Solo Game: the story so far and the rooms of the map with what lies in them.
public struct AdventureRoomStoryRequest: Sendable, Equatable {
    public struct Room: Sendable, Equatable {
        public var number: Int
        /// What the room is for, in English ("common room").
        public var kind: String
        /// The name the map gave the room.
        public var name: String
        /// The creatures that stand in the room, in a few words; empty when there are none.
        public var foes: String
        /// The loot lying there; empty when there is none.
        public var loot: String
        /// The item or clue the party needs, which lies here; empty when there is none.
        public var plot: String

        public init(number: Int, kind: String, name: String, foes: String = "", loot: String = "", plot: String = "") {
            self.number = number
            self.kind = kind
            self.name = name
            self.foes = foes
            self.loot = loot
            self.plot = plot
        }
    }

    public var adventureTitle: String
    public var hook: String
    public var tone: String
    public var locationName: String
    public var place: String
    public var locationSummary: String
    /// The rooms to write for: the rooms to stay in, not the passages.
    public var rooms: [Room]
    public var language: String
    public var model: AdventureWriterModel

    public init(
        adventureTitle: String, hook: String, tone: String, locationName: String, place: String, locationSummary: String,
        rooms: [Room], language: String, model: AdventureWriterModel
    ) {
        self.adventureTitle = adventureTitle
        self.hook = hook
        self.tone = tone
        self.locationName = locationName
        self.place = place
        self.locationSummary = locationSummary
        self.rooms = rooms
        self.language = language
        self.model = model
    }
}

/// What the party can find and do in the rooms of one place. A field the model did not give is `nil`; the generator then writes a
/// plain sentence of its own where one is needed.
public struct AdventureRoomStoryResult: Sendable, Equatable {
    public struct Risk: Sendable, Equatable {
        public var label: String
        public var success: String
        public var failure: String

        public init(label: String, success: String, failure: String) {
            self.label = label
            self.success = success
            self.failure = failure
        }
    }

    public struct Room: Sendable, Equatable {
        /// What the party finds when it searches the room.
        public var search: String?
        /// What it finds on the bodies of the creatures of the room.
        public var bodies: String?
        /// What it hears at the door of the room.
        public var listen: String?
        /// A risk the party may take in the room.
        public var risk: Risk?

        public init(search: String? = nil, bodies: String? = nil, listen: String? = nil, risk: Risk? = nil) {
            self.search = search
            self.bodies = bodies
            self.listen = listen
            self.risk = risk
        }

        var isEmpty: Bool { search == nil && bodies == nil && listen == nil && risk == nil }
    }

    /// By room number. A room the model left out has no entry.
    public var rooms: [Int: Room] = [:]

    public init(rooms: [Int: Room] = [:]) {
        self.rooms = rooms
    }
}

/// Writes what makes a Solo Game's rooms more than a fight: what the party finds when it searches a room or the bodies in it, what it
/// hears at the door, and a risk it may take (a locked door, a sleeping guard) that the host rolls for. Short texts in the second
/// person, read aloud. Nothing here fails: a model that gives nothing leaves its rooms to the plain sentences of the generator.
public struct AdventureRoomStoryWriter: Sendable {
    public init() {}

    static let textLimit = 400
    static let labelLimit = 60

    public func write(_ request: AdventureRoomStoryRequest) async throws -> AdventureRoomStoryResult {
        var result = AdventureRoomStoryResult()
        let size = request.model.roomsPerRequest
        for start in stride(from: 0, to: request.rooms.count, by: size) {
            try Task.checkCancellation()
            let chunk = Array(request.rooms[start..<min(start + size, request.rooms.count)])
            do {
                let answer = try await request.model.respond(
                    instructions: Self.instructions(request), prompt: Self.prompt(request, chunk: chunk)
                )
                let part = Self.parse(answer, rooms: chunk)
                for (number, room) in part.rooms where result.rooms[number] == nil { result.rooms[number] = room }
            } catch is CancellationError {
                throw CancellationError()
            } catch AdventureWriterError.unavailable {
                throw AdventureWriterError.unavailable
            } catch {
                Logger.generatorRPG.notice("Adventure room story writer: request failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        return result
    }

    // MARK: - Wording

    static func instructions(_ request: AdventureRoomStoryRequest) -> String {
        """
        You help prepare a solo adventure that is played like a gamebook, in a place with several rooms. For each room you write \
        what the party finds when it searches, what it finds on the bodies of the creatures there, what it hears at the door and a \
        risk it may take. Short, vivid, in the second person, two sentences at most for each. What is searched and found is the \
        loot and the item that lie in the room; never invent other treasures. Write in \(request.language). Keep the labels of the \
        lines (Search, Bodies, Listen, Risk) in English.
        \(UntrustedPromptText.instruction)
        """
    }

    static func prompt(_ request: AdventureRoomStoryRequest, chunk: [AdventureRoomStoryRequest.Room]) -> String {
        var lines = [
            "Adventure: \(request.adventureTitle) (tone: \(request.tone)).",
            "Story: \(request.hook)",
            "Place: \(request.locationName), a \(request.place). \(request.locationSummary)",
            "",
            "Rooms:"
        ]
        for room in chunk {
            var line = "\(room.number): \(room.name) (\(room.kind))"
            if !room.foes.isEmpty { line += "; creatures: \(room.foes)" }
            if !room.loot.isEmpty { line += "; loot: \(room.loot)" }
            if !room.plot.isEmpty { line += "; needed item: \(room.plot)" }
            lines.append(line)
        }
        lines.append("")
        lines.append("Answer with one block per room, in exactly this layout and nothing else:")
        lines.append("Room <number>")
        lines.append("Search: <what the party finds when it searches the room: the loot and the needed item of the room if it has any, else what the room shows>")
        lines.append("Bodies: <what the party finds on the dead creatures of the room, or none when the room has no creatures>")
        lines.append("Listen: <what the party hears at the door before it goes in, a hint of the creatures; or none when the room has no creatures>")
        lines.append("Risk: <what the party tries, at most 6 words> | <what happens when it works> | <what happens when it fails>")
        lines.append("Give a Risk to about every second room, and none to the others. A Risk is a locked or stuck door, a sleeping guard, a rotten floor, a trap or a riddle, in this room.")
        return lines.joined(separator: "\n")
    }

    // MARK: - Reading the answer

    /// The rooms of an answer. A room is kept only when it was asked for; a line without a label belongs to the field before it.
    static func parse(_ answer: String, rooms: [AdventureRoomStoryRequest.Room]) -> AdventureRoomStoryResult {
        let wanted = Dictionary(uniqueKeysWithValues: rooms.map { ($0.number, $0) })
        var result = AdventureRoomStoryResult()
        var current: Int?
        var lastLabel: String?
        let labels = ["search", "bodies", "listen", "risk"]
        var raw: [Int: [String: String]] = [:]
        for rawLine in answer.split(whereSeparator: \.isNewline) {
            let line = AdventureAnswerText.cleanedLine(rawLine)
            if let header = line.wholeMatch(of: #/[<\[(]?\s*(?:room\s*)?(\d{1,2})\s*[>\])]?\s*[:.\-–—]?\s*/#.ignoresCase()) {
                let number = Int(header.output.1) ?? 0
                current = wanted[number] != nil && raw[number] == nil ? number : nil
                if let current { raw[current] = [:] }
                lastLabel = nil
                continue
            }
            guard let number = current else { continue }
            if let label = labels.first(where: { AdventureAnswerText.value(of: line, label: $0) != nil }),
               let value = AdventureAnswerText.value(of: line, label: label) {
                raw[number]?[label] = value
                lastLabel = label
            } else if let lastLabel, !line.isEmpty {
                raw[number]?[lastLabel, default: ""] += " " + line
            }
        }
        for (number, fields) in raw {
            var room = AdventureRoomStoryResult.Room()
            room.search = text(fields["search"])
            room.bodies = wanted[number]?.foes.isEmpty == false ? text(fields["bodies"]) : nil
            room.listen = wanted[number]?.foes.isEmpty == false ? text(fields["listen"]) : nil
            room.risk = risk(fields["risk"])
            if !room.isEmpty { result.rooms[number] = room }
        }
        return result
    }

    /// The small model often keeps the angle brackets of the layout ("<what happens>") in its answer.
    private static func withoutBrackets(_ field: String) -> String {
        field.replacingOccurrences(of: "<", with: "").replacingOccurrences(of: ">", with: "")
    }

    private static func text(_ field: String?) -> String? {
        guard let field else { return nil }
        let text = AdventureAnswerText.field(withoutBrackets(field))
        guard !AdventureAnswerText.isNothing(text), text.count <= textLimit, !text.contains("|") else { return nil }
        return AdventureAnswerText.capitalizingFirstLetter(text)
    }

    private static func risk(_ field: String?) -> AdventureRoomStoryResult.Risk? {
        guard let field else { return nil }
        let parts = withoutBrackets(field).split(separator: "|", omittingEmptySubsequences: false).map { AdventureAnswerText.field(String($0)) }
        guard parts.count == 3, parts.allSatisfy({ !AdventureAnswerText.isNothing($0) }),
              parts[0].count <= labelLimit, parts[1].count <= textLimit, parts[2].count <= textLimit else { return nil }
        return AdventureRoomStoryResult.Risk(
            label: AdventureAnswerText.capitalizingFirstLetter(parts[0].trimmingCharacters(in: CharacterSet(charactersIn: "."))),
            success: AdventureAnswerText.capitalizingFirstLetter(parts[1]),
            failure: AdventureAnswerText.capitalizingFirstLetter(parts[2])
        )
    }
}

#endif
