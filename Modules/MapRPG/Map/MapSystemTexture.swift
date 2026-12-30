// @copyright André Trettin

import CoreGraphics
import Foundation
import SwiftUI

/// The textures that come with the app (the floors of the generator): a wall, door, window or piece of furniture can wear one
/// like a Photo. They are stored as the texture id of the entry with a fixed id each, so nothing else in the map, its sync or its
/// export has to know them; no Photo has such an id.
enum MapSystemTexture {
    /// "SYSTEMTX", then zeros, then the number of the texture.
    private static let prefix: [UInt8] = [0x53, 0x59, 0x53, 0x54, 0x45, 0x4D, 0x54, 0x58]

    /// The id an entry stores for `texture` at the standard size.
    static func id(of texture: MapGeneratorFloorTexture) -> UUID {
        id(of: texture, size: .standard)
    }

    /// The id an entry stores for `texture` at `size`. The size is the byte before the number of the texture; ids stored before
    /// there were sizes have a 0 there, which is the standard size.
    static func id(of texture: MapGeneratorFloorTexture, size: MapSystemTextureSize) -> UUID {
        UUID(uuid: (
            prefix[0], prefix[1], prefix[2], prefix[3], prefix[4], prefix[5], prefix[6], prefix[7],
            0, 0, 0, 0, 0, 0, UInt8(size.rawValue), UInt8(texture.rawValue + 1)
        ))
    }

    /// The texture a stored id stands for, whatever its size; `nil` for the id of a Photo.
    static func texture(for id: UUID) -> MapGeneratorFloorTexture? {
        let bytes = id.uuid
        guard bytes.0 == prefix[0], bytes.1 == prefix[1], bytes.2 == prefix[2], bytes.3 == prefix[3],
              bytes.4 == prefix[4], bytes.5 == prefix[5], bytes.6 == prefix[6], bytes.7 == prefix[7],
              bytes.8 == 0, bytes.9 == 0, bytes.10 == 0, bytes.11 == 0, bytes.12 == 0, bytes.13 == 0,
              MapSystemTextureSize(rawValue: Int(bytes.14)) != nil else { return nil }
        return MapGeneratorFloorTexture(rawValue: Int(bytes.15) - 1)
    }

    /// The size a stored id stands for; `nil` for the id of a Photo.
    static func size(for id: UUID) -> MapSystemTextureSize? {
        texture(for: id) == nil ? nil : MapSystemTextureSize(rawValue: Int(id.uuid.14))
    }

    /// Whether `id` is the id of a texture of the app, not of a Photo.
    static func isSystem(_ id: UUID) -> Bool {
        texture(for: id) != nil
    }

    /// The side of a tile, in pixels: a tile is a meter at the standard size, so a pixel is a millimeter, and the 3D table can be
    /// looked at from close by.
    static let tilePixels = 1024

    /// A tile takes about 4 MB, so the system may drop them when memory runs short; they are made again.
    @MainActor private static let tiles = NSCache<NSNumber, CGImage>()

    /// The picture of a texture: a tile of two squares of the plan on each side, made once. How large it is on a wall depends on
    /// the size of the id.
    @MainActor
    static func image(of texture: MapGeneratorFloorTexture) -> CGImage? {
        let key = NSNumber(value: texture.rawValue)
        if let tile = tiles.object(forKey: key) { return tile }
        let renderer = ImageRenderer(content: MapSystemTextureTile(texture: texture))
        renderer.scale = 1
        renderer.isOpaque = true
        guard let image = renderer.cgImage else { return nil }
        tiles.setObject(image, forKey: key)
        return image
    }
}

/// How large the pattern of a texture of the app is on the faces of walls, doors and furniture on the 3D table: the length of one
/// picture of it in the world of the map. The stored id carries it, so a texture can be chosen in several sizes.
enum MapSystemTextureSize: Int, CaseIterable, Identifiable, Sendable {
    /// Added with the first sizes: an id without a size is this one, so maps saved before keep their id.
    case standard = 0
    case fine, large, huge

    var id: Int { rawValue }

    /// The side of one picture, in meters.
    var meters: Double {
        switch self {
        case .fine: 0.5
        case .standard: 1
        case .large: 2
        case .huge: 4
        }
    }

