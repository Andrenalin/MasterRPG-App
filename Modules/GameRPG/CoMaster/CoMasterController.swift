// @copyright André Trettin

import AdventureRPG
import CoreRPG
import Foundation
import MapRPG
import TableRPG

/// The story actions of a Co-Master game: the choices of the panel, a door and a staircase. Everything goes through the existing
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
        var situation = CoMasterSituation(mapIsEntered: model.mapIsEntered, battleIsRunning: maps.battleRoundModel.isRunning)
        guard model.mapIsEntered, let mapId = model.partyMapId, let roomId = model.partyRoomId else { return situation }
        let map = maps.liveMap(for: mapId)
        let entries = map.entries
        guard let room = entries.first(where: { $0.id == roomId }) else { return situation }
        situation.foesInPartyRoom = MapDoorRules.livingCreatures(in: room, pins: map.mapPins).map(\.name)
        situation.hasStairs = MapStairLink.destination(of: room, leaving: mapId).map { model.node.mapIds.contains($0.mapId) } ?? false
        var seen: Set<UUID> = []
        for door in entries where door.roomType == .door {
            let touching = MapDoorRules.rooms(touching: door, in: entries)
            guard touching.contains(where: { $0.id == roomId }),
                  MapDoorRules.lockingRoom(of: door, in: entries, pins: map.mapPins) == nil else { continue }
            let others = touching.filter { $0.id != roomId }
            guard let destination = others.first(where: { !$0.isShown }) ?? others.first, seen.insert(destination.id).inserted else { continue }
            situation.exits.append(CoMasterRoomExit(doorId: door.id, roomName: destination.name))
        }
        return situation
    }

    /// The room the party stands in, as the map has it now: its name and description are what the story view reads out.
    func partyRoom(of model: CoMasterGameModel) -> MapEntryModel? {
        guard model.mapIsEntered, let mapId = model.partyMapId, let roomId = model.partyRoomId else { return nil }
        return maps.liveMap(for: mapId).entries.first { $0.id == roomId }
    }

    func phase(of model: CoMasterGameModel) -> CoMasterPhase {
        CoMasterDirector.phase(of: model.node, in: situation(of: model))
    }

    func choices(of model: CoMasterGameModel) -> [CoMasterChoice] {
        model.isFinished ? [] : CoMasterDirector.choices(for: model.node, in: situation(of: model))
    }

    // MARK: - Actions

    /// A button of the panel.
    func perform(_ choice: CoMasterChoice) {
        guard let model = root.gameModel.coMaster, !model.isWorking else { return }
        model.isWorking = true
        model.notice = nil
        root.scheduleNetworkAction {
            await run(choice, in: model)
            model.isWorking = false
        }
    }

    /// The host rolls a Table of the story (the loot of the ending): it is shown as in any game, with its Generate button.
    func showTable(_ tableId: UUID) {
        root.scheduleNetworkAction {
            let reference = await root.tableRoot.gameControllable.share(id: tableId)
            await root.gameModel.masterController?.show(for: reference)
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

    private func run(_ choice: CoMasterChoice, in model: CoMasterGameModel) async {
        switch choice {
        case .enterMap:
            await enterMap(of: model)
        case .startBattle:
            if !root.battleRoundController.start() { model.notice = .battleNotStarted }
        case .endBattle:
            _ = root.battleRoundController.end()
        case .stairs:
            if let roomId = model.partyRoomId { await useStairs(of: roomId, in: model) }
        case .room(let exit):
            await openDoor(exit.doorId, in: model)
        case .option(let option):
            if maps.battleRoundModel.isRunning { _ = root.battleRoundController.end() }
            model.moveTo(option.targetId)
        case .finish:
            if maps.battleRoundModel.isRunning { _ = root.battleRoundController.end() }
            model.isFinished = true
        }
    }

    // MARK: - Maps

    /// Shows the first floor of the step to everyone and the party's first room on it: the room the story names, or the first one.
    private func enterMap(of model: CoMasterGameModel) async {
        guard let mapId = model.node.mapIds.first else { return }
        await show(mapId)
        let rooms = maps.liveMap(for: mapId).entries.filter(\.isRoom)
        guard let first = rooms.first(where: { $0.id == model.node.startRoomId }) ?? rooms.first else { return }
        await arrive(in: first, of: mapId, model: model)
        model.mapIsEntered = true
    }

    private func openDoor(_ doorId: UUID, in model: CoMasterGameModel) async {
        guard model.mapIsEntered, let mapId = model.partyMapId, let partyRoomId = model.partyRoomId else { return }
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
        guard model.mapIsEntered, let mapId = model.partyMapId,
              roomId == model.partyRoomId else { return }
        let map = maps.liveMap(for: mapId)
        guard let room = map.entries.first(where: { $0.id == roomId }),
              let target = MapStairLink.destination(of: room, leaving: mapId), model.node.mapIds.contains(target.mapId) else {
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
