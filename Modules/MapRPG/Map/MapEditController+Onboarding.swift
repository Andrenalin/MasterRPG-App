// @copyright André Trettin

import CoreGraphics
import Foundation

// The guide that leads a user through detecting the rooms of a photo map (`MapRoomOnboardingModel`). The model holds the steps;
// this reads the editor for the model and answers its buttons.

extension MapEditController {
    /// Whether the guide fits this map: a photo map that is being edited by the Game Master, with a picture to scan and no
    /// rooms yet. Walls, doors and windows may be there already: the guide skips what is done.
    @MainActor
    func canOfferRoomOnboarding(editorModel: MapEditorSession) -> Bool {
        guard editorModel.mapMode == .edit, editorModel.displayMode != .player, !editorModel.configuration.isTileEditor,
              let copy = editorModel.workingCopy else { return false }
        // A landscape has no walls or rooms to find.
        guard copy.terrain == nil, !copy.entries.contains(where: { $0.roomType == .room }) else { return false }
        return editorModel.image.wallSearchCGImage != nil
    }

    /// Asks whether to detect rooms automatically, when the map fits and the guide was not offered before. Not on a map that
    /// was opened from another one: a picture of a region has no rooms to find.
    @MainActor
    func offerRoomOnboarding(editorModel: MapEditorSession) {
        let onboarding = editorModel.roomOnboarding
        guard !onboarding.isDone, !onboarding.isActive, editorModel.workingCopy?.generation?.parentMapId == nil,
              canOfferRoomOnboarding(editorModel: editorModel) else { return }
        onboarding.offer()
    }

    /// What the guide reads from the editor. Cheap while the guide is not running, so a view can compare it on every change.
    @MainActor
    func roomOnboardingProgress(editorModel: MapEditorSession) -> MapRoomOnboardingProgress {
        guard editorModel.roomOnboarding.isActive else { return MapRoomOnboardingProgress() }
        var progress = MapRoomOnboardingProgress(drawingType: editorModel.drawingType)
        if let copy = editorModel.workingCopy {
            // The outline being edited is newer than the working copy's.
            let edited = editorModel.editEntries.entries.first
            var entries = copy.entries.map { $0.id == edited?.id ? edited ?? $0 : $0 }
            if let edited, !entries.contains(where: { $0.id == edited.id }) { entries.append(edited) }
            for entry in entries where entry.coordinates.count >= 3 {
                switch entry.roomType {
                case .wall: progress.wallCount += 1
                case .door: progress.doorCount += 1
                case .window: progress.windowCount += 1
                default: break
                }
            }
        }
        if let scan = editorModel.wallSuggestions.scan, scan.phase == .finished {
            progress.finishedScanType = scan.type
            progress.finishedScanFound = scan.found
        }
        return progress
    }

    /// Lets the guide look at the editor: it goes on when a step is done.
    @MainActor
    func updateRoomOnboarding(editorModel: MapEditorSession) {
        guard editorModel.roomOnboarding.isActive else { return }
        editorModel.roomOnboarding.update(roomOnboardingProgress(editorModel: editorModel))
    }

    /// "Yes" to the offer.
    @MainActor
    func acceptRoomOnboarding(editorModel: MapEditorSession) {
        // The guide is active, so the progress reads the editor.
        editorModel.roomOnboarding.accept(roomOnboardingProgress(editorModel: editorModel))
    }
}
