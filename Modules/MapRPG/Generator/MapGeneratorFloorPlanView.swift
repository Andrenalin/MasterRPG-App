// @copyright André Trettin

import CoreGraphics
import Foundation
import SwiftUI

/// The generated place from above, as the picture of the map: floors on a grid, walls, doors, windows, stairs and the room
/// numbers that the entries of the map carry in their names.
struct MapGeneratorFloorPlanView: View {
    let layout: RoomScanLayout
    let picture: MapGeneratorPicture
    /// How large the plan is drawn. A preview scales here, inside the canvas, so that it is rasterized at the size it is
    /// shown: a large place is thousands of points wide.
    var scale: CGFloat = 1

    private struct Palette {
        var background: Color
        var floor: Color
        var passage: Color
        var wall: Color
        var label: Color
        var title: Color
        var water = Color(red: 0.42, green: 0.60, blue: 0.76)
    }

    private var palette: Palette {
        switch picture.structure {
        case .building:
            Palette(
                background: Color(red: 0.92, green: 0.88, blue: 0.79), floor: Color(red: 0.82, green: 0.70, blue: 0.52),
                passage: Color(red: 0.88, green: 0.80, blue: 0.64), wall: Color(red: 0.18, green: 0.13, blue: 0.09),
                label: Color(red: 0.2, green: 0.12, blue: 0.06), title: Color(red: 0.2, green: 0.12, blue: 0.06)
            )
        case .dungeon:
            Palette(
                background: Color(red: 0.17, green: 0.17, blue: 0.19), floor: Color(red: 0.76, green: 0.76, blue: 0.72),
                passage: Color(red: 0.64, green: 0.64, blue: 0.62), wall: Color(red: 0.06, green: 0.06, blue: 0.07),
                label: Color(red: 0.12, green: 0.12, blue: 0.14), title: Color(red: 0.9, green: 0.9, blue: 0.88)
            )
        case .cave:
            Palette(
                background: Color(red: 0.22, green: 0.17, blue: 0.13), floor: Color(red: 0.68, green: 0.58, blue: 0.45),
                passage: Color(red: 0.62, green: 0.52, blue: 0.40), wall: Color(red: 0.11, green: 0.08, blue: 0.06),
                label: Color(red: 0.16, green: 0.1, blue: 0.05), title: Color(red: 0.92, green: 0.88, blue: 0.8)
            )
        }
    }

    /// One square, in pixels.
    private var cell: CGFloat { layout.pixelsPerMeter * CGFloat(MapGeneratorBuilder.cellMeters) }

    var body: some View {
        Canvas { context, _ in
            let palette = palette
            context.scaleBy(x: scale, y: scale)
            context.fill(Path(CGRect(origin: .zero, size: layout.canvasSize)), with: .color(palette.background))
            drawFloors(&context, palette: palette)
            drawTextures(&context)
            if picture.showsGrid { drawGrid(&context) }
            drawStairs(&context)
            drawFurniture(&context)
            drawWalls(&context, palette: palette)
            drawWindows(&context)
            if picture.showsDoors { drawDoors(&context, palette: palette) }
            drawLabels(&context, palette: palette)
        }
        .frame(width: layout.canvasSize.width * scale, height: layout.canvasSize.height * scale)
    }

    // MARK: - Layers

    private func path(of room: RoomScanLayout.Room) -> Path {
        var path = Path()
        path.addLines(room.outline)
        path.closeSubpath()
        return path
    }

    /// The cave's floor: the area inside the smoothed wall outlines, which the wall pieces follow one after the other.
    private func caveFloorPath() -> Path {
        // The wall pieces are chained by their end points: the order of the list is not the order around the cave, and an
        // opening to the outside leaves a gap that the path closes with a straight line.
        func key(_ point: CGPoint) -> String { "\(Int((point.x * 10).rounded())),\(Int((point.y * 10).rounded()))" }
        let walls = layout.pieces.filter { $0.kind == .wall }
        var byStart: [String: [Int]] = [:]
        for (index, piece) in walls.enumerated() { byStart[key(piece.start), default: []].append(index) }
        var used = Set<Int>()
        var path = Path()
        // A chain that has a gap starts at the piece after it, so that the line across the gap is the one that closes it.
        let ends = Set(walls.map { key($0.end) })
        let order = walls.indices.filter { !ends.contains(key(walls[$0].start)) } + walls.indices.filter { ends.contains(key(walls[$0].start)) }
        for first in order where !used.contains(first) {
            used.insert(first)
            path.move(to: walls[first].start)
            path.addLine(to: walls[first].end)
            var end = walls[first].end
            while let next = byStart[key(end)]?.first(where: { !used.contains($0) }) {
                used.insert(next)
                path.addLine(to: walls[next].end)
                end = walls[next].end
            }
            path.closeSubpath()
        }
        return path
    }

    private func drawFloors(_ context: inout GraphicsContext, palette: Palette) {
        // A cave is filled inside its smooth outline, so the squares of the grid do not poke out beyond the wall.
        var floors = context
        if picture.structure == .cave {
            let inside = caveFloorPath()
            context.fill(inside, with: .color(palette.floor), style: FillStyle(eoFill: true))
            floors.clip(to: inside, style: FillStyle(eoFill: true))
        }
        for room in layout.rooms where room.outline.count >= 3 {
            let shape = path(of: room)
            if picture.structure != .cave || picture.passageIds.contains(room.id) {
                floors.fill(shape, with: .color(picture.passageIds.contains(room.id) ? palette.passage : palette.floor))
            }
            if picture.waterIds.contains(room.id) {
                floors.fill(shape, with: .color(palette.water.opacity(0.75)))
            }
        }
    }

    /// The floor of every room: boards, flagstones, pavers or rough rock, drawn in light lines and tints over the colour.
    private func drawTextures(_ context: inout GraphicsContext) {
        let line = max(1, cell * 0.014)
        var base = context
        if picture.structure == .cave { base.clip(to: caveFloorPath(), style: FillStyle(eoFill: true)) }
        let brush = MapGeneratorTextureBrush(cell: cell)
        for room in layout.rooms where room.outline.count >= 3 {
            guard let texture = picture.floorTextures[room.id] else { continue }
            let shape = path(of: room)
            var layer = base
            layer.clip(to: shape)
            // The colour of the material over the colour of the place, so that dark wood and light wood differ on the plan.
            layer.fill(shape, with: .color(texture.baseColor.opacity(0.55)))
            brush.draw(texture, in: &layer, box: shape.boundingRect, seed: MapGeneratorTextureBrush.seed(of: room.id), line: line)
        }
    }
}

