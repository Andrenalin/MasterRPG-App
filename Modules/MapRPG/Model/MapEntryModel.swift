// @copyright André Trettin

import CoreRPG
import CoreGraphics
import Foundation

/// Public so the 3D table (GameRPG, a separate module) can hold and cycle its
/// own `displayMode` to satisfy `GameToolBarSession` — the same shared-toolbar
/// preview mode the 2D map already offers.
public enum MapDisplayMode: Int, Identifiable, Equatable, Hashable, CaseIterable, Sendable {
    case master = 0
    case player = 1
    case reader = 2

    public var id: Int {
        rawValue
    }
}

/// What a map entry is. A room, hex grid cell, wall, door or window is stored the same way, as a polygon.
/// The raw value is saved in the database (`RPGMapEntry.roomType`), so never renumber a case.
public enum MapRoomType: Int, Equatable, Hashable, CaseIterable, Codable, Sendable {
    case room = 0
    case hexGrid = 1
    case wall = 2
    case door = 3
    case window = 4
    /// Hides ground that no room covers (the rock around a dungeon). Players see it as fog, like a hidden room. The game
    /// master does not see it at all, cannot select or reveal it, and no list shows it.
    case fill = 5
    /// A table, chair, bed or another piece of furniture: a solid with its own look on the 3D table. Like a wall it is no room:
    /// it is not listed, not revealed and not a place for a pin, and it can carry a texture.
    case furniture = 6
    /// The cover tile of the map: the piece of the picture the fog of hidden rooms repeats. It is no entry of the map: it lives in
    /// `DisplayConfigModel.tileCoordinates`, and the editor shows it as an entry of this type only while it edits it. No map
    /// stores an entry of this type.
    case cover = 7
}

public struct MapEntryModel: Identifiable, Equatable, Hashable, Codable, Sendable {
    public init(id: UUID, name: String, content: String, coordinates: [CGPoint], isHexGrid: Bool = false, roomType: MapRoomType = .room, textureId: UUID? = nil, standingHeight: Double? = nil, standingBase: Double? = nil, furnitureKind: MapFurnitureKind? = nil, isShown: Bool = false, focused: Bool = false, displayState: Int = 0) {
        self.id = id
        self.name = name
        self.content = content
        self.coordinates = coordinates
        self.roomType = isHexGrid ? .hexGrid : roomType
        self.textureId = textureId
        self.standingHeight = standingHeight
        self.standingBase = standingBase
        self.furnitureKind = furnitureKind
        self.isShown = isShown
        self.focused = focused
        self.displayState = displayState
    }

    public init(id: UUID, name: CRDT<String>, content: CRDT<String>, coordinates: CRDTDataUpdate<[CGPoint]>, isHexGrid: Bool, roomType: MapRoomType = .room, textureId: UUID? = nil, standingHeight: Double? = nil, standingBase: Double? = nil, furnitureKind: MapFurnitureKind? = nil, isShown: Bool) {
        self.id = id
        _name = name
        _content = content
        _coordinates = coordinates
        self.roomType = isHexGrid ? .hexGrid : roomType
        self.textureId = textureId
        self.standingHeight = standingHeight
        self.standingBase = standingBase
        self.furnitureKind = furnitureKind
        self.isShown = isShown
        self.focused = false
        self.displayState = self.roomType == .room ? 0 : DisplayStateMask.groupHidden.rawValue
    }

    public var id: UUID
    @CRDT public var name: String
    @CRDT public var content: String
    @CRDTDataUpdate public var coordinates: [CGPoint]
    /// What the entry is. Only `.room` is listed, selected and revealed like a room (see `isRoom`).
    public var roomType: MapRoomType = .room
    /// Whether the entry is a hex grid cell. A view of `roomType`, kept as its own property because
    /// the database and older versions store it as a flag.
    public var isHexGrid: Bool {
        get { roomType == .hexGrid }
        set {
            if newValue {
                roomType = .hexGrid
            } else if roomType == .hexGrid {
                roomType = .room
            }
        }
    }
    /// The Photo on the vertical faces of a wall, door or window on the 3D table. Its top, and the faces of an entry without a
    /// texture, show the map photo underneath. `nil` for no texture, and for every other type.
    public var textureId: UUID?
    /// How high a wall, door or window stands on the 3D table, in the map's own unit (the unit of `coordinates`). `nil` takes
    /// the default of its type (`MapStructureShape.defaultHeight`), and so does every other type.
    public var standingHeight: Double?
    /// How high above the floor a door or window starts, in the map's own unit: the sill of a window. `nil` and 0 mean on the
    /// floor. The wall stands below a window's sill and, for a door or window, above its top.
    public var standingBase: Double?
    /// What a `.furniture` entry is: the solids it is made of follow from it (`MapFurnitureShape`). `nil` for every other type.
    public var furnitureKind: MapFurnitureKind?
    public var isShown: Bool = false

