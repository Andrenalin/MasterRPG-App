// @copyright André Trettin

import Foundation

/// The body height as the editor's fields hold it: one height or a range, in centimeters.
public struct BodyHeightDraft: Equatable, Sendable {
    public enum Mode: CaseIterable, Sendable {
        case fixed
        case range
    }

    public var mode: Mode
    /// The ends of the range; `nil` while a field is empty.
    public var lower: Int?
    public var upper: Int?

    /// The fields for a stored body height. A value that says no height leaves them empty.
    public init(value: String) {
        let range = BodyHeight.centimeters(of: value)
        lower = range?.lowerBound
        upper = range?.upperBound
        mode = range.map { $0.lowerBound == $0.upperBound } == true ? .fixed : .range
    }

    /// The one height: the middle of the range until it is typed. A range stays as it was, so switching back shows it.
    public var fixed: Int? {
        get {
            guard let lower, let upper else { return lower ?? upper }
            return (lower + upper) / 2
        }
        set {
            lower = newValue
            upper = newValue
        }
    }

    /// The body height as it is stored; `nil` while the fields make no height.
    public var value: String? {
        let ends: (Int, Int)
        switch mode {
        case .fixed:
            guard let fixed else { return nil }
            ends = (fixed, fixed)
        case .range:
            guard let lower, let upper else { return nil }
            ends = (lower, upper)
        }
        let range = min(ends.0, ends.1)...max(ends.0, ends.1)
        let stored = BodyHeight.stored(range)
        // A bare number of 10 or less reads as meters: only what reads back the same is stored.
        return BodyHeight.centimeters(of: stored) == range ? stored : nil
    }

    /// The category of the height that is stored.
    public var size: CreatureSize? {
        value.flatMap { BodyHeight.centimeters(of: $0) }.map { CreatureSize(containing: $0) }
    }

    /// A range takes the range of the category, one height its middle.
    public mutating func choose(_ size: CreatureSize) {
        lower = size.centimeters.lowerBound
        upper = size.centimeters.upperBound
        if mode == .fixed { fixed = fixed }
    }
}