// MARK: - Textures

/// Draws the nine floor textures in light lines and tints over whatever colour lies below: on the floors of the plan, on the
/// furniture, and on the tiles that the walls, doors, windows and furniture of the 3D table show.
struct MapGeneratorTextureBrush {
    /// One square of the plan, in the unit of the drawing: the texture's patterns are sized after it.
    let cell: CGFloat

    /// The line width the texture uses for its joints.
    var line: CGFloat { max(1, cell * 0.014) }

    /// Draws `texture` over `box`, which the caller has clipped to the shape that holds it.
    func draw(_ texture: MapGeneratorFloorTexture, in context: inout GraphicsContext, box: CGRect, seed: Int, line: CGFloat) {
        switch texture {
        case .planks: drawPlanks(&context, box: box, seed: seed, line: line)
        case .parquet: drawParquet(&context, box: box, seed: seed, line: line)
        case .flagstones: drawStones(&context, box: box, seed: seed, line: line, pavers: false)
        case .paving: drawStones(&context, box: box, seed: seed, line: line, pavers: true)
        case .tiles: drawTiles(&context, box: box, seed: seed, line: line)
        case .marble: drawMarble(&context, box: box, seed: seed, line: line)
        case .cobblestone: drawCobbles(&context, box: box, seed: seed, line: line)
        case .earth: drawEarth(&context, box: box, seed: seed, line: line)
        case .rock: drawRock(&context, box: box, seed: seed, line: line)
        case .gravel: drawGravel(&context, box: box, seed: seed, line: line, isBlue: false)
        case .blueGravel: drawGravel(&context, box: box, seed: seed, line: line, isBlue: true)
        case .sand: drawSand(&context, box: box, seed: seed, line: line)
        case .dirt: drawDirt(&context, box: box, seed: seed, line: line)
        case .stoneBlocks: drawBlocks(&context, box: box, seed: seed, line: line)
        case .brick: drawBricks(&context, box: box, seed: seed, line: line)
        case .lightWood: drawBoards(&context, box: box, seed: seed, line: line, width: 0.2, grain: 0.1)
        case .darkWood: drawBoards(&context, box: box, seed: seed, line: line, width: 0.38, grain: 0.22)
        case .ironPlate: drawPlates(&context, box: box, seed: seed, line: line, size: 0.8, patina: 0)
        case .copper: drawPlates(&context, box: box, seed: seed, line: line, size: 1.1, patina: 0.35)
        case .steel: drawTread(&context, box: box, seed: seed, line: line)
        case .carpet: drawWeave(&context, box: box, seed: seed, line: line)
        case .concrete: drawConcrete(&context, box: box, seed: seed, line: line)
        case .linoleum: drawSpeckles(&context, box: box, seed: seed, line: line)
        case .plastic: drawPanels(&context, box: box, seed: seed, line: line, size: 1.2, tone: 0.03)
        case .rubber: drawStuds(&context, box: box, line: line)
        case .glass: drawReflections(&context, box: box, seed: seed, line: line)
        case .deckPlate: drawDeck(&context, box: box, seed: seed, line: line)
        case .hullPanel: drawPanels(&context, box: box, seed: seed, line: line, size: 0.9, tone: 0.09)
        case .screen: drawScreen(&context, box: box, seed: seed, line: line)
        case .upholstery: drawQuilt(&context, box: box, line: line)
        case .greenery: drawLeaves(&context, box: box, seed: seed, line: line)
        case .roofTiles: drawRows(&context, box: box, seed: seed, line: line, height: 0.2, width: 0.16, isRound: true)
        case .slate: drawRows(&context, box: box, seed: seed, line: line, height: 0.18, width: 0.22, isRound: false)
        case .shingles: drawRows(&context, box: box, seed: seed, line: line, height: 0.24, width: 0.13, isRound: false)
        case .thatch: drawThatch(&context, box: box, seed: seed, line: line)
        case .corrugated: drawRidges(&context, box: box, line: line)
        case .roofFelt: drawFelt(&context, box: box, seed: seed, line: line)
        case .plaster: drawPlaster(&context, box: box, seed: seed)
        case .timberFrame: drawTimberFrame(&context, box: box, line: line)
        }
    }

    /// A number from 0 to 1 that depends only on its arguments: the same place always gets the same floor.
    static func noise(_ first: Int, _ second: Int, _ third: Int = 0) -> Double {
        var value = UInt64(bitPattern: Int64(first)) &* 0x9E37_79B9_7F4A_7C15
        value ^= UInt64(bitPattern: Int64(second)) &* 0xC2B2_AE3D_27D4_EB4F
        value ^= UInt64(bitPattern: Int64(third)) &* 0x1656_67B1_9E37_79F9
        value ^= value >> 29
        value = value &* 0xBF58_476D_1CE4_E5B9
        value ^= value >> 32
        return Double(value >> 11) / Double(1 << 53)
    }

    static func seed(of id: UUID) -> Int {
        Int(id.uuid.0) << 24 | Int(id.uuid.1) << 16 | Int(id.uuid.2) << 8 | Int(id.uuid.3)
    }

    /// Boards along the room, each with its own tint and joints where two boards meet.
    private func drawPlanks(_ context: inout GraphicsContext, box: CGRect, seed: Int, line: CGFloat) {
        let width = cell * 0.3
        var seams = Path()
        var joints = Path()
        var row = 0
        var y = box.minY
        while y < box.maxY {
            let tint = Self.noise(seed, row, 1)
            let board = CGRect(x: box.minX, y: y, width: box.width, height: width)
            context.fill(Path(board), with: .color((tint < 0.5 ? Color.black : Color.white).opacity(0.02 + tint * 0.07)))
            seams.move(to: CGPoint(x: box.minX, y: y))
            seams.addLine(to: CGPoint(x: box.maxX, y: y))
            var x = box.minX + Self.noise(seed, row, 2) * cell * 2
            while x < box.maxX {
                joints.move(to: CGPoint(x: x, y: y))
                joints.addLine(to: CGPoint(x: x, y: y + width))
                x += cell * (1.6 + Self.noise(seed, row, Int(x) + 3))
            }
            y += width
            row += 1
        }
        context.stroke(seams, with: .color(.black.opacity(0.18)), lineWidth: line)
        context.stroke(joints, with: .color(.black.opacity(0.24)), lineWidth: line)
    }

