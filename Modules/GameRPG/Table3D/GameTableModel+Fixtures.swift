// @copyright André Trettin

#if os(iOS) || os(macOS) || os(visionOS)
import CoreRPG
import Foundation
import MapRPG
import RealityKit

// The doors, lights and place names of the table: what stands where on it, and what a tap on each does.

extension GameTableModel {
    /// Whether the game master's tools belong to this table: not in a Solo Game, whose host plays and sees what the players see.
    var showsMasterTools: Bool { isGameMaster && solo == nil }

    private var lightViewer: MapLightViewer {
        if solo != nil { return .party }
        if isGameMaster { return renderIsGameMaster ? .gameMaster : .nobody }
        // A shared screen has no pin of its own.
        guard let playerPinId else { return .nobody }
        return .player(pinId: playerPinId)
    }

    /// Stands the touch volumes of the doors and lights and the names of the places where the map has them now. Runs with every
    /// pawn sync; unchanged ones are left as they are.
    func syncFixturesAndCallouts(mapModel: MapModel?) {
        let projection = MapTableProjection.make(mapModel: mapModel, mapImage: currentMapImage, degrees: currentMapDegrees)
        var fixtures: [TableFixture] = []
        var newCallouts: [TableCallout] = []
        if let mapModel, projection != nil {
            let visibility = TableStructureVisibility(
                mapModel: mapModel, isGameMaster: renderIsGameMaster, viewers: renderViewers(of: mapModel)
            )
            if isGameMaster {
                fixtures = TableFixtures.doors(of: mapModel, visibility: visibility)
            }
            fixtures += TableFixtures.lights(
                of: mapModel, viewer: lightViewer, isGameMaster: renderIsGameMaster, isEditor: isPreview,
                visibility: visibility
            )
            newCallouts = TableCallouts.make(of: mapModel, isGameMaster: renderIsGameMaster, canAct: showsMasterTools)
        }
        setup.syncFixtures(fixtures, projection: projection)

        var positions: [UUID: SIMD3<Float>] = [:]
        if let projection {
            for callout in newCallouts {
                var position = projection.tablePosition(for: callout.point)
                if let ground = setup.ground {
                    position.y += Float(ground.surfaceHeight(at: callout.point)) * projection.metersPerPoint
                }
                position.y += Self.calloutClearance
                positions[callout.id] = position
            }
        }
        // Unchanged values are not written: this runs on every pawn sync.
        if calloutPositions != positions {
            calloutPositions = positions
        }
        if callouts != newCallouts {
            callouts = newCallouts
        }
    }

    /// How far above the ground or roof the arrow of a callout ends, in meters.
    private static let calloutClearance: Float = 0.022

    /// A tap on a light lights one that is out and puts out one that burns: at once for the game master, by asking them for a
    /// player.
    func lightTapped(_ entryId: UUID) async {
        if let previewLink {
            guard previewLink.toggleLight(entryId) else { return }
            await refreshPreview()
            return
        }
        if let solo {
            solo.light(entryId)
            return
        }
        guard let mapId = currentMapId else { return }
        if isGameMaster {
            guard renderIsGameMaster, mapRoot.mapGameControllable.toggleLight(itemId: mapId, entryId: entryId) else { return }
            await replaceFogOfWarTask().value
            syncPawnsWithMapPins()
            broadcastMapEdit(for: mapId)
        } else {
            guard let playerPinId,
                  let request = mapRoot.mapGameControllable.networkLightSwitch(itemId: mapId, entryId: entryId, pinId: playerPinId)
            else { return }
            // From a player, `.mapState` is a request to switch a light; see `MasterController+MapMessages.swift`.
            networkActions?.game(request, .mapState, nil)
        }
    }

    /// A tap on the name of a place does what a double tap on the place does.
    func calloutTapped(_ entryId: UUID) async {
        guard callouts.first(where: { $0.id == entryId })?.isTappable == true else { return }
        await toggleRoomVisibility(entryId)
    }

#if !os(visionOS)
    /// Projects the arrow tip of every callout into the table view. Runs every rendered frame and publishes only a visible
    /// change.
    func updateCalloutPoints(project: (SIMD3<Float>) -> CGPoint?) {
        var points: [UUID: CGPoint] = [:]
        for (id, position) in calloutPositions {
            guard let point = project(setup.pinContainer.convert(position: position, to: nil)),
                  point.x.isFinite, point.y.isFinite else { continue }
            points[id] = point
        }
        let isUnchanged = points.count == calloutPoints.count && points.allSatisfy { id, point in
            guard let old = calloutPoints[id] else { return false }
            return abs(old.x - point.x) < 0.5 && abs(old.y - point.y) < 0.5
        }
        if !isUnchanged {
            calloutPoints = points
        }
    }
#else
    /// Registers the attachment of a callout; see `TablePopoverAnchor`.
    func registerCallout(_ attachment: Entity, for id: UUID) {
        let anchor: TablePopoverAnchor
        if let existing = calloutAnchors[id] {
            anchor = existing
        } else {
            anchor = TablePopoverAnchor(name: "PlaceCalloutAnchor")
            calloutAnchors[id] = anchor
        }
        anchor.register(attachment, in: renderer.root)
    }

    /// Stands every callout over its place and takes away those of places that are gone.
    func updateCalloutAnchors() {
        for (id, anchor) in calloutAnchors {
            if let position = calloutPositions[id] {
                anchor.show(at: position)
            } else {
                anchor.detach()
                anchor.entity.removeFromParent()
                calloutAnchors[id] = nil
            }
        }
    }

    /// Detaches the callouts before their `RealityView` tears down; see `TablePopoverAnchor.detach()`.
    func detachCallouts() {
        calloutAnchors.values.forEach { $0.detach() }
    }
#endif
}
#endif
