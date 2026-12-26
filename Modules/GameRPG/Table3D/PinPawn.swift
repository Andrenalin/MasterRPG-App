// @copyright André Trettin

#if os(iOS) || os(macOS) || os(visionOS)
import CoreRPG
import Foundation
import MapRPG
import RealityKit
import SwiftUI

#if os(macOS)
import AppKit
#else
import UIKit
#endif

// The map pin pawn, split out of GameTableEntities.swift. See CODE_AUDIT_29 §9.9.

/// A map pin token on the 3D table (player or monster), synced with the pins
/// of the current map. Lives as a plain RealityKit entity parented to
/// `GameSetup.pinContainer` — visionOS's TabletopKit only snapshots
/// `TableSetup` at init time, so a dynamic `EntityEquipment` addition would
/// never appear there. Pins are deliberately NOT TabletopKit equipment on any
/// platform: `mapState` is their single source of truth, TabletopKit pose
/// sync would fight it on visionOS.
@MainActor
final class PinPawn {
    let pinId: UUID
    let entity: Entity
    private let baseModel: ModelEntity
    private let photoPlane: ModelEntity
    private let highlightModel: ModelEntity
    /// The rim shown while the pin is looked at or hovered, see `makeHoverOutline(radius:groupId:)`.
    private let hoverOutline: ModelEntity
    private let deathMarkModels: [ModelEntity]
    /// The upright photo cutout on the base, see `setStandee(_:)`. Its `BillboardComponent` turns
    /// the figure toward the camera of each device while the pin is alive.
    private let standeeRoot: Entity
    private let standeeFront: ModelEntity
    /// Width / height of the shown cutout; `nil` while the token has no standee.
    private var standeeAspect: Float?
    /// Whether a shown standee lies down because the pin is dead.
    private var isStandeeFallen = false
    /// Whether the pin is hidden from the players. The game master then sees its photo flat on
    /// the token instead of the standee, see `applyFace()`.
    private var isHiddenForMaster = false
    /// The photo on the token face, kept while a standee replaces the face so it can come back.
    private var photoMaterial: UnlitMaterial?
    /// Whether the base and ring are open in the middle, under a standee or a hidden pin's
    /// half-transparent colour. See `applyTokenMeshes()`.
    private var isTokenOpen = false
    /// Whether the cutout stands on the token: there is one and the pin is not hidden.
    private var showsStandee: Bool {
        standeeAspect != nil && !isHiddenForMaster
    }
    /// Whether the pin's action menu is open. The menu stands over the figure, so the hit-test
    /// box then covers only the base: a look or pinch at a button must not land on the standee
    /// behind it. Closing the menu gives the whole figure back.
    var isMenuOpen = false {
        didSet {
            guard isMenuOpen != oldValue else { return }
            refreshCollision()
        }
    }
    var loadedPhotoId: UUID?
    private var currentSize: MapPinModel.MapPinSize
    private var currentPointsToMeters: Float
    /// Standee height relative to what `currentSize` implies, see `MapPinModel.heightScale`;
    /// `nil` while the character's height is unknown.
    private var currentHeightScale: Float?
    /// Everything `update(pin:...)` renders besides position, so an unchanged pin skips the
    /// material/component writes that would otherwise run on every map sync.
    private struct AppliedVisual: Equatable {
        let isDead: Bool
        let isHighlighted: Bool
        let isActiveAttacker: Bool
        let hiddenForMaster: Bool
        let healthColor: Color
        let name: String
        let isShown: Bool
        let color: Color
        let hasStandee: Bool
    }
    private var appliedVisual: AppliedVisual?
    /// Whether the pawn is the needle of a grouped party instead of a token.
    private(set) var isParty = false
    /// The needle, built at a head diameter of one and scaled to the token's; made when first needed.
    private var partyNeedle: Entity?
    /// Orders this pin's parts among themselves, see `DrawLayer`. One per pin, so RealityKit still
    /// draws a nearer pin over a farther one.
    private let sortGroup = ModelSortGroup(depthPass: nil)

