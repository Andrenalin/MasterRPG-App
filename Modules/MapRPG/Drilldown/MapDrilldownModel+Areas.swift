// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation

/// The frames drawn on maps, and where zooming leads.
extension MapDrilldownModel {
    /// A frame of the shown map with the map linked to it.
    struct Area: Identifiable, Equatable {
        var frame: MapAreaFrame
        /// `nil` while no map is there.
        var mapId: UUID?
        var name = ""

        var id: UUID { frame.id }

        /// The name of the tile: that of the linked map.
        var title: String {
            if mapId == nil { return String(localized: "Map Tile", bundle: .module) }
            return name.isEmpty ? String(localized: "Untitled", bundle: .module) : name
        }
    }

    /// A frame a picture or PDF page is being picked for.
    struct Picturing: Identifiable {
        var frame: MapAreaFrame
        var map: MapModel

        var id: UUID { frame.id }
    }

    /// Loads the frames of the map a view shows; `nil` for a view that has none.
    public func showAreas(of map: MapModel?) {
        if areasMapId != map?.id { isDrawingArea = false }
        areasMapId = map?.id
        setAreas(map.map { loadAreas(of: $0.id, else: $0.generation) } ?? [])
    }

    func refreshAreas() {
        guard let areasMapId else { return }
        setAreas(loadAreas(of: areasMapId, else: nil))
    }

    /// Writes only a change: the 3D table asks with every sync.
    private func setAreas(_ loaded: [Area]) {
        guard areas != loaded else { return }
        areas = loaded
        tilesRevision += 1
    }

    /// The frames of a map as the library has them: the map a view shows may be an older copy.
    func loadAreas(of mapId: UUID, else shown: MapGeneratorRecord?) -> [Area] {
        guard let record = root?.storedRecord(of: mapId) ?? shown else { return [] }
        return (record.areas ?? []).map { frame in
            let target = record.links?[frame.spot] ?? MapDrilldownId.id(mapId, frame.spot)
            guard let found = root?.itemController.itemSync(for: target, noGame: true), !found.isHidden else {
                return Area(frame: frame)
            }
            return Area(frame: frame, mapId: target, name: found.name)
        }
    }

    /// Opens the map of a frame, or offers to make or link one.
    func openArea(_ area: Area, on map: MapModel) async {
        await makeOffer([.frame(area.frame)], entryId: area.id, of: map)
    }

    /// Asks what a long press on a tile does: focus it, open or make its map, or choose one.
    func longPressedArea(_ area: Area, on map: MapModel, focus: @escaping @MainActor () -> Void) {
        Task { await makeOffer([.frame(area.frame)], entryId: area.id, of: map, focus: focus) }
    }

    /// Picks a map of the list for a tile, from a list of tiles.
    func pickMap(for area: Area, on map: MapModel) async {
        let choice = await choice(of: .frame(area.frame), on: map)
        picking = Picking(choice: choice, map: map)
    }

    /// Keeps a frame drawn on `map` and asks what it opens.
    func addArea(_ rect: CGRect, on map: MapModel) async {
        isDrawingArea = false
        let inside = rect.standardized.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        // A tap or a slip of the finger is no frame.
        guard !inside.isNull, inside.width >= 0.02, inside.height >= 0.02, let root else { return }
        let frame = MapAreaFrame(rect: inside)
        await root.updateRecord(of: map.id) { record in
            record.areas = (record.areas ?? []) + [frame]
        }
        refreshAreas()
        await openArea(Area(frame: frame), on: map)
    }

    /// Takes a frame off a map. The map it opened stays in the library.
    func removeArea(_ frame: MapAreaFrame, from map: MapModel) async {
        offer = nil
        await root?.updateRecord(of: map.id) { record in
            record.areas?.removeAll { $0.id == frame.id }
            record.links?[frame.spot] = nil
        }
        refreshAreas()
    }

    func choosePicture(for frame: MapAreaFrame) {
        guard let map = offer?.map else { return }
        offer = nil
        picturing = Picturing(frame: frame, map: map)
    }

    /// Makes a map of a picture, links it to the frame being picked for, and opens it.
    ///
    /// - Parameter taken: what was being picked for, for a view that has ended the picking already.
    func addPictureMap(_ data: Data, name: String, for taken: Picturing? = nil) async {
        guard let root, let picturing = taken ?? self.picturing else { return }
        self.picturing = nil
        let spot = picturing.frame.spot
        let parentId = picturing.map.id
        // A frame that had a map once gets a new id, so that the old map is not written over.
        var mapId = MapDrilldownId.id(parentId, spot)
        if await isTaken(mapId) { mapId = UUID() }
        guard await root.savePictureMap(data, name: name, mapId: mapId, parentMapId: parentId) else {
            failure = .unreadable
            return
        }
        await root.setLink(mapId, spot: spot, on: parentId)
        await root.addToWorld([mapId], openedFrom: parentId, isNew: true)
        refreshAreas()
        request = Request(mapId: mapId, isPrivate: true)
    }

    // MARK: - Zooming

    /// Pinching on at the widest view goes back to the map this one was opened from. Zooming in only zooms: a tile is
    /// opened by its name or a long press.
    ///
    /// - Parameters:
    ///   - magnification: above 1 zooms in.
    ///   - wasAtFit: whether the whole map was shown when the gesture began.
    func zoomed(_ magnification: CGFloat, wasAtFit: Bool, map: MapModel) {
        guard wasAtFit, magnification < MapZoomSwitch.pinchOut, let parent = parent(of: map),
              root?.itemController.itemSync(for: parent, noGame: true)?.isHidden == false else { return }
        let frame = loadAreas(of: parent, else: nil).first { $0.mapId == map.id }?.frame
        request = Request(mapId: parent, arrival: frame.map(MapZoomSwitch.arrival(leaving:)), isPrivate: true, isBack: true)
    }

    // MARK: - 3D table

    /// The names of the tiles of a map, over its middles.
    ///
    /// - Parameter canvasSize: the size of the map in map units.
    public func tileLabels(of map: MapModel, canvasSize: CGSize) -> [MapTileLabel] {
        loadAreas(of: map.id, else: map.generation).map { area in
            MapTileLabel(
                id: area.id, title: area.title,
                point: CGPoint(x: area.frame.rect.midX * canvasSize.width, y: area.frame.rect.midY * canvasSize.height),
                hasMap: area.mapId != nil
            )
        }
    }

    /// A tap on the name of a tile opens its map, or offers to make or choose one.
    public func tileTapped(_ id: UUID, on map: MapModel) async {
        guard let area = loadAreas(of: map.id, else: map.generation).first(where: { $0.id == id }) else { return }
        await openArea(area, on: map)
    }
}
