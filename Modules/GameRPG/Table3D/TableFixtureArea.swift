// @copyright André Trettin

#if os(iOS) || os(macOS) || os(visionOS)
import CoreRPG
import Foundation
import MapRPG
import RealityKit
import SwiftUI

/// Identifies the touch volume of a candle, torch, lamp or fire for gesture targeting.
struct LightSwitchComponent: Component {
    let entryId: UUID
}

/// The entity of a `TableFixture` on the table: an invisible volume that takes the taps, with `DoorComponent` or
/// `LightSwitchComponent` like a pin has `PinComponent`, and the flame of a light. It lives in `fixtureContainer`, so the
/// cutaway, which lowers the walls, does not shrink what can be tapped.
@MainActor
final class TableFixtureArea {
    let fixtureId: UUID
    let entity: Entity
    private var applied: (fixture: TableFixture, projection: MapTableProjection, lift: Float)

    /// - Parameter lift: how high the ground of a landscape stands under the fixture, in meters.
    init(fixture: TableFixture, projection: MapTableProjection, lift: Float) {
        fixtureId = fixture.id
        entity = Entity()
        entity.name = "TableFixture"
        applied = (fixture, projection, lift)
        apply()
    }

    /// Rebuilds only when the fixture, the projection or the ground changed; this runs on every pawn sync.
    func update(fixture: TableFixture, projection: MapTableProjection, lift: Float) {
        guard fixture != applied.fixture || projection != applied.projection || lift != applied.lift else { return }
        applied = (fixture, projection, lift)
        apply()
    }

    private func apply() {
        let (fixture, projection, lift) = applied
        let metersPerPoint = projection.metersPerPoint
        for child in entity.children.map({ $0 }) {
            child.removeFromParent()
        }
        var accessibility = AccessibilityComponent()
        accessibility.isAccessibilityElement = true
        let isTappable: Bool
        switch fixture.kind {
        case let .door(isOpen):
            isTappable = true
            entity.components.set(DoorComponent(doorId: fixture.id))
            accessibility.label = LocalizedStringResource("Door", bundle: .module)
            accessibility.value = isOpen
                ? LocalizedStringResource("Open", bundle: .module)
                : LocalizedStringResource("Closed", bundle: .module)
        case let .light(isBurning, isSwitchable, furniture):
            isTappable = isSwitchable
            if isSwitchable {
                entity.components.set(LightSwitchComponent(entryId: fixture.id))
            } else {
                entity.components.remove(LightSwitchComponent.self)
            }
            accessibility.label = furniture?.title ?? LocalizedStringResource("Furniture", bundle: .module)
            accessibility.value = isBurning
                ? LocalizedStringResource("Burning", bundle: .module)
                : LocalizedStringResource("Out", bundle: .module)
            entity.addChild(Self.flame(of: fixture, isBurning: isBurning, projection: projection, lift: lift))
        }
        if isTappable {
            accessibility.systemActions = .activate
            let top = lift + Float(fixture.top) * metersPerPoint
            let shapes: [ShapeResource] = fixture.outlines.map { outline in
                .generateConvex(from: outline.flatMap { point -> [SIMD3<Float>] in
                    let base = projection.tablePosition(for: point)
                    return [base + SIMD3<Float>(0, lift, 0), base + SIMD3<Float>(0, top, 0)]
                })
            }
            entity.components.set(CollisionComponent(shapes: shapes))
            entity.components.set(InputTargetComponent())
            entity.components.set(HoverEffectComponent())
        } else {
            entity.components.remove(CollisionComponent.self)
            entity.components.remove(InputTargetComponent.self)
            entity.components.remove(HoverEffectComponent.self)
        }
        entity.components.set(accessibility)
    }

    /// The flame over a light: orange while it burns, a grey knob to tap while it is out.
    private static func flame(
        of fixture: TableFixture, isBurning: Bool, projection: MapTableProjection, lift: Float
    ) -> ModelEntity {
        let radius = min(max(Float(fixture.meter) * projection.metersPerPoint * 0.14, flameRadii.lowerBound), flameRadii.upperBound)
        let color: GameTablePlatformColor = isBurning ? .orange : .lightGray
        let flame = ModelEntity(mesh: .generateSphere(radius: radius), materials: [UnlitMaterial(color: color)])
        flame.name = "Flame"
        var position = projection.tablePosition(for: fixture.flame)
        position.y += lift + Float(fixture.flameHeight) * projection.metersPerPoint + radius * 1.4
        flame.position = position
        flame.scale = SIMD3<Float>(1, isBurning ? 1.6 : 1, 1)
        return flame
    }

    /// The smallest and largest flame, in meters.
    private static let flameRadii: ClosedRange<Float> = 0.0022...0.006
}

extension TableGameSetup {
    /// Syncs the touch volumes of doors and lights with the map, id-matched like the pins.
    func syncFixtures(_ fixtures: [TableFixture], projection: MapTableProjection?) {
        let fixtures = projection == nil ? [] : fixtures
        let existing = Dictionary(fixtureAreas.map { ($0.fixtureId, $0) }, uniquingKeysWith: { current, _ in current })
        var keptIds: Set<UUID> = []
        if let projection {
            for fixture in fixtures where keptIds.insert(fixture.id).inserted {
                let lift = ground.map { ground in
                    Float(ground.height(at: fixture.middle)) * projection.metersPerPoint
                } ?? 0
                if let area = existing[fixture.id] {
                    area.update(fixture: fixture, projection: projection, lift: lift)
                } else {
                    let area = TableFixtureArea(fixture: fixture, projection: projection, lift: lift)
                    fixtureAreas.append(area)
                    fixtureContainer.addChild(area.entity)
                }
            }
        }
        for area in fixtureAreas where !keptIds.contains(area.fixtureId) {
            area.entity.removeFromParent()
        }
        fixtureAreas.removeAll { !keptIds.contains($0.fixtureId) }
    }
}

private extension TableFixture {
    var middle: CGPoint {
        let points = outlines.first ?? []
        let count = Double(max(points.count, 1))
        return CGPoint(x: points.reduce(0) { $0 + $1.x } / count, y: points.reduce(0) { $0 + $1.y } / count)
    }
}
#endif
