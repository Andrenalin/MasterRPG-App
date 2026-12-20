// @copyright André Trettin

import CoreGraphics
import CoreRPG
import SwiftUI

/// The floor texture of a room: a texture of the app or a Photo, repeated inside the room's outline on the 2D map and on the
/// 3D table. Both start the repeat at the map's top left corner and give a tile the same side, so a floor looks alike in 2D and
/// 3D.
public enum MapRoomFloor {
    /// The side of one repeat of the texture, in map units: twelve thicknesses of a wall, which is 1.8 m on a scanned map.
    public static func tileSide(forCanvas size: CGSize) -> CGFloat {
        MapStructureShape.defaultThickness(forCanvas: size) * 12
    }

    /// The most repeats of the texture inside one room before it is stretched over the room once instead: a room on a huge
    /// map with a tiny tile would otherwise cost more to draw than it is worth.
    public static let maximumTilesPerRoom = 4_096

    /// Whether the room is covered by repeats of the texture (`false`: by one stretched picture).
    public static func isTiled(roomBounds: CGRect, tileSide: CGFloat) -> Bool {
        guard tileSide > 0, roomBounds.width.isFinite, roomBounds.height.isFinite else { return false }
        return (roomBounds.width / tileSide).rounded(.up) * (roomBounds.height / tileSide).rounded(.up) <= CGFloat(maximumTilesPerRoom)
    }
}

extension MapEditorSession {
    /// The rooms that have a floor texture: the rooms of the map and the one being edited.
    var floorRooms: [MapEntryModel] {
        (entries.entries + editEntries.entries).filter { $0.isRoom && $0.textureId != nil && $0.coordinates.count >= 3 }
    }
}

/// The floor textures of the rooms, over the map picture and below the walls, the rooms' boundaries and the fog, so a room that
/// is still hidden is covered like the picture is. Drawn like the other canvas layers: pan and zoom are applied inside the
/// layer's own `GraphicsContext`, see `MapStructureLayer`.
struct MapRoomFloorLayer: View {
    let session: MapEditorSession
    let transform: ViewportTransform
    let viewportSize: CGSize

    @Environment(MapRootModel.self) private var root
    @State private var textures = MapStructureTextureStore()

    var body: some View {
        let floors = session.floorRooms
        let canvasSize = session.mapCanvasSize
        let photoRoot = root.photoRoot
        let keys = MapStructureTextureStore.keys(of: floors, photoRoot: photoRoot)
        let ids = MapStructureTextureStore.textureIds(of: floors)
        Canvas(opaque: false, colorMode: .nonLinear, rendersAsynchronously: false) { context, _ in
            guard !floors.isEmpty else { return }
            // Translate then scale, like `ViewportGeometry.viewportPoint`: everything below is in map coordinates.
            context.translateBy(x: transform.offset.x, y: transform.offset.y)
            context.scaleBy(x: transform.scale, y: transform.scale)
            let tileSide = MapRoomFloor.tileSide(forCanvas: canvasSize)
            for room in floors {
                guard let textureId = room.textureId, let image = textures.images[textureId], image.width > 0 else { continue }
                var path = Path()
                path.addLines(room.coordinates)
                path.closeSubpath()
                let resolved = Image(decorative: image, scale: 1)
                if MapRoomFloor.isTiled(roomBounds: path.boundingRect, tileSide: tileSide) {
                    context.fill(path, with: .tiledImage(resolved, origin: .zero, scale: tileSide / CGFloat(image.width)))
                } else {
                    context.fill(path, with: .tiledImage(
                        resolved,
                        origin: path.boundingRect.origin,
                        scale: max(path.boundingRect.width / CGFloat(image.width), path.boundingRect.height / CGFloat(image.height))
                    ))
                }
            }
        }
        .frame(width: viewportSize.width, height: viewportSize.height, alignment: .topLeading)
        .allowsHitTesting(false)
        // Loads what is not loaded yet, and again when a texture photo arrives on this device.
        .task(id: keys) {
            await textures.load(ids, from: photoRoot)
        }
    }
}
