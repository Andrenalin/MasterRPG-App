// @copyright André Trettin

import Foundation

/// A kind of surface the texture scan looks for in photos, to make a wall or floor texture of it.
///
/// Vision's classifier has no "stone" or "plank" class, only these labels (`visionIdentifiers`): a rock face, a cliff
/// or a ruin is the stone, processed wood the planks. A flat studio picture of a surface is often labeled just
/// "material", which is no match, so the scan finds surfaces inside photos better than swatches.
public enum PhotoTextureMaterial: String, CaseIterable, Sendable, Hashable, Identifiable {
    case stone, brick, wood, grass, sand, dirt, snow, ice, lava, fabric

    public var id: String { rawValue }

    /// The classifier labels that stand for this material.
    var visionIdentifiers: [String] {
        switch self {
        case .stone: ["rocks", "cliff", "ruins", "cave"]
        case .brick: ["brick"]
        case .wood: ["wood_processed", "wood_natural"]
        case .grass: ["grass"]
        case .sand: ["sand", "sand_dune"]
        case .dirt: ["dirt_road"]
        case .snow: ["snow"]
        case .ice: ["ice"]
        case .lava: ["lava"]
        case .fabric: ["textile"]
        }
    }

    /// The materials a first scan looks for: what walls and floors of a map are made of.
    public static let defaultSelection: Set<PhotoTextureMaterial> = [.stone, .brick, .wood]

    public var title: String {
        switch self {
        case .stone: String(localized: "Stone", bundle: .module)
        case .brick: String(localized: "Brick", bundle: .module)
        case .wood: String(localized: "Wood", bundle: .module)
        case .grass: String(localized: "Grass", bundle: .module)
        case .sand: String(localized: "Sand", bundle: .module)
        case .dirt: String(localized: "Dirt", bundle: .module)
        case .snow: String(localized: "Snow", bundle: .module)
        case .ice: String(localized: "Ice", bundle: .module)
        case .lava: String(localized: "Lava", bundle: .module)
        case .fabric: String(localized: "Fabric", bundle: .module)
        }
    }

    public var systemImage: String {
        switch self {
        case .stone: "mountain.2"
        case .brick: "square.grid.3x3.fill"
        case .wood: "tree"
        case .grass: "leaf"
        case .sand: "sun.dust"
        case .dirt: "circle.dotted"
        case .snow: "snowflake"
        case .ice: "thermometer.snowflake"
        case .lava: "flame"
        case .fabric: "tshirt"
        }
    }
}

/// What the classifier said about one image: a label and how sure it is.
struct PhotoTextureLabel: Equatable, Sendable {
    let identifier: String
    let confidence: Float
}

/// The rules that decide whether a classified window is a piece of one material. Pure, so they are testable without
/// running Vision.
enum PhotoTextureMatchPolicy {
    /// A window is a piece of a material when one of its labels is at least this sure ...
    static let minimumConfidence: Float = 0.35
    /// ... and it is among this many of the window's most sure labels: a window of a tavern with a wooden table says
    /// "wood" with some confidence, but is no wood texture.
    static let rankLimit = 3

    /// The material of the window, `nil` when it is none of `materials`.
    static func match(
        _ labels: [PhotoTextureLabel],
        materials: Set<PhotoTextureMaterial>
    ) -> (material: PhotoTextureMaterial, confidence: Float)? {
        let ranked = labels.sorted { $0.confidence > $1.confidence }.prefix(rankLimit)
        for label in ranked where label.confidence >= minimumConfidence {
            if let material = materials.first(where: { $0.visionIdentifiers.contains(label.identifier) }) {
                return (material, label.confidence)
            }
        }
        return nil
    }
}
