// @copyright André Trettin

#if !os(tvOS)

import Foundation
import TableRPG

/// Picks for each place of a story one of the game master's own Tables to take its loot from.
enum AdventureLootMatcher {
    /// The Table for each text about a place, in their order; `nil` where none fits and one has to be written. A Table of
    /// loot fits anywhere; any other fits where its name, tags or description share a word with the place. The best one
    /// wins, and one no other place has yet before one that is taken.
    static func matches(for places: [String], in candidates: [TableCandidate]) -> [TableCandidate?] {
        var used: Set<UUID> = []
        return places.map { place in
            let words = words(in: place)
            let scored = candidates.map { candidate in
                let named = words.intersection(Self.words(in: ([candidate.name] + candidate.tags).joined(separator: " "))).count
                let described = words.intersection(Self.words(in: candidate.description)).count
                return (candidate: candidate, score: named * 3 + described + (candidate.isLoot ? 2 : 0))
            }.filter { $0.score > 0 }
            let free = scored.filter { !used.contains($0.candidate.id) }
            // The first of equals: the order of the candidates, so that a run is the same again.
            let best = (free.isEmpty ? scored : free).reduce(nil as (candidate: TableCandidate, score: Int)?) { best, next in
                next.score > (best?.score ?? 0) ? next : best
            }
            if let best { used.insert(best.candidate.id) }
            return best?.candidate
        }
    }

    /// The words that say something: those of four letters and more, without case and accents.
    private static func words(in text: String) -> Set<String> {
        Set(text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split { !$0.isLetter }.filter { $0.count >= 4 }.map(String.init))
    }
}

#endif