    /// The drawing order of a pin's parts. They skip the depth test (`makeMaterial()`), so only
    /// this order decides which one shows where they overlap: from the table up.
    enum DrawLayer: Int32 {
        case hoverOutline, base, ring, photo, standee, deathMark, needleStick, needleHead
    }

    /// The material of every pin part. Pins show over everything on the table, so that no house,
    /// tree or market stall hides them: the material skips the depth test, and being transparent
    /// (at full opacity) it is drawn after the opaque scenery.
    private static func makeMaterial() -> UnlitMaterial {
        var material = UnlitMaterial()
        material.readsDepth = false
        material.blending = .transparent(opacity: .init(scale: 1))
        return material
    }

    private static func setLayer(_ layer: DrawLayer, of part: Entity, in group: ModelSortGroup) {
        part.components.set(ModelSortGroupComponent(group: group, order: layer.rawValue))
    }

    init(pin: MapPinModel, pointsToMeters: Float) {
        pinId = pin.id
        currentSize = pin.size
        currentPointsToMeters = pointsToMeters
        let radius = Self.radius(for: pin.size, pointsToMeters: pointsToMeters)
        let diameter = radius * GameMetrics.Pin.diameterPerRadius

        // Placeholder only — `update(pin:...)` always runs immediately after
        // construction (see `GameSetup.syncPins`) and sets the real,
        // health-derived color before this ever renders.
        var baseMaterial = Self.makeMaterial()
        baseMaterial.color = .init(tint: .systemGray)
        baseModel = ModelEntity(mesh: .generateCylinder(height: GameMetrics.Pin.baseHeight, radius: radius), materials: [baseMaterial])
        baseModel.name = "PinBase"

        // Placeholder only — `update(pin:...)` always runs immediately after
        // construction (see `GameSetup.syncPins`) and sets the real,
        // health/highlight/attacker-derived color before this ever renders.
        //
        // Narrower than `baseModel` (see `Self.ringRadiusMultiplier`) and
        // stacked in the gap above it (see `Self.ringHeight`/`ringPositionY`)
        // so the pin reads, outside-in, as: `baseModel`'s own health color as
        // the outer rim, this ring's health/highlight/attacker color as a
        // middle band (the two only diverge while highlighted/attacking —
        // see `update(pin:...)`), then `photoPlane` on top. The table
        // surface sits only `GameMetrics.mapSurfaceClearance` (0.5mm) above
        // the solid table mesh, so a ring centered any lower than this
        // renders entirely *inside* the opaque table and is never visible no
        // matter its color.
        var highlightMaterial = Self.makeMaterial()
        highlightMaterial.color = .init(tint: .systemGray)
        let highlight = ModelEntity(
            mesh: .generateCylinder(height: Self.ringHeight, radius: radius * Self.ringRadiusMultiplier),
            materials: [highlightMaterial]
        )
        highlight.name = "PinHighlightRing"
        highlight.position.y = Self.ringPositionY
        highlightModel = highlight

        var photoMaterial = Self.makeMaterial()
        photoMaterial.color = .init(tint: GameTablePlatformColor(pin.color))
        photoPlane = ModelEntity(mesh: .generatePlane(width: diameter, depth: diameter, cornerRadius: diameter / 2), materials: [photoMaterial])
        photoPlane.name = "PinPhotoPlane"
        photoPlane.position.y = GameMetrics.Pin.photoPlaneY

        var deathMaterial = Self.makeMaterial()
        deathMaterial.color = .init(tint: .white)
        let deathBarLength = diameter * GameMetrics.Pin.deathBarLengthRatio
        let deathBarThickness = max(diameter * GameMetrics.Pin.deathBarThicknessRatio, GameMetrics.Pin.deathBarMinimumThickness)
        let firstDeathBar = ModelEntity(
            mesh: .generateBox(width: deathBarLength, height: GameMetrics.Pin.deathBarHeight, depth: deathBarThickness),
            materials: [deathMaterial]
        )
        firstDeathBar.name = "PinDeathMarkFirstBar"
        firstDeathBar.position.y = GameMetrics.Pin.deathBarY
        firstDeathBar.orientation = simd_quatf(angle: .pi / 4, axis: SIMD3<Float>(0, 1, 0))
        firstDeathBar.isEnabled = false

        let secondDeathBar = ModelEntity(
            mesh: .generateBox(width: deathBarLength, height: GameMetrics.Pin.deathBarHeight, depth: deathBarThickness),
            materials: [deathMaterial]
        )
        secondDeathBar.name = "PinDeathMarkSecondBar"
        secondDeathBar.position.y = GameMetrics.Pin.deathBarY
        secondDeathBar.orientation = simd_quatf(angle: -.pi / 4, axis: SIMD3<Float>(0, 1, 0))
        secondDeathBar.isEnabled = false
        deathMarkModels = [firstDeathBar, secondDeathBar]

        // Disabled until `setStandee(_:)`. The root's origin is the standee's bottom edge, the
        // plane (XY, facing +Z) is lifted by half its height in `applyStandeeLayout()`.
        //
        // The billboard keeps +Z pointed at the active camera, which is the camera of the device
        // that renders it: every player sees the figure face them, and nothing is synced. It turns
        // around the root's origin (the feet) and, like the popovers' `TablePopoverAnchor`, on every
        // axis, so a figure seen from above leans toward the viewer. Its result is not readable from
        // the transform, which is why the hit-test box lives on the pin entity, not here.
        let front = ModelEntity(mesh: .generatePlane(width: diameter, height: diameter), materials: [Self.makeMaterial()])
        front.name = "PinStandeeFront"
        let standee = Entity()
        standee.name = "PinStandee"
        standee.addChild(front)
        standee.components.set(BillboardComponent())
        standee.isEnabled = false
        standeeRoot = standee
        standeeFront = front

        let hoverGroupId = HoverEffectComponent.GroupID()
        hoverOutline = Self.makeHoverOutline(radius: radius, groupId: hoverGroupId)

        Self.setLayer(.hoverOutline, of: hoverOutline, in: sortGroup)
        Self.setLayer(.base, of: baseModel, in: sortGroup)
        Self.setLayer(.ring, of: highlight, in: sortGroup)
        Self.setLayer(.photo, of: photoPlane, in: sortGroup)
        Self.setLayer(.standee, of: front, in: sortGroup)
        for bar in deathMarkModels {
            Self.setLayer(.deathMark, of: bar, in: sortGroup)
        }

        let pinEntity = Entity()
        pinEntity.name = "Pin-\(pin.name)"
        pinEntity.addChild(hoverOutline)
        pinEntity.addChild(highlight)
        pinEntity.addChild(baseModel)
        pinEntity.addChild(photoPlane)
        pinEntity.addChild(standee)
        pinEntity.addChild(firstDeathBar)
        pinEntity.addChild(secondDeathBar)
        pinEntity.components.set(PinComponent(pinId: pin.id))
        pinEntity.components.set(InputTargetComponent())
        pinEntity.components.set(CollisionComponent(shapes: [.generateBox(width: diameter, height: GameMetrics.Pin.collisionHeight, depth: diameter)]))
        // Looking at or touching the pin only triggers the group: the pawn itself is not tinted,
        // because a glow over the whole pawn hid the difference between a normal pin and a
        // hidden one. The outline in the same group shows the hover instead.
        pinEntity.components.set(HoverEffectComponent(.highlight(
            HoverEffectComponent.HighlightHoverEffectStyle(color: .white, strength: 0),
            groupID: hoverGroupId
        )))
        var accessibility = AccessibilityComponent()
        accessibility.isAccessibilityElement = true
        accessibility.label = LocalizedStringResource("Map pin \(pin.name)", bundle: .module)
        accessibility.value = Self.accessibilityValue(for: pin)
        accessibility.systemActions = .activate
        accessibility.customActions = [LocalizedStringResource("Show Pin Photo", bundle: .module)]
        pinEntity.components.set(accessibility)
        entity = pinEntity
    }

