// @copyright André Trettin

import SwiftUI

// The textures that came after the first nine: gravel, sand, dirt, blocks and bricks, wood from light to dark, and metal.
extension MapGeneratorTextureBrush {
    private func shade(_ value: Double, strength: Double) -> Color {
        (value < 0.5 ? Color.black : Color.white).opacity(0.02 + value * strength)
    }

    /// Pebbles of different sizes and greys, packed close; the blue-grey kind has a cold cast.
    func drawGravel(_ context: inout GraphicsContext, box: CGRect, seed: Int, line: CGFloat, isBlue: Bool) {
        let squares = box.width * box.height / (cell * cell)
        var outlines = Path()
        for index in 0..<min(Int(squares * 70), 1800) {
            let size = cell * (0.04 + Self.noise(seed, index, 200) * 0.09)
            let pebble = CGRect(
                x: box.minX + Self.noise(seed, index, 201) * box.width,
                y: box.minY + Self.noise(seed, index, 202) * box.height,
                width: size, height: size * (0.65 + Self.noise(seed, index, 203) * 0.4)
            )
            let tone = Self.noise(seed, index, 204)
            let color: Color = isBlue
                ? Color(red: 0.25 + tone * 0.3, green: 0.32 + tone * 0.3, blue: 0.42 + tone * 0.35)
                : Color(white: 0.35 + tone * 0.5)
            context.fill(Path(ellipseIn: pebble), with: .color(color.opacity(0.55)))
            outlines.addEllipse(in: pebble)
        }
        context.stroke(outlines, with: .color(.black.opacity(0.22)), lineWidth: max(0.5, line * 0.6))
    }

    /// Fine grain with a few soft ripples that the wind leaves.
    func drawSand(_ context: inout GraphicsContext, box: CGRect, seed: Int, line: CGFloat) {
        let squares = box.width * box.height / (cell * cell)
        var grain = Path()
        var light = Path()
        for index in 0..<min(Int(squares * 120), 2600) {
            let size = cell * (0.008 + Self.noise(seed, index, 210) * 0.014)
            let spot = CGRect(
                x: box.minX + Self.noise(seed, index, 211) * box.width,
                y: box.minY + Self.noise(seed, index, 212) * box.height,
                width: size, height: size
            )
            if index % 2 == 0 { grain.addEllipse(in: spot) } else { light.addEllipse(in: spot) }
        }
        context.fill(grain, with: .color(.black.opacity(0.2)))
        context.fill(light, with: .color(.white.opacity(0.35)))
        var ripples = Path()
        var y = box.minY + cell * 0.3
        var row = 0
        while y < box.maxY {
            ripples.move(to: CGPoint(x: box.minX, y: y))
            var x = box.minX
            while x < box.maxX {
                x += cell * 0.4
                ripples.addLine(to: CGPoint(x: x, y: y + (Self.noise(seed, row, Int(x) + 213) - 0.5) * cell * 0.12))
            }
            y += cell * (0.45 + Self.noise(seed, row, 214) * 0.3)
            row += 1
        }
        context.stroke(ripples, with: .color(.black.opacity(0.09)), lineWidth: line)
    }

    /// Loose, dark soil: clods and a few roots and pebbles.
    func drawDirt(_ context: inout GraphicsContext, box: CGRect, seed: Int, line: CGFloat) {
        let squares = box.width * box.height / (cell * cell)
        for index in 0..<min(Int(squares * 9), 260) {
            let size = cell * (0.12 + Self.noise(seed, index, 220) * 0.3)
            let clod = CGRect(
                x: box.minX + Self.noise(seed, index, 221) * box.width - size / 2,
                y: box.minY + Self.noise(seed, index, 222) * box.height - size / 2,
                width: size, height: size * (0.6 + Self.noise(seed, index, 223) * 0.4)
            )
            context.fill(Path(ellipseIn: clod), with: .color(shade(Self.noise(seed, index, 224), strength: 0.2)))
        }
        var roots = Path()
        for index in 0..<min(Int(squares * 1.5), 40) {
            var point = CGPoint(x: box.minX + Self.noise(seed, index, 225) * box.width, y: box.minY + Self.noise(seed, index, 226) * box.height)
            roots.move(to: point)
            for step in 0..<3 {
                point.x += (Self.noise(seed, index, 230 + step) - 0.5) * cell * 0.5
                point.y += (Self.noise(seed, index, 240 + step) - 0.3) * cell * 0.4
                roots.addLine(to: point)
            }
        }
        context.stroke(roots, with: .color(.black.opacity(0.28)), lineWidth: line)
        var grit = Path()
        for index in 0..<min(Int(squares * 12), 500) {
            let size = cell * (0.012 + Self.noise(seed, index, 227) * 0.02)
            grit.addEllipse(in: CGRect(x: box.minX + Self.noise(seed, index, 228) * box.width, y: box.minY + Self.noise(seed, index, 229) * box.height, width: size, height: size))
        }
        context.fill(grit, with: .color(.white.opacity(0.2)))
    }

