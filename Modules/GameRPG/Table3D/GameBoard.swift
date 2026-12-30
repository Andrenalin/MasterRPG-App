// @copyright André Trettin

#if os(iOS) || os(macOS) || os(visionOS)
import AVFoundation
import CoreGraphics
import CoreRPG
import Foundation
import MapRPG
import RealityKit
import SwiftUI
import os.log

/// The map surface shared by every platform's table: a thin image plane resting on the tabletop.
/// It deliberately isn't TabletopKit equipment — TabletopKit rests equipment against its centered
/// table shape, while this scene's generated table uses its bottom as y = 0 — so pins, rooms and
/// the board all live in one bottom-origin coordinate space.
@MainActor
final class Board {
    let entity: Entity

    private let imagePlane: ModelEntity
    /// Animated maps: the video, a child of `imagePlane` so it follows the plane's quarter turn.
    /// It is sized to the video and turned by the photo's degrees like the photo in the texture.
    /// Disabled while the map shows a still photo.
    private let videoPlane: ModelEntity
    /// Animated maps: the fog and room overlay above the video, a child of `imagePlane` so it
    /// turns and resizes with it. Disabled while the map shows a still photo.
    private let overlayPlane: ModelEntity
    private var videoPlayer: MapAnimatedVideoPlayer?
    /// Whether an animated map is heard: not from the editor's 3D view, which is silent like the editor, and not from the
    /// external display's table, which would play a second copy.
    var playsVideoSound = true {
        didSet { videoPlayer?.player.isMuted = !playsVideoSound }
    }
    /// The material of `videoPlayer`, kept across renders: every fog or room change renders the
    /// board again, and a new `VideoMaterial` per render opened a new video receiver each time
    /// (a burst of "Failed to sample image from video receiver" while the old one went away).
    private var videoMaterial: VideoMaterial?
    /// The walls, doors and windows standing on the board, a child of `imagePlane` so they turn and scale with it.
    private let structureRoot: Entity
    private var structureLayout: StructureLayout?
    /// The entities standing on the board that the next render can keep.
    private var structureEntities: [StructureKey: [ModelEntity]] = [:]
    /// The trees, rocks and houses of a landscape map, a child of `imagePlane` like the structures.
    private let sceneryRoot: Entity
    /// The walls, doors and windows that the cutaway can lower, with what the decision needs of each.
    private var cutawayEntries: [(entity: ModelEntity, piece: TableCutaway.Piece)] = []
    /// The pieces of `cutawayEntries`, kept so that a frame builds no array of them.
    private var cutawayPieces: [TableCutaway.Piece] = []
    /// The camera of the last cutaway, in the space of the structures; a new set of structures is cut for it at once.
    private var cutawayCamera: SIMD3<Float>?
    private var loweredIds: Set<UUID> = []
    private var structureTextures: [StructureTextureKey: TextureResource] = [:]

    init() {
        let boardEntity = Entity()
        boardEntity.name = "MapSurface"

        var mapMaterial = UnlitMaterial()
        mapMaterial.color = .init(tint: .white)
        let plane = ModelEntity(
            mesh: .generatePlane(width: MapTableProjection.maxPlaneWidth, depth: MapTableProjection.maxPlaneDepth),
            materials: [mapMaterial]
        )
        plane.name = "MapImagePlane"
        plane.position.y = GameMetrics.tableThickness + GameMetrics.mapSurfaceClearance
        plane.isEnabled = false
        // Hit-testable so the board-drag gesture can target the map surface separately from pins
        // and room fog. The collision shape sits well *below* the plane's own Y so a touch over a
        // room's fog always hits the closer room volume first; coincident volumes made the board
        // randomly win room long-press/double-tap.
        plane.components.set(BoardSurfaceComponent())
        plane.components.set(InputTargetComponent())
        plane.components.set(Self.hitTestCollision(width: MapTableProjection.maxPlaneWidth, depth: MapTableProjection.maxPlaneDepth))
        boardEntity.addChild(plane)
        imagePlane = plane

        let video = ModelEntity(
            mesh: .generatePlane(width: MapTableProjection.maxPlaneWidth, depth: MapTableProjection.maxPlaneDepth),
            materials: [UnlitMaterial()]
        )
        video.name = "MapVideoPlane"
        video.position.y = Self.videoLift
        video.isEnabled = false
        plane.addChild(video)
        videoPlane = video

        let overlay = ModelEntity(
            mesh: .generatePlane(width: MapTableProjection.maxPlaneWidth, depth: MapTableProjection.maxPlaneDepth),
            materials: [UnlitMaterial()]
        )
        overlay.name = "MapOverlayPlane"
        overlay.position.y = Self.overlayLift
        overlay.isEnabled = false
        plane.addChild(overlay)
        overlayPlane = overlay

        let structures = Entity()
        structures.name = "MapStructures"
        plane.addChild(structures)
        structureRoot = structures
        let scenery = Entity()
        scenery.name = "MapScenery"
        plane.addChild(scenery)
        sceneryRoot = scenery
        entity = boardEntity
    }

    private static let hitTestBoxHeight: Float = 0.002
    /// How far the video floats above the backdrop plane and the overlay above the video; both
    /// stay under a pin token's own lift.
    private static let videoLift: Float = 0.0001
    private static let overlayLift: Float = 0.0002

    private static func hitTestCollision(width: Float, depth: Float) -> CollisionComponent {
        CollisionComponent(shapes: [
            ShapeResource
                .generateBox(width: width, height: hitTestBoxHeight, depth: depth)
                .offsetBy(translation: SIMD3<Float>(0, GameMetrics.boardHitTestYOffset, 0))
        ])
    }

