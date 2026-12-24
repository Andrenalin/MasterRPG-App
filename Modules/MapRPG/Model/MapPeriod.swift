// @copyright André Trettin

import Foundation

/// The time a place belongs to: it decides which places, rooms, furniture and textures the generators offer.
public enum MapPeriod: Int, CaseIterable, Identifiable, Codable, Sendable {
    case fantasy, modern, future

    public var id: Int { rawValue }

    public var title: LocalizedStringResource {
        switch self {
        case .fantasy: LocalizedStringResource("Medieval Fantasy", bundle: .module)
        case .modern: LocalizedStringResource("Modern", bundle: .module)
        case .future: LocalizedStringResource("Future", bundle: .module)
        }
    }

    public var systemImage: String {
        switch self {
        case .fantasy: "shield"
        case .modern: "building.2"
        case .future: "sparkles"
        }
    }

    /// When the game is set, in the words a writing model is told.
    public var englishName: String {
        switch self {
        case .fantasy: "medieval fantasy"
        case .modern: "the present day"
        case .future: "the far future, science fiction"
        }
    }
}
