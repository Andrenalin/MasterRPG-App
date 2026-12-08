// @copyright André Trettin

#if canImport(Testing)
import CoreRPG
import Foundation
import SwiftUI
import Testing

@testable import MapRPG

@MainActor
@Suite("Room detection in the editor", .serialized)
struct MapRoomDetectionControllerTests {
    private func rectangle(_ minX: CGFloat, _ minY: CGFloat, _ maxX: CGFloat, _ maxY: CGFloat) -> [CGPoint] {
        [CGPoint(x: minX, y: minY), CGPoint(x: maxX, y: minY), CGPoint(x: maxX, y: maxY), CGPoint(x: minX, y: maxY)]
    }

    /// Two rooms side by side that share a wall at x = 200 with a door in it.
    private func twoRooms() -> MapRoomAnalysis {
        let sharedWall = MapDetectedSegment(start: CGPoint(x: 200, y: 20), end: CGPoint(x: 200, y: 180))
        let door = MapDetectedSegment(start: CGPoint(x: 200, y: 90), end: CGPoint(x: 200, y: 110))
        return MapRoomAnalysis(candidates: [
            MapRoomCandidate(
                id: UUID(),
                polygon: rectangle(20, 20, 200, 180),
                walls: [MapDetectedSegment(start: CGPoint(x: 20, y: 20), end: CGPoint(x: 200, y: 20)), sharedWall],
                doors: [door],
                area: 180 * 160
            ),
            MapRoomCandidate(
                id: UUID(),
                polygon: rectangle(200, 20, 380, 180),
                walls: [sharedWall, MapDetectedSegment(start: CGPoint(x: 200, y: 20), end: CGPoint(x: 380, y: 20))],
                doors: [door],
                area: 180 * 160
            )
        ])
    }

    @Test("A suggestion is the room being edited, but no undo step and no part of a commit")
    func suggestionIsProvisional() throws {
        let context = makeContext()
        context.start(with: twoRooms())

        let detection = context.session.roomDetection
        let suggestion = try #require(detection.suggestion)
        #expect(detection.phase == .reviewing)
        #expect(detection.remainingCount == 1)
        #expect(context.session.workingCopy?.entries.map(\.id) == [suggestion.entryId])
        #expect(context.session.editEntries.entries.first?.id == suggestion.entryId)
        #expect(context.session.editEntries.entries.first?.coordinates == suggestion.candidate.polygon)
        #expect(!context.session.history.canUndo)

        context.controller.commitChanges(editorModel: context.session)

        let stored = context.root.itemController.itemSync(for: context.map.id)
        #expect(stored?.entries.contains { $0.id == suggestion.entryId } != true)
    }

    @Test("Accept keeps the room with its walls and doors as one undo step")
    func acceptIsOneUndoStep() throws {
        let context = makeContext()
        context.start(with: twoRooms())
        let first = try #require(context.session.roomDetection.suggestion)

        context.controller.acceptRoomSuggestion(editorModel: context.session)

        let copy = try #require(context.session.workingCopy)
        #expect(copy.entries.contains { $0.id == first.entryId })
        #expect(copy.walls.count == 3)
        #expect(copy.walls.filter { $0.doorType == .door }.count == 1)
        #expect(copy.walls.allSatisfy { $0.sourceIdentifier.hasPrefix(MapEditController.detectedWallPrefix) })
        #expect(context.session.roomDetection.acceptedCount == 1)
        #expect(context.session.roomDetection.suggestion?.entryId != first.entryId)
        #expect(context.session.history.canUndo)

        #expect(context.controller.undo(editorModel: context.session))
        let undone = try #require(context.session.workingCopy)
        #expect(undone.walls.isEmpty)
        #expect(!undone.entries.contains { $0.id == first.entryId })
    }

    @Test("A wall that two rooms share is stored once")
    func sharedWallIsStoredOnce() throws {
        let context = makeContext()
        context.start(with: twoRooms())

        context.controller.acceptRoomSuggestion(editorModel: context.session)
        context.controller.acceptRoomSuggestion(editorModel: context.session)

        let copy = try #require(context.session.workingCopy)
        #expect(copy.entries.count == 2)
        // Two top walls, one shared wall, one shared door.
        #expect(copy.walls.count == 4)
        #expect(copy.walls.filter { $0.doorType == .door }.count == 1)
    }

    @Test("After the last room the run is finished and says how many rooms were added")
    func runFinishes() throws {
        let context = makeContext()
        context.start(with: twoRooms())

        context.controller.acceptRoomSuggestion(editorModel: context.session)
        context.controller.acceptRoomSuggestion(editorModel: context.session)

        let detection = context.session.roomDetection
        #expect(detection.phase == .finished)
        #expect(detection.acceptedCount == 2)
        #expect(detection.suggestion == nil)
        #expect(context.session.editEntries.entries.isEmpty)
        #expect(!detection.isHistorySuspended)

        context.controller.dismissRoomDetectionResult(editorModel: context.session)
        #expect(detection.phase == .idle)
    }

