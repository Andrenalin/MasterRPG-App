// @copyright André Trettin

#if canImport(Testing)
import CoreGraphics
import CoreRPG
import Foundation
import SwiftUI
import Testing

@testable import MapRPG

@Suite("Map editor interaction models")
@MainActor
struct MapEditorInteractionModelTests {
    @Test("External map surfaces do not own the shared game toolbar session")
    func toolbarSessionRegistrationIsConfigurable() {
        let main = MapEditorConfiguration(mode: .player, displayMode: .player)
        let external = MapEditorConfiguration(
            mode: .player,
            displayMode: .player,
            registersGameToolbarSession: false
        )

        #expect(main.registersGameToolbarSession)
        #expect(!external.registersGameToolbarSession)
    }

    @Test("Reshare state includes hex-grid visibility changes")
    func reshareTracksHexGridChanges() {
        let session = MapEditorSession(
            map: .previewEmpty,
            image: AKImage(),
            photoDegrees: 0,
            containerSize: CGSize(width: 800, height: 600),
            mapMode: .gameMaster
        )

        #expect(!session.canReshare)

        session.isHexMap.toggle()
        #expect(session.canReshare)

        session.resetReshare()
        #expect(!session.canReshare)
    }

    @Test("Room hit targets are removed while the immediate pointer plane is active")
    func roomHitTargetsAreDisabledDuringPointerInteraction() {
        let gameSession = MapEditorSession(
            map: .previewEmpty,
            image: AKImage(),
            photoDegrees: 0,
            containerSize: CGSize(width: 800, height: 600),
            mapMode: .gameMaster
        )

        #expect(gameSession.roomHitTargetsAreEnabled)

        gameSession.isPointing = true
        #expect(gameSession.isPointerInteractionActive)
        #expect(!gameSession.roomHitTargetsAreEnabled)

        gameSession.isPointing = false
        gameSession.displayMode = .player
        #expect(!gameSession.roomHitTargetsAreEnabled)

        let editSession = MapEditorSession(
            map: .previewEmpty,
            image: AKImage(),
            photoDegrees: 0,
            containerSize: CGSize(width: 800, height: 600),
            mapMode: .edit
        )
        #expect(editSession.roomHitTargetsAreEnabled)

        editSession.editEntries.resetEntries(
            mapId: editSession.mapId,
            entries: [MapEntryModel(
                id: UUID(),
                name: "Active room",
                content: "",
                coordinates: [CGPoint(x: 0, y: 0)]
            )]
        )
        #expect(!editSession.roomHitTargetsAreEnabled)
    }

    @Test("A Solo Game's player view still takes the host's door and room taps")
    func soloGameDoorAndRoomTaps() {
        let actions = MapEditorActions(coMaster: MapCoMasterActions(door: { _ in }, room: { _ in }, light: { _ in }))
        let soloSession = MapEditorSession(
            map: .previewEmpty,
            image: AKImage(),
            photoDegrees: 0,
            containerSize: CGSize(width: 800, height: 600),
            configuration: MapEditorConfiguration(mode: .gameMaster, displayMode: .player),
            actions: actions
        )
        #expect(soloSession.roomHitTargetsAreEnabled)

        // The pointer still wins, as for the game master.
        soloSession.isPointing = true
        #expect(!soloSession.roomHitTargetsAreEnabled)

        // Without the Solo Game's actions the player view has no hit targets.
        let playerView = MapEditorSession(
            map: .previewEmpty,
            image: AKImage(),
            photoDegrees: 0,
            containerSize: CGSize(width: 800, height: 600),
            mapMode: .gameMaster
        )
        playerView.displayMode = .player
        #expect(!playerView.roomHitTargetsAreEnabled)
    }

    @Test("Only the game master moves the party into the unknown freely, not a player or a Solo Game's host")
    func onlyTheGameMasterMovesThePartyFreely() {
        func session(_ mode: MapMode, coMaster: MapCoMasterActions? = nil) -> MapEditorSession {
            MapEditorSession(
                map: .previewEmpty,
                image: AKImage(),
                photoDegrees: 0,
                containerSize: CGSize(width: 800, height: 600),
                configuration: MapEditorConfiguration(mode: mode, displayMode: coMaster == nil ? .master : .player),
                actions: MapEditorActions(coMaster: coMaster)
            )
        }
        let solo = MapCoMasterActions(door: { _ in }, room: { _ in }, light: { _ in })

        #expect(session(.gameMaster).movesPartyFreely)
        #expect(!session(.player).movesPartyFreely)
        #expect(!session(.gameMaster, coMaster: solo).movesPartyFreely)
    }