    /// Large dressed blocks in even courses, every course shifted against the one below, with broad mortar joints.
    func drawBlocks(_ context: inout GraphicsContext, box: CGRect, seed: Int, line: CGFloat) {
        let height = cell * 0.55
        var joints = Path()
        var row = 0
        var y = box.minY
        while y < box.maxY {
            var x = box.minX - Self.noise(seed, row, 250) * cell
            var column = 0
            while x < box.maxX {
                let length = cell * (0.8 + Self.noise(seed, row, column + 251) * 0.5)
                let block = CGRect(x: x, y: y, width: length, height: height)
                context.fill(Path(block.insetBy(dx: line, dy: line)), with: .color(shade(Self.noise(seed ^ 0x33, row, column), strength: 0.14)))
                joints.addRect(block)
                x += length
                column += 1
            }
            y += height
            row += 1
        }
        context.stroke(joints, with: .color(.black.opacity(0.32)), lineWidth: line * 1.8)
    }

    /// Small bricks in a running bond, each a shade of its own.
    func drawBricks(_ context: inout GraphicsContext, box: CGRect, seed: Int, line: CGFloat) {
        let height = cell * 0.17
        let length = cell * 0.4
        var joints = Path()
        var row = 0
        var y = box.minY
        while y < box.maxY {
            var x = box.minX - (row % 2 == 0 ? 0 : length / 2)
            var column = 0
            while x < box.maxX {
                let brick = CGRect(x: x, y: y, width: length, height: height)
                context.fill(Path(brick.insetBy(dx: line * 0.6, dy: line * 0.6)), with: .color(shade(Self.noise(seed, row, column + 260), strength: 0.2)))
                joints.addRect(brick)
                x += length
                column += 1
            }
            y += height
            row += 1
        }
        context.stroke(joints, with: .color(.white.opacity(0.3)), lineWidth: max(1, line * 1.2))
    }

    /// Boards of one width along the room, each with its own tint, and the grain along them.
    func drawBoards(_ context: inout GraphicsContext, box: CGRect, seed: Int, line: CGFloat, width: Double, grain: Double) {
        let boardWidth = cell * width
        var seams = Path()
        var joints = Path()
        var grains = Path()
        var row = 0
        var y = box.minY
        while y < box.maxY {
            let tint = Self.noise(seed, row, 270)
            context.fill(Path(CGRect(x: box.minX, y: y, width: box.width, height: boardWidth)), with: .color(shade(tint, strength: 0.12)))
            seams.move(to: CGPoint(x: box.minX, y: y))
            seams.addLine(to: CGPoint(x: box.maxX, y: y))
            var x = box.minX + Self.noise(seed, row, 271) * cell * 2
            while x < box.maxX {
                joints.move(to: CGPoint(x: x, y: y))
                joints.addLine(to: CGPoint(x: x, y: y + boardWidth))
                x += cell * (1.4 + Self.noise(seed, row, Int(x) + 272))
            }
            for stripe in 1..<4 {
                let offset = boardWidth * Double(stripe) / 4 + (Self.noise(seed, row, stripe + 273) - 0.5) * boardWidth * 0.1
                grains.move(to: CGPoint(x: box.minX, y: y + offset))
                var grainX = box.minX
                while grainX < box.maxX {
                    grainX += cell * 0.5
                    grains.addLine(to: CGPoint(x: grainX, y: y + offset + (Self.noise(seed, row * 7 + stripe, Int(grainX) + 274) - 0.5) * boardWidth * 0.08))
                }
            }
            y += boardWidth
            row += 1
        }
        context.stroke(grains, with: .color(.black.opacity(grain)), lineWidth: max(0.5, line * 0.6))
        context.stroke(seams, with: .color(.black.opacity(0.3)), lineWidth: line)
        context.stroke(joints, with: .color(.black.opacity(0.3)), lineWidth: line)
    }

