// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation
import Testing
#if canImport(UIKit)
import UIKit
#endif

@testable import MapRPG

@Suite("Map time periods")
@MainActor
struct MapPeriodTests {
    // MARK: - Furniture

    @Test("Every piece has solids inside its footprint, no higher than the piece", arguments: MapFurnitureKind.allCases)
    func pieceGeometry(kind: MapFurnitureKind) {
        let size = kind.nominalSize
        #expect(!kind.parts.isEmpty, "\(kind) has no solids")
        for part in kind.parts {
            #expect(part.minX < part.maxX && part.minY < part.maxY && part.base < part.top, "\(kind): an empty solid")
            #expect(part.top <= size.height + 0.001 && part.base >= 0, "\(kind): a solid is higher than the piece")
            // A handle may stick out a little at the front.
            #expect(part.minX >= -size.width / 2 - 0.05 && part.maxX <= size.width / 2 + 0.05, "\(kind): too wide")
            #expect(part.minY >= -size.depth / 2 - 0.05 && part.maxY <= size.depth / 2 + 0.05, "\(kind): too deep")
        }
        #expect(!kind.englishName.isEmpty && kind.englishName != "piece of furniture")
        #expect(!kind.periods.isEmpty)
    }

#if canImport(UIKit)
    @Test("Every piece has a symbol the system knows", arguments: MapFurnitureKind.allCases)
    func pieceSymbol(kind: MapFurnitureKind) {
        #expect(UIImage(systemName: kind.symbolName) != nil, "\(kind.symbolName) is no symbol")
    }
#endif

    @Test("The kinds stored in a database keep their numbers")
    func storedNumbers() {
        #expect(MapFurnitureKind.table.rawValue == 1)
        #expect(MapFurnitureKind.step.rawValue == 22)
        #expect(MapFurnitureKind.ladder.rawValue + 1 == MapFurnitureKind.anvil.rawValue)
    }

    @Test("A map's period follows the pieces only one period has")
    func periodOfPieces() {
        #expect(MapFurnitureKind.period(of: [.table, .chair]) == .fantasy)
        #expect(MapFurnitureKind.period(of: [.table, .sofa, .car]) == .modern)
        #expect(MapFurnitureKind.period(of: [.sofa, .console, .cryoPod]) == .future)
    }

    @Test("Each period has a catalog without the treads of stairs", arguments: MapPeriod.allCases)
    func catalog(period: MapPeriod) {
        let kinds = MapFurnitureKind.catalog(of: period)
        #expect(kinds.count > 30)
        #expect(!kinds.contains(.step))
        #expect(kinds.allSatisfy { $0.periods.contains(period) })
    }

    // MARK: - Generator

    nonisolated private static var places: [MapGeneratorSettings] {
        var seed: UInt64 = 900
        return MapGeneratorPurpose.allCases.filter { $0.period != .fantasy }.flatMap { purpose in
            purpose.structures.flatMap { structure in
                [6, 14].map { rooms in
                    seed += 1
                    var settings = MapGeneratorSettings()
                    settings.purpose = purpose
                    settings.structure = structure
                    settings.roomCount = rooms
                    settings.hasCellar = purpose == .bar
                    settings.seed = seed
                    return settings.normalized()
                }
            }
        }
    }

