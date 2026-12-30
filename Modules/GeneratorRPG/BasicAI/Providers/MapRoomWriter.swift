// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import FoundationModels
import os.log

/// What the map generator asks the writing model to describe: the place and its rooms, in plain words. The rooms are laid out
/// already; the model only names them and says what is in them.
public struct MapRoomWriterRequest: Sendable {
    public struct Room: Sendable {
        public var number: Int
        /// What the room is for, in English ("common room").
        public var kind: String
        public var floor: String
        /// The kinds of the rooms it has a door to.
        public var neighbors: [String]
        /// The furniture that stands in it, with counts ("2 beds").
        public var furniture: [String]

        public init(number: Int, kind: String, floor: String, neighbors: [String], furniture: [String] = []) {
            self.number = number
            self.kind = kind
            self.floor = floor
            self.neighbors = neighbors
            self.furniture = furniture
        }
    }

    /// "tavern with an inn"
    public var place: String
    /// "building", "dungeon" or "cave"
    public var structure: String
    /// "abandoned"
    public var condition: String
    /// What the game master wrote about the place; may be empty. Untrusted text.
    public var idea: String
    /// The English name of the language to write in.
    public var language: String
    public var rooms: [Room]
    /// When the game is set ("the present day"); empty says nothing about it.
    public var setting: String
    /// What is known about the place already, such as who runs the house of a village; the rooms fit it. Untrusted text.
    public var story = ""

    public init(place: String, structure: String, condition: String, idea: String, language: String, rooms: [Room], setting: String = "") {
        self.setting = setting
        self.place = place
        self.structure = structure
        self.condition = condition
        self.idea = idea
        self.language = language
        self.rooms = rooms
    }
}

public struct MapRoomWriterResult: Sendable {
    public struct Room: Sendable, Equatable {
        public var name: String
        public var text: String
        /// The small things in the room, in one line; empty when the model did not list any.
        public var inventory = ""

        public init(name: String, text: String, inventory: String = "") {
            self.name = name
            self.text = text
            self.inventory = inventory
        }
    }

    public var title: String?
    public var summary: String?
    /// By room number. A room the models did not describe well is left out.
    public var rooms: [Int: Room]
    public var usedOnDevice: Bool
    public var usedPrivateCloud: Bool
    /// The numbers of the rooms that were asked for and not described: they keep the generator's own words.
    public var missing: [Int]
    /// What the first request that failed said; `nil` when every request got an answer.
    public var failure: String?

    public init(
        title: String? = nil, summary: String? = nil, rooms: [Int: Room] = [:], usedOnDevice: Bool = false,
        usedPrivateCloud: Bool = false, missing: [Int] = [], failure: String? = nil
    ) {
        self.title = title
        self.summary = summary
        self.rooms = rooms
        self.usedOnDevice = usedOnDevice
        self.usedPrivateCloud = usedPrivateCloud
        self.missing = missing
        self.failure = failure
    }
}

/// Names the rooms of a generated map and describes them. The on-device model goes first, a few rooms at a time; what it
/// leaves out or gets wrong goes to the Private Cloud Compute model when that is available; what is still missing stays with
/// the generator's own tables. Nothing here fails: a model that cannot help just leaves its rooms to the next one.
public struct MapRoomWriter: Sendable {
    /// The one model that writes; `nil` lets the on-device model go first and the cloud model finish what is missing.
    public var only: AdventureWriterModel?

    public init(only: AdventureWriterModel? = nil) {
        self.only = only
    }

    /// Rooms per request of the small on-device model: it loses track of more.
    static let onDeviceChunk = 5

    public static var isOnDeviceAvailable: Bool {
        SystemLanguageModel.default.availability == .available
    }

