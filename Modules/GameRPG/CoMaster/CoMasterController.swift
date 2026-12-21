// @copyright André Trettin

import AdventureRPG
import CoreRPG
import Foundation
import MapRPG

/// The story actions of a Co-Master game: the co-master's buttons, a door and a staircase. Everything goes through the existing
/// game master controllers, so the players get what they get in a normal game: the shown map, the revealed rooms, the pins and
/// the Battle Round. The rules (when a door may open) are the pure `CoMasterDirector` and `MapDoorRules`.
@MainActor
struct CoMasterController: Sendable {
    // `unowned` for the reason `BattleRoundController` gives: this struct is stored on `GameRoot`.
    unowned let root: GameRoot

    private var maps: any (GameControllable & MapGameStorable) { root.mapRoot.mapGameControllable }

    // MARK: - Live state

    /// The situation as the maps show it right now.
    func situation(of model: CoMasterGameModel) -> CoMasterSituation {
        var situation = model.progress
        situation.battleIsRunning = maps.battleRoundModel.isRunning
        situation.foesInPartyRoom = []
        situation.livingFoesInPlace = 0
        guard model.progress.placeEntered, let place = model.place else { return situation }
        for mapId in place.mapIds {
            situation.livingFoesInPlace += maps.liveMap(for: mapId).mapPins.filter(MapDoorRules.isLivingCreature).count
        }
        if let mapId = model.partyMapId, let roomId = model.partyRoomId {
            let map = maps.liveMap(for: mapId)
            if let room = map.entries.first(where: { $0.id == roomId }) {
                situation.foesInPartyRoom = MapDoorRules.livingCreatures(in: room, pins: map.mapPins).map(\.name)
            }
        }
        return situation
    }

    func order(of model: CoMasterGameModel) -> CoMasterOrder {
        CoMasterDirector.order(for: situation(of: model), placeCount: model.story.places.count)
    }

    // MARK: - Actions

    /// A button of the panel.
    func perform(_ action: CoMasterAction) {
        guard let model = root.gameModel.coMaster, !model.isWorking else { return }
        model.isWorking = true
        model.notice = nil
        root.scheduleNetworkAction {
            await run(action, in: model)
            model.isWorking = false
        }
    }

    /// The co-master taps a door of the map.
    func tapDoor(_ doorId: UUID) {
        guard let model = root.gameModel.coMaster, !model.isWorking else { return }
        model.isWorking = true
        model.notice = nil
        root.scheduleNetworkAction {
            await openDoor(doorId, in: model)
            model.isWorking = false
        }
    }

    /// The co-master taps a room: the staircase the party stands in leads to the next floor, any other room is reached by a door.
    func tapRoom(_ roomId: UUID) {
        guard let model = root.gameModel.coMaster, !model.isWorking else { return }
        model.isWorking = true
        model.notice = nil
        root.scheduleNetworkAction {
            await useStairs(of: roomId, in: model)
            model.isWorking = false
        }
    }

    private func run(_ action: CoMasterAction, in model: CoMasterGameModel) async {
        let count = model.story.places.count
        switch action {
        case .beginAdventure, .finish:
            model.progress = CoMasterDirector.apply(action, to: model.progress, placeCount: count)
        case .enterPlace:
            await enterPlace(of: model)
        case .startBattle:
            guard root.battleRoundController.start() else {
                model.notice = .battleNotStarted
                return
            }
            model.progress = CoMasterDirector.apply(action, to: model.progress, placeCount: count)
        case .endBattle:
            _ = root.battleRoundController.end()
            model.progress = CoMasterDirector.apply(action, to: model.progress, placeCount: count)
        case .leavePlace:
            if maps.battleRoundModel.isRunning { _ = root.battleRoundController.end() }
            model.partyMapId = nil
            model.partyRoomId = nil
            model.progress = CoMasterDirector.apply(action, to: model.progress, placeCount: count)
        }
    }

    // MARK: - Maps

