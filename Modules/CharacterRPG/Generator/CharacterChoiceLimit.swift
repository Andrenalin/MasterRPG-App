// @copyright André Trettin

#if !os(tvOS)

/// How often the entries of a choice of several can still be taken.
struct CharacterChoiceLimit: Equatable {
    /// How many the slot takes.
    var count: Int
    /// A value says how many (`countFrom`), so 0 is none. Any other choice takes at least one.
    var isCounted = false
    /// The levels a choice of spells can add up to; `nil` for other choices.
    var levelBudget: Int?

    private var limit: Int { isCounted ? count : max(1, count) }

    /// How often more an entry of `level` can be chosen next to `chosen`, whose levels add up to `spentLevels`.
    func remaining(level: Int?, chosen: Int, spentLevels: Int) -> Int {
        if let levelBudget { return max(0, levelBudget - spentLevels) / max(1, level ?? 1) }
        // A choice of one gives up what it has for the new one.
        return limit == 1 ? 1 : max(0, limit - chosen)
    }

    /// The highest number of an entry's stepper: `taken` now, `copies` at most, `remaining` more.
    func maximum(taken: Int, copies: Int, remaining: Int) -> Int {
        if levelBudget == nil, limit <= 1 { return max(taken, limit) }
        return max(taken, min(copies, taken + remaining))
    }

    /// The entries after `name` is taken `times` times; `nil` when that is more than the choice takes.
    func choosing(_ name: String, times: Int, from chosen: [String]) -> [String]? {
        var changed = chosen.filter { $0 != name }
        let added = max(0, times)
        if levelBudget == nil, limit == 1, added > 0 { changed = [] }
        changed += Array(repeating: name, count: added)
        if levelBudget == nil, added > 0, changed.count > limit { return nil }
        return changed
    }
}

#endif
