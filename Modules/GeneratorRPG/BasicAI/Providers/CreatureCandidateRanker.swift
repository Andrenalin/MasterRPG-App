// @copyright André Trettin

#if !os(tvOS)

import Foundation

/// A Character the adventure may use as an enemy or a person, as the writer sees it.
public struct CreatureCandidate: Sendable, Equatable, Identifiable {
    public var id: UUID
    public var name: String
    /// "monster", "character" or "game master": what the Character is marked as.
    public var kind: String
    public var tags: [String]
    /// The start of its description; may be empty.
    public var summary: String

    public init(id: UUID, name: String, kind: String = "", tags: [String] = [], summary: String = "") {
        self.id = id
        self.name = name
        self.kind = kind
        self.tags = tags
        self.summary = summary
    }
}

/// Chooses the creatures a location is offered. The small on-device model cannot read a list of hundreds of monsters, so the
/// code keeps those whose name, tags or description share words with what the location is about, and fills up with a seeded
/// sample of the others, so that a library without matching words still gets a mix.
public enum CreatureCandidateRanker {
    /// - Parameters:
    ///   - theme: The words the location is about (its place, name, foes and clue).
    ///   - limit: The most candidates to keep.
    ///   - seed: Decides the order of equal scores, so the same adventure gets the same list.
    public static func rank(_ candidates: [CreatureCandidate], theme: String, limit: Int, seed: UInt64) -> [CreatureCandidate] {
        guard candidates.count > limit else { return candidates.sorted(by: Self.byName) }
        let words = Self.words(in: theme)
        let scored = candidates.enumerated().map { index, candidate -> (score: Int, order: UInt64, candidate: CreatureCandidate) in
            (score(candidate, words: words), mix(seed, UInt64(index)), candidate)
        }
        let kept = scored.sorted { lhs, rhs in
            lhs.score != rhs.score ? lhs.score > rhs.score : lhs.order < rhs.order
        }.prefix(limit)
        return kept.map(\.candidate)
    }

    static func score(_ candidate: CreatureCandidate, words: Set<String>) -> Int {
        guard !words.isEmpty else { return 0 }
        var score = 0
        score += 3 * words.intersection(Self.words(in: candidate.name)).count
        score += 2 * words.intersection(Self.words(in: candidate.tags.joined(separator: " "))).count
        score += words.intersection(Self.words(in: candidate.summary)).count
        return score
    }

    /// The words of a text that carry a meaning: lowercased, without accents, at least four letters. Plural endings are cut,
    /// so "skeletons" meets "skeleton".
    static func words(in text: String) -> Set<String> {
        var result: Set<String> = []
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        for piece in folded.split(whereSeparator: { !$0.isLetter }) {
            var word = String(piece)
            guard word.count >= 4 else { continue }
            if word.hasSuffix("s"), word.count > 4 { word.removeLast() }
            result.insert(word)
        }
        return result
    }

    private static func byName(_ lhs: CreatureCandidate, _ rhs: CreatureCandidate) -> Bool {
        lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
    }

    /// SplitMix64 of a seed and an index: the same pair always gives the same number, whatever the order of a collection.
    private static func mix(_ seed: UInt64, _ index: UInt64) -> UInt64 {
        var value = seed &+ (index &+ 1) &* 0x9E37_79B9_7F4A_7C15
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}

#endif