    /// Renders the map photo with its fog-of-war and applies it to the board. For an animated map
    /// `image` is the video's poster frame and `video` plays on the board instead of the photo;
    /// the rendered texture then holds only the fog, the rooms and the focus border.
    ///
    /// The Core Graphics composite runs off the main actor; only the mesh/texture application
    /// happens here. Returns `true` when the board now shows this render, `false` when the request
    /// was cancelled, superseded (`shouldApply`) or nothing could be rendered — callers must not record the render as applied
    /// in that case. A failed render hides the plane rather than falling back to the raw photo,
    /// which would show hidden rooms to players.
    @discardableResult
    func updateMap(
        image: AKImage,
        video: PhotoVideoSource? = nil,
        degrees: Double,
        mapModel: MapModel,
        isGameMaster: Bool,
        viewers: Set<UUID>? = nil,
        structures: [BoardStructure] = [],
        floorTextures: [UUID: CGImage] = [:],
        shouldApply: @MainActor () -> Bool = { true }
    ) async -> Bool {
        guard var input = BoardTextureInput(
            image: image,
            degrees: degrees,
            mapModel: mapModel,
            isGameMaster: isGameMaster,
            viewers: viewers,
            floorTextures: floorTextures
        ) else {
            Logger.gameTable.error("Failed to snapshot the current photo for the board texture")
            clearMap()
            return false
        }

        Logger.gameTable.debug("Board texture input: photo \(input.image.width, privacy: .public)x\(input.image.height, privacy: .public) px, size \(input.sourceSize.width, privacy: .public)x\(input.sourceSize.height, privacy: .public), degrees \(input.degrees, privacy: .public), canvas \(input.coordinateSize.width, privacy: .public)x\(input.coordinateSize.height, privacy: .public)")
        input.omitsPhoto = video != nil
        // A landscape map raises its picture to its relief. Read with the texture's input, so that the fog painted on a
        // hidden cell and the flat ground under it belong together. A video has no relief.
        let ground = video == nil
            ? TableTerrain(mapModel: mapModel, canvas: input.coordinateSize, isGameMaster: isGameMaster, viewers: viewers)
            : nil
        let compositeImage = await BoardTextureRenderer.render(input)
        guard !Task.isCancelled, shouldApply() else { return false }
        guard let compositeImage else {
            Logger.gameTable.error("Failed to composite the board texture")
            clearMap()
            return false
        }

        var material = UnlitMaterial()
        do {
            let texture = try await TextureResource(image: compositeImage, options: .init(semantic: .color, mipmapsMode: .allocateAndGenerateAll))
            material.color = .init(texture: .init(texture))
        } catch {
            Logger.gameTable.error(
                "Failed to create the board texture: \(error.logIdentifier, privacy: .public) \(error.localizedDescription, privacy: .private)"
            )
            material.color = .init(tint: .gray)
        }
        // The texture upload suspended too: apply only if nothing newer started meanwhile.
        guard !Task.isCancelled, shouldApply() else { return false }

        let plane = MapTableProjection(
            imageSize: input.coordinateSize,
            planeAspectRatio: input.displaySize.width / input.displaySize.height
        )
        let relief: Relief? = if let ground {
            await relief(of: ground, plane: plane, material: material, textures: floorTextures)
        } else {
            nil
        }
        guard !Task.isCancelled, shouldApply() else { return false }
        for child in sceneryRoot.children.map({ $0 }) {
            child.removeFromParent()
        }
        if let scenery = relief?.scenery {
            sceneryRoot.addChild(scenery)
        }
        // The plane is built in the map image's own shape and turned with the map; its hit-test
        // box is a child component, so it turns along.
        imagePlane.model?.mesh = relief?.mesh ?? .generatePlane(width: plane.imagePlaneWidth, depth: plane.imagePlaneDepth)
        imagePlane.components.set(Self.hitTestCollision(width: plane.imagePlaneWidth, depth: plane.imagePlaneDepth))
        imagePlane.orientation = plane.isQuarterTurned
            ? simd_quatf(angle: -.pi / 2, axis: SIMD3<Float>(0, 1, 0))
            : simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0))
        if let video {
            applyVideo(video, overlay: material, plane: plane, posterSize: input.sourceSize, degrees: input.degrees)
        } else {
            videoPlane.isEnabled = false
            overlayPlane.isEnabled = false
            videoPlayer?.pause()
            imagePlane.model?.materials = relief?.materials ?? [material]
        }
        imagePlane.isEnabled = true

        // The tops of the structures show the same picture the board does; over a video they stay dark.
        var topMaterial = material
        if video != nil {
            topMaterial = UnlitMaterial()
            topMaterial.color = .init(tint: .init(white: 0.1, alpha: 1))
        }
        structureLayout = StructureLayout(plane: plane, canvas: input.coordinateSize, topMaterial: topMaterial, ground: ground)
        // The board shows this render already; a cancelled structure pass leaves the old structures for the render that
        // replaced this one to change, and must not be recorded as shown.
        return await applyStructures(structures, shouldApply: shouldApply)
    }

    // MARK: - Relief

    /// The raised picture of a landscape map and what stands on it, ready to be put on the board.
    private struct Relief {
        let mesh: MeshResource
        let materials: [any RealityKit.Material]
        let scenery: ModelEntity?
    }

    @concurrent
    nonisolated private static func geometry(
        of ground: TableTerrain, board: TableStructureMesh.BoardCoordinates, metersPerPoint: Float
    ) async -> (ground: TableTerrainMesh, scenery: TableTerrainSceneryMesh) {
        (
            TableTerrainMesh.make(terrain: ground, board: board, metersPerPoint: metersPerPoint),
            TableTerrainSceneryMesh.make(terrain: ground, size: SIMD2(board.width, board.depth), metersPerPoint: metersPerPoint)
        )
    }

    /// `nil` when no mesh could be made; the board then stays flat.
    private func relief(
        of ground: TableTerrain, plane: MapTableProjection, material: UnlitMaterial, textures: [UUID: CGImage]
    ) async -> Relief? {
        let board = TableStructureMesh.BoardCoordinates(width: plane.imagePlaneWidth, depth: plane.imagePlaneDepth, topV: Self.planeTopV)
        let geometry = await Self.geometry(of: ground, board: board, metersPerPoint: plane.metersPerPoint)
        guard !geometry.ground.ground.isEmpty else { return nil }
        var top = material
        top.faceCulling = .none
        var descriptors = [Self.descriptor(of: geometry.ground.ground, name: "Terrain", materialIndex: 0)]
        var materials: [any RealityKit.Material] = [top]
        if !geometry.ground.cliffs.isEmpty {
            // The sides show the picture's own colours along the edge, in shadow.
            var side = top
            side.color = .init(tint: .init(white: 0.55, alpha: 1), texture: material.color.texture)
            descriptors.append(Self.descriptor(of: geometry.ground.cliffs, name: "TerrainCliffs", materialIndex: 1))
            materials.append(side)
        }
        guard let mesh = try? MeshResource.generate(from: descriptors) else { return nil }
        var resources: [UUID: TextureResource] = [:]
        for textureId in Set(geometry.scenery.textured.keys.map(\.textureId)) {
            guard let image = textures[textureId] else { continue }
            resources[textureId] = await textureResource(id: textureId, image: image)
        }
        return Relief(
            mesh: mesh, materials: materials,
            scenery: Self.sceneryEntity(geometry.scenery, wash: ground.terrain.sceneryWash, textures: resources)
        )
    }

    /// The textures repeat over a face however long it is.
    private static var repeatingSampler: MaterialParameters.Texture.Sampler {
        let descriptor = MTLSamplerDescriptor()
        descriptor.sAddressMode = .repeat
        descriptor.tAddressMode = .repeat
        descriptor.minFilter = .linear
        descriptor.magFilter = .linear
        descriptor.mipFilter = .linear
        descriptor.maxAnisotropy = 8
        return MaterialParameters.Texture.Sampler(descriptor)
    }

    private static func sceneryEntity(
        _ scenery: TableTerrainSceneryMesh, wash: Double, textures: [UUID: TextureResource]
    ) -> ModelEntity? {
        let paper = SIMD3<Float>(0.9, 0.84, 0.68)
        let amount = Float(min(max(wash, 0), 1))
        var descriptors: [MeshDescriptor] = []
        var materials: [any RealityKit.Material] = []
        for (color, part) in scenery.parts.sorted(by: { $0.key < $1.key }) where !part.isEmpty {
            let dim: Float = color.isRemembered ? Float(TableStructureLight.rememberedBrightness) : 1
            let value = (color.components + (paper - color.components) * amount) * dim
            var material = UnlitMaterial()
            material.color = .init(tint: .init(red: CGFloat(value.x), green: CGFloat(value.y), blue: CGFloat(value.z), alpha: 1))
            material.faceCulling = .none
            descriptors.append(descriptor(of: part, name: "Scenery-\(materials.count)-\(color.rgb)", materialIndex: UInt32(materials.count)))
            materials.append(material)
        }
        let sampler = repeatingSampler
        func order(_ surface: TableTerrainSceneryMesh.Surface) -> (String, Int, Int) {
            (surface.textureId.uuidString, surface.isShaded ? 1 : 0, surface.isRemembered ? 1 : 0)
        }
        let surfaces = scenery.textured.sorted { order($0.key) < order($1.key) }
        for (surface, part) in surfaces where !part.isEmpty {
            // Without its picture a face stays grey rather than missing.
            var material = UnlitMaterial()
            let dim: Float = surface.isRemembered ? Float(TableStructureLight.rememberedBrightness) : 1
            let light: Float = (surface.isShaded ? 0.72 : 1) * dim
            let tint = SIMD3<Float>(repeating: light) * (SIMD3<Float>(repeating: 1) + (paper - 1) * amount)
            let color = AKColor(red: CGFloat(tint.x), green: CGFloat(tint.y), blue: CGFloat(tint.z), alpha: 1)
            if let resource = textures[surface.textureId] {
                material.color = .init(tint: color, texture: .init(resource, sampler: sampler))
            } else {
                material.color = .init(tint: .init(white: CGFloat(light) * 0.7, alpha: 1))
            }
            material.faceCulling = .none
            descriptors.append(descriptor(of: part, name: "Scenery-texture-\(materials.count)", materialIndex: UInt32(materials.count)))
            materials.append(material)
        }
        guard !descriptors.isEmpty, let mesh = try? MeshResource.generate(from: descriptors) else { return nil }
        let entity = ModelEntity(mesh: mesh, materials: materials)
        entity.name = "Scenery"
        return entity
    }

    // MARK: - Walls, doors and windows

    /// What the structures are placed with: the plane they stand on, the map's canvas their outlines are in, and the board's
    /// material for their tops. Set by the last map render.
    private struct StructureLayout {
        let plane: MapTableProjection
        let canvas: CGSize
        let topMaterial: UnlitMaterial
        /// The relief of a landscape map, which a structure stands on.
        let ground: TableTerrain?
    }

    /// What the mesh of a structure and the pictures on its faces are built from.
    private struct StructureKey: Hashable {
        let coordinates: [CGPoint]
        let height: Double
        let base: Double
        let textureId: UUID?
        let texture: CGImage?
        let colorSource: CGPoint?
        let faceTextureHeight: Double?
        let faceTextureSide: Double?
        let isGlass: Bool
        let plane: SIMD3<Float>
        let canvas: CGSize

        /// `nil` for a structure that is built anew every time: the light on it or the ground under it may have changed.
        init?(_ structure: BoardStructure, layout: StructureLayout) {
            guard structure.light == nil, layout.ground == nil else { return nil }
            coordinates = structure.coordinates
            height = structure.height
            base = structure.base
            textureId = structure.textureId
            texture = structure.texture
            colorSource = structure.colorSource
            faceTextureHeight = structure.faceTextureHeight
            faceTextureSide = structure.faceTextureSide
            isGlass = structure.isGlass
            plane = SIMD3(layout.plane.imagePlaneWidth, layout.plane.imagePlaneDepth, layout.plane.metersPerPoint)
            canvas = layout.canvas
        }
    }

    /// Whether a plane's texture has the picture's top row at vertical coordinate 0 (otherwise at 1) on the far edge. Read from
    /// RealityKit's own plane, which `TableStructureMeshTests` checks.
    static let planeTopV: Float = 1

    /// Stands the walls, doors and windows on the board, replacing the ones there. The board's last render has to be applied
    /// (`updateMap`); until then there is nothing to stand them on. `false` when the pass was cancelled or superseded and
    /// the old ones stay.
    private func applyStructures(_ structures: [BoardStructure], shouldApply: @MainActor () -> Bool) async -> Bool {
        guard let layout = structureLayout else { return true }
        var built: [ModelEntity] = []
        var cutaway: [(entity: ModelEntity, piece: TableCutaway.Piece)] = []
        // A room revealed or focused changes the board's picture, not the walls: their meshes are kept.
        var reusable = structureEntities
        var kept: [StructureKey: [ModelEntity]] = [:]
        var reused: [(entity: ModelEntity, structure: BoardStructure)] = []
        for structure in structures {
            let key = StructureKey(structure, layout: layout)
            let entity: ModelEntity
            if let key, let old = reusable[key]?.popLast() {
                entity = old
                reused.append((old, structure))
            } else {
                guard let new = await structureEntity(for: structure, layout: layout) else { continue }
                entity = new
            }
            if let key { kept[key, default: []].append(entity) }
            built.append(entity)
            if structure.isCutaway, let piece = TableCutaway.piece(id: structure.id, ring: Self.ring(of: structure, layout: layout)) {
                cutaway.append((entity, piece))
            }
        }
        guard !Task.isCancelled, shouldApply() else { return false }
        for child in structureRoot.children.map({ $0 }) {
            child.removeFromParent()
        }
        for (entity, structure) in reused {
            // Standing again, with the board's new picture on top.
            entity.scale.y = 1
            if !(structure.isGlass && structure.texture == nil), var model = entity.model, !model.materials.isEmpty {
                var top = layout.topMaterial
                top.faceCulling = .none
                model.materials[0] = top
                entity.model = model
            }
        }
        for entity in built {
            structureRoot.addChild(entity)
        }
        structureEntities = kept
        cutawayEntries = cutaway
        cutawayPieces = cutaway.map(\.piece)
        loweredIds = []
        lowerWalls()
        return true
    }

    /// The outline of a structure in the space of the structures: the image plane's own, which the plane's quarter turn carries along.
    private static func ring(of structure: BoardStructure, layout: StructureLayout) -> [SIMD2<Float>] {
        structure.coordinates.map { point in
            SIMD2<Float>(
                Float(point.x / layout.canvas.width - 0.5) * layout.plane.imagePlaneWidth,
                Float(point.y / layout.canvas.height - 0.5) * layout.plane.imagePlaneDepth
            )
        }
    }

    /// The space the structures stand in, for the camera's position to be put into.
    var structureSpace: Entity { structureRoot }

    /// Lowers the walls on the near side of the building that face the camera, and stands the others up again. `camera` is its
    /// position in `structureSpace`; `nil` stands every wall up. Cheap enough to call on every frame: a camera that has not
    /// moved changes nothing.
    func updateCutaway(cameraInStructureSpace camera: SIMD3<Float>?) {
        guard camera != cutawayCamera else { return }
        cutawayCamera = camera
        lowerWalls()
    }

    private func lowerWalls() {
        let lowered = cutawayCamera.map { TableCutaway.lowered(cutawayPieces, camera: SIMD2($0.x, $0.z)) } ?? []
        guard lowered != loweredIds else { return }
        loweredIds = lowered
        for (entity, piece) in cutawayEntries {
            entity.scale.y = lowered.contains(piece.id) ? TableCutaway.loweredScale : 1
        }
    }

    private func structureEntity(for structure: BoardStructure, layout: StructureLayout) async -> ModelEntity? {
        let plane = layout.plane
        let canvas = layout.canvas
        guard canvas.width > 0, canvas.height > 0 else { return nil }
        // The outline in the image plane's own space, which the plane's quarter turn carries along.
        let ring = structure.coordinates.map { point in
            SIMD2<Float>(
                Float(point.x / canvas.width - 0.5) * plane.imagePlaneWidth,
                Float(point.y / canvas.height - 0.5) * plane.imagePlaneDepth
            )
        }
        let height = Float(structure.height) * plane.metersPerPoint
        let base = Float(structure.base) * plane.metersPerPoint
        let texture = structure.texture
        var boardCoordinates = TableStructureMesh.BoardCoordinates(width: plane.imagePlaneWidth, depth: plane.imagePlaneDepth, topV: Self.planeTopV)
        if let source = structure.colorSource {
            boardCoordinates.fixedPoint = SIMD2<Float>(
                Float(source.x / canvas.width - 0.5) * plane.imagePlaneWidth,
                Float(source.y / canvas.height - 0.5) * plane.imagePlaneDepth
            )
        }
        guard let mesh = TableStructureMesh.make(
            ring: ring,
            height: height,
            base: base,
            board: boardCoordinates,
            faceTextureAspect: texture.map { MapStructureTexture.aspect(of: $0) }.map(Float.init),
            faceTextureHeight: structure.faceTextureHeight.map { Float($0) * plane.metersPerPoint },
            faceTextureSide: structure.faceTextureSide.map { Float($0) * plane.metersPerPoint }
        ) else { return nil }

        var descriptors: [MeshDescriptor] = []
        var materials: [any RealityKit.Material] = []
        var topMaterial = layout.topMaterial
        // The pane of a window is blue glass, not the picture under it, where the plan draws the window as a bar.
        if structure.isGlass, texture == nil {
            // A pane is as dark as what falls on it, not a lamp of its own.
            let brightness = structure.light.map { $0.brightest(structure.coordinates, step: $0.meter * 0.5) } ?? 1
            topMaterial = Self.glassMaterial(brightness: brightness)
        }
        topMaterial.faceCulling = .none
        descriptors.append(Self.descriptor(of: mesh.board, name: "StructureBoard", materialIndex: 0))
        materials.append(topMaterial)
        if !mesh.faces.isEmpty, let texture, let resource = await structureTexture(for: structure, image: texture) {
            for (tint, part) in Self.faces(mesh.faces, of: structure, layout: layout) {
                var faceMaterial = UnlitMaterial()
                let color = AKColor(red: CGFloat(tint.x), green: CGFloat(tint.y), blue: CGFloat(tint.z), alpha: 1)
                faceMaterial.color = .init(tint: color, texture: .init(resource))
                faceMaterial.faceCulling = .none
                descriptors.append(Self.descriptor(of: part, name: "StructureFaces-\(materials.count)", materialIndex: UInt32(materials.count)))
                materials.append(faceMaterial)
            }
        }
        guard let resource = try? MeshResource.generate(from: descriptors) else { return nil }
        let entity = ModelEntity(mesh: resource, materials: materials)
        entity.name = "Structure"
        // On a landscape a wall or piece of furniture stands on the ground under its middle.
        if let ground = layout.ground, !structure.coordinates.isEmpty {
            let count = Double(structure.coordinates.count)
            let middle = CGPoint(
                x: structure.coordinates.reduce(0) { $0 + $1.x } / count,
                y: structure.coordinates.reduce(0) { $0 + $1.y } / count
            )
            entity.position.y = Float(ground.height(at: middle)) * plane.metersPerPoint
        }
        return entity
    }

    /// The textured faces of a structure with the tint of their picture: as they are, or shaded strip by strip by the lights
    /// of the flashlight mode.
    private static func faces(
        _ faces: TableStructureMesh.Part, of structure: BoardStructure, layout: StructureLayout
    ) -> [(SIMD3<Double>, TableStructureMesh.Part)] {
        let plane = layout.plane
        let canvas = layout.canvas
        guard let light = structure.light, plane.imagePlaneWidth > 0, plane.imagePlaneDepth > 0 else {
            return [(SIMD3(repeating: 1), faces)]
        }
        let meter = Float(light.meter) * plane.metersPerPoint
        let full = TableStructureShade(brightness: 1, warmth: 0)
        let shaded = faces.shaded(stripWidth: max(meter * 0.5, 0.004), unshaded: full) { middle, normal in
            // A little before the face, where the light that falls on it is.
            let spot = middle + normal * meter * 0.2
            let point = CGPoint(
                x: Double(spot.x / plane.imagePlaneWidth + 0.5) * canvas.width,
                y: Double(spot.z / plane.imagePlaneDepth + 0.5) * canvas.height
            )
            return TableStructureShade(brightness: light.brightness(at: point), warmth: light.warmth(at: point))
        }
        return shaded.sorted { ($0.key.level, $0.key.warmth) < ($1.key.level, $1.key.warmth) }.map { ($0.key.tint, $0.value) }
    }

    /// The pane of a window without a texture: light blue, see-through.
    private static func glassMaterial(brightness: Double) -> UnlitMaterial {
        let light = CGFloat(min(max(brightness, 0), 1))
        var material = UnlitMaterial()
        material.color = .init(tint: .init(red: 0.45 * light, green: 0.72 * light, blue: 0.95 * light, alpha: 1))
        material.blending = .transparent(opacity: .init(floatLiteral: 0.6))
        return material
    }

    private static func descriptor(of part: TableStructureMesh.Part, name: String, materialIndex: UInt32) -> MeshDescriptor {
        var descriptor = MeshDescriptor(name: name)
        descriptor.positions = MeshBuffers.Positions(part.positions)
        descriptor.normals = MeshBuffers.Normals(part.normals)
        descriptor.textureCoordinates = MeshBuffers.TextureCoordinates(part.coordinates)
        descriptor.primitives = .triangles(part.indices)
        descriptor.materials = .allFaces(materialIndex)
        return descriptor
    }

    /// The texture of a picked picture, made once per picture.
    private func structureTexture(for structure: BoardStructure, image: CGImage) async -> TextureResource? {
        guard let textureId = structure.textureId else { return nil }
        return await textureResource(id: textureId, image: image)
    }

    private func textureResource(id textureId: UUID, image: CGImage) async -> TextureResource? {
        let key = StructureTextureKey(textureId: textureId, width: image.width, height: image.height)
        if let cached = structureTextures[key] { return cached }
        guard let resource = try? await TextureResource(image: image, options: .init(semantic: .color, mipmapsMode: .allocateAndGenerateAll)) else {
            return nil
        }
        structureTextures[key] = resource
        return resource
    }

    private struct StructureTextureKey: Hashable {
        let textureId: UUID
        let width: Int
        let height: Int
    }

    /// The looping video plays on its own plane over a dark backdrop and the rendered texture (fog,
    /// rooms, focus; transparent elsewhere) lies on a third plane above it.
    ///
    /// The video plane is the video's own shape, fitted into the board's frame after the photo's
    /// rotation: a quarter turn fills the frame exactly, any other angle leaves the dark corners
    /// the photo's texture has too (`BoardTextureRenderer.drawPhoto`).
    private func applyVideo(
        _ video: PhotoVideoSource,
        overlay: UnlitMaterial,
        plane: MapTableProjection,
        posterSize: CGSize,
        degrees: Double
    ) {
        if let videoPlayer {
            videoPlayer.replace(with: video)
        } else {
            videoPlayer = MapAnimatedVideoPlayer(source: video, playsSound: playsVideoSound)
        }
        let player = videoPlayer
        player?.play()

        var backdrop = UnlitMaterial()
        backdrop.color = .init(tint: .init(white: 0.1, alpha: 1))
        imagePlane.model?.materials = [backdrop]

        let orientedSize = MapTableProjection.orientedImageSize(posterSize, degrees: degrees)
        if let player, orientedSize.width > 0, orientedSize.height > 0, posterSize.width > 0, posterSize.height > 0 {
            let fitScale = Float(min(
                CGFloat(plane.imagePlaneWidth) / orientedSize.width,
                CGFloat(plane.imagePlaneDepth) / orientedSize.height
            ))
            videoPlane.model?.mesh = .generatePlane(
                width: Float(posterSize.width) * fitScale,
                depth: Float(posterSize.height) * fitScale
            )
            // A positive angle turns the photo clockwise seen from above; a right-handed turn
            // about +Y is counterclockwise there.
            videoPlane.orientation = simd_quatf(angle: -Float(degrees * .pi / 180), axis: SIMD3<Float>(0, 1, 0))
            // The player object lives as long as the board's `videoPlayer` (`replace(with:)` keeps
            // it), so one material serves every render.
            let material = videoMaterial ?? VideoMaterial(avPlayer: player.player)
            videoMaterial = material
            videoPlane.model?.materials = [material]
            videoPlane.isEnabled = true
        } else {
            videoPlane.isEnabled = false
        }

        var overlayMaterial = overlay
        overlayMaterial.blending = .transparent(opacity: .init(floatLiteral: 1))
        overlayPlane.model?.mesh = .generatePlane(width: plane.imagePlaneWidth, depth: plane.imagePlaneDepth)
        overlayPlane.model?.materials = [overlayMaterial]
        overlayPlane.isEnabled = true
    }

    /// Describes the map for VoiceOver. The game master hears the map's name and how many rooms are
    /// still hidden; a player only hears a generic label, since both would reveal what the fog hides.
    func updateAccessibility(gameMasterSummary: (name: String, hiddenRooms: Int, rooms: Int)?) {
        var accessibility = AccessibilityComponent()
        accessibility.isAccessibilityElement = true
        if let summary = gameMasterSummary {
            accessibility.label = LocalizedStringResource("Map \(summary.name)", bundle: .module)
            accessibility.value = LocalizedStringResource("\(summary.hiddenRooms) of \(summary.rooms) rooms hidden", bundle: .module)
        } else {
            accessibility.label = LocalizedStringResource("Game map", bundle: .module)
        }
        imagePlane.components.set(accessibility)
    }

    /// Hides the board when no map photo is available.
    func clearMap() {
        structureLayout = nil
        structureEntities = [:]
        cutawayEntries = []
        cutawayPieces = []
        loweredIds = []
        for child in structureRoot.children.map({ $0 }) + sceneryRoot.children.map({ $0 }) {
            child.removeFromParent()
        }
        imagePlane.isEnabled = false
        videoPlane.isEnabled = false
        overlayPlane.isEnabled = false
        videoPlayer?.pause()
        GameTableImage.clearBoardImageCache()
    }
}