    /// Matches the 2D map's `pin.size.size × pinScale` sizing, projected from
    /// image points into table meters via `pointsToMeters` (see
    /// `MapTableProjection.metersPerPoint`) so a token covers the same
    /// fraction of the table that its pin covers of the map image.
    static func radius(for size: MapPinModel.MapPinSize, pointsToMeters: Float) -> Float {
        Float(size.size.width) * pointsToMeters / 2
    }

    /// A ring slightly wider than the base and lower than its top, so only a rim around the base
    /// can show. Open in the middle, so it does not fill the open token under a standee. Its material is fully transparent; the highlight hover effect, drawn with
    /// `.full` opacity, paints it opaque white while the pin's hover group is active.
    private static func makeHoverOutline(radius: Float, groupId: HoverEffectComponent.GroupID) -> ModelEntity {
        var material = makeMaterial()
        material.color = .init(tint: .white)
        material.blending = .transparent(opacity: .init(scale: 0))
        let outline = ModelEntity(mesh: hoverOutlineMesh(radius: radius), materials: [material])
        outline.name = "PinHoverOutline"
        outline.components.set(HoverEffectComponent(.highlight(
            HoverEffectComponent.HighlightHoverEffectStyle(color: .white, strength: 1, opacityFunction: .full),
            groupID: groupId
        )))
        return outline
    }