    @Test("Needles render from top-left to bottom-right without changing persisted indices")
    func needlePainterOrder() {
        let entryId = UUID()
        let coordinates = [
            CGPoint(x: 300, y: 300),
            CGPoint(x: 80, y: 40),
            CGPoint(x: 20, y: 40),
            CGPoint(x: 10, y: 200),
        ]
        let model = makeEntryModel(entryId: entryId, coordinates: coordinates)

        let rendered = model.renderedNeedlePoints(for: entryId)

        #expect(rendered.map(\.coordinate) == [
            CGPoint(x: 20, y: 40),
            CGPoint(x: 80, y: 40),
            CGPoint(x: 10, y: 200),
            CGPoint(x: 300, y: 300),
        ])
        #expect(rendered.map(\.coordinateIndex) == [2, 1, 3, 0])
    }

    @Test("Needle movement preserves stable identity and commits one coordinate")
    func needleMovePreservesIdentity() throws {
        let entryId = UUID()
        let model = makeEntryModel(
            entryId: entryId,
            coordinates: [CGPoint(x: 10, y: 20), CGPoint(x: 30, y: 40)]
        )
        let point = try #require(
            model.renderedNeedlePoints(for: entryId).first { $0.coordinateIndex == 0 }
        )
        let stableId = point.id

        model.moveNeedle(point, to: CGPoint(x: 50, y: 60), entryId: entryId)

        #expect(point.id == stableId)
        #expect(model.entry(entryId).coordinates == [
            CGPoint(x: 50, y: 60),
            CGPoint(x: 30, y: 40),
        ])
    }

    @Test("Pin reconciliation preserves sibling node identity")
    func pinReconciliationPreservesNodes() throws {
        let first = MapPinModel(id: UUID(), name: "First", location: CGPoint(x: 10, y: 20))
        let second = MapPinModel(id: UUID(), name: "Second", location: CGPoint(x: 30, y: 40))
        let model = MapPinViewModel(mapPins: [first, second], pointer: .empty)
        let firstNode = try #require(model.pinNode(for: first.id))
        let secondNode = try #require(model.pinNode(for: second.id))
        var updatedFirst = first
        updatedFirst.location = CGPoint(x: 70, y: 80)

        model.mapPins = [updatedFirst, second]

        #expect(model.pinNode(for: first.id) === firstNode)
        #expect(model.pinNode(for: second.id) === secondNode)
        #expect(firstNode.pin.location == CGPoint(x: 70, y: 80))
    }

    @Test("Dragging one pin in a 200-pin map commits once and leaves sibling nodes untouched")
    func heavyPinDragIsIsolated() throws {
        let pins = (0..<200).map { index in
            MapPinModel(
                id: UUID(),
                name: "Pin \(index)",
                location: CGPoint(x: CGFloat(index), y: CGFloat(index * 2))
            )
        }
        let model = MapPinViewModel(mapPins: pins, pointer: .empty)
        let target = try #require(model.pinNode(for: pins[0].id))
        let siblingNodes = model.mapPinNodes.dropFirst().map { $0 }
        let siblingPins = siblingNodes.map(\.pin)
        let originalLayerNodeIds = model.ordinaryPinNodes.map(\.id)
        var committedMoves = 0
        model.configureInteractionHandler { event in
            if case .move = event {
                committedMoves += 1
            }
        }

        target.beginMove()
        target.move(by: CGSize(width: 20, height: 30))

        #expect(committedMoves == 1)
        #expect(target.pin.location == CGPoint(x: 20, y: 30))
        #expect(model.ordinaryPinNodes.map(\.id) == originalLayerNodeIds)
        for (index, sibling) in siblingNodes.enumerated() {
            #expect(model.mapPinNodes[index + 1] === sibling)
            #expect(sibling.pin == siblingPins[index])
        }
    }

    @Test("Editor pin actions mutate the store before emitting one event")
    func editorPinActionIsModelDriven() throws {
        let pin = MapPinModel(id: UUID(), name: "Token")
        let model = MapPinViewModel(mapPins: [pin], pointer: .empty)
        let node = try #require(model.pinNode(for: pin.id))
        var events: [MapPinInteractionEvent] = []
        model.configureInteractionHandler { event in
            events.append(event)
        }

        node.choose(.size(.large), context: .editor)

        #expect(node.pin.size == .large)
        #expect(events.count == 1)
        guard case let .setting(.size(.large), emittedPin, false, .editor) = events[0] else {
            Issue.record("Expected one editor resize event")
            return
        }
        #expect(emittedPin.size == .large)
    }

    @Test("Master tap opens the pin action menu (not highlight) when no battle is preparing, and toggles it closed again")
    func masterTapTogglesTheActionMenu() throws {
        let pin = MapPinModel(id: UUID(), name: "Battle target")
        let map = MapModel(id: UUID(), name: "Game map", mapPins: [pin])
        let root = MapRootModel.previewFixture(models: [map])
        let liveMap = map.copy()
        root.gameController.setGame(item: liveMap, itemId: map.id)
        var sentMapUpdates = 0
        let session = MapEditorSession(
            map: liveMap,
            image: AKImage(),
            photoDegrees: 0,
            containerSize: CGSize(width: 800, height: 600),
            configuration: MapEditorConfiguration(
                mode: .gameMaster,
                displayMode: .master
            ),
            actions: MapEditorActions(sendMapUpdates: { sentMapUpdates += 1 })
        )
        session.installActionRouter(MapEditorActionRouter(
            session: session,
            editController: root.editController,
            mapEditController: MapEditController(editController: root.editController),
            map: liveMap,
            root: root
        ))
        session.isStreaming = true
        let node = try #require(session.pins.pinNode(for: pin.id))

        // No battle round is preparing, so the master's tap can't add this
        // pin as an attacker — it opens the pin action menu instead (long
        // press is no longer a gesture; a tap reaches the same underlying
        // toggle via `MapEditorActionRouter.handlePinSingleTap`'s fallback).
        // Highlighting stays player-only, so it's never toggled here.
        node.handleTap(context: .gameMaster)

        #expect(!root.gameController.gameItem(for: map.id)[MapPinId.id, pin.id].isHighlighted)
        #expect(!node.pin.isHighlighted)
        #expect(sentMapUpdates == 0)
        #expect(node.isExpanded)
        #expect(session.selection.pinId == pin.id)

        // A second tap on the same, already-open pin closes the menu again.
        node.handleTap(context: .gameMaster)

        #expect(!node.isExpanded)
        #expect(session.selection.pinId == nil)
        #expect(!root.gameController.gameItem(for: map.id)[MapPinId.id, pin.id].isHighlighted)
        #expect(sentMapUpdates == 0)
    }

    @Test("A completed editor pin drag creates one working-copy undo step")
    func pinDragCanBeUndoneAndRedone() throws {
        let pin = MapPinModel(
            id: UUID(),
            name: "Draggable token",
            location: CGPoint(x: 20, y: 30)
        )
        let map = MapModel(id: UUID(), name: "Undo map", mapPins: [pin])
        let session = MapEditorSession(
            map: map,
            image: AKImage(),
            photoDegrees: 0,
            containerSize: CGSize(width: 800, height: 600),
            configuration: MapEditorConfiguration(mode: .edit, displayMode: .master)
        )
        let root = MapRootModel.preview
        let controller = MapEditController(editController: root.editController)
        controller.prepareWorkingCopy(from: map, editorModel: session)
        session.installActionRouter(MapEditorActionRouter(
            session: session,
            editController: root.editController,
            mapEditController: controller,
            map: map,
            root: root
        ))
        let node = try #require(session.pins.pinNode(for: pin.id))

        node.move(by: CGSize(width: 40, height: 50))

        #expect(session.history.canUndo)
        #expect(session.workingCopy?.mapPins.first?.location == CGPoint(x: 60, y: 80))
        #expect(controller.undo(editorModel: session))
        #expect(session.pins.pinNode(for: pin.id) === node)
        #expect(session.workingCopy?.mapPins == [pin])
        #expect(controller.redo(editorModel: session))
        #expect(session.workingCopy?.mapPins.first?.location == CGPoint(x: 60, y: 80))
    }

    @Test("Saving an older editor working copy preserves the latest map photo")
    func commitPreservesLatestStoredPhoto() throws {
        let root = MapRootModel.preview
        let mapId = UUID()
        let photoId = UUID()
        let map = MapModel(id: mapId, name: "Photo map")
        root.itemController.replace(model: map, isInsert: true)

        let session = MapEditorSession(
            map: map,
            image: AKImage(),
            photoDegrees: 0,
            containerSize: CGSize(width: 800, height: 600),
            configuration: MapEditorConfiguration(mode: .edit, displayMode: .master)
        )
        let controller = MapEditController(editController: root.editController)
        controller.prepareWorkingCopy(from: map, editorModel: session)

        let latest = try #require(root.itemController.itemSync(for: mapId)?.copy())
        latest.photoId = photoId
        root.itemController.replace(model: latest, isInsert: false)
        session.workingCopy?.entries = [
            MapEntryModel(
                id: UUID(),
                name: "New room",
                content: "",
                coordinates: [CGPoint(x: 20, y: 20)]
            )
        ]

        controller.commitChanges(editorModel: session)

        let saved = try #require(root.itemController.itemSync(for: mapId))
        #expect(saved.photoId == photoId)
        #expect(saved.entries.map(\.name) == ["New room"])
    }

    @Test("Structural editor pin actions participate in the same undo history")
    func removedPinCanBeUndone() throws {
        let pin = MapPinModel(id: UUID(), name: "Removable token")
        let map = MapModel(id: UUID(), name: "Undo map", mapPins: [pin])
        let session = MapEditorSession(
            map: map,
            image: AKImage(),
            photoDegrees: 0,
            containerSize: CGSize(width: 800, height: 600),
            configuration: MapEditorConfiguration(mode: .edit, displayMode: .master)
        )
        let root = MapRootModel.preview
        let controller = MapEditController(editController: root.editController)
        controller.prepareWorkingCopy(from: map, editorModel: session)
        session.installActionRouter(MapEditorActionRouter(
            session: session,
            editController: root.editController,
            mapEditController: controller,
            map: map,
            root: root
        ))
        let node = try #require(session.pins.pinNode(for: pin.id))

        node.perform(.remove, context: .editor)

        #expect(session.workingCopy?.mapPins.isEmpty == true)
        #expect(controller.undo(editorModel: session))
        #expect(session.workingCopy?.mapPins == [pin])
    }

    @Test("Replacing a pin photo preserves its character and emits one editor change")
    func replacingPinPhotoIsAnIsolatedChange() throws {
        let oldPhotoId = UUID()
        let replacementPhotoId = UUID()
        let characterId = UUID()
        let playerId = UUID()
        let original = MapPinModel(
            id: UUID(),
            name: "Character token",
            color: .indigo,
            photoId: oldPhotoId,
            characterId: characterId,
            location: CGPoint(x: 73, y: 41),
            size: .huge,
            isShown: false,
            isPlayer: true,
            players: [playerId],
            timeInterval: 123,
            isPhotoShared: true,
            isDead: true,
            isHighlighted: true
        )
        let model = MapPinViewModel(mapPins: [original], pointer: .empty)
        let node = try #require(model.pinNode(for: original.id))
        var events: [MapPinInteractionEvent] = []
        model.configureInteractionHandler { events.append($0) }

        node.replacePhoto(with: replacementPhotoId)

        var expected = original
        expected.photoId = replacementPhotoId
        #expect(node.pin == expected)
        #expect(node.pin.characterId == characterId)
        #expect(events.count == 1)
        guard case let .action(.photo, emittedPin, false, .editor) = events[0] else {
            Issue.record("Expected one editor photo event")
            return
        }
        #expect(emittedPin == expected)

        // Re-dropping the displayed photo is not a domain change and should
        // not produce another persistence/network event.
        node.replacePhoto(with: replacementPhotoId)
        #expect(events.count == 1)
    }

    @Test("Successive pin taps open and close the action menu")
    func pinTapTogglesActionMenu() throws {
        let pin = MapPinModel(id: UUID(), name: "Token")
        let model = MapPinViewModel(mapPins: [pin], pointer: .empty)
        let node = try #require(model.pinNode(for: pin.id))

        node.handleTap(context: .editor)

        #expect(node.isExpanded)
        #expect(model.isExpandedId == pin.id)

        node.handleTap(context: .editor)

        #expect(!node.isExpanded)
        #expect(model.isExpandedId == nil)
    }

    @Test("Duplicating a pin moves the action menu and selection to the duplicate")
    func duplicatingPinSelectsDuplicate() throws {
        let pin = MapPinModel(id: UUID(), name: "Token")
        let map = MapModel(id: UUID(), name: "Copy map", mapPins: [pin])
        let session = MapEditorSession(
            map: map,
            image: AKImage(),
            photoDegrees: 0,
            containerSize: CGSize(width: 800, height: 600),
            configuration: MapEditorConfiguration(mode: .edit, displayMode: .master)
        )
        let node = try #require(session.pins.pinNode(for: pin.id))
        node.handleTap(context: .editor)
        #expect(session.pins.isExpandedId == pin.id)

        node.perform(.copy, context: .editor)

        let copy = try #require(session.pins.mapPinNodes.first { $0.id != pin.id })
        #expect(session.pins.isExpandedId == copy.id)
        #expect(copy.isExpanded)
        #expect(!node.isExpanded)
        #expect(session.selection.pinId == copy.id)
    }

    @Test("Switching maps discards stale editor interaction state")
    func switchingMapsReseedsEditorState() {
        let firstEntry = MapEntryModel(
            id: UUID(),
            name: "First room",
            content: "",
            coordinates: [CGPoint(x: 10, y: 10)]
        )
        let firstPin = MapPinModel(id: UUID(), name: "First pin")
        let firstMap = MapModel(
            id: UUID(),
            name: "First map",
            entries: [firstEntry],
            mapPins: [firstPin]
        )
        firstMap.pointer = MapPinModel(id: UUID(), name: "First pointer", isShown: true)

        let model = MapEditorSession(
            map: firstMap,
            image: AKImage(),
            photoDegrees: 0,
            containerSize: CGSize(width: 800, height: 600),
            configuration: MapEditorConfiguration(
                mode: .edit,
                displayMode: .master
            )
        )
        model.workingCopy = firstMap
        model.entries.resetEntries(mapId: firstMap.id, entries: firstMap.entries)
        model.editEntries.resetEntries(mapId: firstMap.id, entries: [firstEntry])
        model.focusId = firstEntry.id
        model.appeared = true
        model.pins.isExpandedId = firstPin.id
        model.editEntries.needleInteraction.dragCoordinate = CGPoint(x: 30, y: 40)

        let secondPin = MapPinModel(id: UUID(), name: "Second pin")
        let secondMap = MapModel(
            id: UUID(),
            name: "Second map",
            mapPins: [secondPin]
        )
        secondMap.pointer = MapPinModel(id: UUID(), name: "Second pointer", isShown: true)

        model.changeImage(map: secondMap)

        #expect(model.mapId == secondMap.id)
        #expect(model.workingCopy == nil)
        #expect(model.focusId == nil)
        // The unplaced pin is shown at its display spot (CODE_AUDIT_31 §5.21); it is the same pin.
        #expect(model.pins.mapPins.map(\.id) == [secondPin.id])
        #expect(model.pins.pointer == secondMap.pointer)
        #expect(model.pins.isExpandedId == nil)
        #expect(model.entries.mapId == secondMap.id)
        #expect(model.entries.entries.isEmpty)
        #expect(model.editEntries.mapId == secondMap.id)
        #expect(model.editEntries.entries.isEmpty)
        #expect(model.editEntries.needleInteraction.dragCoordinate == nil)
    }

    private func makeEntryModel(
        entryId: UUID,
        coordinates: [CGPoint]
    ) -> MapEntryViewerModel {
        MapEntryViewerModel(
            mapId: UUID(),
            entries: [MapEntryModel(
                id: entryId,
                name: "Room",
                content: "",
                coordinates: coordinates
            )]
        )
    }
}
#endif