/// A wall, door or window to stand on the board: the outline in map coordinates, how high it stands in the map's own unit, and
/// the picture picked for its faces once that is loaded.
struct BoardStructure {
    let id: UUID
    let coordinates: [CGPoint]
    let height: Double
    /// How high above the floor it starts: a window's sill, or the wall above a door.
    var base: Double = 0
    let textureId: UUID?
    let texture: CGImage?
    /// Whether the cutaway may lower it: a wall, door or window, not a piece of furniture.
    var isCutaway = false
    /// The one spot of the map whose colour the whole piece takes, when not its own place: the wall next to a door or window.
    var colorSource: CGPoint? = nil
    /// How high one picture of its texture is, when the piece is a part of a higher wall: the wall around a window shows its part
    /// of the picture of the wall next to it. `nil` for a picture as high as the piece.
    var faceTextureHeight: Double? = nil
    /// How long one picture of its texture is, in map units, for a texture of the app that has a real size: the pictures repeat
    /// along and up the faces from the floor. `nil` for a Photo, whose picture is as high as the piece.
    var faceTextureSide: Double? = nil
    /// Whether it is the pane of a window: blue glass unless a texture is picked.
    var isGlass = false
    /// The players' view in the flashlight mode: how bright each part of its textured faces is.
    var light: TableStructureLight? = nil
}

