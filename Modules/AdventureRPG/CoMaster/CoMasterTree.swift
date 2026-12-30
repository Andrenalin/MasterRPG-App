// @copyright André Trettin

import CoreRPG
import Foundation

/// The story of a Co-Master game: a decision tree made of the entries of an Adventure. The first entry is the start. Every entry
/// is one step of the story: the text the co-master (or the solo player) reads aloud, and what the party can do next.
///
/// What an entry says is written in its text, so the Adventure can be read and edited like any other:
/// - a line `→ [Order food](RPG://ADVENTURES/0/<adventure>/<entry>)` is a choice that leads on to that entry,
/// - a line `↩ [Run away](…)` is a way out that is offered only while creatures of the room are alive,
/// - a line `❓ [Ask about the amulet](…)` is a question or a side step: offered until the party has been there,
/// - a line `🎯 Pick Lock: hard` asks for a check, which the players roll at the table; the lines `✅ [It opens](…)` and
///   `❌ [The guards hear you](…)` below it say where success and failure lead,
/// - a line with nothing but a link to a Map (`[The Cellar](RPG://MAPS/0/<map>)`, optionally to a room of it) makes the step a
///   place on that Map; the first Map is where the party enters, more Maps are the other floors,
/// - everything else is the text of the step.
/// A step without a choice is an ending.
public struct CoMasterTree: Equatable, Sendable {
    public struct Option: Equatable, Sendable {
        public enum Kind: Equatable, Sendable {
            /// A choice of the story.
            case go
            /// A way out of a fight.
            case retreat
            /// A question or a side step: offered until the party has been there.
            case question
        }

        public var label: String
        public var targetId: UUID
        public var kind: Kind

        public init(label: String, targetId: UUID, kind: Kind = .go) {
            self.label = label
            self.targetId = targetId
            self.kind = kind
        }
    }

    /// A check the story asks for: the players roll, the host says how it went.
    public struct Check: Equatable, Sendable {
        /// What is rolled and how hard it is ("Pick Lock: hard").
        public var title: String
        public var success: Option?
        public var failure: Option?

        public init(title: String, success: Option?, failure: Option?) {
            self.title = title
            self.success = success
            self.failure = failure
        }

        /// The steps the check leads to.
        public var outcomes: [Option] { [success, failure].compactMap { $0 } }
    }

    /// A Table a step links to, for example the loot of the ending.
    public struct TableLink: Equatable, Sendable, Identifiable {
        public var id: UUID
        public var name: String

        public init(id: UUID, name: String) {
            self.id = id
            self.name = name
        }
    }

    public struct Node: Equatable, Sendable, Identifiable {
        public var id: UUID
        public var name: String
        public var text: String
        public var options: [Option]
        /// The floors of the place of this step, the one the party enters first; empty for a step without a Map.
        public var mapIds: [UUID]
        /// The room of the first Map the party enters in, when the link names one.
        public var startRoomId: UUID?
        /// The Tables the text of the step links to, in the order of the text, each once: the host rolls them in the Story View.
        public var tables: [TableLink]
        public var checks: [Check]

        public init(
            id: UUID, name: String, text: String, options: [Option], mapIds: [UUID], startRoomId: UUID?, tables: [TableLink] = [],
            checks: [Check] = []
        ) {
            self.id = id
            self.name = name
            self.text = text
            self.options = options
            self.mapIds = mapIds
            self.startRoomId = startRoomId
            self.tables = tables
            self.checks = checks
        }

        public var hasMap: Bool { !mapIds.isEmpty }
        /// Every step this one can lead to.
        public var targetIds: [UUID] { (options + checks.flatMap(\.outcomes)).map(\.targetId) }
        /// No choice leads on from here.
        public var isEnding: Bool { targetIds.isEmpty }
    }

    /// The marker of a line that is a choice, and of a line that is a way out of a fight.
    public static let goMarker = "→"
    public static let retreatMarker = "↩"
    public static let questionMarker = "❓"
    public static let checkMarker = "🎯"
    public static let successMarker = "✅"
    public static let failureMarker = "❌"

    public var title: String
    /// What the Adventure's entry of a room says, by the id of the room on its Map: its description and actions.
    public private(set) var rooms: [UUID: String] = [:]
    public let startId: UUID
    private let nodes: [UUID: Node]
    /// The ids in the order of the entries.
    public let order: [UUID]

    public var start: Node { nodes[startId] ?? Node(id: startId, name: "", text: "", options: [], mapIds: [], startRoomId: nil) }

    public func node(_ id: UUID) -> Node? { nodes[id] }

    /// The steps in the order of the entries.
    public var allNodes: [Node] { order.compactMap { nodes[$0] } }

    /// The steps nothing leads on from. Read by the tests of the story generators only, as is `reachableIds`.
    public var endings: [Node] { allNodes.filter(\.isEnding) }

    /// The steps the start leads to, directly or not.
    public var reachableIds: Set<UUID> {
        var seen: Set<UUID> = [startId]
        var open = [startId]
        while let id = open.popLast() {
            for target in nodes[id]?.targetIds ?? [] where seen.insert(target).inserted { open.append(target) }
        }
        return seen
    }