    /// Stones laid in rows, every row shifted against the one before: flagstones of different lengths, or square pavers.
    private func drawStones(_ context: inout GraphicsContext, box: CGRect, seed: Int, line: CGFloat, pavers: Bool) {
        let height = cell * 0.5
        var joints = Path()
        var row = 0
        var y = box.minY
        while y < box.maxY {
            var x = box.minX - (pavers ? (row % 2 == 0 ? 0 : height / 2) : Self.noise(seed, row, 4) * cell)
            var column = 0
            while x < box.maxX {
                let length = pavers ? height : cell * (0.45 + Self.noise(seed, row, column + 5) * 0.55)
                let stone = CGRect(x: x, y: y, width: length, height: height).insetBy(dx: line, dy: line)
                let tint = Self.noise(seed ^ 0x55, row, column)
                context.fill(Path(stone), with: .color((tint < 0.5 ? Color.black : Color.white).opacity(0.03 + tint * 0.08)))
                joints.addRect(CGRect(x: x, y: y, width: length, height: height))
                x += length
                column += 1
            }
            y += height
            row += 1
        }
        context.stroke(joints, with: .color(.black.opacity(0.24)), lineWidth: line)
    }

    /// Small blocks of three boards, every block turned a quarter against its neighbours.
    private func drawParquet(_ context: inout GraphicsContext, box: CGRect, seed: Int, line: CGFloat) {
        let block = cell * 0.5
        var seams = Path()
        var row = 0
        var y = box.minY
        while y < box.maxY {
            var column = 0
            var x = box.minX
            while x < box.maxX {
                let isHorizontal = (row + column) % 2 == 0
                let tint = Self.noise(seed, row, column + 40)
                context.fill(
                    Path(CGRect(x: x, y: y, width: block, height: block)),
                    with: .color((tint < 0.5 ? Color.black : Color.white).opacity(0.02 + tint * 0.08))
                )
                for strip in 1..<3 {
                    let offset = block / 3 * CGFloat(strip)
                    seams.move(to: isHorizontal ? CGPoint(x: x, y: y + offset) : CGPoint(x: x + offset, y: y))
                    seams.addLine(to: isHorizontal ? CGPoint(x: x + block, y: y + offset) : CGPoint(x: x + offset, y: y + block))
                }
                seams.addRect(CGRect(x: x, y: y, width: block, height: block))
                x += block
                column += 1
            }
            y += block
            row += 1
        }
        context.stroke(seams, with: .color(.black.opacity(0.2)), lineWidth: line)
    }

    /// Square tiles with a light grout line, now and then one a shade off.
    private func drawTiles(_ context: inout GraphicsContext, box: CGRect, seed: Int, line: CGFloat) {
        let size = cell * 0.5
        var grout = Path()
        var row = 0
        var y = box.minY
        while y < box.maxY {
            var column = 0
            var x = box.minX
            while x < box.maxX {
                let tile = CGRect(x: x, y: y, width: size, height: size)
                let isDark = (row + column) % 2 == 0
                let tint = Self.noise(seed, row, column + 60)
                context.fill(Path(tile), with: .color((isDark ? Color.black : Color.white).opacity(0.05 + tint * 0.05)))
                grout.addRect(tile)
                x += size
                column += 1
            }
            y += size
            row += 1
        }
        context.stroke(grout, with: .color(.black.opacity(0.28)), lineWidth: line * 1.3)
    }

    /// Big slabs with thin veins running through them.
    private func drawMarble(_ context: inout GraphicsContext, box: CGRect, seed: Int, line: CGFloat) {
        let size = cell * 1.2
        var joints = Path()
        var veins = Path()
        var row = 0
        var y = box.minY
        while y < box.maxY {
            var column = 0
            var x = box.minX
            while x < box.maxX {
                let slab = CGRect(x: x, y: y, width: size, height: size)
                let tint = Self.noise(seed, row, column + 80)
                context.fill(Path(slab), with: .color(Color.white.opacity(0.08 + tint * 0.14)))
                joints.addRect(slab)
                for vein in 0..<2 {
                    var point = CGPoint(x: x + Self.noise(seed, row * 31 + column, vein + 90) * size, y: y)
                    veins.move(to: point)
                    for step in 0..<4 {
                        point.x += (Self.noise(seed, row * 31 + column, vein * 10 + step + 100) - 0.5) * size * 0.5
                        point.y += size / 4
                        veins.addLine(to: point)
                    }
                }
                x += size
                column += 1
            }
            y += size
            row += 1
        }
        context.stroke(veins, with: .color(.gray.opacity(0.35)), lineWidth: line)
        context.stroke(joints, with: .color(.black.opacity(0.22)), lineWidth: line * 1.2)
    }

    /// Round stones in rows, every row shifted against the one before.
    private func drawCobbles(_ context: inout GraphicsContext, box: CGRect, seed: Int, line: CGFloat) {
        let size = cell * 0.3
        var outlines = Path()
        var row = 0
        var y = box.minY
        while y < box.maxY {
            var column = 0
            var x = box.minX - (row % 2 == 0 ? 0 : size / 2)
            while x < box.maxX {
                let jitterX = (Self.noise(seed, row, column + 120) - 0.5) * size * 0.2
                let jitterY = (Self.noise(seed, row, column + 121) - 0.5) * size * 0.2
                let stone = CGRect(x: x + jitterX, y: y + jitterY, width: size * 0.92, height: size * 0.88)
                let tint = Self.noise(seed, row, column + 122)
                context.fill(Path(ellipseIn: stone), with: .color((tint < 0.5 ? Color.black : Color.white).opacity(0.04 + tint * 0.1)))
                outlines.addEllipse(in: stone)
                x += size
                column += 1
            }
            y += size * 0.9
            row += 1
        }
        context.stroke(outlines, with: .color(.black.opacity(0.28)), lineWidth: line)
    }