/// Immutable snapshot of everything the board texture depends on, captured on the main actor so
/// the composite can run elsewhere. `CGImage`/`CGColor` are `Sendable`, so this is checked.
/// See CODE_AUDIT_18 §3.18.
struct BoardTextureInput: Sendable {
    struct Room {
        let coordinates: [CGPoint]
        let isShown: Bool
        let isFocused: Bool
        /// A fill: the ground no room covers, covered like a hidden room, for the game master too.
        let isFill: Bool
    }

    /// A room with a floor texture: the picture is repeated inside its outline, under the fog.
    struct Floor {
        let coordinates: [CGPoint]
        let image: CGImage
    }

    struct PlayerFog {
        let fill: CGColor
        let border: CGColor?
        let borderThickness: CGFloat
        /// The map area (in `coordinateSize` space) repeated inside hidden rooms instead of `fill`,
        /// matching the 2D map's player fog. `nil` keeps the solid fill.
        let tile: CGRect?
    }

    let image: CGImage
    /// The photo's size in the map's own unit (`image.size`), which is what `MapModel.width/height` was measured in.
    let sourceSize: CGSize
    let degrees: Double
    /// The coordinate space room polygons (and pins) are stored in.
    let coordinateSize: CGSize
    /// The shape of the drawn texture and the plane: the photo's own aspect ratio, which can differ
    /// from `coordinateSize` when the map's stored size is stale. Room polygons are stretched from
    /// the canvas onto it, the same way the 2D map stretches the photo over the canvas.
    let displaySize: CGSize
    let rooms: [Room]
    /// The rooms that have a floor texture, whose picture is loaded.
    let floors: [Floor]
    /// The side of one repeat of a floor texture, in `coordinateSize` units.
    let floorTileSide: CGFloat
    let isGameMaster: Bool
    /// PROTOTYPE (animated maps): the texture holds only the fog and room overlays on a
    /// transparent background, because a video plays under it.
    var omitsPhoto = false
    let playerFog: PlayerFog
    /// The dark of the flashlight mode, over everything else on the board; `nil` while the mode is off.
    let darkness: MapDarkness?
    let gameMasterShownFill: CGColor
    let gameMasterHiddenFill: CGColor
    let gameMasterStroke: CGColor
    let focusStroke: CGColor