    private static func hoverOutlineMesh(radius: Float) -> MeshResource {
        // The hole is a little narrower than the base, so no gap shows between the two.
        PinTubeMesh.make(
            height: GameMetrics.Pin.hoverOutlineHeight,
            outerRadius: radius * GameMetrics.Pin.hoverOutlineRadiusPerRadius,
            innerRadius: radius * 0.98
        )
    }

    /// Narrower than `baseModel`'s own radius (1.0×) so the base's identity
    /// color remains visible as the pin's outer rim, with this ring forming
    /// a middle band between it and `photoPlane` (0.9×) — an even ~5%-wide
    /// step on each side.
    private static let ringRadiusMultiplier: Float = 0.95
    /// Stacked in the gap between `baseModel`'s top face (local Y +0.0025)
    /// and `photoPlane` (local Y +0.004), clear of both by a real margin on
    /// each side rather than touching either exactly: two opaque RealityKit
    /// meshes sharing an exact Y (or, before this ring was narrowed, an
    /// exact radius) boundary z-fight — flicker between each other every
    /// frame — which previously showed as the base's own `pin.color`
    /// (defaults red) shimmering through the ring's actual color. Also clear
    /// of the table surface itself (only `GameMetrics.mapSurfaceClearance`,
    /// 0.5mm, above the solid table mesh) — anything centered at or below
    /// that renders entirely *inside* the opaque table and is never visible
    /// no matter its color.
    private static let ringHeight: Float = 0.001
    private static let ringPositionY: Float = 0.0033

