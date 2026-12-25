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
}