    @MainActor
    init?(
        image: AKImage, degrees: Double, mapModel: MapModel, isGameMaster: Bool, viewers: Set<UUID>? = nil,
        floorTextures: [UUID: CGImage] = [:]
    ) {
        // `image.size` — not the CGImage's pixel size — matches the unit `MapModel.resetImage`
        // measured the stored width/height in; mixing the two rendered the photo at a fraction of
        // its size on Retina `NSImage`s.
        guard image.size.width > 0, image.size.height > 0 else { return nil }
        let normalizedDegrees = MapTableProjection.normalizedDegrees(degrees)
        // The same canvas the 2D map resolves, so rooms and pins land where they do in 2D.
        guard let coordinateSize = MapTableProjection.canvasSize(
            map: mapModel,
            image: image,
            degrees: normalizedDegrees
        ), coordinateSize.width > 0, coordinateSize.height > 0,
              let cgImage = GameTableImage.cachedCGImage(from: image) else { return nil }

        let displayConfig = mapModel.displayConfig
        self.image = cgImage
        self.sourceSize = image.size
        self.degrees = normalizedDegrees
        self.coordinateSize = coordinateSize
        let displayAspect = MapTableProjection.planeAspectRatio(
            photoSize: image.size,
            degrees: normalizedDegrees,
            canvasSize: coordinateSize
        )
        self.displaySize = CGSize(width: displayAspect, height: 1)
        self.isGameMaster = isGameMaster
        // In the flashlight mode of a room map the dark takes the place of the fog, and no room counts as hidden.
        let isLightOnly = mapModel.isFlashlightOn && !mapModel.entries.contains(where: \.isHexGrid)
        self.darkness = MapDarkness(map: mapModel, viewers: viewers)
        self.rooms = mapModel.entries
            .filter { !$0.isStructure && (isGameMaster || !$0.isShown && !isLightOnly) }
            .map { Room(coordinates: $0.coordinates, isShown: $0.isShown || isLightOnly, isFocused: $0.focused, isFill: $0.isFill) }
        self.floors = mapModel.entries.compactMap { entry in
            guard entry.isRoom, entry.coordinates.count >= 3,
                  let image = entry.textureId.flatMap({ floorTextures[$0] }) else { return nil }
            return Floor(coordinates: entry.coordinates, image: image)
        }
        self.floorTileSide = MapRoomFloor.tileSide(forCanvas: coordinateSize)
        self.playerFog = PlayerFog(
            fill: Self.cgColor(displayConfig.color),
            border: displayConfig.hasBorder ? Self.cgColor(displayConfig.borderColor) : nil,
            borderThickness: displayConfig.borderThickness,
            tile: displayConfig.fogTileRectangle
        )
        // A hex map is covered by cells, all hidden at first: a strong tint would hide the picture from the game master.
        let isShaded = mapModel.terrain != nil || mapModel.hasShadedHexCells && mapModel.entries.contains(where: \.isHexGrid)
        self.gameMasterShownFill = Self.cgColor(isShaded ? Color.clear : Color.green.opacity(0.1))
        self.gameMasterHiddenFill = Self.cgColor(isShaded ? MapShadedHexCell.hiddenFill : Color.green.opacity(0.5))
        self.gameMasterStroke = Self.cgColor(isShaded ? MapShadedHexCell.stroke : Color.green.opacity(0.8))
        self.focusStroke = Self.cgColor(.red)
    }

