// @copyright André Trettin

import Foundation

/// What the party can do in a room of a Solo Game besides fighting and leaving, written in the room's entry like the choices of the
/// story are written in an Adventure's entries, so it can be read and edited like any other text:
/// - a line `🔍 <text>` is what the party finds when it searches the room,
/// - a line `💀 <text>` is what it finds on the bodies of the creatures of the room, after the fight,
/// - a line `👂 <text>` is what it hears when it listens at the door of the room, before it goes in,
/// - a line `🎲 <label> | <success> | <failure>` is a risk the party may take in the room: the players roll at the table and
///   the host says whether it worked,
/// - a line `💤 <roll> | <success> | <failure>` says the creatures of the room are asleep: the party that comes in has to roll
///   ("Stealth: hard"). It gets past them when it works; they wake when it fails.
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
    public static let sleepMarker = "💤"

    public var search: String?
    public var bodies: String?
    public var listen: String?
    public var gamble: Gamble?
    /// The roll to get past the sleeping creatures of the room; its label is what is rolled.
    public var sleep: Gamble?

    public init(
        search: String? = nil, bodies: String? = nil, listen: String? = nil, gamble: Gamble? = nil, sleep: Gamble? = nil
    ) {
        self.search = search
        self.bodies = bodies
        self.listen = listen
        self.gamble = gamble
        self.sleep = sleep
    }

    public var isEmpty: Bool { search == nil && bodies == nil && listen == nil && gamble == nil && sleep == nil }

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
                gamble = Self.roll(in: text) ?? gamble
            } else if let text = Self.text(of: line, after: Self.sleepMarker) {
                sleep = Self.roll(in: text) ?? sleep
            }
        }
    }

    /// `<label> | <success> | <failure>`; `nil` when a part is missing.
    private static func roll(in text: String) -> Gamble? {
        let parts = text.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 3, parts.allSatisfy({ !$0.isEmpty }) else { return nil }
        return Gamble(label: parts[0], success: parts[1], failure: parts[2])
    }

    private static func line(_ marker: String, _ roll: Gamble) -> String {
        "\(marker) \(oneLine(roll.label)) | \(oneLine(roll.success)) | \(oneLine(roll.failure))"
    }

    /// The lines to add to a room's entry text.
    public var lines: [String] {
        var lines: [String] = []
        if let search { lines.append("\(Self.searchMarker) \(Self.oneLine(search))") }
        if let bodies { lines.append("\(Self.bodiesMarker) \(Self.oneLine(bodies))") }
        if let listen { lines.append("\(Self.listenMarker) \(Self.oneLine(listen))") }
        if let gamble { lines.append(Self.line(Self.gambleMarker, gamble)) }
        if let sleep { lines.append(Self.line(Self.sleepMarker, sleep)) }
        return lines
    }

    /// The text of how a risk ended.
    public func outcome(isSuccess: Bool) -> String? {
        gamble.map { isSuccess ? $0.success : $0.failure }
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