    /// Applies pin state without recreating the entity. `baseModel` (the
    /// outer rim) is health-colored (gray/green/orange/red, see
    /// `MapPinModel.healthBorderColor(for:)`) rather than the pin's own
    /// `pin.color` identity — a pin with no linked hit-points entry reads as
    /// neutral gray, same as the 2D map. The middle ring mirrors the 2D
    /// map's highlight rule on top of that: an active battle attacker
    /// overrides it blue, a highlighted (but non-attacking) pin overrides it
    /// red, otherwise it shows the same health color as the base — so the
    /// two rings only diverge while a pin is actually highlighted/attacking.
    /// Both go black when dead, matching the base's death-mark bars.
    func update(
        pin: MapPinModel,
        position: SIMD3<Float>,
        hiddenForMaster: Bool,
        activeAttackerPinId: UUID? = nil,
        healthPercent: Double? = nil,
        pointsToMeters: Float,
        isParty: Bool = false
    ) {
        entity.position = position
        if isParty {
            showPartyNeedle(pin: pin, pointsToMeters: pointsToMeters)
            return
        }
        if self.isParty { removePartyNeedle() }
        let heightScale = pin.heightScale.map { Float($0) }
        if pin.size != currentSize || pointsToMeters != currentPointsToMeters {
            currentSize = pin.size
            currentPointsToMeters = pointsToMeters
            currentHeightScale = heightScale
            applySize(pin.size, pointsToMeters: pointsToMeters)
        } else if heightScale != currentHeightScale {
            currentHeightScale = heightScale
            applyStandeeLayout()
            applyStandeePose()
            refreshCollision()
        }
        let healthColor = MapPinModel.healthBorderColor(for: healthPercent)
        let isActiveAttacker = pin.id == activeAttackerPinId
        let visual = AppliedVisual(
            isDead: pin.isDead,
            isHighlighted: pin.isHighlighted,
            isActiveAttacker: isActiveAttacker,
            hiddenForMaster: hiddenForMaster,
            healthColor: healthColor,
            name: pin.name,
            isShown: pin.isShown,
            color: pin.color,
            hasStandee: standeeAspect != nil
        )
        guard visual != appliedVisual else { return }
        appliedVisual = visual

        var baseMaterial = Self.makeMaterial()
        baseMaterial.color = .init(tint: pin.isDead ? .black : GameTablePlatformColor(healthColor))
        baseModel.model?.materials = [baseMaterial]

        let ringColor: Color = if isActiveAttacker {
            .blue
        } else if pin.isHighlighted {
            .red
        } else if pin.isDead {
            .black
        } else {
            healthColor
        }
        var highlightMaterial = Self.makeMaterial()
        highlightMaterial.color = .init(tint: GameTablePlatformColor(ringColor))
        highlightModel.model?.materials = [highlightMaterial]
        isHiddenForMaster = hiddenForMaster
        if isStandeeFallen != pin.isDead {
            isStandeeFallen = pin.isDead
            applyStandeePose()
        }
        applyFace()
        highlightModel.isEnabled = true
        deathMarkModels.forEach { $0.isEnabled = pin.isDead }
        // A hidden pin stays fully opaque: its flat photo instead of the standee marks it.
        updateAccessibility(for: pin)
    }

    /// Puts the pin's photo (thumbnail) onto the token face.
    /// - Returns: whether the texture was made; a failed one leaves the face as it was, so the
    ///   caller does not record the photo as loaded. See CODE_AUDIT_23 §5.24.
    @discardableResult
    func setPhotoTexture(_ image: AKImage) -> Bool {
        guard let cgImage = GameTableImage.cgImage(from: image),
              let texture = try? TextureResource(image: cgImage, options: .init(semantic: .color)) else { return false }
        var material = Self.makeMaterial()
        material.color = .init(texture: .init(texture))
        photoMaterial = material
        // A new photo: the standee of the previous one must not stay until its own cutout is made.
        standeeAspect = nil
        applyFace()
        return true
    }