    /// Shows the first floor of the place to everyone and the party's first room on it.
    private func enterPlace(of model: CoMasterGameModel) async {
        guard let place = model.place, let mapId = place.mapIds.first else { return }
        await show(mapId)
        let map = maps.liveMap(for: mapId)
        guard let first = map.entries.first(where: \.isRoom) else { return }
        await arrive(in: first, of: mapId, model: model)
        model.progress = CoMasterDirector.apply(.enterPlace, to: model.progress, placeCount: model.story.places.count)
    }

    private func openDoor(_ doorId: UUID, in model: CoMasterGameModel) async {
        guard model.progress.placeEntered, let mapId = model.partyMapId, let partyRoomId = model.partyRoomId else { return }
        let map = maps.liveMap(for: mapId)
        let entries = map.entries
        guard let door = entries.first(where: { $0.id == doorId && $0.roomType == .door }) else { return }
        let touching = MapDoorRules.rooms(touching: door, in: entries)
        guard touching.contains(where: { $0.id == partyRoomId }) else {
            model.notice = .doorNotNextToParty
            return
        }
        let locking = MapDoorRules.lockingRoom(of: door, in: entries, pins: map.mapPins)
        switch CoMasterDirector.passage(battleIsRunning: maps.battleRoundModel.isRunning, lockedByFoes: locking != nil) {
        case .allowed: break
        case .battleRunning:
            model.notice = .battleRunning
            return
        case .blockedByFoes:
            model.notice = .lockedByFoes(roomName: locking?.name ?? "")
            return
        }
        let others = touching.filter { $0.id != partyRoomId }
        guard let destination = others.first(where: { !$0.isShown }) ?? others.first else {
            model.notice = .nothingBehind
            return
        }
        if !door.isShown { _ = maps.toggleDoor(itemId: mapId, doorId: doorId) }
        // Everything behind the door that is still hidden shows, the party steps into the first of it.
        let hidden = MapDoorRules.roomsBehind(door, in: maps.liveMap(for: mapId).entries)
        if !hidden.isEmpty { _ = maps.setRoomsShown(itemId: mapId, roomIds: hidden.map(\.id), isShown: true) }
        await arrive(in: destination, of: mapId, model: model)
    }

    private func useStairs(of roomId: UUID, in model: CoMasterGameModel) async {
        guard model.progress.placeEntered, let place = model.place, let mapId = model.partyMapId,
              roomId == model.partyRoomId else { return }
        let map = maps.liveMap(for: mapId)
        guard let room = map.entries.first(where: { $0.id == roomId }),
              let target = MapStairLink.destination(of: room, leaving: mapId), place.mapIds.contains(target.mapId) else {
            model.notice = .noStairs
            return
        }
        if maps.battleRoundModel.isRunning {
            model.notice = .battleRunning
            return
        }
        if !MapDoorRules.livingCreatures(in: room, pins: map.mapPins).isEmpty {
            model.notice = .lockedByFoes(roomName: room.name)
            return
        }
        await show(target.mapId)
        guard let arrival = maps.liveMap(for: target.mapId).entries.first(where: { $0.id == target.roomId }) else { return }
        await arrive(in: arrival, of: target.mapId, model: model)
    }

    /// The party steps into `room`: it shows, the creatures in it show, the players' view focuses it, and the players get the map
    /// state.
    private func arrive(in room: MapEntryModel, of mapId: UUID, model: CoMasterGameModel) async {
        if !room.isShown { _ = maps.setRoomsShown(itemId: mapId, roomIds: [room.id], isShown: true) }
        let map = maps.liveMap(for: mapId)
        for pin in MapDoorRules.livingCreatures(in: room, pins: map.mapPins) where !pin.isShown {
            _ = maps.togglePin(itemId: mapId, pinId: pin.id)
        }
        if map.entries.first(where: { $0.id == room.id })?.focused != true {
            _ = maps.toggleRoomFocus(itemId: mapId, roomId: room.id)
        }
        model.partyMapId = mapId
        model.partyRoomId = room.id
        await root.gameModel.masterController?.sendMapFollowUps(for: mapId)
    }

    private func show(_ mapId: UUID) async {
        await root.gameModel.masterController?.show(for: NetworkCodableDataType(id: mapId, type: .map, version: 0))
    }
}