    /// Trodden earth: soft dark and light patches, fine grit and a few stones.
    private func drawEarth(_ context: inout GraphicsContext, box: CGRect, seed: Int, line: CGFloat) {
        let squares = box.width * box.height / (cell * cell)
        for index in 0..<min(Int(squares * 1.5), 160) {
            let size = cell * (0.5 + Self.noise(seed, index, 130) * 1.1)
            let patch = CGRect(
                x: box.minX + Self.noise(seed, index, 131) * box.width - size / 2,
                y: box.minY + Self.noise(seed, index, 132) * box.height - size / 2,
                width: size, height: size * (0.6 + Self.noise(seed, index, 133) * 0.5)
            )
            let isDark = Self.noise(seed, index, 134) < 0.55
            context.fill(Path(ellipseIn: patch), with: .color((isDark ? Color.black : Color.white).opacity(0.04 + Self.noise(seed, index, 135) * 0.05)))
        }
        var grit = Path()
        var stones = Path()
        for index in 0..<min(Int(squares * 14), 900) {
            let size = cell * (0.015 + Self.noise(seed, index, 136) * 0.03)
            let spot = CGRect(
                x: box.minX + Self.noise(seed, index, 137) * box.width,
                y: box.minY + Self.noise(seed, index, 138) * box.height,
                width: size, height: size
            )
            if index % 25 == 0 { stones.addEllipse(in: spot.insetBy(dx: -size, dy: -size * 0.7)) } else { grit.addEllipse(in: spot) }
        }
        context.fill(grit, with: .color(.black.opacity(0.22)))
        context.fill(stones, with: .color(.gray.opacity(0.4)))
        context.stroke(stones, with: .color(.black.opacity(0.3)), lineWidth: line * 0.8)
    }

    /// Rough rock: dark specks and hairline cracks scattered over the floor.
    private func drawRock(_ context: inout GraphicsContext, box: CGRect, seed: Int, line: CGFloat) {
        let squares = box.width * box.height / (cell * cell)
        let specks = min(Int(squares * 9), 600)
        var dots = Path()
        var lights = Path()
        for index in 0..<specks {
            let point = CGPoint(
                x: box.minX + Self.noise(seed, index, 6) * box.width,
                y: box.minY + Self.noise(seed, index, 7) * box.height
            )
            let size = cell * (0.03 + Self.noise(seed, index, 8) * 0.08)
            let speck = CGRect(x: point.x, y: point.y, width: size, height: size * (0.6 + Self.noise(seed, index, 9) * 0.6))
            if index % 3 == 0 { lights.addEllipse(in: speck) } else { dots.addEllipse(in: speck) }
        }
        context.fill(dots, with: .color(.black.opacity(0.14)))
        context.fill(lights, with: .color(.white.opacity(0.10)))
        var cracks = Path()
        for index in 0..<min(Int(squares / 2), 60) {
            var point = CGPoint(
                x: box.minX + Self.noise(seed, index, 10) * box.width,
                y: box.minY + Self.noise(seed, index, 11) * box.height
            )
            cracks.move(to: point)
            for step in 0..<3 {
                point.x += (Self.noise(seed, index, 20 + step) - 0.5) * cell * 0.6
                point.y += (Self.noise(seed, index, 30 + step) - 0.5) * cell * 0.6
                cracks.addLine(to: point)
            }
        }
        context.stroke(cracks, with: .color(.black.opacity(0.2)), lineWidth: line)
    }
}

extension MapGeneratorFloorPlanView {
    // MARK: - Furniture

    /// Every piece from above: its shadow, its material with the texture of its entry, and what makes it a bed, a chair or a
    /// barrel.
    private func drawFurniture(_ context: inout GraphicsContext) {
        let brush = MapGeneratorTextureBrush(cell: cell * 0.5)
        let line = max(1, cell * 0.02)
        let outline = Color(red: 0.12, green: 0.08, blue: 0.05)
        // Carpets lie on the floor under everything else.
        // The treads and the ladder of stairs are drawn with the stairs.
        for item in layout.furniture.sorted(by: { $0.kind.isFlat && !$1.kind.isFlat }) where item.kind != .step && item.kind != .ladder {
            let box = CGRect(x: -item.width / 2, y: -item.depth / 2, width: item.width, height: item.depth)
            let shape = item.kind.isRound ? Path(ellipseIn: box) : Path(roundedRect: box, cornerRadius: min(item.width, item.depth) * 0.06)
            let turn = CGAffineTransform(translationX: item.center.x, y: item.center.y).rotated(by: item.angle)
            // The shadow falls to the lower right whichever way the piece is turned.
            let shadow = CGAffineTransform(translationX: line * 2, y: line * 2)
            if !item.kind.isFlat { context.fill(shape.applying(turn.concatenating(shadow)), with: .color(.black.opacity(0.3))) }
            var layer = context
            layer.translateBy(x: item.center.x, y: item.center.y)
            layer.rotate(by: .radians(Double(item.angle)))
            layer.fill(shape, with: .color(item.texture.baseColor))
            // Wood a shade darker than the floor it stands on, so that it stands out of it.
            if item.texture != .marble, !item.kind.isFlat { layer.fill(shape, with: .color(.black.opacity(0.18))) }
            var inner = layer
            inner.clip(to: shape)
            brush.draw(item.texture, in: &inner, box: box, seed: MapGeneratorTextureBrush.seed(of: item.id), line: brush.line)
            drawDetails(of: item, in: &inner, box: box, line: line)
            layer.stroke(shape, with: .color(outline.opacity(0.85)), lineWidth: line)
        }
    }

