// @copyright André Trettin

#if os(iOS) || os(macOS) || os(visionOS)
import CoreRPG
import Foundation
import MapRPG
import RealityKit
import SwiftUI

/// The party's standard on the 3D table: a round base with a pulsing ring flat on the ground, and on it a pole, a banner and
/// the players, which turn to the camera like a pin's standee. Built at a pin diameter of one and scaled to the token's.
///
/// Each part is the 2D map's drawing of it (`PartyBaseArt` and the others) as a texture.
@MainActor
final class PartyMarker {
    let entity: Entity
    private let ring: ModelEntity
    private let bannerPivot: Entity
    private let figures: ModelEntity
    /// What the figures show, so a repeated sync renders nothing.
    private var shownFigures: (heroes: [PartyHero], photos: [UUID: CGImage])?

    /// The pixels of one pin diameter in the textures.
    private static let texturePointsPerUnit: CGFloat = 200
    /// The heights of the flat parts above the spot.
    private static let baseY: Float = 0.004
    private static let ringY: Float = 0.005

    /// The static parts look alike for every party.
    private static var baseTexture: TextureResource?
    private static var ringTexture: TextureResource?
    private static var poleTexture: TextureResource?
    private static var bannerTexture: TextureResource?

    private static let canvasSize = SIMD2<Float>(Float(PartyStandardLayout.canvas.width), Float(PartyStandardLayout.canvas.height))
    private static let canvasCenterY = Float(PartyStandardLayout.canvasCenterHeight)
    private static let crossbarY = Float(PartyStandardLayout.crossbarHeight)

    /// `material` makes the pin's material, and `setLayer` gives a part its place in the pin's drawing order.
    init(material: () -> UnlitMaterial, setLayer: (PinPawn.DrawLayer, Entity) -> Void) {
        PartyMotionSystem.register()
        let unit = Self.texturePointsPerUnit

        func part(_ name: String, mesh: MeshResource, texture: TextureResource?, layer: PinPawn.DrawLayer) -> ModelEntity {
            var partMaterial = material()
            if let texture {
                partMaterial.color = .init(texture: .init(texture))
                // The clear pixels around the drawing leave no depth behind.
                partMaterial.writesDepth = false
            } else {
                partMaterial.blending = .transparent(opacity: .init(scale: 0))
            }
            let model = ModelEntity(mesh: mesh, materials: [partMaterial])
            model.name = name
            setLayer(layer, model)
            return model
        }

        let baseSide = Float(PartyStandardLayout.baseRadius * 2)
        Self.baseTexture = Self.baseTexture ?? Self.texture(of: PartyBaseArt(unit: unit))
        let base = part("PartyBase", mesh: .generatePlane(width: baseSide, depth: baseSide), texture: Self.baseTexture, layer: .partyBase)
        base.position.y = Self.baseY

        let ringSide = Float(PartyStandardLayout.ringSize)
        Self.ringTexture = Self.ringTexture ?? Self.texture(of: PartyRingArt(unit: unit))
        ring = part("PartyRing", mesh: .generatePlane(width: ringSide, depth: ringSide), texture: Self.ringTexture, layer: .partyRing)
        ring.position.y = Self.ringY

        let upright = MeshResource.generatePlane(width: Self.canvasSize.x, height: Self.canvasSize.y)
        Self.poleTexture = Self.poleTexture ?? Self.texture(of: PartyPoleArt(unit: unit))
        let pole = part("PartyPole", mesh: upright, texture: Self.poleTexture, layer: .partyPole)
        pole.position.y = Self.canvasCenterY

        Self.bannerTexture = Self.bannerTexture ?? Self.texture(of: PartyBannerArt(unit: unit))
        let banner = part("PartyBanner", mesh: upright, texture: Self.bannerTexture, layer: .partyBanner)
        banner.position.y = Self.canvasCenterY - Self.crossbarY
        bannerPivot = Entity()
        bannerPivot.name = "PartyBannerPivot"
        bannerPivot.position.y = Self.crossbarY
        bannerPivot.addChild(banner)

        figures = part("PartyFigures", mesh: upright, texture: nil, layer: .partyFigures)
        figures.position.y = Self.canvasCenterY

        let standard = Entity()
        standard.name = "PartyStandard"
        standard.position.y = Self.ringY
        standard.addChild(pole)
        standard.addChild(bannerPivot)
        standard.addChild(figures)
        standard.components.set(BillboardComponent())

        entity = Entity()
        entity.name = "PinPartyMarker"
        entity.addChild(base)
        entity.addChild(ring)
        entity.addChild(standard)
    }

