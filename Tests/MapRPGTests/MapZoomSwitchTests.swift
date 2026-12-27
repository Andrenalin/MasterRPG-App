import CoreGraphics
import CoreRPG
import Foundation
import Testing
@testable import MapRPG

@Suite("Zooming between maps")
@MainActor
struct MapZoomSwitchTests {
    private let content = CGSize(width: 1000, height: 800)
    private let container = CGSize(width: 500, height: 400)

    private func geometry(maximum: CGFloat = 8) -> ViewportGeometry {
        ViewportGeometry(configuration: ViewportConfiguration(
            id: UUID(), contentSize: content, containerSize: container, maximumScaleMultiplier: maximum,
            panPolicy: .minimumVisible(44)
        ))
    }

    @Test("A frame opens once it fills most of the view, the smaller of two first")
    func entersFrames() {
        let wide = MapAreaFrame(rect: CGRect(x: 0.2, y: 0.2, width: 0.6, height: 0.6))
        let narrow = MapAreaFrame(rect: CGRect(x: 0.4, y: 0.4, width: 0.2, height: 0.2))
        let geometry = geometry()
        #expect(MapZoomSwitch.frameEntered([wide, narrow], content: content, container: container, transform: geometry.fitTransform) == nil)

        let closer = MapZoomSwitch.transform(showing: wide.rect, geometry: geometry)
        #expect(MapZoomSwitch.frameEntered([wide, narrow], content: content, container: container, transform: closer) == wide)

        let closest = MapZoomSwitch.transform(showing: narrow.rect, geometry: geometry)
        #expect(MapZoomSwitch.frameEntered([wide, narrow], content: content, container: container, transform: closest) == narrow)
    }

    @Test("A frame beside the middle of the view does not open")
    func ignoresFramesBeside() {
        let frame = MapAreaFrame(rect: CGRect(x: 0, y: 0, width: 0.2, height: 0.2))
        let shown = MapZoomSwitch.transform(showing: CGRect(x: 0.6, y: 0.6, width: 0.2, height: 0.2), geometry: geometry())
        #expect(MapZoomSwitch.frameEntered([frame], content: content, container: container, transform: shown) == nil)
    }

    @Test("The closer map shows the same ground, and going back does not open it again")
    func arrives() {
        let frame = MapAreaFrame(rect: CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5))
        let geometry = geometry()
        let whole = MapZoomSwitch.arrival(
            in: frame, content: content, container: container,
            transform: MapZoomSwitch.transform(showing: frame.rect, geometry: geometry)
        )
        #expect(abs(whole.midX - 0.5) < 0.001 && abs(whole.width - 1) < 0.001)

        let back = MapZoomSwitch.transform(showing: MapZoomSwitch.arrival(leaving: frame), geometry: geometry)
        #expect(MapZoomSwitch.frameEntered([frame], content: content, container: container, transform: back) == nil)
    }

    @Test("Arriving off the middle leaves no empty space beside the map")
    func fillsTheView() {
        let geometry = geometry()
        let beside = MapZoomSwitch.transform(showing: CGRect(x: -0.4, y: 0.3, width: 0.8, height: 0.8), geometry: geometry)
        #expect(beside.offset.x == 0)
        let small = MapZoomSwitch.transform(showing: CGRect(x: -1, y: -1, width: 3, height: 3), geometry: geometry)
        let shown = MapZoomSwitch.shownRect(of: CGRect(x: 0, y: 0, width: 1, height: 1), content: content, transform: small)
        #expect(abs(shown.midX - container.width / 2) < 0.001 && abs(shown.midY - container.height / 2) < 0.001)
    }

    @Test("Small frames let the map zoom further")
    func zoomsToSmallFrames() {
        #expect(MapZoomSwitch.maximumZoom(for: []) == 8)
        let small = MapAreaFrame(rect: CGRect(x: 0, y: 0, width: 0.05, height: 0.04))
        #expect(MapZoomSwitch.maximumZoom(for: [small]) > 20)
    }

    @Test("Frames are kept with the map, their links by their own key")
    func keepsFrames() throws {
        let frame = MapAreaFrame(rect: CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.4))
        let record = MapGeneratorRecord(links: [frame.spot: UUID()], areas: [frame])
        let read = try #require(MapGeneratorRecord(storedData: record.storedData))
        #expect(read == record)

        let map = MapModel(id: UUID(), name: "Land", description: "", degrees: 0)
        let target = MapDrilldownTarget.frame(frame)
        #expect(target.spot(on: map) == frame.spot)
        #expect(MapDrilldown.mapId(of: target, on: map) == MapDrilldownId.id(map.id, frame.spot))
    }

    @Test("A world holds every climate, and land and sea")
    func makesWorlds() {
        var settings = MapLandscapeSettings()
        settings.scale = .world
        settings.kind = .continents
        settings.size = .huge
        settings.seed = 3
        let world = MapLandscapeBuilder.build(settings)
        let grounds = Set(world.ground.indices.filter { world.shore[$0] >= 0 }.map { world.ground[$0] })
        #expect(grounds.isSuperset(of: [.snow, .forest, .grass, .rock, .sand, .steppe, .jungle, .ash]))
        let wet = Double(world.shore.filter { $0 < 0 }.count) / Double(world.shore.count)
        #expect(wet > 0.35 && wet < 0.75)

        let canvas = settings.canvasSize
        #expect(MapLandscapeBuilder.climate(at: CGPoint(x: canvas.width * 0.7, y: 0), canvas: canvas, seed: 3) == .arctic)
        #expect(MapLandscapeBuilder.climate(at: CGPoint(x: canvas.width * 0.7, y: canvas.height), canvas: canvas, seed: 3) == .jungle)
    }
}