    /// What marks the piece, in its own turned space: its back is at the top of `box`.
    private func drawDetails(of item: RoomScanLayout.Furnishing, in context: inout GraphicsContext, box: CGRect, line: CGFloat) {
        let dark = Color.black.opacity(0.35)
        let seed = MapGeneratorTextureBrush.seed(of: item.id)
        switch item.kind {
        case .chair, .armchair:
            context.fill(Path(CGRect(x: box.minX, y: box.minY, width: box.width, height: box.height * 0.24)), with: .color(dark))
            if item.kind == .armchair {
                context.fill(Path(CGRect(x: box.minX, y: box.minY, width: box.width * 0.16, height: box.height)), with: .color(dark))
                context.fill(Path(CGRect(x: box.maxX - box.width * 0.16, y: box.minY, width: box.width * 0.16, height: box.height)), with: .color(dark))
            }
        case .stool:
            context.stroke(Path(ellipseIn: box.insetBy(dx: box.width * 0.15, dy: box.height * 0.15)), with: .color(dark), lineWidth: line)
        case .throne:
            context.fill(Path(CGRect(x: box.minX, y: box.minY, width: box.width, height: box.height * 0.2)), with: .color(dark))
            context.fill(Path(CGRect(x: box.minX, y: box.minY, width: box.width * 0.16, height: box.height)), with: .color(dark))
            context.fill(Path(CGRect(x: box.maxX - box.width * 0.16, y: box.minY, width: box.width * 0.16, height: box.height)), with: .color(dark))
        case .strawSack, .hammock, .cradle:
            // A sack of straw, a sling between two posts, a basket on rockers: an inner outline and a few strokes across.
            let inner = box.insetBy(dx: box.width * 0.12, dy: box.height * 0.06)
            context.stroke(Path(roundedRect: inner, cornerRadius: min(inner.width, inner.height) * 0.4), with: .color(.black.opacity(0.4)), lineWidth: line)
            var strokes = Path()
            for level in 1..<4 {
                let y = inner.minY + inner.height * Double(level) / 4
                strokes.move(to: CGPoint(x: inner.minX + inner.width * 0.15, y: y))
                strokes.addLine(to: CGPoint(x: inner.maxX - inner.width * 0.15, y: y))
            }
            context.stroke(strokes, with: .color(.black.opacity(0.25)), lineWidth: line)
        case .bed, .childBed, .doubleBed, .bunkBed, .canopyBed:
            let blankets = [Color(red: 0.55, green: 0.15, blue: 0.15), Color(red: 0.18, green: 0.30, blue: 0.50), Color(red: 0.2, green: 0.4, blue: 0.25)]
            let blanket = CGRect(x: box.minX, y: box.minY + box.height * 0.36, width: box.width, height: box.height * 0.64)
            context.fill(Path(blanket), with: .color(blankets[seed % blankets.count].opacity(0.7)))
            let pillow = CGRect(x: box.minX + box.width * 0.12, y: box.minY + box.height * 0.06, width: box.width * 0.76, height: box.height * 0.2)
            context.fill(Path(roundedRect: pillow, cornerRadius: pillow.height * 0.3), with: .color(.white.opacity(0.85)))
            context.stroke(Path(roundedRect: pillow, cornerRadius: pillow.height * 0.3), with: .color(.black.opacity(0.4)), lineWidth: line)
            var fold = Path()
            fold.move(to: CGPoint(x: box.minX, y: blanket.minY))
            fold.addLine(to: CGPoint(x: box.maxX, y: blanket.minY))
            context.stroke(fold, with: .color(.black.opacity(0.4)), lineWidth: line)
        case .crate:
            context.stroke(Path(box.insetBy(dx: box.width * 0.1, dy: box.height * 0.1)), with: .color(.black.opacity(0.4)), lineWidth: line)
            var cross = Path()
            cross.move(to: CGPoint(x: box.minX, y: box.minY))
            cross.addLine(to: CGPoint(x: box.maxX, y: box.maxY))
            cross.move(to: CGPoint(x: box.maxX, y: box.minY))
            cross.addLine(to: CGPoint(x: box.minX, y: box.maxY))
            context.stroke(cross, with: .color(.black.opacity(0.3)), lineWidth: line)
        case .chest, .coffer, .largeChest:
            var lid = Path()
            lid.move(to: CGPoint(x: box.minX, y: box.minY + box.height * 0.38))
            lid.addLine(to: CGPoint(x: box.maxX, y: box.minY + box.height * 0.38))
            context.stroke(lid, with: .color(.black.opacity(0.5)), lineWidth: line)
            context.fill(Path(CGRect(x: box.midX - box.width * 0.04, y: box.minY + box.height * 0.3, width: box.width * 0.08, height: box.height * 0.2)), with: .color(Color(red: 0.8, green: 0.65, blue: 0.2)))
        case .bookcase:
            var books = Path()
            let step = max(line * 2, box.width / 12)
            var x = box.minX + step
            while x < box.maxX - step / 2 {
                books.move(to: CGPoint(x: x, y: box.minY))
                books.addLine(to: CGPoint(x: x, y: box.maxY))
                x += step
            }
            context.stroke(books, with: .color(dark), lineWidth: max(line, step * 0.45))
        case .altar, .sarcophagus:
            let lid = box.insetBy(dx: box.width * 0.12, dy: box.height * 0.08)
            context.stroke(Path(roundedRect: lid, cornerRadius: min(lid.width, lid.height) * 0.1), with: .color(.black.opacity(0.4)), lineWidth: line)
            if item.kind == .sarcophagus {
                var cross = Path()
                cross.move(to: CGPoint(x: box.midX, y: lid.minY + lid.height * 0.1))
                cross.addLine(to: CGPoint(x: box.midX, y: lid.minY + lid.height * 0.5))
                cross.move(to: CGPoint(x: box.midX - box.width * 0.18, y: lid.minY + lid.height * 0.2))
                cross.addLine(to: CGPoint(x: box.midX + box.width * 0.18, y: lid.minY + lid.height * 0.2))
                context.stroke(cross, with: .color(.black.opacity(0.4)), lineWidth: line)
            }
        case .roundTable, .smallRoundTable, .barrel, .keg, .largeBarrel:
            let isBarrel = item.kind == .barrel || item.kind == .keg || item.kind == .largeBarrel
            let ring = box.insetBy(dx: box.width * (isBarrel ? 0.18 : 0.12), dy: box.height * (isBarrel ? 0.18 : 0.12))
            context.stroke(Path(ellipseIn: ring), with: .color(.black.opacity(0.4)), lineWidth: line)
            if isBarrel {
                var staves = Path()
                staves.move(to: CGPoint(x: box.minX, y: box.midY))
                staves.addLine(to: CGPoint(x: box.maxX, y: box.midY))
                staves.move(to: CGPoint(x: box.midX, y: box.minY))
                staves.addLine(to: CGPoint(x: box.midX, y: box.maxY))
                context.stroke(staves, with: .color(.black.opacity(0.3)), lineWidth: line)
            }
        case .counter:
            context.stroke(Path(box.insetBy(dx: box.width * 0.02, dy: box.height * 0.18)), with: .color(.black.opacity(0.3)), lineWidth: line)
        case .table, .smallTable, .longTable, .workbench, .bench, .step, .ladder:
            break
        case .desk:
            // The drawers under one end.
            context.stroke(Path(CGRect(x: box.minX + box.width * 0.04, y: box.minY + box.height * 0.1, width: box.width * 0.3, height: box.height * 0.8)), with: .color(.black.opacity(0.35)), lineWidth: line)
        case .carpet, .runner, .furRug:
            context.stroke(Path(box.insetBy(dx: box.width * 0.07, dy: box.height * 0.1)), with: .color(Color(red: 0.95, green: 0.8, blue: 0.4).opacity(0.6)), lineWidth: line * 1.4)
        case .roundCarpet:
            context.stroke(Path(ellipseIn: box.insetBy(dx: box.width * 0.1, dy: box.height * 0.1)), with: .color(Color(red: 0.95, green: 0.8, blue: 0.4).opacity(0.6)), lineWidth: line * 1.4)
        case .weaponRack:
            var bars = Path()
            for level in 1..<3 {
                let y = box.minY + box.height * Double(level) / 3
                bars.move(to: CGPoint(x: box.minX + box.width * 0.05, y: y))
                bars.addLine(to: CGPoint(x: box.maxX - box.width * 0.05, y: y))
            }
            context.stroke(bars, with: .color(.black.opacity(0.5)), lineWidth: line * 1.5)
        case .cupboard, .shelf, .wardrobe, .dresser, .wallShelf:
            // The doors of a cupboard, the boards of a shelf.
            var lines = Path()
            if item.kind == .cupboard || item.kind == .wardrobe || item.kind == .dresser {
                lines.move(to: CGPoint(x: box.midX, y: box.minY))
                lines.addLine(to: CGPoint(x: box.midX, y: box.maxY))
            } else {
                for level in 1..<3 {
                    let y = box.minY + box.height * Double(level) / 3
                    lines.move(to: CGPoint(x: box.minX, y: y))
                    lines.addLine(to: CGPoint(x: box.maxX, y: y))
                }
            }
            context.stroke(lines, with: .color(.black.opacity(0.4)), lineWidth: line)
            context.fill(Path(CGRect(x: box.midX - box.width * 0.07, y: box.maxY - box.height * 0.3, width: box.width * 0.04, height: box.height * 0.2)), with: .color(Color(red: 0.8, green: 0.65, blue: 0.2)))
        case .fireplace:
            // Stone around a hearth with embers.
            let hearth = CGRect(x: box.minX + box.width * 0.2, y: box.minY + box.height * 0.2, width: box.width * 0.6, height: box.height * 0.8)
            context.fill(Path(hearth), with: .color(Color(red: 0.15, green: 0.1, blue: 0.08)))
            var flames = Path()
            for index in 0..<5 {
                let x = hearth.minX + hearth.width * (0.12 + Double(index) * 0.19)
                flames.move(to: CGPoint(x: x, y: hearth.maxY - hearth.height * 0.1))
                flames.addQuadCurve(to: CGPoint(x: x, y: hearth.midY - hearth.height * (index % 2 == 0 ? 0.0 : 0.15)), control: CGPoint(x: x + hearth.width * 0.06, y: hearth.midY + hearth.height * 0.2))
            }
            context.stroke(flames, with: .color(Color(red: 1.0, green: 0.55, blue: 0.12)), lineWidth: line * 2.2)
        case .stove:
            for index in 0..<2 {
                let plate = CGRect(x: box.minX + box.width * (0.12 + Double(index) * 0.42), y: box.minY + box.height * 0.2, width: box.width * 0.34, height: box.height * 0.6)
                context.fill(Path(ellipseIn: plate), with: .color(.black.opacity(0.6)))
            }
        case .cauldron:
            let rim = box.insetBy(dx: box.width * 0.1, dy: box.height * 0.1)
            context.fill(Path(ellipseIn: rim), with: .color(.black.opacity(0.75)))
            context.fill(Path(ellipseIn: rim.insetBy(dx: rim.width * 0.12, dy: rim.height * 0.12)), with: .color(Color(red: 0.3, green: 0.65, blue: 0.35).opacity(0.8)))
        case .washstand:
            context.fill(Path(ellipseIn: box.insetBy(dx: box.width * 0.15, dy: box.height * 0.2)), with: .color(Color(red: 0.7, green: 0.85, blue: 0.95).opacity(0.9)))
        case .toilet:
            context.fill(Path(CGRect(x: box.minX, y: box.minY, width: box.width, height: box.height * 0.28)), with: .color(.white.opacity(0.7)))
            context.fill(Path(ellipseIn: CGRect(x: box.minX + box.width * 0.1, y: box.minY + box.height * 0.3, width: box.width * 0.8, height: box.height * 0.65)), with: .color(.white.opacity(0.85)))
        case .bathtub:
            let water = box.insetBy(dx: box.width * 0.08, dy: box.height * 0.14)
            context.fill(Path(roundedRect: water, cornerRadius: water.height * 0.4), with: .color(Color(red: 0.55, green: 0.78, blue: 0.92).opacity(0.9)))
        default:
            // The other pieces are drawn from the solids they are made of.
            drawSolids(of: item.kind, in: &context, box: box, line: line)
        }
    }

