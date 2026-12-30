// @copyright André Trettin

extension Collection where Element: Comparable {
    /// The middle value in order, and of the two middle values of an even count the larger one, so it is always one of the
    /// values; `nil` without any. The PDF readers measure lines and rows with it.
    var upperMedian: Element? {
        let sorted = sorted()
        return sorted.isEmpty ? nil : sorted[sorted.count / 2]
    }
}
