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
    }

    /// A frame a picture or PDF page is being picked for.
    struct Picturing: Identifiable {
        var frame: MapAreaFrame
        var map: MapModel

        var id: UUID { frame.id }
    }

    /// Loads the frames of the map a view shows; `nil` for a view that has none.
    func showAreas(of map: MapModel?) {
        if areasMapId != map?.id { isDrawingArea = false }
        areasMapId = map?.id
        areas = map.map { loadAreas(of: $0.id, else: $0.generation) } ?? []
    }

    func refreshAreas() {
        guard let areasMapId else { return }
        areas = loadAreas(of: areasMapId, else: nil)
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

    /// What a zoom of the game master leads to: into the map of a frame they zoomed into, or, pinching on at the widest view,
    /// back to the map this one was opened from.
    ///
    /// - Parameters:
    ///   - content: the size of the shown map in the view's points, which `transform` scales and moves.
    ///   - magnification: above 1 zooms in.
    ///   - wasAtFit: whether the whole map was shown when the gesture began.
    func zoomed(
        _ magnification: CGFloat, wasAtFit: Bool, map: MapModel, areas: [Area],
        content: CGSize, container: CGSize, transform: ViewportTransform
    ) {
        if magnification > 1.02 {
            let frames = areas.filter { $0.mapId != nil }.map(\.frame)
            guard let frame = MapZoomSwitch.frameEntered(frames, content: content, container: container, transform: transform),
                  let mapId = areas.first(where: { $0.id == frame.id })?.mapId else { return }
            request = Request(
                mapId: mapId,
                arrival: MapZoomSwitch.arrival(in: frame, content: content, container: container, transform: transform),
                isPrivate: true
            )
        } else if wasAtFit, magnification < MapZoomSwitch.pinchOut, let parent = parent(of: map),
                  root?.itemController.itemSync(for: parent, noGame: true)?.isHidden == false {
            let frame = loadAreas(of: parent, else: nil).first { $0.mapId == map.id }?.frame
            request = Request(mapId: parent, arrival: frame.map(MapZoomSwitch.arrival(leaving:)), isPrivate: true, isBack: true)
        }
    }
}
