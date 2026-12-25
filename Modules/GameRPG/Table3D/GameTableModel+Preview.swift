// @copyright André Trettin

#if os(iOS) || os(macOS) || os(visionOS)
import CoreRPG
import Foundation
import MapRPG

// The map editor's 3D table. It is the game master's table without a game: the editor's working
// copy stands on it, and what the game master does on it is done in the editor through
// `MapTablePreviewLink`, so it lands in the 2D canvas and in the undo history. What the editor
// changes (in 2D, or by undo) makes the table draw itself again.

extension GameTableModel {
    /// Draws the table again for the editor's working copy: the board's fog and structures, the
    /// pins and the scanned building. Cancel-then-replace like every map sync, so a quick series
    /// of edits ends with the latest one drawn.
    func refreshPreview() async {
        guard let previewLink else { return }
        drawnPreviewRevision = previewLink.revision
        await handleMapChange(isGameMaster: true)
    }

    /// The editor changed: draws the table again unless it already shows that state, as after
    /// an edit the table made itself.
    func previewRevisionChanged() async {
        guard let previewLink, previewLink.revision != drawnPreviewRevision else { return }
        await refreshPreview()
    }

    /// A pin edit made on the table: the pawns follow it at once. The board does not change with
    /// a pin, so the revision it caused needs no second drawing.
    func previewPinEdited(_ changed: Bool) {
        guard changed, let previewLink else { return }
        drawnPreviewRevision = previewLink.revision
        syncPawnsWithMapPins()
    }

    /// The pin menu's actions in the editor. Highlight and battle belong to a running game.
    func performPreviewPinAction(_ action: MapPinButtonType, on pinId: UUID) {
        guard let previewLink else { return }
        switch action {
        case .dead:
            previewPinEdited(previewLink.toggleDeadPin(pinId))
        case .visibility:
            previewPinEdited(previewLink.togglePinVisibility(pinId))
        case .resize:
            previewPinEdited(previewLink.resizePin(pinId))
        case .highlight, .battle, .remove, .copy, .photo, .character, .light, .sight:
            // The light of a pin is picked on the 2D editor.
            break
        }
    }

    /// A double tap on a pin shows or hides it, as it does on the 2D editor's canvas.
    func previewPinDoubleTapped(pinId: UUID) {
        guard let previewLink, let mapModel = currentMapModel(),
              pinId != mapModel.pointer.id,
              setup.pinPawns.contains(where: { $0.pinId == pinId }) else { return }
        previewPinEdited(previewLink.togglePinVisibility(pinId))
    }
}

#endif