    /// `nil` when no entry has a choice (the Adventure is no decision tree) or there is no entry at all. Choices to an entry that
    /// does not exist are dropped.
    public init?(title: String, entries: [AdventureEntryModel]) {
        // The entries of rooms are no steps of the story: they say what is in a room of a Map.
        var rooms: [UUID: String] = [:]
        let entries = entries.filter { entry in
            guard let room = Self.roomEntry(entry.content) else { return true }
            rooms[room.roomId] = room.text
            return false
        }
        guard let first = entries.first else { return nil }
        let ids = Set(entries.map(\.id))
        var nodes: [UUID: Node] = [:]
        var hasChoice = false
        for entry in entries {
            var node = Self.node(from: entry)
            node.options = node.options.filter { ids.contains($0.targetId) }
            node.checks = node.checks.compactMap { check in
                var check = check
                if let success = check.success, !ids.contains(success.targetId) { check.success = nil }
                if let failure = check.failure, !ids.contains(failure.targetId) { check.failure = nil }
                return check.outcomes.isEmpty ? nil : check
            }
            hasChoice = hasChoice || !node.isEnding
            nodes[entry.id] = node
        }
        guard hasChoice else { return nil }
        self.title = title
        startId = first.id
        self.nodes = nodes
        order = entries.map(\.id)
        self.rooms = rooms
    }

    /// Starts the entry of a room, followed by a link to the room on its Map.
    public static let roomMarker = "🚪"

    /// The room an entry is about and its text behind the first line; `nil` for every other entry.
    static func roomEntry(_ content: String) -> (roomId: UUID, text: String)? {
        var lines = content.components(separatedBy: "\n")
        guard let first = lines.first?.trimmingCharacters(in: .whitespaces),
              let link = CoMasterRoomActions.rest(of: first, after: roomMarker),
              let room = mapLink(in: link), let roomId = room.roomId else { return nil }
        lines.removeFirst()
        return (roomId, lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines))
    }

    // MARK: - Reading an entry

    static func node(from entry: AdventureEntryModel) -> Node {
        var textLines: [String] = []
        var options: [Option] = []
        var mapIds: [UUID] = []
        var startRoomId: UUID?
        var checks: [Check] = []
        for rawLine in entry.content.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if let option = option(in: line) {
                options.append(option)
            } else if let title = CoMasterRoomActions.rest(of: line, after: checkMarker), !title.isEmpty {
                checks.append(Check(title: LinkBuilder.labels(in: title), success: nil, failure: nil))
            } else if !checks.isEmpty, let success = link(in: line, after: successMarker) {
                checks[checks.count - 1].success = success
            } else if !checks.isEmpty, let failure = link(in: line, after: failureMarker) {
                checks[checks.count - 1].failure = failure
            } else if let map = mapLink(in: line) {
                if mapIds.isEmpty { startRoomId = map.roomId }
                if !mapIds.contains(map.mapId) { mapIds.append(map.mapId) }
            } else {
                textLines.append(rawLine)
            }
        }
        let rawText = textLines.joined(separator: "\n")
        let text = LinkBuilder.labels(in: rawText).trimmingCharacters(in: .whitespacesAndNewlines)
        return Node(
            id: entry.id, name: entry.name, text: text, options: options, mapIds: mapIds, startRoomId: startRoomId,
            tables: tableLinks(in: rawText), checks: checks
        )
    }

    /// The Tables linked in `text` (`[Loot](RPG://TABLES/0/<table>)`), each once.
    public static func tableLinks(in text: String) -> [TableLink] {
        var tables: [TableLink] = []
        for match in text.matches(of: LinkBuilder.markdownLinkPattern) {
            guard let parts = addressParts(of: String(match.output.target)), parts.count == 4 || parts.count == 5,
                  parts[1] == NetworkModules.table.token, let tableId = UUID(uuidString: parts[3]),
                  !tables.contains(where: { $0.id == tableId }) else { continue }
            tables.append(TableLink(id: tableId, name: LinkBuilder.unescapedLabel(String(match.output.label))))
        }
        return tables
    }

    private static func option(in line: String) -> Option? {
        link(in: line, after: goMarker)
            ?? link(in: line, after: retreatMarker, kind: .retreat)
            ?? link(in: line, after: questionMarker, kind: .question)
    }

    /// The link to an entry behind `marker`; `nil` when the line is no such line.
    private static func link(in line: String, after marker: String, kind: Option.Kind = .go) -> Option? {
        guard let rest = CoMasterRoomActions.rest(of: line, after: marker),
              let match = rest.wholeMatch(of: LinkBuilder.markdownLinkPattern),
              let parts = addressParts(of: String(match.output.target)), parts.count == 5,
              parts[1] == NetworkModules.adventure.token, let targetId = UUID(uuidString: parts[4]) else { return nil }
        return Option(label: LinkBuilder.unescapedLabel(String(match.output.label)), targetId: targetId, kind: kind)
    }

    private static func mapLink(in line: String) -> (mapId: UUID, roomId: UUID?)? {
        let text = line.hasPrefix("- ") ? String(line.dropFirst(2)) : line
        guard let match = text.wholeMatch(of: LinkBuilder.markdownLinkPattern),
              let parts = addressParts(of: String(match.output.target)), parts.count == 4 || parts.count == 5,
              parts[1] == NetworkModules.map.token, let mapId = UUID(uuidString: parts[3]) else { return nil }
        return (mapId, parts.count == 5 ? UUID(uuidString: parts[4]) : nil)
    }

    /// `RPG://<module>/<number>/<id>[/<id>]` as `["RPG:", module, number, id, …]`; `nil` for any other address.
    private static func addressParts(of target: String) -> [String]? {
        let parts = target.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard parts.count >= 4, parts[0].caseInsensitiveCompare(URL.appScheme + ":") == .orderedSame else { return nil }
        return parts
    }
}

extension AdventureRootModel {
    /// The decision tree of an Adventure of the library; `nil` when it is none.
    @MainActor
    public func coMasterTree(for adventureId: UUID) -> CoMasterTree? {
        guard let adventure = itemController.itemSync(for: adventureId, noGame: true) else { return nil }
        return CoMasterTree(title: adventure.name, entries: adventure.entries)
    }
}
