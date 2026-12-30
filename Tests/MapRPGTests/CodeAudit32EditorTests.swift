// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation
import SwiftUI
import Testing

@testable import MapRPG

@MainActor
@Suite("Code audit 32: the map editor and changes made elsewhere")
struct CodeAudit32EditorTests {
    private static let square = [CGPoint.zero, CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 100), CGPoint(x: 0, y: 100)]

    @MainActor
    private struct Editor {
        let root: MapRootModel
        let session: MapEditorSession
        let controller: MapEditController
        let mapId: UUID

        var stored: MapModel {
            get throws { try #require(root.editController.itemController.itemSync(for: mapId)) }
        }

        /// An edit of the stored map made outside the editor, as the entry editor or the inspector make it.
        func editElsewhere(_ edit: (MapModel) -> Void) throws {
            let map = try #require(try stored.copy() as? MapModel)
            edit(map)
            root.editController.save(updated: map, message: "elsewhere", forceSave: false)
        }
    }

    private func makeEditor(entries: [MapEntryModel], pins: [MapPinModel] = [], selected: UUID? = nil) -> Editor {
        let map = MapModel(id: MapModel.previewId, name: "Map", entries: entries, width: 600, height: 400, mapPins: pins)
        let root = MapRootModel.previewFixture(models: [map])
        let stored = root.editController.itemController.itemSync(for: map.id) ?? map
        let session = MapEditorSession(
            map: stored,
            image: AKImage(),
            photoDegrees: 0,
            containerSize: CGSize(width: 800, height: 600),
            configuration: MapEditorConfiguration(mode: .edit, displayMode: .master),
            actions: MapEditorActions()
        )
        let controller = MapEditController(editController: root.editController)
        root.editController.editorModel.sheetEditorModel.entryId = selected
        controller.prepareWorkingCopy(from: stored, editorModel: session)
        return Editor(root: root, session: session, controller: controller, mapId: map.id)
    }

    private func room(_ name: String, content: String = "", isShown: Bool = false) -> MapEntryModel {
        MapEntryModel(id: UUID(), name: name, content: content, coordinates: Self.square, isShown: isShown)
    }

    /// Makes `room` the room being edited, as a tap on it does.
    private func select(_ room: MapEntryModel, in editor: Editor) throws {
        let working = try #require(editor.session.workingCopy)
        editor.session.editEntries.resetEntries(mapId: working.id, entries: [working[room.id]])
    }

    @Test("A point drawn after the room's text was typed elsewhere keeps the text")
    func pointEditKeepsOutsideText() throws {
        let hall = room("Hall")
        let editor = makeEditor(entries: [hall])
        try select(hall, in: editor)

        try editor.editElsewhere { $0[hall.id].content = "Typed outside" }
        editor.controller.mergeExternalChanges(editorModel: editor.session)
        editor.controller.releaseAction(at: CGPoint(x: 50, y: 150), map: try editor.stored, editorModel: editor.session, hasEditableEntry: true)
        editor.controller.commitChanges(editorModel: editor.session)

        #expect(try editor.stored[hall.id].content == "Typed outside")
        #expect(try editor.stored[hall.id].coordinates.count == 5)
    }

    @Test("Cancel keeps the text, the new room and the reveal made elsewhere and reverts the editor's outline")
    func cancelKeepsOutsideChanges() throws {
        let hall = room("Hall")
        let editor = makeEditor(entries: [hall])
        try select(hall, in: editor)
        editor.controller.releaseAction(at: CGPoint(x: 50, y: 150), map: try editor.stored, editorModel: editor.session, hasEditableEntry: true)
        editor.controller.commitChanges(editorModel: editor.session)

        let cellar = room("Cellar")
        try editor.editElsewhere {
            $0[hall.id].content = "Typed outside"
            $0[hall.id].isShown = true
            $0.entries.append(cellar)
        }
        editor.controller.discardChanges(editorModel: editor.session)

        let stored = try editor.stored
        #expect(stored[hall.id].content == "Typed outside")
        #expect(stored[hall.id].isShown)
        #expect(stored[hall.id].coordinates == Self.square)
        #expect(stored.entries.map(\.id) == [hall.id, cellar.id])
    }

    @Test("Undo takes back the editor's step and keeps a text typed elsewhere")
    func undoKeepsOutsideText() throws {
        let hall = room("Hall")
        let editor = makeEditor(entries: [hall])
        try select(hall, in: editor)
        editor.controller.releaseAction(at: CGPoint(x: 50, y: 150), map: try editor.stored, editorModel: editor.session, hasEditableEntry: true)

        try editor.editElsewhere { $0[hall.id].content = "Typed outside" }
        editor.controller.mergeExternalChanges(editorModel: editor.session)
        editor.controller.undo(editorModel: editor.session)
        editor.controller.commitChanges(editorModel: editor.session)

        #expect(try editor.stored[hall.id].content == "Typed outside")
        #expect(try editor.stored[hall.id].coordinates == Self.square)
    }

    @Test("A change elsewhere does not revert an uncommitted height or visibility")
    func outsideChangeKeepsUncommittedEdits() throws {
        let hall = room("Hall")
        let editor = makeEditor(entries: [hall])
        let working = try #require(editor.session.workingCopy)
        working[hall.id].standingHeight = 80
        working[hall.id].isShown = true

        try editor.editElsewhere { $0[hall.id].content = "Typed outside" }
        editor.controller.mergeExternalChanges(editorModel: editor.session)
        editor.controller.commitChanges(editorModel: editor.session)

        let stored = try editor.stored[hall.id]
        #expect(stored.standingHeight == 80)
        #expect(stored.isShown)
        #expect(stored.content == "Typed outside")
    }

    @Test("A display setting changed elsewhere is not overwritten by the next commit")
    func commitKeepsOutsideDisplaySettings() throws {
        let editor = makeEditor(entries: [room("Hall")])

        try editor.editElsewhere {
            $0.displayConfig.borderThickness = 7
            $0.pinScale = 2
        }
        editor.controller.commitChanges(editorModel: editor.session)

        #expect(try editor.stored.displayConfig.borderThickness == 7)
        #expect(try editor.stored.pinScale == 2)
        #expect(editor.session.pinScale == 2)
    }

    @Test("A room being edited is the room under a point")
    func editedRoomIsFound() throws {
        let hall = room("Hall")
        let editor = makeEditor(entries: [hall])
        try select(hall, in: editor)
        editor.session.entries.resetEntries(mapId: editor.mapId, entries: [])

        #expect(editor.session.entry(for: CGPoint(x: 50, y: 50), in: try editor.stored)?.id == hall.id)
    }

    @Test("Pins added to a map without rooms are shown in the middle and stay unplaced")
    func pinsWithoutRoom() throws {
        let editor = makeEditor(entries: [])

        editor.controller.addPhotoPins(photoIds: [UUID()], editorModel: editor.session)
        editor.controller.commitChanges(editorModel: editor.session)

        #expect(editor.session.pins.mapPins.first?.location != .zero)
        #expect(try editor.stored.mapPins.first?.location == .zero)
    }

    @Test("An entry selected on another map is not the room being edited")
    func foreignSelectionIsDropped() {
        let editor = makeEditor(entries: [room("Hall")], selected: UUID())

        #expect(editor.root.editController.editorModel.sheetEditorModel.entryId == nil)
    }
}