    /// The solids of a piece seen from above, the highest last: its legs vanish under its top, its back and its arms show.
    private func drawSolids(of kind: MapFurnitureKind, in context: inout GraphicsContext, box: CGRect, line: CGFloat) {
        let size = kind.nominalSize
        guard size.width > 0, size.depth > 0, size.height > 0 else { return }
        for part in kind.parts.sorted(by: { $0.top < $1.top }) {
            let rectangle = CGRect(
                x: box.midX + part.minX / size.width * box.width, y: box.midY + part.minY / size.depth * box.height,
                width: (part.maxX - part.minX) / size.width * box.width, height: (part.maxY - part.minY) / size.depth * box.height
            )
            let path = part.isRound ? Path(ellipseIn: rectangle) : Path(rectangle)
            context.fill(path, with: .color(.black.opacity(0.22 * (1 - part.top / size.height))))
            context.stroke(path, with: .color(.black.opacity(0.4)), lineWidth: line * 0.7)
        }
    }

    /// Lines every square, only on the floors, in step with the corners of the rooms of each floor.
    private func drawGrid(_ context: inout GraphicsContext) {
        var union = Path()
        for room in layout.rooms where room.outline.count >= 3 { union.addPath(path(of: room)) }
        var gridContext = context
        if picture.structure == .cave {
            gridContext.clip(to: caveFloorPath(), style: FillStyle(eoFill: true))
        } else {
            gridContext.clip(to: union)
        }
        let lineWidth = max(1, cell * 0.02)
        for (_, rooms) in Dictionary(grouping: layout.rooms.filter { $0.outline.count >= 3 }, by: \.story) {
            guard let anchor = rooms.first?.outline.first else { continue }
            let points = rooms.flatMap(\.outline)
            guard let minX = points.map(\.x).min(), let maxX = points.map(\.x).max(),
                  let minY = points.map(\.y).min(), let maxY = points.map(\.y).max() else { continue }
            var grid = Path()
            var x = anchor.x - ((anchor.x - minX) / cell).rounded(.up) * cell
            while x <= maxX + 0.5 {
                grid.move(to: CGPoint(x: x, y: minY))
                grid.addLine(to: CGPoint(x: x, y: maxY))
                x += cell
            }
            var y = anchor.y - ((anchor.y - minY) / cell).rounded(.up) * cell
            while y <= maxY + 0.5 {
                grid.move(to: CGPoint(x: minX, y: y))
                grid.addLine(to: CGPoint(x: maxX, y: y))
                y += cell
            }
            gridContext.stroke(grid, with: .color(.black.opacity(0.13)), lineWidth: lineWidth)
        }
    }

