// @copyright André Trettin

import Foundation

/// How a Character sees in the dark, which matters in the flashlight mode of a map. The raw value is saved and sent: never
/// renumber a case.
public enum CharacterVision: Int, CaseIterable, Identifiable, Codable, Sendable {
    case normal = 0
    /// Sees everything in sight in grey while some light is in sight, lit ground in color.
    case night = 1
    /// Sees everything in sight in grey without any light, lit ground in color.
    case dark = 2

    /// How far night vision and dark vision reach, in meters.
    public static let rangeMeters = 50.0

    public var id: Int { rawValue }

    public var title: LocalizedStringResource {
        switch self {
        case .normal: LocalizedStringResource("Normal Sight", bundle: .module)
        case .night: LocalizedStringResource("Night Vision", bundle: .module)
        case .dark: LocalizedStringResource("Dark Vision", bundle: .module)
        }
    }

    /// The title next to the label "Vision".
    public var shortTitle: LocalizedStringResource {
        switch self {
        case .normal: LocalizedStringResource("Normal", bundle: .module)
        case .night: LocalizedStringResource("Night", bundle: .module)
        case .dark: LocalizedStringResource("Dark", bundle: .module)
        }
    }

    /// What this sight sees.
    public var explanation: LocalizedStringResource {
        switch self {
        case .normal: LocalizedStringResource("Sees only what light shows in flashlight mode.", bundle: .module)
        case .night: LocalizedStringResource("Sees in grey up to 50 m in flashlight mode, while some light is in sight.", bundle: .module)
        case .dark: LocalizedStringResource("Sees in grey up to 50 m in flashlight mode, even without any light.", bundle: .module)
        }
    }
}
