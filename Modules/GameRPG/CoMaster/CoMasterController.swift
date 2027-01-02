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
        situation.isMapMissing = model.isMapMissing
        situation.visitedIds = model.visitedIds
        situation.rolledChecks = model.rolledChecksOfNode
        guard model.mapIsEntered, let mapId = model.partyMapId, let roomId = model.partyRoomId else { return situation }
        let map = maps.liveMap(for: mapId)
        let entries = map.entries
        guard let room = entries.first(where: { $0.id == roomId }) else { return situation }
        let living = MapDoorRules.livingCreatures(in: room, pins: map.mapPins).map(\.name)
        // Sleepers the party got past are alive, but hold nothing.
        situation.foesInPartyRoom = model.sneakedRoomIds.contains(roomId) ? [] : living
        situation.hasStairs = MapStairLink.destination(of: room, leaving: mapId).map { model.node.mapIds.contains($0.mapId) } ?? false
        // What the room offers: search, the bodies of the creatures that are down, a risk. Not while creatures hold the room.
        let isFree = situation.foesInPartyRoom.isEmpty
        let actions = CoMasterRoomActions(content: content(of: room, in: model))
        if !isFree, !model.wokenRoomIds.contains(roomId) { situation.sleepRoll = actions.sleep?.label }
        func offer(_ action: CoMasterRoomAction, if isOffered: Bool) {
            if isFree, isOffered, !model.isDone(action, in: roomId) { situation.roomActions.append(action) }
        }
        offer(.search, if: actions.search != nil)
        offer(.bodies, if: actions.bodies != nil && living.isEmpty)
        if let gamble = actions.gamble {
            let action = CoMasterRoomAction.gamble(label: gamble.label)
            if isFree, model.attemptedRiskRoomIds.contains(roomId), !model.isDone(action, in: roomId) {
                situation.riskUnderway = gamble.label
            }
            offer(action, if: true)
        }
        var seen: Set<UUID> = []
        for door in entries where door.roomType == .door {
            let touching = MapDoorRules.rooms(touching: door, in: entries)
            guard touching.contains(where: { $0.id == roomId }),
                  MapDoorRules.lockingRoom(of: door, in: entries, pins: map.mapPins, sneaked: model.sneakedRoomIds) == nil
            else { continue }
            let others = touching.filter { $0.id != roomId }
            guard let destination = others.first(where: { !$0.isShown }) ?? others.first, seen.insert(destination.id).inserted else { continue }
            situation.exits.append(CoMasterRoomExit(doorId: door.id, roomName: destination.name))
            // A room not opened yet may be listened to first.
            if !destination.isShown, CoMasterRoomActions(content: content(of: destination, in: model)).listen != nil {
                offer(.listen(doorId: door.id, roomName: destination.name), if: true)
            }
        }
        if let partyRoom = entries.first(where: { $0.id == roomId }) {
            for destination in MapDoorRules.roomsThroughArchways(of: partyRoom, in: entries, pixelsPerMeter: map.pixelsPerMeter) {
                guard MapDoorRules.lockingRoom(among: [partyRoom, destination], pins: map.mapPins, sneaked: model.sneakedRoomIds) == nil,
                      seen.insert(destination.id).inserted
                else { continue }
                situation.exits.append(CoMasterRoomExit(archwayTo: destination.id, roomName: destination.name))
            }
        }
        return situation
    }

    /// The room the party stands in, as the map has it now: its name and description are what the story view reads out.
    func partyRoom(of model: CoMasterGameModel) -> MapEntryModel? {
        guard model.mapIsEntered, let mapId = model.partyMapId, let roomId = model.partyRoomId else { return nil }
        return maps.liveMap(for: mapId).entries.first { $0.id == roomId }
    }

    /// What a room says: the Adventure's entry of it where there is one, else its entry on the Map.
    func content(of room: MapEntryModel, in model: CoMasterGameModel) -> String {
        model.tree.rooms[room.id] ?? room.content
    }

    func phase(of model: CoMasterGameModel) -> CoMasterPhase {
        CoMasterDirector.phase(of: model.node, in: situation(of: model))
    }

    func choices(of model: CoMasterGameModel) -> [CoMasterChoice] {
        model.isFinished ? [] : CoMasterDirector.choices(for: model.node, in: situation(of: model))
    }

    // MARK: - Actions

    /// What the door, room and light taps of the host's map do, 2D and on the 3D table.
    var mapActions: MapCoMasterActions {
        MapCoMasterActions(
            door: { tapDoor($0) },
            room: { tapRoom($0) },
            light: { tapLight($0) }
        )
    }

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

    /// Back to the map the party is on, after a Table took the screen: the solo screen has no menu that shows one.
    func showPartyMap() {
        guard let mapId = root.gameModel.coMaster?.partyMapId else { return }
        root.scheduleNetworkAction {
            await show(mapId)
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

    /// The co-master taps a light the party stands next to (the map offers only those): it is lit or put out.
    func tapLight(_ entryId: UUID) {
        guard let model = root.gameModel.coMaster, !model.isWorking, let mapId = model.partyMapId else { return }
        model.isWorking = true
        model.notice = nil
        root.scheduleNetworkAction {
            if maps.toggleLight(itemId: mapId, entryId: entryId) {
                await root.gameModel.masterController?.sendMapFollowUps(for: mapId)
            }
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
            switch exit.way {
            case .door(let doorId): await openDoor(doorId, in: model)
            case .archway(let roomId): await passArchway(to: roomId, in: model)
            }
        case .act(.gamble):
            // Taking the risk only opens the roll; how it went is the next choice.
            if let roomId = model.partyRoomId { model.attemptRisk(in: roomId) }
        case .act(let action):
            perform(action, in: model)
        case .risk(let label, let isSuccess):
            perform(.gamble(label: label), isSuccess: isSuccess, in: model)
        case .sneak(_, let isSuccess):
            sneak(isSuccess: isSuccess, in: model)
        case .option(let option), .check(_, _, let option):
            if maps.battleRoundModel.isRunning { _ = root.battleRoundController.end() }
            if case .check(let title, _, _) = choice { model.recordRolledCheck(title) }
            model.moveTo(option.targetId)
            await stayOnMap(of: model)
        case .finish:
            if maps.battleRoundModel.isRunning { _ = root.battleRoundController.end() }
            model.isFinished = true
        }
    }

    // MARK: - Rooms

    /// The party searches its room, or the bodies in it, listens at a door or takes the risk of the room (`isSuccess` is how the
    /// players' roll went). What it finds is read from the room's entry and shown in the Story View; each thing is done once.
    func perform(_ action: CoMasterRoomAction, isSuccess: Bool = true, in model: CoMasterGameModel) {
        guard model.mapIsEntered, let mapId = model.partyMapId, let roomId = model.partyRoomId,
              !model.isDone(action, in: roomId) else { return }
        let entries = maps.liveMap(for: mapId).entries
        guard let room = entries.first(where: { $0.id == roomId }) else { return }
        let actions = CoMasterRoomActions(content: content(of: room, in: model))
        let locale = model.locale
        var heading: String?
        let found: String
        switch action {
        case .search:
            guard let text = actions.search else { return }
            found = text
        case .bodies:
            guard let text = actions.bodies else { return }
            found = text
        case .listen(let doorId, let roomName):
            guard let door = entries.first(where: { $0.id == doorId && $0.roomType == .door }),
                  let behind = MapDoorRules.rooms(touching: door, in: entries).first(where: { $0.id != roomId }),
                  let text = CoMasterRoomActions(content: content(of: behind, in: model)).listen else { return }
            heading = CoMasterPanelText.listeningTitle(roomName: roomName, locale: locale)
            found = text
        case .gamble:
            guard let gamble = actions.gamble, let text = actions.outcome(isSuccess: isSuccess) else { return }
            heading = gamble.label
            found = text
        }
        let discovery = CoMasterDiscovery(
            heading: heading, text: LinkBuilder.labels(in: found), tables: CoMasterTree.tableLinks(in: found)
        )
        model.record(action, in: roomId, discovery: discovery)
    }

    /// How the players' roll to get past the sleepers of the room went: they sleep on, or they wake and have to be fought.
    private func sneak(isSuccess: Bool, in model: CoMasterGameModel) {
        guard model.mapIsEntered, let mapId = model.partyMapId, let roomId = model.partyRoomId,
              let room = maps.liveMap(for: mapId).entries.first(where: { $0.id == roomId }),
              let roll = CoMasterRoomActions(content: content(of: room, in: model)).sleep else { return }
        let found = isSuccess ? roll.success : roll.failure
        let discovery = CoMasterDiscovery(heading: roll.label, text: LinkBuilder.labels(in: found))
        model.recordSneak(in: roomId, isSuccess: isSuccess, discovery: discovery)
    }

    /// Whether a roll is open at the step or in the room: the party goes nowhere before it is made.
    private func isRollOpen(in model: CoMasterGameModel) -> Bool {
        let situation = situation(of: model)
        return situation.riskUnderway != nil
            || choices(of: model).contains { if case .check = $0 { true } else { false } }
    }

    // MARK: - Maps

    /// A step on the Map the party stands on needs no new entering: the party goes on there, or walks to the room the step
    /// names.
    private func stayOnMap(of model: CoMasterGameModel) async {
        guard let mapId = model.partyMapId, let roomId = model.partyRoomId, model.node.mapIds.contains(mapId) else { return }
        await show(mapId)
        if let target = model.node.startRoomId, model.node.mapIds.first == mapId, target != roomId,
           let room = maps.liveMap(for: mapId).entries.first(where: { $0.id == target }) {
            await arrive(in: room, of: mapId, model: model)
        }
        model.mapIsEntered = true
    }

    /// Shows the first floor of the step to everyone and the party's first room on it: the room the story names, or the first one.
    private func enterMap(of model: CoMasterGameModel) async {
        guard let mapId = model.node.mapIds.first else { return }
        await show(mapId)
        let rooms = maps.liveMap(for: mapId).entries.filter(\.isRoom)
        guard let first = rooms.first(where: { $0.id == model.node.startRoomId }) ?? rooms.first else {
            model.isMapMissing = true
            model.notice = .mapMissing
            return
        }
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
        let locking = MapDoorRules.lockingRoom(of: door, in: entries, pins: map.mapPins, sneaked: model.sneakedRoomIds)
        guard mayLeave(lockedBy: locking, in: model) else { return }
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

    /// The party walks through an archway of its room into the room behind it.
    private func passArchway(to roomId: UUID, in model: CoMasterGameModel) async {
        guard model.mapIsEntered, let mapId = model.partyMapId, let partyRoomId = model.partyRoomId else { return }
        let map = maps.liveMap(for: mapId)
        guard let partyRoom = map.entries.first(where: { $0.id == partyRoomId }),
              let destination = MapDoorRules.roomsThroughArchways(of: partyRoom, in: map.entries, pixelsPerMeter: map.pixelsPerMeter)
                  .first(where: { $0.id == roomId })
        else {
            model.notice = .nothingBehind
            return
        }
        let locking = MapDoorRules.lockingRoom(among: [partyRoom, destination], pins: map.mapPins, sneaked: model.sneakedRoomIds)
        guard mayLeave(lockedBy: locking, in: model) else { return }
        if !destination.isShown { _ = maps.setRoomsShown(itemId: mapId, roomIds: [destination.id], isShown: true) }
        await arrive(in: destination, of: mapId, model: model)
    }

    /// Whether the party may walk into another room now; says why when it may not.
    private func mayLeave(lockedBy locking: MapEntryModel?, in model: CoMasterGameModel) -> Bool {
        if isRollOpen(in: model) {
            model.notice = .rollFirst
            return false
        }
        switch CoMasterDirector.passage(battleIsRunning: maps.battleRoundModel.isRunning, lockedByFoes: locking != nil) {
        case .allowed: return true
        case .battleRunning: model.notice = .battleRunning
        case .blockedByFoes: model.notice = .lockedByFoes(roomName: locking?.name ?? "")
        }
        return false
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
        if isRollOpen(in: model) {
            model.notice = .rollFirst
            return
        }
        if !model.sneakedRoomIds.contains(room.id), !MapDoorRules.livingCreatures(in: room, pins: map.mapPins).isEmpty {
            model.notice = .lockedByFoes(roomName: room.name)
            return
        }
        await show(target.mapId)
        guard let arrival = maps.liveMap(for: target.mapId).entries.first(where: { $0.id == target.roomId }) else { return }
        await arrive(in: arrival, of: target.mapId, model: model)
    }

    /// The party steps into `room`: it shows, on a hex map the ground around it and on the way there shows, the creatures in it
    /// show, the players' view focuses it, and the players get the map state.
    private func arrive(in room: MapEntryModel, of mapId: UUID, model: CoMasterGameModel) async {
        let ground = MapHexTravel.cells(toReveal: maps.liveMap(for: mapId).entries, from: model.lastRoomIds[mapId], to: room.id)
        if !ground.isEmpty { _ = maps.setRoomsShown(itemId: mapId, roomIds: ground, isShown: true) }
        model.lastRoomIds[mapId] = room.id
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
