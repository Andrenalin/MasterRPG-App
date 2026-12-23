// @copyright André Trettin

import Foundation

/// What the party can do in a room of a Solo Game besides fighting and leaving, written in the room's entry like the choices of the
/// story are written in an Adventure's entries, so it can be read and edited like any other text:
/// - a line `🔍 <text>` is what the party finds when it searches the room,
/// - a line `💀 <text>` is what it finds on the bodies of the creatures of the room, after the fight,
/// - a line `👂 <text>` is what it hears when it listens at the door of the room, before it goes in,
/// - a line `🎲 <label> | <success> | <failure>` is a risk the party may take in the room: the host rolls a d20, from
///   `successRoll` on it works.
/// The first paragraph of an entry stays the description of the room.
public struct CoMasterRoomActions: Equatable, Sendable {
    public struct Gamble: Equatable, Sendable {
        public var label: String
        public var success: String
        public var failure: String

        public init(label: String, success: String, failure: String) {
            self.label = label
            self.success = success
            self.failure = failure
        }
    }

    public static let searchMarker = "🔍"
    public static let bodiesMarker = "💀"
    public static let listenMarker = "👂"
    public static let gambleMarker = "🎲"
    /// The lowest roll of the d20 that wins a gamble.
    public static let successRoll = 11

    public var search: String?
    public var bodies: String?
    public var listen: String?
    public var gamble: Gamble?

    public init(search: String? = nil, bodies: String? = nil, listen: String? = nil, gamble: Gamble? = nil) {
        self.search = search
        self.bodies = bodies
        self.listen = listen
        self.gamble = gamble
    }

    public var isEmpty: Bool { search == nil && bodies == nil && listen == nil && gamble == nil }

    /// Reads the lines of a room's entry text; every other line is none of its business.
    public init(content: String) {
        for rawLine in content.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if let text = Self.text(of: line, after: Self.searchMarker) {
                search = text
            } else if let text = Self.text(of: line, after: Self.bodiesMarker) {
                bodies = text
            } else if let text = Self.text(of: line, after: Self.listenMarker) {
                listen = text
            } else if let text = Self.text(of: line, after: Self.gambleMarker) {
                let parts = text.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
                if parts.count == 3, !parts[0].isEmpty, !parts[1].isEmpty, !parts[2].isEmpty {
                    gamble = Gamble(label: parts[0], success: parts[1], failure: parts[2])
                }
            }
        }
    }

    /// The lines to add to a room's entry text.
    public var lines: [String] {
        var lines: [String] = []
        if let search { lines.append("\(Self.searchMarker) \(Self.oneLine(search))") }
        if let bodies { lines.append("\(Self.bodiesMarker) \(Self.oneLine(bodies))") }
        if let listen { lines.append("\(Self.listenMarker) \(Self.oneLine(listen))") }
        if let gamble {
            lines.append("\(Self.gambleMarker) \(Self.oneLine(gamble.label)) | \(Self.oneLine(gamble.success)) | \(Self.oneLine(gamble.failure))")
        }
        return lines
    }

    /// The text of the outcome of a gamble for the roll of a d20.
    public func outcome(ofRoll roll: Int) -> (isSuccess: Bool, text: String)? {
        guard let gamble else { return nil }
        let isSuccess = roll >= Self.successRoll
        return (isSuccess, isSuccess ? gamble.success : gamble.failure)
    }

    private static func text(of line: String, after marker: String) -> String? {
        guard let rest = rest(of: line, after: marker), !rest.isEmpty else { return nil }
        return rest
    }

    /// The text after `marker`; `nil` when the line does not start with it. By scalars: a sign typed with the emoji keyboard
    /// carries an invisible selector and is another character ("↩️" is not "↩").
    static func rest(of line: String, after marker: String) -> String? {
        guard line.unicodeScalars.starts(with: marker.unicodeScalars) else { return nil }
        let rest = line.unicodeScalars.dropFirst(marker.unicodeScalars.count).drop { $0 == "\u{FE0F}" }
        return String(String.UnicodeScalarView(rest)).trimmingCharacters(in: .whitespaces)
    }

    /// A line holds one text: line breaks and the bar of the gamble's fields cannot be part of it.
    private static func oneLine(_ text: String) -> String {
        text.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "|", with: "/")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