    public var focused: Bool = false
    public var displayState: Int = 0

    public init(from decoder: Decoder) throws {
        let container: KeyedDecodingContainer<MapEntryModel.CodingKeys> = try decoder.container(keyedBy: MapEntryModel.CodingKeys.self)
        
        self.id = try container.decode(UUID.self, forKey: MapEntryModel.CodingKeys.id)
        self._name = try container.decode(CRDT<String>.self, forKey: MapEntryModel.CodingKeys.name)
        self._content = try container.decode(CRDT<String>.self, forKey: MapEntryModel.CodingKeys.content)
        self._coordinates = try container.decode(CRDTDataUpdate<[CGPoint]>.self, forKey: MapEntryModel.CodingKeys.coordinates)
        // An entry from before the room type has only the flag.
        let isHexGrid = try container.decodeIfPresent(Bool.self, forKey: MapEntryModel.CodingKeys.isHexGrid) ?? false
        let storedType = try container.decodeIfPresent(Int.self, forKey: MapEntryModel.CodingKeys.roomType).flatMap(MapRoomType.init(rawValue:))
        self.roomType = isHexGrid ? .hexGrid : storedType ?? .room
        self.textureId = try container.decodeIfPresent(UUID.self, forKey: MapEntryModel.CodingKeys.textureId)
        self.standingHeight = try container.decodeIfPresent(Double.self, forKey: MapEntryModel.CodingKeys.standingHeight)
        self.standingBase = try container.decodeIfPresent(Double.self, forKey: MapEntryModel.CodingKeys.standingBase)
        self.furnitureKind = try container.decodeIfPresent(Int.self, forKey: MapEntryModel.CodingKeys.furnitureKind).flatMap(MapFurnitureKind.init(rawValue:))
        self.isShown = try container.decode(Bool.self, forKey: MapEntryModel.CodingKeys.isShown)
        self.focused = try container.decode(Bool.self, forKey: MapEntryModel.CodingKeys.focused)
        self.displayState = try container.decode(Int.self, forKey: MapEntryModel.CodingKeys.displayState)
    }
}

public extension MapEntryModel {
    /// A room the players see and the game master lists: neither a hex cell, a fill, a wall, a door nor a window.
    var isRoom: Bool { roomType == .room }

    /// Fog the players always see over ground that no room covers. It is no room: nothing lists it, the game master
    /// does not see it and cannot reveal it, and it holds no name or text.
    var isFill: Bool { roomType == .fill }

    /// Whether the entry takes part in what the game master sees and edits: every entry but a fill.
    var isVisibleToGameMaster: Bool { !isFill }

    /// A wall, door, window or piece of furniture of the building. Stored as a polygon like a room, but it is no room and
    /// neither hides pins nor gets revealed. It can carry a texture.
    var isStructure: Bool { roomType == .wall || roomType == .door || roomType == .window || roomType == .furniture }

    /// The editor's stand-in for the cover tile (`MapRoomType.cover`).
    var isCover: Bool { roomType == .cover }

    /// A piece of furniture: stands in a room, and shows only when the room does.
    var isFurniture: Bool { roomType == .furniture }

    /// Whether the entry is a door that stands open. A door has no reveal state of its own, so `isShown` holds it: it is saved,
    /// merged, sent to the players with the live state and undone like the reveal of a room, with no field of its own.
    var isOpenDoor: Bool { roomType == .door && isShown }

    /// Whether the room polygon spanned by `coordinates` contains the point.
    func contains(_ point: CGPoint) -> Bool {
        guard coordinates.count >= 3 else { return false }
        let path = CGMutablePath()
        path.addLines(between: coordinates)
        path.closeSubpath()
        return path.contains(point)
    }

    /// Whether the two room polygons share an area: an edge of one crosses an edge of the other,
    /// or one lies inside the other. Polygons that only touch along a border do not overlap.
    /// See CODE_AUDIT_29 §6.2.
    func overlaps(_ other: MapEntryModel) -> Bool {
        let own = coordinates
        let others = other.coordinates
        guard own.count >= 3, others.count >= 3,
              let ownBounds = own.bounds, let otherBounds = others.bounds,
              ownBounds.intersects(otherBounds) else { return false }
        for index in own.indices {
            let a = own[index], b = own[(index + 1) % own.count]
            for otherIndex in others.indices {
                let c = others[otherIndex], d = others[(otherIndex + 1) % others.count]
                if Self.segmentsCross(a, b, c, d) { return true }
            }
        }
        // No crossing edges: either disjoint or one inside the other. A vertex on the other's
        // border is not inside, so test the centroids too (a cell that exactly fills a room).
        return own.contains(where: { other.containsStrictly($0) })
            || others.contains(where: { containsStrictly($0) })
            || other.containsStrictly(Self.centroid(of: own))
            || containsStrictly(Self.centroid(of: others))
    }