    /// Stands the photo's subject (`cutout`, with a transparent background) upright on the base,
    /// like an acrylic miniature. The disc below disappears, so the figure stands on the open
    /// base and ring with the map showing through. A hidden pin keeps the flat photo.
    /// - Returns: whether the texture was made; on failure the token stays as it was.
    @discardableResult
    func setStandee(_ cutout: CGImage) -> Bool {
        guard cutout.width > 0, cutout.height > 0,
              let texture = try? TextureResource(image: cutout, options: .init(semantic: .color)) else { return false }
        var material = Self.makeMaterial()
        material.color = .init(texture: .init(texture))
        // Blended by the cutout's own alpha, not alpha-clipped: on iOS and visionOS an
        // `opacityThreshold` puts the material back with the opaque scenery. It writes no depth,
        // so the clear pixels around the figure hide nothing that is drawn later.
        material.writesDepth = false
        standeeFront.model?.materials = [material]
        standeeAspect = Float(cutout.width) / Float(cutout.height)
        applyStandeeLayout()
        applyStandeePose()
        applyFace()
        return true
    }

    /// Back to the pin's color after its photo was removed.
    func clearPhotoTexture(for pin: MapPinModel) {
        photoMaterial = nil
        standeeAspect = nil
        loadedPhotoId = nil
        var material = Self.makeMaterial()
        material.color = .init(tint: GameTablePlatformColor(pin.color))
        photoPlane.model?.materials = [material]
        applyFace()
    }

    /// Shows the standee on the open token, or the flat face: the photo, or without one the
    /// pin's own colour, which can be edited after the token was created (CODE_AUDIT_26 §5.81).
    /// A hidden pin always shows the flat face, so the game master tells it apart at a glance;
    /// without a photo its colour is half transparent over the open token, showing the map.
    private func applyFace() {
        // A photo that arrives late must not show under the needle.
        guard !isParty else {
            standeeRoot.isEnabled = false
            photoPlane.isEnabled = false
            refreshCollision()
            return
        }
        let standing = showsStandee
        let translucentColor = !standing && photoMaterial == nil && isHiddenForMaster
        standeeRoot.isEnabled = standing
        photoPlane.isEnabled = !standing
        if !standing {
            if let photoMaterial {
                photoPlane.model?.materials = [photoMaterial]
            } else if let color = appliedVisual?.color {
                var faceMaterial = Self.makeMaterial()
                faceMaterial.color = .init(tint: GameTablePlatformColor(color))
                if translucentColor {
                    faceMaterial.blending = .transparent(opacity: .init(scale: Self.hiddenColorOpacity))
                }
                photoPlane.model?.materials = [faceMaterial]
            }
        }
        let open = standing || translucentColor
        if isTokenOpen != open {
            isTokenOpen = open
            applyTokenMeshes()
        }
        refreshCollision()
    }

    /// The opacity of a hidden pin's colour face when it has no photo.
    static let hiddenColorOpacity: Float = 0.5

    /// The base and the ring, open in the middle (the photo disc's radius) under a standee or a
    /// half-transparent colour face.
    private func applyTokenMeshes() {
        let radius = Self.radius(for: currentSize, pointsToMeters: currentPointsToMeters)
        let hole: Float? = isTokenOpen ? diameter / 2 : nil
        baseModel.model?.mesh = PinTubeMesh.make(height: GameMetrics.Pin.baseHeight, outerRadius: radius, innerRadius: hole)
        highlightModel.model?.mesh = PinTubeMesh.make(
            height: Self.ringHeight,
            outerRadius: radius * Self.ringRadiusMultiplier,
            innerRadius: hole
        )
    }

    /// The height of the pawn's top above its origin: the head of an upright standee, otherwise
    /// the death-mark bars on the flat token. Popovers over the pin start above it.
    var topHeight: Float {
        if isParty { return diameter * PartyNeedle.height }
        if let aspect = standeeAspect, showsStandee, !isStandeeFallen {
            return PinStandeeLayout.bottomY + PinStandeeLayout(aspect: aspect, diameter: diameter, heightScale: currentHeightScale).height
        }
        return GameMetrics.Pin.deathBarY + GameMetrics.Pin.deathBarHeight / 2
    }

    private var diameter: Float {
        Self.radius(for: currentSize, pointsToMeters: currentPointsToMeters) * GameMetrics.Pin.diameterPerRadius
    }

