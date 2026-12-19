// @copyright André Trettin

import CoreGraphics
import CoreRPG
import PhotoRPG
import SwiftUI

// Split out of MapEditController.swift — see CODE_AUDIT §9.13.

// MARK: - Pin Mutations (working copy only)

extension MapEditController {
    /// Records one completed pin action or drag. Pin leaf views keep transient
    /// drag state locally; this is the only point that updates the working copy.
    @MainActor @discardableResult
    func commitPinMutation(editorModel: MapEditorSession) -> Bool {
        editorModel.workingCopy?.mapPins = editorModel.pins.mapPins
        return recordMutation(
            String(localized: "Edit map pin", bundle: .module),
            editorModel: editorModel
        )
    }

    @MainActor
    func updatePinMove(pin: MapPinModel, editorModel: MapEditorSession) {
        editorModel.pins.setPinPointer(updatedPin: pin)
        commitPinMutation(editorModel: editorModel)
    }

    @MainActor @discardableResult
    func togglePinVisibility(pinId: UUID, editorModel: MapEditorSession) -> Bool {
        changePin(pinId: pinId, editorModel: editorModel) { $0.isShown.toggle() }
    }

    /// Puts a pin at `location`, as a drag on the 3D table does.
    @MainActor @discardableResult
    func movePin(pinId: UUID, to location: CGPoint, editorModel: MapEditorSession) -> Bool {
        guard editorModel.pins.pinPointer(for: pinId)?.location != location else { return false }
        return changePin(pinId: pinId, editorModel: editorModel) { $0.location = location }
    }

    @MainActor @discardableResult
    func toggleDeadPin(pinId: UUID, editorModel: MapEditorSession) -> Bool {
        changePin(pinId: pinId, editorModel: editorModel) { $0.isDead.toggle() }
    }

    /// Gives a pin the next size and rolls its height again in the range of that size. Refused for
    /// a pin whose character's Height entry decides its height, like in a game.
    @MainActor @discardableResult
    func resizePin(pinId: UUID, editorModel: MapEditorSession) -> Bool {
        guard editorModel.pins.pinPointer(for: pinId)?.isHeightFixed == false else { return false }
        return changePin(pinId: pinId, editorModel: editorModel) { pin in
            pin.size = pin.size.nextSize()
            pin.heightRoll = PinHeightRange.newRoll()
        }
    }

    /// Changes one pin of the session and records the change as one undo step.
    @MainActor
    private func changePin(pinId: UUID, editorModel: MapEditorSession, _ change: (inout MapPinModel) -> Void) -> Bool {
        guard var pin = editorModel.pins.pinPointer(for: pinId) else { return false }
        change(&pin)
        editorModel.pins.setPinPointer(updatedPin: pin)
        return commitPinMutation(editorModel: editorModel)
    }
}

// MARK: - Drop Pin

extension MapEditController {
    @MainActor
    func dropPin(
        at point: CGPoint,
        map: MapModel,
        monsters: [ItemRowModel],
        editorModel: MapEditorSession
    ) {
        guard editorModel.workingCopy != nil else { return }
        dropPins(at: editorModel.contentPoint(fromViewport: point), in: map, monsters: monsters, editorModel: editorModel)
    }

    /// Drops characters and photos at a place of the map, where the 3D table lets go of them.
    @MainActor
    func dropPins(at location: CGPoint, in map: MapModel, monsters: [ItemRowModel], editorModel: MapEditorSession) {
        guard editorModel.workingCopy != nil else { return }
        let entry = editorModel.entry(for: location, in: map)

        let characters = monsters.filter { $0.typeId != .photo }
        let photoIds = monsters.filter { $0.typeId == .photo }.map(\.itemId)

        // Characters and photos are one drop: one undo step, laid side by side.
        // See CODE_AUDIT_31 §5.49.
        let existingIds = Set(editorModel.pins.mapPins.map(\.id))
        withAnimation(editorModel.motion(.bouncy)) {
            if !characters.isEmpty {
                addMonsters(entryId: entry?.id, location: location, monsters: characters, number: 1, editorModel: editorModel, records: false)
            }
            addPhotoPins(entryId: entry?.id, location: location, photoIds: photoIds, editorModel: editorModel, records: false)
            let dropped = editorModel.pins.mapPins.filter { !existingIds.contains($0.id) }
            let spread = Dictionary(
                uniqueKeysWithValues: MapPinPlacement.spread(dropped, around: location, pinScale: editorModel.pinScale).map { ($0.id, $0) }
            )
            editorModel.pins.mapPins = editorModel.pins.mapPins.map { spread[$0.id] ?? $0 }
            commitPinMutation(editorModel: editorModel)
        }
    }
}

// MARK: - Add Photo Pins (working copy only)

extension MapEditController {
    /// Adds one pin per photo, named after the photo and linked to no character. At `location`
    /// when it is given, otherwise cascaded in the selected room (or the first one) like
    /// monster pins.
    @MainActor
    func addPhotoPins(
        entryId: UUID? = nil,
        location: CGPoint? = nil,
        photoIds: [UUID],
        editorModel: MapEditorSession,
        records: Bool = true
    ) {
        guard let copy = editorModel.workingCopy, !photoIds.isEmpty else { return }

        let photoRoot = editController.root.photoRoot
        let photos = photoIds.map { photoId in
            (photoId: photoId, name: photoRoot.itemControllable.nameSync(itemId: photoId))
        }
        var pins = MapPinPlacement.spawnPhotoPins(photos: photos, location: location)

        let selectedEntryId = entryId ?? editController.editorModel.sheetEditorModel.entryId
        let targetEntryId = selectedEntryId ?? copy.entries.first(where: \.isRoom)?.id
        if location == nil, let targetEntryId {
            pins = MapPinPlacement.cascade(
                pins: pins,
                in: copy[targetEntryId],
                pinScale: copy.pinScale,
                occupied: copy.mapPins.map(\.location)
            )
        }

        editorModel.pins.mapPins = copy.mapPins + pins
        recordPins(records, editorModel: editorModel)
    }

    /// Records the pin change as an undo step, or only writes it into the working copy for a
    /// caller that records several changes as one. See CODE_AUDIT_31 §5.49.
    @MainActor
    private func recordPins(_ records: Bool, editorModel: MapEditorSession) {
        if records {
            commitPinMutation(editorModel: editorModel)
        } else {
            editorModel.workingCopy?.mapPins = editorModel.pins.mapPins
        }
    }
}

// MARK: - Add Monsters (working copy only)

extension MapEditController {
    @MainActor
    func addMonsters(entryId: UUID?, location: CGPoint?, monsters: [ItemRowModel], number: Int, editorModel: MapEditorSession, records: Bool = true) {
        guard let copy = editorModel.workingCopy else { return }

        var pins = MapPinPlacement.spawnPins(
            monsters: monsters,
            count: number,
            location: location,
            characterRoot: editController.root.characterRoot
        )

        // Without a selected room, pins added by selection go into the first room.
        let targetEntryId = entryId ?? (location == nil ? copy.entries.first(where: \.isRoom)?.id : nil)
        if let targetEntryId, location == nil {
            // Around the pins already there. See CODE_AUDIT_30 §5.43.
            pins = MapPinPlacement.cascade(pins: pins, into: targetEntryId, of: copy)
        }

        editorModel.pins.mapPins = copy.mapPins + pins
        appendCharacterLinks(monsters.map(\.itemId), to: targetEntryId, editorModel: editorModel)
        recordPins(records, editorModel: editorModel)
    }
}