    /// Square plates, riveted at their corners; copper turns green in streaks.
    func drawPlates(_ context: inout GraphicsContext, box: CGRect, seed: Int, line: CGFloat, size: Double, patina: Double) {
        let plateSize = cell * size
        var seams = Path()
        var rivets = Path()
        var row = 0
        var y = box.minY
        while y < box.maxY {
            var column = 0
            var x = box.minX
            while x < box.maxX {
                let plate = CGRect(x: x, y: y, width: plateSize, height: plateSize)
                context.fill(Path(plate.insetBy(dx: line, dy: line)), with: .color(shade(Self.noise(seed, row, column + 280), strength: 0.16)))
                if patina > 0, Self.noise(seed, row, column + 281) < patina {
                    let streak = CGRect(x: x + plateSize * Self.noise(seed, row, column + 282) * 0.7, y: y, width: plateSize * 0.12, height: plateSize * (0.4 + Self.noise(seed, row, column + 283) * 0.5))
                    context.fill(Path(streak), with: .color(Color(red: 0.25, green: 0.6, blue: 0.5).opacity(0.35)))
                }
                seams.addRect(plate)
                let inset = plateSize * 0.08
                for corner in [CGPoint(x: x + inset, y: y + inset), CGPoint(x: x + plateSize - inset, y: y + inset),
                               CGPoint(x: x + inset, y: y + plateSize - inset), CGPoint(x: x + plateSize - inset, y: y + plateSize - inset)] {
                    rivets.addEllipse(in: CGRect(x: corner.x - line * 1.3, y: corner.y - line * 1.3, width: line * 2.6, height: line * 2.6))
                }
                x += plateSize
                column += 1
            }
            y += plateSize
            row += 1
        }
        context.stroke(seams, with: .color(.black.opacity(0.45)), lineWidth: line * 1.4)
        context.fill(rivets, with: .color(.white.opacity(0.35)))
        context.stroke(rivets, with: .color(.black.opacity(0.4)), lineWidth: max(0.5, line * 0.5))
    }

    /// Woven cloth: a fine grid of threads, with a pattern of diamonds in a darker band along the edge.
    func drawWeave(_ context: inout GraphicsContext, box: CGRect, seed: Int, line: CGFloat) {
        let step = cell * 0.06
        var threads = Path()
        var x = box.minX
        while x < box.maxX {
            threads.move(to: CGPoint(x: x, y: box.minY))
            threads.addLine(to: CGPoint(x: x, y: box.maxY))
            x += step
        }
        var y = box.minY
        while y < box.maxY {
            threads.move(to: CGPoint(x: box.minX, y: y))
            threads.addLine(to: CGPoint(x: box.maxX, y: y))
            y += step
        }
        context.stroke(threads, with: .color(.black.opacity(0.1)), lineWidth: max(0.5, line * 0.4))
        let diamond = cell * 0.3
        var diamonds = Path()
        var column = 0
        var cursor = box.minX + diamond / 2
        while cursor < box.maxX {
            let middleY = box.minY + (box.height > diamond * 3 ? diamond * 0.6 : box.height / 2)
            diamonds.move(to: CGPoint(x: cursor, y: middleY - diamond / 2))
            diamonds.addLine(to: CGPoint(x: cursor + diamond / 2, y: middleY))
            diamonds.addLine(to: CGPoint(x: cursor, y: middleY + diamond / 2))
            diamonds.addLine(to: CGPoint(x: cursor - diamond / 2, y: middleY))
            diamonds.closeSubpath()
            cursor += diamond * 1.2
            column += 1
        }
        context.stroke(diamonds, with: .color(Color(red: 0.95, green: 0.8, blue: 0.4).opacity(0.5)), lineWidth: line * 1.3)
    }

    /// Anti-slip steel: short raised bars, crossed on every other row.
    func drawTread(_ context: inout GraphicsContext, box: CGRect, seed: Int, line: CGFloat) {
        let step = cell * 0.16
        var bars = Path()
        var highlights = Path()
        var row = 0
        var y = box.minY
        while y < box.maxY {
            var column = 0
            var x = box.minX + (row % 2 == 0 ? 0 : step)
            while x < box.maxX {
                let isRising = (row + column) % 2 == 0
                let from = CGPoint(x: x, y: isRising ? y + step * 0.8 : y)
                let to = CGPoint(x: x + step * 0.8, y: isRising ? y : y + step * 0.8)
                bars.move(to: from)
                bars.addLine(to: to)
                highlights.move(to: CGPoint(x: from.x + line, y: from.y))
                highlights.addLine(to: CGPoint(x: to.x + line, y: to.y))
                x += step * 2
                column += 1
            }
            y += step
            row += 1
        }
        context.stroke(bars, with: .color(.black.opacity(0.32)), lineWidth: max(1, line * 1.6))
        context.stroke(highlights, with: .color(.white.opacity(0.4)), lineWidth: max(0.5, line * 0.7))
        // Plates of the sheet.
        var seams = Path()
        var x = box.minX
        while x < box.maxX {
            seams.move(to: CGPoint(x: x, y: box.minY))
            seams.addLine(to: CGPoint(x: x, y: box.maxY))
            x += cell * 1.5
        }
        context.stroke(seams, with: .color(.black.opacity(0.35)), lineWidth: line * 1.3)
    }
}