    /// The one place SwiftUI colours become platform colours, so resolution is consistent.
    @MainActor
    private static func cgColor(_ color: Color) -> CGColor {
        AKColor(color).cgColor
    }
}

/// Composites the map photo with its fog-of-war, drawn directly with Core Graphics rather than a
/// SwiftUI stack snapshotted through `ImageRenderer`: the photo and the fog have different sizing
/// rules (the photo keeps its aspect ratio, the fog exactly fills the plane's), and nested SwiftUI
/// frames repeatedly ended up subtly misaligned. Each layer is drawn against an explicit rect.
enum BoardTextureRenderer {
    /// Keeps texture upload and fog composition within a conservative GPU budget.
    static let maximumDimension: CGFloat = 2_048
    private static let gameMasterStrokeWidth: CGFloat = 8
    private static let focusStrokeWidth: CGFloat = 10

    @concurrent
    static func render(_ input: BoardTextureInput) async -> CGImage? {
        let canvas = input.coordinateSize
        let orientedSize = MapTableProjection.orientedImageSize(input.sourceSize, degrees: input.degrees)

        // The texture has the photo's own shape (`displaySize`), not the stored canvas': the photo is
        // never stretched. Its pixel budget follows the photo's own resolution (never upscaling it,
        // never exceeding the GPU cap), so a high-resolution photo whose stored map size is small
        // isn't squeezed into a tiny texture.
        let displayAspect = input.displaySize.width / input.displaySize.height
        let photoLongSide = CGFloat(max(input.image.width, input.image.height))
        let targetLongSide = min(maximumDimension, max(1, photoLongSide))
        let pixelWidth = max(1, Int((displayAspect >= 1 ? targetLongSide : targetLongSide * displayAspect).rounded()))
        let pixelHeight = max(1, Int((displayAspect >= 1 ? targetLongSide / displayAspect : targetLongSide).rounded()))

        guard let context = CGContext(
            data: nil,
            width: pixelWidth,
            height: pixelHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        let pixelSize = CGSize(width: pixelWidth, height: pixelHeight)

        // The photo is drawn in pixel space, scaled uniformly to fit: it fills the texture exactly
        // (its shape *is* the texture's) except for a rotation that isn't a multiple of 90°, where
        // the canvas is a bounding box and the remainder stays dark. Drawn in Core Graphics' native
        // bottom-left-origin space because `CGContext.draw` maps a `CGImage`'s first row to the
        // rect's max y — right side up here, upside down in the flipped space the fog uses. The
        // angle is negated so a positive `degrees` still turns the photo clockwise like
        // `.rotationEffect` on the 2D map.
        let fitScale = orientedSize.width > 0 && orientedSize.height > 0
            ? min(pixelSize.width / orientedSize.width, pixelSize.height / orientedSize.height)
            : 1
        if !input.omitsPhoto {
            drawPhoto(input, in: context, pixelSize: pixelSize, fitScale: fitScale)
        }

        // Maps canvas points (where the rooms live) onto the texture's pixels — per axis, so rooms
        // stay on the same spot of the picture even when the canvas' shape differs from the photo's.
        context.scaleBy(x: pixelSize.width / canvas.width, y: pixelSize.height / canvas.height)

        guard !Task.isCancelled else { return nil }

        // Snapshotted from the photo layer before any fog is drawn, so the tile repeats the same
        // pixels the 2D map crops from its oriented image.
        // The game master sees the cover only on a fill.
        let fogTile = input.isGameMaster && !input.rooms.contains(where: \.isFill)
            ? nil
            : fogTileImage(input.playerFog.tile, canvas: canvas, pixelSize: pixelSize) { tileContext in
                drawPhoto(input, in: tileContext, pixelSize: pixelSize, fitScale: fitScale)
            }

        drawFloors(input, in: context)

        // Room polygons use `entry.coordinates`' top-left-origin, +y-down convention. The 3D board
        // never crops into a focused room; a red border marks the focus instead.
        context.saveGState()
        context.translateBy(x: 0, y: canvas.height)
        context.scaleBy(x: 1, y: -1)
        for room in input.rooms {
            guard let firstPoint = room.coordinates.first else { continue }
            let path = CGMutablePath()
            path.move(to: firstPoint)
            for point in room.coordinates.dropFirst() {
                path.addLine(to: point)
            }
            path.closeSubpath()

            // The outline of a fill leaves out the lines that join its loops: they enclose nothing, but stroked they would
            // show as lines from one corner of the map to every room inside the fill.
            let outline = room.isFill ? MapFillOutline.path(of: room.coordinates).cgPath : path

            if input.isGameMaster && !room.isFill {
                // Transparent green with a border — lighter for a shown room, more solid for one
                // still hidden from players. A fill has the cover of the map for the game master too (below).
                context.addPath(path)
                context.setFillColor(room.isShown ? input.gameMasterShownFill : input.gameMasterHiddenFill)
                context.fillPath()
                context.addPath(outline)
                context.setStrokeColor(input.gameMasterStroke)
                context.setLineWidth(gameMasterStrokeWidth)
                context.setLineCap(.round)
                context.setLineJoin(.round)
                context.strokePath()
            } else {
                // Players only ever get the hidden rooms (see `BoardTextureInput`), and the game master the fills, drawn as fog:
                // the repeated map tile when one is configured, otherwise the solid colour.
                // A room needing more tiles than the 2D budget gets solid fog there, so here too.
                // See CODE_AUDIT_19 §5.18.
                // The fog of a fill also covers a hair of what is around it: its polygon stops short of the rooms next to it
                // (and a fill saved before that was fixed still does), so a strip of the picture would show between them.
                var fogPaths: [CGPath] = [path]
                if room.isFill {
                    fogPaths.append(outline.copy(strokingWithWidth: MapFillOutline.reach * 2, lineCap: .butt, lineJoin: .miter, miterLimit: 2))
                }
                for fogPath in fogPaths {
                    if let fogTile, MapFogTileBudget.allowsTiling(roomBounds: fogPath.boundingBoxOfPath, tileRectangle: fogTile.rect) {
                        drawTiledFog(fogTile, in: fogPath, context: context, canvas: canvas)
                    } else {
                        context.addPath(fogPath)
                        context.setFillColor(input.playerFog.fill)
                        context.fillPath()
                    }
                }
                if let border = input.playerFog.border {
                    context.addPath(outline)
                    context.setStrokeColor(border)
                    context.setLineWidth(input.playerFog.borderThickness)
                    context.strokePath()
                }
            }

            if room.isFocused {
                context.addPath(path)
                context.setStrokeColor(input.focusStroke)
                context.setLineWidth(focusStrokeWidth)
                context.setLineCap(.round)
                context.setLineJoin(.round)
                context.strokePath()
            }
        }
        context.restoreGState()

        // What is seen in the dark loses its color, under the dark itself.
        if let grey = input.darkness?.greyImage() {
            context.saveGState()
            context.setBlendMode(.saturation)
            context.setAlpha(input.isGameMaster ? 0.55 : 1)
            context.draw(grey, in: CGRect(origin: .zero, size: canvas))
            context.restoreGState()
        }

        // The game master sees the dark faintly, to know what the players see.
        if let dark = input.darkness?.image(strength: input.isGameMaster ? 0.55 : 1) {
            context.draw(dark, in: CGRect(origin: .zero, size: canvas))
        }

        return context.makeImage()
    }

    /// The floor textures of the rooms, repeated inside their outlines, over the photo and under the fog. `context` maps canvas
    /// units onto pixels with Core Graphics' bottom-left origin, so the outlines are turned over here: the repeat starts at the
    /// map's top left corner, where the 2D map's repeat starts, and the pictures stand upright.
    private static func drawFloors(_ input: BoardTextureInput, in context: CGContext) {
        let canvas = input.coordinateSize
        let side = input.floorTileSide
        guard side > 0 else { return }
        context.interpolationQuality = .high
        for floor in input.floors {
            guard let first = floor.coordinates.first else { continue }
            let path = CGMutablePath()
            path.move(to: CGPoint(x: first.x, y: canvas.height - first.y))
            for point in floor.coordinates.dropFirst() {
                path.addLine(to: CGPoint(x: point.x, y: canvas.height - point.y))
            }
            path.closeSubpath()
            let bounds = path.boundingBoxOfPath
            context.saveGState()
            context.addPath(path)
            context.clip()
            if MapRoomFloor.isTiled(roomBounds: bounds, tileSide: side) {
                context.draw(floor.image, in: CGRect(x: 0, y: canvas.height - side, width: side, height: side), byTiling: true)
            } else {
                context.draw(floor.image, in: bounds)
            }
            context.restoreGState()
        }
    }

    /// The dark background and the oriented photo, in pixel space (Core Graphics'
    /// bottom-left origin). Shared by the texture and the fog tile.
    private static func drawPhoto(_ input: BoardTextureInput, in context: CGContext, pixelSize: CGSize, fitScale: CGFloat) {
        context.setFillColor(CGColor(gray: 0.1, alpha: 1))
        context.fill(CGRect(origin: .zero, size: pixelSize))
        context.interpolationQuality = .high
        context.saveGState()
        context.translateBy(x: pixelSize.width / 2, y: pixelSize.height / 2)
        context.rotate(by: -CGFloat(input.degrees) * .pi / 180)
        context.scaleBy(x: fitScale, y: fitScale)
        context.draw(
            input.image,
            in: CGRect(
                x: -input.sourceSize.width / 2,
                y: -input.sourceSize.height / 2,
                width: input.sourceSize.width,
                height: input.sourceSize.height
            )
        )
        context.restoreGState()
    }

    struct FogTile {
        let image: CGImage
        /// The tile's exact rect in canvas space (top-left origin): the lattice's period and phase.
        /// Snapping it to whole texture pixels made the 3D pattern drift from the 2D one after a
        /// few repeats. See CODE_AUDIT_19 §5.18.
        let rect: CGRect
    }

    /// Renders the tile's pixels of the texture: `drawPhoto` draws the photo into a tile-sized
    /// context shifted to the tile. Snapshotting the whole board context to crop one tile
    /// allocated a full extra texture on every fog render. `nil` (solid fog) when there is no
    /// tile or it covers less than one texture pixel. See CODE_AUDIT_19 §7.2.
    static func fogTileImage(
        _ tile: CGRect?,
        canvas: CGSize,
        pixelSize: CGSize,
        drawPhoto: (CGContext) -> Void
    ) -> FogTile? {
        guard let tile, canvas.width > 0, canvas.height > 0 else { return nil }
        let scaleX = pixelSize.width / canvas.width
        let scaleY = pixelSize.height / canvas.height
        // A bitmap context's image rows run top to bottom, the same top-left-origin convention as
        // the tile's canvas coordinates.
        let exactPixelRect = CGRect(
            x: tile.minX * scaleX,
            y: tile.minY * scaleY,
            width: tile.width * scaleX,
            height: tile.height * scaleY
        )
        .intersection(CGRect(origin: .zero, size: pixelSize))
        guard !exactPixelRect.isNull else { return nil }
        // Crop to the nearest whole pixels (snapping outward added slivers of the neighbouring
        // pixels, visible as seams), then draw the crop into the exact tile rect, so the repeat
        // period is the tile's, as in 2D. See CODE_AUDIT_19 §5.18.
        let minX = exactPixelRect.minX.rounded()
        let minY = exactPixelRect.minY.rounded()
        let cropRect = CGRect(
            x: minX,
            y: minY,
            width: exactPixelRect.maxX.rounded() - minX,
            height: exactPixelRect.maxY.rounded() - minY
        )
        guard cropRect.width >= 1,
              cropRect.height >= 1,
              let tileContext = CGContext(
                data: nil,
                width: Int(cropRect.width),
                height: Int(cropRect.height),
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        // `cropRect` has a top-left origin (image rows); the context's origin is bottom-left.
        tileContext.translateBy(x: -cropRect.minX, y: -(pixelSize.height - cropRect.maxY))
        drawPhoto(tileContext)
        guard let image = tileContext.makeImage() else { return nil }
        return FogTile(
            image: image,
            rect: CGRect(
                x: exactPixelRect.minX / scaleX,
                y: exactPixelRect.minY / scaleY,
                width: exactPixelRect.width / scaleX,
                height: exactPixelRect.height / scaleY
            )
        )
    }

    /// Fills `path` (in the flipped, top-left-origin canvas space) with `tile` repeated on the
    /// lattice anchored at the tile's own origin — the same lattice `MapFogTilePlanner` lays out
    /// for the 2D map.
    private static func drawTiledFog(_ tile: FogTile, in path: CGPath, context: CGContext, canvas: CGSize) {
        context.saveGState()
        context.addPath(path)
        context.clip()
        // The clip is kept in device space, so the flip can be undone for the draw: a `CGImage`
        // drawn in the flipped space would land upside down. Applying the flip a second time
        // returns to the canvas' bottom-left-origin space, where the tile's top-left-origin rect
        // becomes `canvas.height - maxY`; the lattice keeps the same period and phase.
        context.translateBy(x: 0, y: canvas.height)
        context.scaleBy(x: 1, y: -1)
        context.draw(
            tile.image,
            in: CGRect(
                x: tile.rect.minX,
                y: canvas.height - tile.rect.maxY,
                width: tile.rect.width,
                height: tile.rect.height
            ),
            byTiling: true
        )
        context.restoreGState()
    }
}
#endif