    @Test("A modern or future place has its rooms and only the furniture of its time", arguments: places)
    func periodPlaces(settings: MapGeneratorSettings) {
        let result = MapGeneratorBuilder.generate(settings)
        let numbered = result.rooms.filter { $0.number != nil }
        #expect(numbered.count >= settings.roomCount)
        for room in numbered {
            if let kind = room.kind, !kind.profile.isCirculation {
                #expect(kind.exists(in: settings.period) || kind == .sealedChamber || kind == .trapRoom, "\(kind) in \(settings.purpose)")
            }
        }
        // Stairs are built of treads and ladders in every time.
        let furniture = result.plan.furniture.map(\.kind).filter { $0 != .step && $0 != .ladder }
        #expect(furniture.allSatisfy { $0.periods.contains(settings.period) }, "\(settings.purpose): \(Set(furniture.filter { !$0.periods.contains(settings.period) }))")
        if settings.structure != .cave { #expect(!furniture.isEmpty, "\(settings.purpose) is empty") }
    }

    @Test("Changing the period takes a place of that period")
    func changingPeriod() {
        var settings = MapGeneratorSettings()
        settings.period = .modern
        #expect(settings.purpose.period == .modern && settings.structure == .building)
        settings.structure = .cave
        #expect(settings.normalized().structure != .cave, "today has no cave")
        settings.structure = .building
        settings.period = .future
        #expect(settings.purpose.period == .future)
        settings.period = .fantasy
        #expect(settings.purpose.period == .fantasy)
    }

    @Test("A room made in a period gets its furniture", arguments: [
        (MapPeriod.modern, MapGeneratorKind.openOffice), (.modern, .kitchen), (.future, .bridge), (.future, .kitchen)
    ])
    func generatedRoom(period: MapPeriod, kind: MapGeneratorKind) {
        #expect(MapRoomGenerator.selectableKinds(in: period).contains(kind))
        let outline = [CGPoint(x: 0, y: 0), CGPoint(x: 800, y: 0), CGPoint(x: 800, y: 600), CGPoint(x: 0, y: 600)]
        let generation = MapRoomGenerator.generate(
            outline: outline, doors: [], windows: [], kind: kind,
            settings: MapRoomGenerator.settings(isBuilding: true, period: period), pixelsPerMeter: 100, seed: 3
        )
        #expect(!generation.furnitureKinds.isEmpty)
        #expect(generation.furnitureKinds.allSatisfy { $0.periods.contains(period) })
    }

    // MARK: - Placing by hand

    private struct Context {
        var controller: MapEditController
        var session: MapEditorSession
        var map: MapModel
    }

    private func makeContext() -> Context {
        let map = MapModel(
            id: UUID(), name: "Room", entries: [],
            displayConfig: DisplayConfigModel(id: UUID(), tileCoordinates: [], border: DisplayBorderViewModel(id: UUID())),
            width: 1200, height: 900, mapPins: [], pixelsPerMeter: 100
        )
        let root = MapRootModel.previewFixture(models: [map])
        root.editController.setCurrentItem(model: map)
        let controller = MapEditController(editController: root.editController)
        let session = MapEditorSession(
            map: map, image: AKImage(), photoDegrees: 0, containerSize: CGSize(width: 1200, height: 900),
            configuration: MapEditorConfiguration(mode: .edit, displayMode: .master)
        )
        controller.prepareWorkingCopy(from: map, editorModel: session)
        session.resetEntries(newEntries: map.entries, map: map, appliesFocus: false)
        controller.changeDrawingType(.furniture, editorModel: session)
        return Context(controller: controller, session: session, map: map)
    }

    private func pieces(_ context: Context) -> [MapEntryModel] {
        context.session.workingCopy?.entries.filter(\.isFurniture) ?? []
    }

    private func width(of entry: MapEntryModel) -> Double {
        Double(hypot(entry.coordinates[1].x - entry.coordinates[0].x, entry.coordinates[1].y - entry.coordinates[0].y))
    }

    @Test("A piece is placed in its real size, moved, turned, sized and doubled, and each step can be undone")
    func placeAndChange() throws {
        let context = makeContext()
        context.session.furnitureKind = .sofa
        context.session.furniturePeriod = .modern
        let id = try #require(context.controller.placeFurniture(at: CGPoint(x: 300, y: 300), editorModel: context.session))
        var piece = try #require(pieces(context).first)
        #expect(piece.id == id && piece.furnitureKind == .sofa && piece.coordinates.count == 4)
        #expect(abs(width(of: piece) - 200) < 0.001, "a sofa is two meters wide")
        #expect(piece.textureId.map(MapSystemTexture.isSystem) == true)

        context.controller.moveFurniture(entryId: id, to: CGPoint(x: 500, y: 400), editorModel: context.session)
        piece = try #require(pieces(context).first)
        #expect(MapFurnitureShape.center(of: piece) == CGPoint(x: 500, y: 400))

        context.controller.rotateFurniture(entryId: id, by: .pi / 2, editorModel: context.session)
        piece = try #require(pieces(context).first)
        let bounds = try #require(piece.coordinates.bounds)
        #expect(abs(bounds.width - 90) < 0.001 && abs(bounds.height - 200) < 0.001)

        context.controller.scaleFurniture(entryId: id, by: MapEditController.furnitureSizeStep, editorModel: context.session)
        piece = try #require(pieces(context).first)
        #expect(abs(width(of: piece) - 230) < 0.001)

        context.controller.duplicateFurniture(entryId: id, editorModel: context.session)
        #expect(pieces(context).count == 2)

        context.controller.undo(editorModel: context.session)
        #expect(pieces(context).count == 1)
        context.controller.undo(editorModel: context.session)
        #expect(abs(width(of: try #require(pieces(context).first)) - 200) < 0.001)
    }

    @Test("A tap places a piece on the floor, and a tap on it adds no corner")
    func tapping() throws {
        let context = makeContext()
        context.session.furnitureKind = .table
        let viewport = context.session.viewportPoint(fromContent: CGPoint(x: 400, y: 400))
        context.controller.furnitureTap(atViewport: viewport, editorModel: context.session)
        #expect(pieces(context).count == 1)
        // The same place again puts the piece down.
        context.controller.furnitureTap(atViewport: viewport, editorModel: context.session)
        #expect(pieces(context).count == 1)
        #expect(context.session.editEntries.entries.isEmpty)
        #expect(pieces(context).first?.coordinates.count == 4)
    }

    @Test("A carpet does not take the tap from what stands on it")
    func carpetBelow() {
        let square = [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0), CGPoint(x: 10, y: 10), CGPoint(x: 0, y: 10)]
        let chair = MapEntryModel(id: UUID(), name: "", content: "", coordinates: square, roomType: .furniture, furnitureKind: .chair)
        let carpet = MapEntryModel(id: UUID(), name: "", content: "", coordinates: square, roomType: .furniture, furnitureKind: .carpet)
        #expect(MapStructureHitTest.structureId(at: CGPoint(x: 5, y: 5), in: [chair, carpet], tolerance: 1) == chair.id)
    }
}
