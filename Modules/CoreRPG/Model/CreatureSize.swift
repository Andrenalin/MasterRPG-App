// @copyright André Trettin

import Foundation

/// The size categories of a creature and the body heights each stands for. The map's pin sizes
/// (`MapPinModel.MapPinSize`) are these, by raw value.
public enum CreatureSize: Int, CaseIterable, Identifiable, Sendable {
    case tiny = 0
    case small = 1
    case normal = 2
    case large = 3
    case huge = 4
    case gargantuan = 5

    public var id: Int { rawValue }

    /// The body heights of the category. The categories follow on from each other without a gap.
    public var centimeters: ClosedRange<Int> {
        switch self {
        case .tiny: 10...60
        case .small: 60...140
        case .normal: 140...210
        case .large: 210...400
        case .huge: 400...800
        case .gargantuan: 800...1600
        }
    }

    public var title: LocalizedStringResource {
        switch self {
        case .tiny: LocalizedStringResource("Tiny", bundle: .module)
        case .small: LocalizedStringResource("Small", bundle: .module)
        case .normal: LocalizedStringResource("Normal", bundle: .module)
        case .large: LocalizedStringResource("Large", bundle: .module)
        case .huge: LocalizedStringResource("Huge", bundle: .module)
        // Short: six segments share the width of an iPhone.
        case .gargantuan: LocalizedStringResource("Giant", bundle: .module)
        }
    }

    /// The category a height belongs to, by its middle. A height on the border of two is the smaller one.
    public init(containing centimeters: ClosedRange<Int>) {
        let middle = (centimeters.lowerBound + centimeters.upperBound) / 2
        self = Self.allCases.first { middle <= $0.centimeters.upperBound } ?? .gargantuan
    }

    /// The category a word names, for sheets that carry a size category instead of a measure:
    /// "Large", "Gargantuan", "Sehr groß". `nil` for any other text.
    public init?(named text: String) {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let firstWord = name.split(whereSeparator: { !$0.isLetter }).first.map(String.init) ?? ""
        guard let size = Self.names[name] ?? Self.names[firstWord] else { return nil }
        self = size
    }

    /// English and German words, and the short forms of the d20 sheets.
    private static let names: [String: CreatureSize] = [
        "tiny": .tiny, "winzig": .tiny, "sehr klein": .tiny,
        "small": .small, "sm": .small, "klein": .small,
        "normal": .normal, "medium": .normal, "med": .normal, "mittel": .normal, "mittelgroß": .normal, "mittelgross": .normal,
        "large": .large, "lg": .large, "groß": .large, "gross": .large,
        "huge": .huge, "riesig": .huge, "sehr groß": .huge, "sehr gross": .huge,
        "colossal": .gargantuan, "gargantuan": .gargantuan, "grg": .gargantuan, "gigantic": .gargantuan,
        "giant": .gargantuan, "gigant": .gargantuan, "kolossal": .gargantuan, "gigantisch": .gargantuan, "gewaltig": .gargantuan
    ]
}