    @Test("Skip drops the suggested room and shows the next one")
    func skipShowsTheNextRoom() throws {
        let context = makeContext()
        let analysis = twoRooms()
        context.start(with: analysis)

        context.controller.skipRoomSuggestion(editorModel: context.session)

        let copy = try #require(context.session.workingCopy)
        #expect(copy.entries.count == 1)
        #expect(copy.entries.first?.coordinates == analysis.candidates[1].polygon)
        #expect(copy.walls.isEmpty)
        #expect(!context.session.history.canUndo)

        context.controller.skipRoomSuggestion(editorModel: context.session)
        #expect(copy.entries.isEmpty)
        #expect(context.session.roomDetection.phase == .finished)
        #expect(context.session.roomDetection.acceptedCount == 0)
    }

    @Test("Stop leaves the rooms accepted so far and removes the suggestion")
    func stopKeepsAcceptedRooms() throws {
        let context = makeContext()
        context.start(with: twoRooms())
        context.controller.acceptRoomSuggestion(editorModel: context.session)

        context.controller.stopRoomDetection(editorModel: context.session)

        let copy = try #require(context.session.workingCopy)
        #expect(copy.entries.count == 1)
        #expect(context.session.roomDetection.phase == .idle)
        #expect(context.session.editEntries.entries.isEmpty)
        #expect(context.session.canDetectRooms)
    }

    @Test("Moving the pins before Accept keeps the moved outline")
    func movedPinsAreKept() throws {
        let context = makeContext()
        context.start(with: twoRooms())
        let suggestion = try #require(context.session.roomDetection.suggestion)
        var edited = try #require(context.session.editEntries.entries.first)
        edited.coordinates[0] = CGPoint(x: 5, y: 7)
        context.session.editEntries.setEntry(entry: edited)

        context.controller.acceptRoomSuggestion(editorModel: context.session)

        let copy = try #require(context.session.workingCopy)
        #expect(copy[suggestion.entryId].coordinates.first == CGPoint(x: 5, y: 7))
    }

    @Test("Rooms that exist already are not suggested")
    func existingRoomsAreNotSuggested() throws {
        let existing = MapEntryModel(id: UUID(), name: "Hall", content: "", coordinates: rectangle(20, 20, 200, 180))
        let context = makeContext(entries: [existing])
        let analysis = twoRooms()
        context.start(with: analysis)

        let suggestion = try #require(context.session.roomDetection.suggestion)
        #expect(suggestion.candidate.id == analysis.candidates[1].id)
        #expect(context.session.roomDetection.remainingCount == 0)
    }

    @Test("A map without any room left finishes at once")
    func nothingFound() {
        let context = makeContext()
        context.start(with: .empty)

        #expect(context.session.roomDetection.phase == .finished)
        #expect(context.session.workingCopy?.entries.isEmpty == true)
    }

    @Test("Undo, redo, pencil and the tile editor are off while rooms are detected")
    func locksWhileActive() {
        let context = makeContext()
        #expect(context.session.canDetectRooms)

        context.start(with: twoRooms())

        #expect(context.session.roomDetection.isActive)
        #expect(!context.session.canDetectRooms)
        #expect(!context.session.canDrawWithPencil)
    }

    @Test("Edits during the review of a suggestion record no history of their own")
    func reviewEditsRecordNothing() {
        let context = makeContext()
        context.start(with: twoRooms())

        let recorded = context.controller.recordMutation("Edit map area", editorModel: context.session)

        #expect(!recorded)
        #expect(!context.session.history.canUndo)
    }

    // MARK: - Fixture

    @MainActor
    private struct Context {
        let controller: MapEditController
        let session: MapEditorSession
        let root: MapRootModel
        let map: MapModel

        /// Runs the part of a run after the analysis: the detector is tested on its own.
        func start(with analysis: MapRoomAnalysis) {
            session.roomDetection.begin()
            session.roomDetection.setAnalysis(analysis)
            controller.presentNextSuggestion(editorModel: session)
        }
    }

    private func makeContext(entries: [MapEntryModel] = []) -> Context {
        let map = MapModel(
            id: UUID(),
            name: "Detection Test Map",
            entries: entries,
            displayConfig: DisplayConfigModel(
                id: UUID(),
                tileCoordinates: [],
                border: DisplayBorderViewModel(id: UUID())
            ),
            width: 400,
            height: 200,
            mapPins: []
        )
        let root = MapRootModel.previewFixture(models: [map])
        root.editController.setCurrentItem(model: map)
        root.editController.editorModel.sheetEditorModel.entryId = nil
        let controller = MapEditController(editController: root.editController)
        let session = MapEditorSession(
            map: map,
            image: AKImage(),
            photoDegrees: 0,
            containerSize: CGSize(width: 400, height: 200),
            configuration: MapEditorConfiguration(mode: .edit, displayMode: .master)
        )
        controller.prepareWorkingCopy(from: map, editorModel: session)
        session.resetEntries(newEntries: map.entries, map: map, appliesFocus: false)
        controller.changeMap(map: map, currentEntryId: nil, editorModel: session)
        return Context(controller: controller, session: session, root: root, map: map)
    }
}
#endif