    public static var isPrivateCloudAvailable: Bool {
        if #available(anyAppleOS 27.0, *) {
            return AdventureWriterModel.PrivateCloud.model.availability == .available
        }
        return false
    }

    public static var isAvailable: Bool {
        isOnDeviceAvailable || isPrivateCloudAvailable
    }

    public func write(_ request: MapRoomWriterRequest) async throws -> MapRoomWriterResult {
        var result = MapRoomWriterResult(title: nil, summary: nil, rooms: [:], usedOnDevice: false, usedPrivateCloud: false)
        // A model that does not write the language is not asked: every one of its requests would fail.
        let language = OutputLanguage.named(request.language)
        var usesOnDevice = Self.isOnDeviceAvailable && only != .privateCloud
        var usesPrivateCloud = Self.isPrivateCloudAvailable && only != .onDevice
        var isLanguageRefused = false
        if usesOnDevice, let language, await !AdventureWriterModel.onDevice.supports(language) {
            usesOnDevice = false
            isLanguageRefused = true
        }
        if usesPrivateCloud, let language, await !AdventureWriterModel.privateCloud.supports(language) {
            usesPrivateCloud = false
            isLanguageRefused = true
        }
        if usesOnDevice {
            // A second round for the rooms the first one left out: the small model often skips a room or two, and a room it
            // never wrote keeps the generator's own words.
            rounds: for round in 0..<2 {
                let wanted = request.rooms.filter { result.rooms[$0.number] == nil }
                if round > 0, wanted.isEmpty { break }
                for start in stride(from: 0, to: wanted.count, by: Self.onDeviceChunk) {
                    try Task.checkCancellation()
                    let chunk = Array(wanted[start..<min(start + Self.onDeviceChunk, wanted.count)])
                    // Asked for until the place has its title: the first answer may fail or leave the line out.
                    let prompt = Self.prompt(request, describing: chunk, includesPlace: result.title == nil)
                    do {
                        let answer = try await Self.onDevice(instructions: Self.instructions(request), prompt: prompt)
                        Self.merge(Self.parse(answer, wanted: Set(chunk.map(\.number))), into: &result)
                        result.usedOnDevice = true
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        result.failure = result.failure ?? error.localizedDescription
                        Logger.generatorRPG.notice("Map room writer: on-device request failed: \(error.localizedDescription, privacy: .private)")
                        // Every further request would fail the same way.
                        if AdventureWriterFailure(error).stopsTheRun { break rounds }
                    }
                }
            }
        }

        // What the small model did not manage goes to the cloud model, all at once.
        let missing = request.rooms.filter { result.rooms[$0.number] == nil }
        if (!missing.isEmpty || result.title == nil), usesPrivateCloud {
            try Task.checkCancellation()
            let rooms = missing.isEmpty ? Array(request.rooms.prefix(1)) : missing
            let prompt = Self.prompt(request, describing: rooms, includesPlace: result.title == nil)
            do {
                let answer = try await Self.privateCloud(instructions: Self.instructions(request), prompt: prompt)
                Self.merge(Self.parse(answer, wanted: Set(missing.map(\.number))), into: &result)
                result.usedPrivateCloud = true
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                result.failure = result.failure ?? error.localizedDescription
                Logger.generatorRPG.notice("Map room writer: Private Cloud Compute request failed: \(error.localizedDescription, privacy: .private)")
            }
        }
        // A cancel during the last request must not end as a result, whatever that request threw.
        try Task.checkCancellation()
        result.missing = request.rooms.map(\.number).filter { result.rooms[$0] == nil }
        if isLanguageRefused, !result.missing.isEmpty {
            result.failure = result.failure ?? AdventureWriterFailure.unsupportedLanguage.errorDescription
        }
        return result
    }

    // MARK: - Models

    private static func onDevice(instructions: String, prompt: String) async throws -> String {
        // Permissive: a crypt or a lair reads as "sensitive" to the default guardrails, and this is plain text for a game.
        let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
        let session = LanguageModelSession(model: model, instructions: instructions)
        return try await session.respond(to: prompt, options: GenerationOptions(temperature: 0.7)).content
    }

    private static func privateCloud(instructions: String, prompt: String) async throws -> String {
        guard #available(anyAppleOS 27.0, *) else { throw MapRoomWriterError.unavailable }
        let model = AdventureWriterModel.PrivateCloud.model
        guard model.availability == .available else { throw MapRoomWriterError.unavailable }
        let session = LanguageModelSession(model: model, instructions: instructions)
        return try await session.respond(to: prompt, options: GenerationOptions(temperature: 0.7)).content
    }

    enum MapRoomWriterError: Error {
        case unavailable
    }

    // MARK: - Wording

    static func instructions(_ request: MapRoomWriterRequest) -> String {
        """
        You help a game master prepare a tabletop role-playing game. You name the rooms of a place, describe them in a \
        few words and list what lies in them. Every room keeps its purpose: the name says what the room is for. Describe what \
        the players see, with one detail the game master can use. The inventory names small things that lie in a room or \
        in and on its furniture, and fit the place and its state; it never repeats the furniture itself. Never write numbers of rooms into names or descriptions. Write in \
        \(request.language).
        \(UntrustedPromptText.instruction)
        """
    }

    static func prompt(_ request: MapRoomWriterRequest, describing chunk: [MapRoomWriterRequest.Room], includesPlace: Bool) -> String {
        var lines = ["Place: a \(request.condition) \(request.place), built as a \(request.structure)."]
        if !request.setting.isEmpty {
            lines.append("The game is set in \(request.setting). Names, descriptions and things fit that time.")
        }
        let idea = UntrustedPromptText.withoutOrders(request.idea).trimmingCharacters(in: .whitespacesAndNewlines)
        if !idea.isEmpty {
            lines.append("What the game master has in mind for it:")
            lines.append(UntrustedPromptText.fenced(String(idea.prefix(300))))
        }
        let story = UntrustedPromptText.withoutOrders(request.story).trimmingCharacters(in: .whitespacesAndNewlines)
        if !story.isEmpty {
            lines.append("The story of the place. The names, descriptions and things of the rooms tell the same story, with the people named in it:")
            lines.append(UntrustedPromptText.fenced(String(story.prefix(600))))
        }
        lines.append("")
        lines.append("All rooms of the place:")
        for room in request.rooms {
            var line = "\(room.number): \(room.kind), \(room.floor)"
            if !room.neighbors.isEmpty { line += ", doors to: " + room.neighbors.joined(separator: ", ") }
            if !room.furniture.isEmpty { line += ", furniture: " + room.furniture.joined(separator: ", ") }
            lines.append(line)
        }
        lines.append("")
        let numbers = chunk.map { String($0.number) }.joined(separator: ", ")
        lines.append("Write only for the rooms with these numbers: \(numbers).")
        lines.append("Answer in exactly this layout and nothing else:")
        if includesPlace {
            lines.append("Title: <a short name for the place>")
            lines.append("Summary: <one sentence about the place>")
        }
        lines.append("<number> | <short name of the room> | <one or two sentences about the room> | <inventory>")
        // Without an example the small model often leaves the inventory in the sentence. The number is no room's.
        lines.append("Like this: 99 | Old Stable | The straw is fresh, although no horse lives here. | horseshoe, brush, leather strap")
        lines.append("One line per room. The name has two to five words. The inventory is three to six small things, separated by commas, with no sentence; write a dash when the room has no furniture.")
        return lines.joined(separator: "\n")
    }

    // MARK: - Reading the answer

    /// The title, summary and room lines of an answer. A room line is kept only when its number was asked for and its name
    /// and text look like a name and a description.
    static func parse(_ answer: String, wanted: Set<Int>) -> MapRoomWriterResult {
        var result = MapRoomWriterResult(title: nil, summary: nil, rooms: [:], usedOnDevice: false, usedPrivateCloud: false)
        for rawLine in answer.split(whereSeparator: \.isNewline) {
            let line = rawLine.replacing("*", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            if let value = value(of: line, label: "title") {
                let title = cleaned(value)
                if (1...8).contains(wordCount(title)), result.title == nil { result.title = title }
                continue
            }
            if let value = value(of: line, label: "summary") {
                let summary = cleaned(value)
                if !summary.isEmpty, summary.count <= 300, result.summary == nil { result.summary = summary }
                continue
            }
            let parts = line.split(separator: "|", maxSplits: 3, omittingEmptySubsequences: false).map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard parts.count == 3 || parts.count == 4, let number = Int(parts[0].trimmingCharacters(in: .punctuationCharacters)), wanted.contains(number) else { continue }
            let name = capitalizingFirstLetter(cleaned(parts[1]))
            let text = cleaned(parts[2])
            guard (1...6).contains(wordCount(name)), name.count <= 48, !text.isEmpty, text.count <= 420,
                  result.rooms[number] == nil else { continue }
            result.rooms[number] = MapRoomWriterResult.Room(name: name, text: text, inventory: parts.count == 4 ? inventory(from: parts[3]) : "")
        }
        return result
    }

    /// The inventory line of an answer: a list of at most 300 characters; a dash or an empty field means none.
    static func inventory(from field: String) -> String {
        let list = cleaned(field).trimmingCharacters(in: CharacterSet(charactersIn: "-–—. "))
        guard !list.isEmpty, list.count <= 300, !list.contains("|") else { return "" }
        return capitalizingFirstLetter(list)
    }

    private static func value(of line: String, label: String) -> String? {
        guard let colon = line.firstIndex(of: ":"),
              line[..<colon].trimmingCharacters(in: .whitespaces).lowercased() == label else { return nil }
        return String(line[line.index(after: colon)...])
    }

    private static func cleaned(_ text: String) -> String {
        var result = text.trimmingCharacters(in: .whitespacesAndNewlines)
        result = result.trimmingCharacters(in: CharacterSet(charactersIn: "\"“”„<>"))
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func capitalizingFirstLetter(_ text: String) -> String {
        text.prefix(1).localizedUppercase + text.dropFirst()
    }

    private static func wordCount(_ text: String) -> Int {
        text.split(whereSeparator: \.isWhitespace).count
    }

    private static func merge(_ part: MapRoomWriterResult, into result: inout MapRoomWriterResult) {
        if result.title == nil { result.title = part.title }
        if result.summary == nil { result.summary = part.summary }
        for (number, room) in part.rooms where result.rooms[number] == nil { result.rooms[number] = room }
    }
}

#endif