    /// Inside and not on the border.
    private func containsStrictly(_ point: CGPoint) -> Bool {
        guard contains(point) else { return false }
        for index in coordinates.indices {
            let a = coordinates[index], b = coordinates[(index + 1) % coordinates.count]
            if Self.cross(a, b, point) == 0,
               point.x >= min(a.x, b.x), point.x <= max(a.x, b.x),
               point.y >= min(a.y, b.y), point.y <= max(a.y, b.y) {
                return false
            }
        }
        return true
    }

    /// A proper crossing: each segment's ends lie strictly on both sides of the other.
    private static func segmentsCross(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint) -> Bool {
        let d1 = cross(c, d, a), d2 = cross(c, d, b)
        let d3 = cross(a, b, c), d4 = cross(a, b, d)
        return ((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) && ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0))
    }

    private static func cross(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint) -> CGFloat {
        (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
    }

    private static func centroid(of points: [CGPoint]) -> CGPoint {
        let sum = points.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x, y: $0.y + $1.y) }
        return CGPoint(x: sum.x / CGFloat(points.count), y: sum.y / CGFloat(points.count))
    }
}

extension MapEntryModel {
    private var boundingBox: CGRect? { coordinates.bounds }

    var xOffset: CGFloat { boundingBox?.minX ?? 0 }
    var yOffset: CGFloat { boundingBox?.minY ?? 0 }
    var height: CGFloat { boundingBox?.maxY ?? 0 }
    var width: CGFloat { boundingBox?.maxX ?? 0 }

    var size: CGSize {
        let w = width - xOffset
        let h = height - yOffset
        return CGSize(width: w, height: h)
    }

    /// The middle of the room's bounding box, in canvas coordinates.
    var center: CGPoint {
        CGPoint(x: xOffset + size.width / 2, y: yOffset + size.height / 2)
    }

    var rect: CGRect {
        CGRect(origin: CGPoint(x: xOffset, y: yOffset) - 25, size: size + 25)
    }

    /// The room with 25 points of margin on every side, for the thumbnail crop: the origin moves
    /// up-left by the margin, so the size grows by it twice. `rect` stays as it was because the
    /// hex-grid toggle and the pin counter read it. See CODE_AUDIT_22a §5.2.
    var thumbnailRect: CGRect {
        CGRect(origin: CGPoint(x: xOffset, y: yOffset) - 25, size: size + 50)
    }
}

extension MapEntryModel: EntryDataAccessible {
    public var childId: UUID { id }
    /// Only rooms are rows of a map's lists: hex cells, walls, doors, windows, furniture and fill are only drawn.
    public var isListed: Bool { isRoom }
    public static func newChild(id: UUID) -> Self {
        empty(id)
    }

    public static var empty: MapEntryModel {
        empty(UUID())
    }

    public static func empty(_ id: UUID) -> MapEntryModel {
        MapEntryModel(id: id, name: "", content: "", coordinates: [])
    }

    /// The editor's stand-in for the cover tile of a map: it has the id of the display configuration and the tile's points.
    public static func cover(of displayConfig: DisplayConfigModel) -> MapEntryModel {
        MapEntryModel(id: displayConfig.id, name: "", content: "", coordinates: displayConfig.tileCoordinates, roomType: .cover, isShown: true)
    }

    public func duplicate() -> MapEntryModel {
        MapEntryModel(id: UUID(), name: name, content: content, coordinates: coordinates, roomType: roomType, textureId: textureId, standingHeight: standingHeight, standingBase: standingBase, furnitureKind: furnitureKind, isShown: isShown, focused: focused, displayState: displayState)
    }

    public func filter(with search: String) -> Bool {
        (search.isEmpty || name.localizedStandardContains(search) || content.localizedStandardContains(search))
    }
    
    public func linkContent() -> String { content }
}