    /// Steps across the room of a stair, along its longer side.
    private func drawStairs(_ context: inout GraphicsContext) {
        for room in layout.rooms where picture.stairIds.contains(room.id) && room.outline.count >= 3 {
            let xs = room.outline.map(\.x)
            let ys = room.outline.map(\.y)
            guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { continue }
            let box = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
            let stair = picture.stairs[room.id]
            // Without what the generator knew about the stairs, they are straight treads along the long side of the room.
            let resolved = stair ?? MapGeneratedStair(direction: .up, entry: box.width >= box.height ? .west : .north)
            let stairLayout = resolved.layout(in: box, cell: cell)
            let count = stairLayout.levelCount
            var steps = Path()
            for tread in stairLayout.treads {
                let rect = CGRect(x: -tread.width / 2, y: -tread.depth / 2, width: tread.width, height: tread.depth)
                let turn = CGAffineTransform(translationX: tread.center.x, y: tread.center.y).rotated(by: tread.angle)
                let outline = Path(rect).applying(turn)
                if stair != nil {
                    // Light for the high steps, dark for the low ones; the stairs look the same from above and from below.
                    let height = Double(tread.level) / Double(count)
                    context.fill(outline, with: .color(Color.white.opacity(0.05 + height * 0.35)))
                }
                steps.addPath(outline)
            }
            context.stroke(steps, with: .color(.black.opacity(0.45)), lineWidth: max(1, cell * 0.03))
            if let ladder = stairLayout.ladder { drawLadder(ladder, in: &context) }
            if let stair { drawStairIndicator(stair, guide: stairLayout.guide, in: &context) }
        }
    }

    /// A ladder from above: two rails with the rungs between them, laid out from the wall into the room.
    private func drawLadder(_ ladder: MapGeneratorStairLadder, in context: inout GraphicsContext) {
        let length = cell * 0.8
        let line = max(1, cell * 0.03)
        var layer = context
        layer.translateBy(x: ladder.center.x, y: ladder.center.y)
        layer.rotate(by: .radians(Double(ladder.angle)))
        // The back, at the top of the turned piece, is against the wall.
        let box = CGRect(x: -ladder.width / 2, y: -ladder.depth / 2, width: ladder.width, height: length)
        layer.fill(Path(box), with: .color(Color(red: 0.55, green: 0.38, blue: 0.2).opacity(0.85)))
        var rungs = Path()
        var y = box.minY + length * 0.12
        while y < box.maxY - length * 0.05 {
            rungs.move(to: CGPoint(x: box.minX, y: y))
            rungs.addLine(to: CGPoint(x: box.maxX, y: y))
            y += length / 6
        }
        layer.stroke(rungs, with: .color(.black.opacity(0.6)), lineWidth: line)
        var rails = Path()
        rails.move(to: CGPoint(x: box.minX + line / 2, y: box.minY))
        rails.addLine(to: CGPoint(x: box.minX + line / 2, y: box.maxY))
        rails.move(to: CGPoint(x: box.maxX - line / 2, y: box.minY))
        rails.addLine(to: CGPoint(x: box.maxX - line / 2, y: box.maxY))
        layer.stroke(rails, with: .color(.black.opacity(0.8)), lineWidth: line * 1.6)
    }

