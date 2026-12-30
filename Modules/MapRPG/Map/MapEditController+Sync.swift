// @copyright André Trettin

import CoreRPG

// Split out of MapEditController.swift — see CODE_AUDIT §9.13.

extension MapEditController {
    /// Takes what was changed elsewhere in the stored map into the editor: into the working copy, the map as it was opened
    /// and the undo steps, so that all of them differ from the stored map only by what the editor did. See
    /// `MapExternalChange`. The stored map is read here: a view's value of it may be older than the last commit.
    @MainActor
    func mergeExternalChanges(editorModel: MapEditorSession) {
        guard let copy = editorModel.workingCopy, let baseline = editorModel.externalBaseline,
              let stored = editController.itemController.itemSync(for: copy.id) else { return }
        let change = MapExternalChange(from: baseline, to: stored)
        guard !change.isEmpty else { return }
        // What the editor shows goes into the working copy first: it is older than the change.
        synchronizeWorkingCopy(editorModel: editorModel)
        change.apply(to: copy, keeping: editorModel.editEntries.entries.first?.id)
        if let atOpen = editorModel.mapAtOpen {
            change.apply(to: atOpen)
        }
        editorModel.history.rebase { change.apply(to: $0) }
        editorModel.externalBaseline = stored.copy()
        showMergedWorkingCopy(editorModel: editorModel)
    }

    /// Reads the editor's own state from the working copy again. It would otherwise write the older values back over the
    /// merged ones with the next change. See CODE_AUDIT_32 §5.3, §5.19.
    @MainActor
    private func showMergedWorkingCopy(editorModel: MapEditorSession) {
        guard let copy = editorModel.workingCopy else { return }
        editorModel.pinScale = copy.pinScale
        editorModel.hexScale = copy.hexMapScale
        editorModel.isHexMap = copy.entries.contains(where: { $0.isHexGrid })
        editorModel.maxWidthRatio = editController.maxWidthRatio(for: copy)
        editorModel.maxHeightRatio = editController.maxHeightRatio(for: copy)
        editorModel.isMapSizeOutOfSync = editController.isMapSizeOutOfSync(for: copy)
        editorModel.pins.mapPins = MapPinPlacement.displayPins(copy.mapPins, in: copy, pinScale: copy.pinScale)
        if var edited = editorModel.editEntries.entries.first {
            if edited.id == copy.displayConfig.id {
                edited.coordinates = copy.displayConfig.tileCoordinates
            } else if copy.entries.contains(where: { $0.id == edited.id }) {
                edited = copy[edited.id]
            }
            editorModel.editEntries.setEntry(entry: edited)
        }
        if !editorModel.configuration.isTileEditor {
            syncDisplayEntries(from: copy, editorModel: editorModel)
        }
        editorModel.focusId = copy.entries.first(where: \.focused)?.id
        editorModel.tableLink.noteChange()
    }
}