extension MapEntryModel {
    /// The entry with what another place changed from `old` to `new`: every field that differs is taken, every other one
    /// stays as it is here. Unlike `merge`, a value only this entry changed is kept.
    func applying(changesFrom old: MapEntryModel, to new: MapEntryModel) -> MapEntryModel {
        var result = self
        if old.name != new.name { result._name = new._name }
        if old.content != new.content { result._content = new._content }
        if old.coordinates != new.coordinates { result._coordinates = new._coordinates }
        if old.roomType != new.roomType { result.roomType = new.roomType }
        if old.textureId != new.textureId { result.textureId = new.textureId }
        if old.standingHeight != new.standingHeight { result.standingHeight = new.standingHeight }
        if old.standingBase != new.standingBase { result.standingBase = new.standingBase }
        if old.furnitureKind != new.furnitureKind { result.furnitureKind = new.furnitureKind }
        if old.isShown != new.isShown { result.isShown = new.isShown }
        if old.focused != new.focused { result.focused = new.focused }
        if old.displayState != new.displayState { result.displayState = new.displayState }
        return result
    }
}

extension MapEntryModel: ItemDiffComparable {
    public func merge(_ other: MapEntryModel) -> MapEntryModel {
        MapEntryModel(
            id: id,
            name: $name.merged(other: other.$name),
            content: $content.merged(other: other.$content),
            coordinates: $coordinates.merged(other: other.$coordinates),
            isHexGrid: other.isHexGrid,
            roomType: other.roomType,
            textureId: other.textureId,
            standingHeight: other.standingHeight,
            standingBase: other.standingBase,
            furnitureKind: other.furnitureKind,
            isShown: other.isShown
        )
    }

    public func isSame(_ other: MapEntryModel) -> Bool {
        name == other.name &&
        content == other.content &&
        coordinates == other.coordinates &&
        roomType == other.roomType &&
        textureId == other.textureId &&
        standingHeight == other.standingHeight &&
        standingBase == other.standingBase &&
        furnitureKind == other.furnitureKind &&
        isShown == other.isShown
    }
}


#if DEBUG
extension MapEntryModel {
    /// Creates a test fixture with sensible defaults for testing.
    ///
    /// All parameters have default values, allowing you to specify only what matters for your test:
    /// ```swift
    /// let entry = MapEntryModel.fixture(name: "Test Map", coordinates: [CGPoint(x: 0, y: 0)])
    /// ```
    public static func fixture(
        id: UUID = UUID(),
        name: String = "Test Map Entry",
        content: String = "Test map content",
        coordinates: [CGPoint] = [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 100)],
        isHexGrid: Bool = false,
        roomType: MapRoomType = .room,
        textureId: UUID? = nil,
        standingHeight: Double? = nil,
        isShown: Bool = false,
        focused: Bool = false,
        displayState: Int = 0
    ) -> MapEntryModel {
        MapEntryModel(
            id: id,
            name: name,
            content: content,
            coordinates: coordinates,
            isHexGrid: isHexGrid,
            roomType: roomType,
            textureId: textureId,
            standingHeight: standingHeight,
            isShown: isShown,
            focused: focused,
            displayState: displayState
        )
    }
}
#endif

extension MapEntryModel {
    enum CodingKeys: CodingKey {
        case id
        case name
        case content
        case coordinates
        case isHexGrid
        case roomType
        case textureId
        case standingHeight
        case standingBase
        case furnitureKind
        case isShown
        case focused
        case displayState
    }

    public func encode(to encoder: Encoder) throws {
        var container: KeyedEncodingContainer<MapEntryModel.CodingKeys> = encoder.container(keyedBy: MapEntryModel.CodingKeys.self)

        try container.encode(self.id, forKey: MapEntryModel.CodingKeys.id)
        try container.encode(self._name, forKey: MapEntryModel.CodingKeys.name)
        try container.encode(self._content, forKey: MapEntryModel.CodingKeys.content)
        try container.encode(self._coordinates, forKey: MapEntryModel.CodingKeys.coordinates)
        try container.encode(self.isHexGrid, forKey: MapEntryModel.CodingKeys.isHexGrid)
        try container.encode(self.roomType, forKey: MapEntryModel.CodingKeys.roomType)
        try container.encodeIfPresent(self.textureId, forKey: MapEntryModel.CodingKeys.textureId)
        try container.encodeIfPresent(self.standingHeight, forKey: MapEntryModel.CodingKeys.standingHeight)
        try container.encodeIfPresent(self.standingBase, forKey: MapEntryModel.CodingKeys.standingBase)
        try container.encodeIfPresent(self.furnitureKind?.rawValue, forKey: MapEntryModel.CodingKeys.furnitureKind)
        try container.encode(self.isShown, forKey: MapEntryModel.CodingKeys.isShown)
        try container.encode(self.focused, forKey: MapEntryModel.CodingKeys.focused)
        try container.encode(self.displayState, forKey: MapEntryModel.CodingKeys.displayState)
    }
}
