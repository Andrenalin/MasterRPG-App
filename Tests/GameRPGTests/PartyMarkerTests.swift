// @copyright André Trettin

#if (os(iOS) || os(macOS) || os(visionOS)) && canImport(Testing)
import Foundation
import RealityKit
import SwiftUI
import Testing

@testable import GameRPG
@testable import MapRPG

@MainActor
@Suite("Party standard on the table", .tags(.table3D))
struct PartyMarkerTests {
    private static let pointsToMeters = MapTableProjection.fallbackPointsToMeters

    private static func update(_ pawn: PinPawn, pin: MapPinModel, isParty: Bool) {
        pawn.update(pin: pin, position: .zero, hiddenForMaster: false, pointsToMeters: pointsToMeters, isParty: isParty)
    }

    private func makePartyPawn(_ pin: MapPinModel) -> PinPawn {
        let pawn = PinPawn(pin: pin, pointsToMeters: Self.pointsToMeters)
        Self.update(pawn, pin: pin, isParty: true)
        return pawn
    }

    @Test("The standard has a base and a ring on the ground, and a banner and figures that face the camera")
    func builtOfItsParts() throws {
        let pawn = makePartyPawn(MapPinModel(id: UUID(), name: "Party"))

        for name in ["PartyBase", "PartyRing", "PartyPole", "PartyBanner", "PartyFigures"] {
            #expect(pawn.entity.findEntity(named: name) != nil, "\(name) is missing")
        }
        let standard = try #require(pawn.entity.findEntity(named: "PartyStandard"))
        #expect(standard.components.has(BillboardComponent.self))
        #expect(standard.findEntity(named: "PartyFigures") != nil)
        #expect(standard.findEntity(named: "PartyBase") == nil)
    }

    @Test("Setting the figures draws them, an unchanged party keeps the drawing")
    func figuresAreDrawnOnce() throws {
        let pawn = makePartyPawn(MapPinModel(id: UUID(), name: "Party"))
        let figures = try #require(pawn.entity.findEntity(named: "PartyFigures") as? ModelEntity)
        let heroes = [PartyHero(id: UUID(), color: .blue)]

        pawn.setPartyFigures(heroes: heroes, portraits: [:])
        let drawn = try #require((figures.model?.materials.first as? UnlitMaterial)?.color.texture?.resource)
        pawn.setPartyFigures(heroes: heroes, portraits: [:])

        #expect((figures.model?.materials.first as? UnlitMaterial)?.color.texture?.resource === drawn)
    }

    @Test("Reduce Motion holds the ring and the banner still")
    func motionCanBeStopped() throws {
        let pawn = makePartyPawn(MapPinModel(id: UUID(), name: "Party"))
        let ring = try #require(pawn.entity.findEntity(named: "PartyRing"))
        let banner = try #require(pawn.entity.findEntity(named: "PartyBannerPivot"))

        pawn.setPartyAnimated(true)
        #expect(ring.components.has(PartyMotionComponent.self))
        #expect(banner.components.has(PartyMotionComponent.self))

        pawn.setPartyAnimated(false)
        #expect(!ring.components.has(PartyMotionComponent.self))
        #expect(!banner.components.has(PartyMotionComponent.self))
        #expect(ring.scale == .one)
    }

    @Test("Splitting the party shows the token again")
    func splittingShowsTheToken() throws {
        let pin = MapPinModel(id: UUID(), name: "Party")
        let pawn = makePartyPawn(pin)

        Self.update(pawn, pin: pin, isParty: false)

        #expect(try #require(pawn.entity.findEntity(named: "PinPartyMarker")).isEnabled == false)
        #expect(try #require(pawn.entity.findEntity(named: "PinBase")).isEnabled)
    }
}
#endif