    /// Draws the players in front of the banner.
    func setFigures(heroes: [PartyHero], portraits: [UUID: PartyPortrait], material: () -> UnlitMaterial) {
        let photos = portraits.mapValues(\.image)
        if let shownFigures, shownFigures.heroes == heroes,
           shownFigures.photos.count == photos.count,
           photos.allSatisfy({ shownFigures.photos[$0.key] === $0.value }) {
            return
        }
        let art = PartyFiguresArt(unit: Self.texturePointsPerUnit, heroes: heroes, portraits: portraits)
        guard let texture = Self.texture(of: art) else { return }
        shownFigures = (heroes, photos)
        var figureMaterial = material()
        figureMaterial.color = .init(texture: .init(texture))
        figureMaterial.writesDepth = false
        figures.model?.materials = [figureMaterial]
    }

    /// Lets the ring pulse and the banner sway, or holds both still.
    func setAnimated(_ isAnimated: Bool) {
        if isAnimated {
            guard !ring.components.has(PartyMotionComponent.self) else { return }
            ring.components.set(PartyMotionComponent(kind: .pulse))
            bannerPivot.components.set(PartyMotionComponent(kind: .sway))
        } else {
            ring.components.remove(PartyMotionComponent.self)
            bannerPivot.components.remove(PartyMotionComponent.self)
            ring.scale = .one
            bannerPivot.orientation = simd_quatf(angle: 0, axis: SIMD3(0, 0, 1))
        }
    }

    private static func texture(of art: some View) -> TextureResource? {
        let renderer = ImageRenderer(content: art)
        renderer.isOpaque = false
        guard let image = renderer.cgImage else { return nil }
        return try? TextureResource(image: image, options: .init(semantic: .color))
    }
}

/// The party standard's gentle motion.
struct PartyMotionComponent: Component {
    enum Kind {
        /// The ring grows and shrinks.
        case pulse
        /// The banner swings from its crossbar.
        case sway
    }

    let kind: Kind
    var elapsed: TimeInterval = 0

    /// The ring's scale and the banner's angle after `elapsed` seconds.
    static func ringScale(elapsed: TimeInterval) -> Float {
        1.03 + 0.07 * Float(sin(elapsed * 2.2))
    }

    static func bannerAngle(elapsed: TimeInterval) -> Float {
        0.045 * Float(sin(elapsed * 1.7))
    }
}

/// Moves the entities with a `PartyMotionComponent`. A system, because it also runs for a standard that was built before its
/// table was on screen.
struct PartyMotionSystem: System {
    private static let query = EntityQuery(where: .has(PartyMotionComponent.self))
    @MainActor private static var isRegistered = false

    @MainActor
    static func register() {
        guard !isRegistered else { return }
        isRegistered = true
        PartyMotionComponent.registerComponent()
        registerSystem()
    }

    init(scene: RealityKit.Scene) {}

    func update(context: SceneUpdateContext) {
        for entity in context.entities(matching: Self.query, updatingSystemWhen: .rendering) {
            guard var motion = entity.components[PartyMotionComponent.self] else { continue }
            motion.elapsed += context.deltaTime
            entity.components.set(motion)
            switch motion.kind {
            case .pulse:
                let scale = PartyMotionComponent.ringScale(elapsed: motion.elapsed)
                entity.scale = SIMD3(scale, 1, scale)
            case .sway:
                entity.orientation = simd_quatf(angle: PartyMotionComponent.bannerAngle(elapsed: motion.elapsed), axis: SIMD3(0, 0, 1))
            }
        }
    }
}
#endif
