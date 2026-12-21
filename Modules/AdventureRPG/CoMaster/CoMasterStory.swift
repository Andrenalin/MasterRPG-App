// @copyright André Trettin

import CoreRPG
import Foundation

/// The story of a Co-Master game, read from the entries of an Adventure made by "New Adventure from Generator": the first entry
/// is the overview (its first paragraph is the introduction the co-master reads aloud), then one entry for every place (its first
/// paragraph is read when the party arrives, and the links without a room to the Maps of its floors, ground floor first), and
/// the ending when the last entry links to no Map.
public struct CoMasterStory: Equatable, Sendable {
    public struct Place: Equatable, Sendable {
        public var name: String
        public var text: String
        /// One Map for every floor, the ground floor first.
        public var mapIds: [UUID]
    }

    public var title: String
    public var intro: String
    public var places: [Place]
    public var ending: String

    public init(title: String, intro: String, places: [Place], ending: String) {
        self.title = title
        self.intro = intro
        self.places = places
        self.ending = ending
    }

    /// `nil` when no entry links to a Map: that Adventure has no place to play in.
    public init?(title: String, entries: [AdventureEntryModel]) {
        var places: [Place] = []
        var ending = ""
        var intro = ""
        for (index, entry) in entries.enumerated() {
            let maps = Self.floorMapIds(in: entry.content)
            if index == 0 {
                intro = Self.firstParagraph(of: entry.content)
            } else if !maps.isEmpty {
                places.append(Place(name: entry.name, text: Self.firstParagraph(of: entry.content), mapIds: maps))
            } else if index == entries.count - 1 {
                ending = Self.firstParagraph(of: entry.content)
            }
        }
        guard !places.isEmpty else { return nil }
        self.init(title: title, intro: intro, places: places, ending: ending)
    }

    /// The first block of text with its links replaced by their names, and what the model or the game master wrote after a blank line left out.
    static func firstParagraph(of content: String) -> String {
        let paragraph = content.components(separatedBy: "\n\n").first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? ""
        return LinkBuilder.labels(in: paragraph).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The Maps linked without a room, in the order of the text, each once. A link to a room of a Map (the "Rooms that matter") is no floor.
    static func floorMapIds(in content: String) -> [UUID] {
        var ids: [UUID] = []
        for match in content.matches(of: LinkBuilder.markdownLinkPattern) {
            let parts = String(match.output.target).split(separator: "/", omittingEmptySubsequences: true).map(String.init)
            guard parts.count == 4, parts[0].caseInsensitiveCompare(URL.appScheme + ":") == .orderedSame,
                  parts[1] == NetworkModules.map.token, let id = UUID(uuidString: parts[3]), !ids.contains(id) else { continue }
            ids.append(id)
        }
        return ids
    }
}

extension AdventureRootModel {
    /// The story of a Co-Master game in an Adventure of the library; `nil` when it has no Map to play in.
    @MainActor
    public func coMasterStory(for adventureId: UUID) -> CoMasterStory? {
        guard let adventure = itemController.itemSync(for: adventureId, noGame: true) else { return nil }
        return CoMasterStory(title: adventure.name, entries: adventure.entries)
    }
}