    var title: LocalizedStringResource {
        switch self {
        case .fine: LocalizedStringResource("Fine", bundle: .module)
        case .standard: LocalizedStringResource("Standard", bundle: .module)
        case .large: LocalizedStringResource("Large", bundle: .module)
        case .huge: LocalizedStringResource("Huge", bundle: .module)
        }
    }
}

/// A texture of the app drawn on its own colour: the tile that the faces of walls and furniture show.
struct MapSystemTextureTile: View {
    let texture: MapGeneratorFloorTexture

    var body: some View {
        Canvas { context, size in
            let box = CGRect(origin: .zero, size: size)
            context.fill(Path(box), with: .color(texture.baseColor))
            let brush = MapGeneratorTextureBrush(cell: size.width / 2)
            brush.draw(texture, in: &context, box: box, seed: texture.rawValue + 1, line: brush.line)
        }
        .frame(width: CGFloat(MapSystemTexture.tilePixels), height: CGFloat(MapSystemTexture.tilePixels))
    }
}

extension MapGeneratorFloorTexture {
    /// The colour of the material, below the pattern of its joints and tints.
    var baseColor: Color {
        switch self {
        case .planks: Color(red: 0.72, green: 0.54, blue: 0.34)
        case .parquet: Color(red: 0.64, green: 0.44, blue: 0.26)
        case .flagstones: Color(red: 0.69, green: 0.68, blue: 0.64)
        case .tiles: Color(red: 0.80, green: 0.74, blue: 0.64)
        case .marble: Color(red: 0.88, green: 0.87, blue: 0.84)
        case .paving: Color(red: 0.60, green: 0.58, blue: 0.56)
        case .cobblestone: Color(red: 0.55, green: 0.53, blue: 0.50)
        case .earth: Color(red: 0.50, green: 0.39, blue: 0.27)
        case .rock: Color(red: 0.46, green: 0.44, blue: 0.42)
        case .gravel: Color(red: 0.62, green: 0.61, blue: 0.59)
        case .blueGravel: Color(red: 0.50, green: 0.56, blue: 0.62)
        case .sand: Color(red: 0.85, green: 0.76, blue: 0.55)
        case .dirt: Color(red: 0.40, green: 0.30, blue: 0.21)
        case .stoneBlocks: Color(red: 0.66, green: 0.64, blue: 0.60)
        case .brick: Color(red: 0.62, green: 0.32, blue: 0.24)
        case .lightWood: Color(red: 0.86, green: 0.72, blue: 0.50)
        case .darkWood: Color(red: 0.36, green: 0.22, blue: 0.13)
        case .ironPlate: Color(red: 0.34, green: 0.35, blue: 0.37)
        case .copper: Color(red: 0.72, green: 0.45, blue: 0.27)
        case .steel: Color(red: 0.64, green: 0.67, blue: 0.70)
        case .carpet: Color(red: 0.56, green: 0.17, blue: 0.17)
        case .concrete: Color(red: 0.66, green: 0.66, blue: 0.65)
        case .linoleum: Color(red: 0.70, green: 0.72, blue: 0.66)
        case .plastic: Color(red: 0.90, green: 0.91, blue: 0.92)
        case .rubber: Color(red: 0.17, green: 0.17, blue: 0.18)
        case .glass: Color(red: 0.68, green: 0.83, blue: 0.87)
        case .deckPlate: Color(red: 0.38, green: 0.42, blue: 0.47)
        case .hullPanel: Color(red: 0.78, green: 0.81, blue: 0.85)
        case .screen: Color(red: 0.06, green: 0.12, blue: 0.18)
        case .upholstery: Color(red: 0.22, green: 0.31, blue: 0.44)
        case .greenery: Color(red: 0.27, green: 0.45, blue: 0.22)
        case .roofTiles: Color(red: 0.69, green: 0.32, blue: 0.23)
        case .slate: Color(red: 0.36, green: 0.39, blue: 0.45)
        case .thatch: Color(red: 0.73, green: 0.61, blue: 0.33)
        case .shingles: Color(red: 0.49, green: 0.35, blue: 0.23)
        case .corrugated: Color(red: 0.56, green: 0.60, blue: 0.63)
        case .roofFelt: Color(red: 0.32, green: 0.33, blue: 0.35)
        case .plaster: Color(red: 0.89, green: 0.84, blue: 0.72)
        case .timberFrame: Color(red: 0.87, green: 0.81, blue: 0.69)
        }
    }
}