    /// Sizes the two faces to the cutout's aspect inside the token's limits.
    private func applyStandeeLayout() {
        guard let aspect = standeeAspect else { return }
        let layout = PinStandeeLayout(aspect: aspect, diameter: diameter, heightScale: currentHeightScale)
        standeeFront.model?.mesh = .generatePlane(width: layout.width, height: layout.height)
        standeeFront.position = SIMD3(0, layout.height / 2, 0)
    }

    /// Upright on the base and turned toward the camera, or lying down on it, face up and no
    /// longer billboarded, while the pin is dead.
    private func applyStandeePose() {
        guard let aspect = standeeAspect else { return }
        var billboard = standeeRoot.components[BillboardComponent.self] ?? BillboardComponent()
        if isStandeeFallen {
            let layout = PinStandeeLayout(aspect: aspect, diameter: diameter, heightScale: currentHeightScale)
            billboard.blendFactor = 0
            standeeRoot.orientation = simd_quatf(angle: -.pi / 2, axis: SIMD3<Float>(1, 0, 0))
            standeeRoot.position = SIMD3(0, PinStandeeLayout.fallenY, layout.fallenRootZ)
        } else {
            billboard.blendFactor = 1
            standeeRoot.orientation = simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0))
            standeeRoot.position = SIMD3(0, PinStandeeLayout.bottomY, 0)
        }
        standeeRoot.components.set(billboard)
    }

    /// The hit-test box: covers the upright figure, or the flat token otherwise (also when the
    /// figure lies down or the pin's action menu is open).
    private func refreshCollision() {
        let diameter = diameter
        let shape: ShapeResource
        if isParty {
            let height = diameter * PartyNeedle.height
            shape = .generateBox(width: diameter, height: height, depth: diameter).offsetBy(translation: SIMD3(0, height / 2, 0))
        } else if let aspect = standeeAspect, showsStandee, !isStandeeFallen, !isMenuOpen {
            let layout = PinStandeeLayout(aspect: aspect, diameter: diameter, heightScale: currentHeightScale)
            let size = layout.collisionSize(diameter: diameter)
            shape = .generateBox(size: size).offsetBy(translation: SIMD3(0, layout.collisionCenterY(), 0))
        } else {
            shape = .generateBox(width: diameter, height: PinStandeeLayout.flatCollisionHeight, depth: diameter)
        }
        entity.components.set(CollisionComponent(shapes: [shape]))
    }

    /// The needle's measures in head diameters.
    private enum PartyNeedle {
        static let headRadius: Float = 0.45
        static let stickRadius: Float = 0.05
        static let stickLength: Float = 1.2
        static let height = stickLength + 2 * headRadius
    }

    /// Replaces the token by the party's needle, its tip on the spot the party stands on.
    private func showPartyNeedle(pin: MapPinModel, pointsToMeters: Float) {
        let needle = partyNeedle ?? Self.makePartyNeedle(sortGroup: sortGroup)
        if partyNeedle == nil {
            partyNeedle = needle
            entity.addChild(needle)
        }
        let changed = !isParty || pointsToMeters != currentPointsToMeters
        isParty = true
        currentPointsToMeters = pointsToMeters
        currentSize = .normal
        needle.scale = SIMD3<Float>(repeating: diameter)
        guard changed else { return }
        needle.isEnabled = true
        baseModel.isEnabled = false
        highlightModel.isEnabled = false
        deathMarkModels.forEach { $0.isEnabled = false }
        hoverOutline.model?.mesh = Self.hoverOutlineMesh(radius: Self.radius(for: .normal, pointsToMeters: pointsToMeters))
        applyFace()
        if var accessibility = entity.components[AccessibilityComponent.self] {
            accessibility.label = LocalizedStringResource("Party Pin", bundle: .module)
            accessibility.value = nil
            accessibility.customActions = []
            entity.components.set(accessibility)
        }
    }

    /// Back to the token, which the following `update` draws anew.
    private func removePartyNeedle() {
        isParty = false
        partyNeedle?.isEnabled = false
        baseModel.isEnabled = true
        appliedVisual = nil
        applySize(currentSize, pointsToMeters: currentPointsToMeters)
        if var accessibility = entity.components[AccessibilityComponent.self] {
            accessibility.customActions = [LocalizedStringResource("Show Pin Photo", bundle: .module)]
            entity.components.set(accessibility)
        }
    }

    private static func makePartyNeedle(sortGroup: ModelSortGroup) -> Entity {
        var stickMaterial = makeMaterial()
        stickMaterial.color = .init(tint: .systemGray)
        let stick = ModelEntity(
            mesh: .generateCylinder(height: PartyNeedle.stickLength, radius: PartyNeedle.stickRadius),
            materials: [stickMaterial]
        )
        stick.position.y = PartyNeedle.stickLength / 2
        var headMaterial = makeMaterial()
        headMaterial.color = .init(tint: .systemRed)
        let head = ModelEntity(mesh: .generateSphere(radius: PartyNeedle.headRadius), materials: [headMaterial])
        head.position.y = PartyNeedle.stickLength + PartyNeedle.headRadius
        setLayer(.needleStick, of: stick, in: sortGroup)
        setLayer(.needleHead, of: head, in: sortGroup)
        let needle = Entity()
        needle.name = "PinPartyNeedle"
        needle.addChild(stick)
        needle.addChild(head)
        return needle
    }

    private func applySize(_ size: MapPinModel.MapPinSize, pointsToMeters: Float) {
        let radius = Self.radius(for: size, pointsToMeters: pointsToMeters)
        let diameter = radius * GameMetrics.Pin.diameterPerRadius
        applyTokenMeshes()
        hoverOutline.model?.mesh = Self.hoverOutlineMesh(radius: radius)
        photoPlane.model?.mesh = .generatePlane(width: diameter, depth: diameter, cornerRadius: diameter / 2)
        let deathBarLength = diameter * GameMetrics.Pin.deathBarLengthRatio
        let deathBarThickness = max(diameter * GameMetrics.Pin.deathBarThicknessRatio, GameMetrics.Pin.deathBarMinimumThickness)
        deathMarkModels.forEach {
            $0.model?.mesh = .generateBox(width: deathBarLength, height: GameMetrics.Pin.deathBarHeight, depth: deathBarThickness)
        }
        applyStandeeLayout()
        applyStandeePose()
        refreshCollision()
    }

    private func updateAccessibility(for pin: MapPinModel) {
        guard var accessibility = entity.components[AccessibilityComponent.self] else { return }
        accessibility.label = LocalizedStringResource("Map pin \(pin.name)", bundle: .module)
        accessibility.value = Self.accessibilityValue(for: pin)
        entity.components.set(accessibility)
    }

    private static func accessibilityValue(for pin: MapPinModel) -> LocalizedStringResource {
        switch (pin.isShown, pin.isDead, pin.isHighlighted) {
        case (true, false, false): LocalizedStringResource("Visible, Alive, Not Highlighted", bundle: .module)
        case (true, false, true): LocalizedStringResource("Visible, Alive, Highlighted", bundle: .module)
        case (true, true, false): LocalizedStringResource("Visible, Dead, Not Highlighted", bundle: .module)
        case (true, true, true): LocalizedStringResource("Visible, Dead, Highlighted", bundle: .module)
        case (false, false, false): LocalizedStringResource("Hidden, Alive, Not Highlighted", bundle: .module)
        case (false, false, true): LocalizedStringResource("Hidden, Alive, Highlighted", bundle: .module)
        case (false, true, false): LocalizedStringResource("Hidden, Dead, Not Highlighted", bundle: .module)
        case (false, true, true): LocalizedStringResource("Hidden, Dead, Highlighted", bundle: .module)
        }
    }
}

#endif