    /// An arrow along the stairs in the way one walks, with the word "Up" or "Down" next to it.
    private func drawStairIndicator(_ stair: MapGeneratedStair, guide: [CGPoint], in context: inout GraphicsContext) {
        guard guide.count >= 2, let tip = guide.last, let before = guide.dropLast().last, let start = guide.first else { return }
        let length = hypot(tip.x - before.x, tip.y - before.y)
        guard length > 0 else { return }
        let direction = CGVector(dx: (tip.x - before.x) / length, dy: (tip.y - before.y) / length)
        let head = cell * 0.2
        let side = CGVector(dx: -direction.dy, dy: direction.dx)
        // The arrow follows the way one walks, round the corner of an L or round the post of a spiral.
        var arrow = Path()
        arrow.move(to: start)
        for point in guide.dropFirst() { arrow.addLine(to: point) }
        arrow.move(to: CGPoint(x: tip.x - direction.dx * head + side.dx * head * 0.7, y: tip.y - direction.dy * head + side.dy * head * 0.7))
        arrow.addLine(to: tip)
        arrow.addLine(to: CGPoint(x: tip.x - direction.dx * head - side.dx * head * 0.7, y: tip.y - direction.dy * head - side.dy * head * 0.7))
        let color: Color = stair.direction == .up ? Color(red: 0.1, green: 0.45, blue: 0.2) : Color(red: 0.7, green: 0.2, blue: 0.1)
        context.stroke(arrow, with: .color(.white.opacity(0.9)), style: StrokeStyle(lineWidth: cell * 0.1, lineCap: .round, lineJoin: .round))
        context.stroke(arrow, with: .color(color), style: StrokeStyle(lineWidth: cell * 0.05, lineCap: .round, lineJoin: .round))
        // The word at the low end of the stairs: behind the start of the arrow going up, past the tip of the arrow going down (the
        // arrow starts at the highest end, at the wall).
        let label = stair.direction == .up ? MapGeneratorLanguage.text("Up") : MapGeneratorLanguage.text("Down")
        let next = guide[1]
        let along = hypot(next.x - start.x, next.y - start.y)
        let back = along > 0 ? CGVector(dx: (next.x - start.x) / along, dy: (next.y - start.y) / along) : direction
        let point = stair.direction == .up ? start : tip
        let outward = stair.direction == .up ? CGVector(dx: -back.dx, dy: -back.dy) : direction
        let at = CGPoint(x: point.x + outward.dx * cell * 0.08, y: point.y + outward.dy * cell * 0.08)
        var text = context.resolve(Text(label).font(.system(size: cell * 0.24, weight: .bold)).foregroundColor(color))
        text.shading = .color(color)
        // The word lies beyond the end of the arrow it is put at, whichever way the arrow points.
        let anchor: UnitPoint = abs(outward.dx) >= abs(outward.dy) ? (outward.dx > 0 ? .leading : .trailing) : (outward.dy > 0 ? .top : .bottom)
        context.draw(text, at: at, anchor: anchor)
    }

    private func drawWalls(_ context: inout GraphicsContext, palette: Palette) {
        var walls = Path()
        for piece in layout.pieces where piece.kind == .wall {
            walls.move(to: piece.start)
            walls.addLine(to: piece.end)
        }
        let isCave = picture.structure == .cave
        context.stroke(
            walls,
            with: .color(palette.wall),
            style: StrokeStyle(lineWidth: cell * (isCave ? 0.42 : 0.14), lineCap: isCave ? .round : .square, lineJoin: .round)
        )
    }

    private func drawWindows(_ context: inout GraphicsContext) {
        for piece in layout.pieces where piece.kind == .window {
            var line = Path()
            line.move(to: piece.start)
            line.addLine(to: piece.end)
            context.stroke(line, with: .color(Color(white: 0.1)), style: StrokeStyle(lineWidth: cell * 0.2, lineCap: .butt))
            context.stroke(line, with: .color(Color(red: 0.75, green: 0.9, blue: 1)), style: StrokeStyle(lineWidth: cell * 0.1, lineCap: .butt))
        }
    }

    /// A door is a small slab across the wall.
    private func drawDoors(_ context: inout GraphicsContext, palette: Palette) {
        for piece in layout.pieces where piece.kind == .door {
            let dx = piece.end.x - piece.start.x
            let dy = piece.end.y - piece.start.y
            let length = (dx * dx + dy * dy).squareRoot()
            guard length > 0 else { continue }
            let along = CGPoint(x: dx / length, y: dy / length)
            let across = CGPoint(x: -along.y, y: along.x)
            let middle = CGPoint(x: (piece.start.x + piece.end.x) / 2, y: (piece.start.y + piece.end.y) / 2)
            let half = length / 2 * 0.94
            let thickness = cell * 0.16
            var slab = Path()
            slab.move(to: CGPoint(x: middle.x - along.x * half - across.x * thickness, y: middle.y - along.y * half - across.y * thickness))
            slab.addLine(to: CGPoint(x: middle.x + along.x * half - across.x * thickness, y: middle.y + along.y * half - across.y * thickness))
            slab.addLine(to: CGPoint(x: middle.x + along.x * half + across.x * thickness, y: middle.y + along.y * half + across.y * thickness))
            slab.addLine(to: CGPoint(x: middle.x - along.x * half + across.x * thickness, y: middle.y - along.y * half + across.y * thickness))
            slab.closeSubpath()
            context.fill(slab, with: .color(Color(red: 0.55, green: 0.34, blue: 0.16)))
            context.stroke(slab, with: .color(palette.wall), lineWidth: max(1, cell * 0.03))
        }
    }

    private func drawLabels(_ context: inout GraphicsContext, palette: Palette) {
        for room in layout.rooms {
            guard let label = picture.labels[room.id], let spot = labelPoint(of: room) else { continue }
            let text = Text(label)
                .font(.system(size: cell * 0.46, weight: .bold, design: .rounded))
                .foregroundStyle(palette.label)
            context.draw(context.resolve(text), at: spot, anchor: .center)
        }
        // The name of each floor above it, when there are several.
        for (story, rooms) in Dictionary(grouping: layout.rooms.filter { $0.outline.count >= 3 }, by: \.story) {
            guard let title = picture.storyLabels[story],
                  let minX = rooms.flatMap(\.outline).map(\.x).min(),
                  let minY = rooms.flatMap(\.outline).map(\.y).min() else { continue }
            let text = Text(title)
                .font(.system(size: cell * 0.5, weight: .semibold, design: .rounded))
                .foregroundStyle(palette.title)
            context.draw(context.resolve(text), at: CGPoint(x: minX, y: minY - cell * 0.15), anchor: .bottomLeading)
        }
    }

    /// Where the number of a room is written: the middle of its box when that lies inside the room, the average of its
    /// corners otherwise (a hall bent around a corner).
    private func labelPoint(of room: RoomScanLayout.Room) -> CGPoint? {
        guard room.outline.count >= 3 else { return nil }
        let xs = room.outline.map(\.x)
        let ys = room.outline.map(\.y)
        guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { return nil }
        let middle = CGPoint(x: (minX + maxX) / 2, y: (minY + maxY) / 2)
        let shape = path(of: room)
        if shape.contains(middle) { return middle }
        let average = CGPoint(x: xs.reduce(0, +) / CGFloat(xs.count), y: ys.reduce(0, +) / CGFloat(ys.count))
        return shape.contains(average) ? average : room.outline.first
    }
}
