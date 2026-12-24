// @copyright André Trettin

import SwiftUI

// The textures of the present day and the future: concrete and plastics, glass and screens, the plates of a ship.
extension MapGeneratorTextureBrush {
    /// Poured slabs: soft blotches, small pores and a few wide joints.
    func drawConcrete(_ context: inout GraphicsContext, box: CGRect, seed: Int, line: CGFloat) {
        let squares = box.width * box.height / (cell * cell)
        for index in 0..<min(Int(squares * 3), 120) {
            let size = cell * (0.3 + Self.noise(seed, index, 300) * 0.5)
            let blotch = CGRect(
                x: box.minX + Self.noise(seed, index, 301) * box.width - size / 2,
                y: box.minY + Self.noise(seed, index, 302) * box.height - size / 2,
                width: size, height: size * 0.7
            )
            let color: Color = index.isMultiple(of: 2) ? .white : .black
            context.fill(Path(ellipseIn: blotch), with: .color(color.opacity(0.05)))
        }
        var pores = Path()
        for index in 0..<min(Int(squares * 30), 900) {
            let size = cell * (0.008 + Self.noise(seed, index, 303) * 0.015)
            pores.addEllipse(in: CGRect(x: box.minX + Self.noise(seed, index, 304) * box.width, y: box.minY + Self.noise(seed, index, 305) * box.height, width: size, height: size))
        }
        context.fill(pores, with: .color(.black.opacity(0.22)))
        context.stroke(grid(box, step: cell * 2), with: .color(.black.opacity(0.25)), lineWidth: line)
    }

    /// A smooth sheet with fine chips of colour.
    func drawSpeckles(_ context: inout GraphicsContext, box: CGRect, seed: Int, line: CGFloat) {
        let squares = box.width * box.height / (cell * cell)
        var dark = Path()
        var light = Path()
        for index in 0..<min(Int(squares * 60), 1600) {
            let size = cell * (0.012 + Self.noise(seed, index, 310) * 0.02)
            let spot = CGRect(x: box.minX + Self.noise(seed, index, 311) * box.width, y: box.minY + Self.noise(seed, index, 312) * box.height, width: size, height: size)
            if index.isMultiple(of: 2) { dark.addEllipse(in: spot) } else { light.addEllipse(in: spot) }
        }
        context.fill(dark, with: .color(.black.opacity(0.2)))
        context.fill(light, with: .color(.white.opacity(0.4)))
        context.stroke(grid(box, step: cell), with: .color(.black.opacity(0.1)), lineWidth: line)
    }

    /// Flat panels with a narrow gap between them, each a shade of its own.
    func drawPanels(_ context: inout GraphicsContext, box: CGRect, seed: Int, line: CGFloat, size: Double, tone: Double) {
        let side = cell * size
        var seams = Path()
        var row = 0
        var y = box.minY
        while y < box.maxY {
            var column = 0
            var x = box.minX - (row.isMultiple(of: 2) ? 0 : side / 2)
            while x < box.maxX {
                let panel = CGRect(x: x, y: y, width: side, height: side)
                context.fill(Path(panel.insetBy(dx: line, dy: line)), with: .color(.black.opacity(Self.noise(seed, row, column + 320) * tone)))
                seams.addRoundedRect(in: panel.insetBy(dx: line, dy: line), cornerSize: CGSize(width: side * 0.06, height: side * 0.06))
                x += side
                column += 1
            }
            y += side
            row += 1
        }
        context.stroke(seams, with: .color(.black.opacity(0.28)), lineWidth: line)
    }

    /// Round studs in even rows.
    func drawStuds(_ context: inout GraphicsContext, box: CGRect, line: CGFloat) {
        let step = cell * 0.14
        var studs = Path()
        var y = box.minY + step / 2
        while y < box.maxY {
            var x = box.minX + step / 2
            while x < box.maxX {
                studs.addEllipse(in: CGRect(x: x - step * 0.25, y: y - step * 0.25, width: step * 0.5, height: step * 0.5))
                x += step
            }
            y += step
        }
        context.fill(studs, with: .color(.white.opacity(0.1)))
        context.stroke(studs, with: .color(.black.opacity(0.5)), lineWidth: max(0.5, line * 0.6))
    }

    /// Two or three bright stripes across a pane.
    func drawReflections(_ context: inout GraphicsContext, box: CGRect, seed: Int, line: CGFloat) {
        var x = box.minX - box.height
        var index = 0
        while x < box.maxX {
            var stripe = Path()
            stripe.move(to: CGPoint(x: x, y: box.maxY))
            stripe.addLine(to: CGPoint(x: x + box.height, y: box.minY))
            context.stroke(stripe, with: .color(.white.opacity(0.45)), lineWidth: line * (index.isMultiple(of: 2) ? 5 : 2))
            x += cell * (0.5 + Self.noise(seed, index, 330) * 0.6)
            index += 1
        }
        context.stroke(grid(box, step: cell * 2), with: .color(.black.opacity(0.2)), lineWidth: line)
    }

    /// Ribbed metal plates bolted down, for the decks of a ship.
    func drawDeck(_ context: inout GraphicsContext, box: CGRect, seed: Int, line: CGFloat) {
        var ribs = Path()
        var y = box.minY
        while y < box.maxY {
            ribs.move(to: CGPoint(x: box.minX, y: y))
            ribs.addLine(to: CGPoint(x: box.maxX, y: y))
            y += cell * 0.14
        }
        context.stroke(ribs, with: .color(.black.opacity(0.16)), lineWidth: line)
        drawPanels(&context, box: box, seed: seed, line: line * 2, size: 1, tone: 0.14)
        var bolts = Path()
        var boltY = box.minY + cell * 0.1
        while boltY < box.maxY {
            var x = box.minX + cell * 0.1
            while x < box.maxX {
                bolts.addEllipse(in: CGRect(x: x - line, y: boltY - line, width: line * 2, height: line * 2))
                x += cell * 0.5
            }
            boltY += cell * 0.5
        }
        context.fill(bolts, with: .color(.white.opacity(0.4)))
    }

    /// Lines of readout on a dark screen.
    func drawScreen(_ context: inout GraphicsContext, box: CGRect, seed: Int, line: CGFloat) {
        let step = cell * 0.12
        var row = 0
        var y = box.minY + step
        var readout = Path()
        while y < box.maxY {
            var x = box.minX + step
            var column = 0
            while x < box.maxX {
                let length = cell * (0.08 + Self.noise(seed, row, column + 340) * 0.3)
                if Self.noise(seed, row, column + 341) < 0.65 {
                    readout.move(to: CGPoint(x: x, y: y))
                    readout.addLine(to: CGPoint(x: min(x + length, box.maxX), y: y))
                }
                x += length + step
                column += 1
            }
            y += step
            row += 1
        }
        context.stroke(readout, with: .color(Color(red: 0.3, green: 0.9, blue: 0.95).opacity(0.75)), lineWidth: max(1, line * 1.4))
    }

    /// Stitched cushions: a diamond seam over cloth.
    func drawQuilt(_ context: inout GraphicsContext, box: CGRect, line: CGFloat) {
        let step = cell * 0.25
        var seams = Path()
        var x = box.minX - box.height
        while x < box.maxX + box.height {
            seams.move(to: CGPoint(x: x, y: box.minY))
            seams.addLine(to: CGPoint(x: x + box.height, y: box.maxY))
            seams.move(to: CGPoint(x: x, y: box.maxY))
            seams.addLine(to: CGPoint(x: x + box.height, y: box.minY))
            x += step
        }
        context.stroke(seams, with: .color(.black.opacity(0.2)), lineWidth: line)
    }

    /// Small leaves in several greens.
    func drawLeaves(_ context: inout GraphicsContext, box: CGRect, seed: Int, line: CGFloat) {
        let squares = box.width * box.height / (cell * cell)
        for index in 0..<min(Int(squares * 45), 1200) {
            let size = cell * (0.06 + Self.noise(seed, index, 350) * 0.1)
            let leaf = CGRect(
                x: box.minX + Self.noise(seed, index, 351) * box.width - size / 2,
                y: box.minY + Self.noise(seed, index, 352) * box.height - size / 2,
                width: size, height: size * 0.55
            )
            let tone = Self.noise(seed, index, 353)
            context.fill(Path(ellipseIn: leaf), with: .color(Color(red: 0.15 + tone * 0.35, green: 0.35 + tone * 0.4, blue: 0.12 + tone * 0.15).opacity(0.85)))
        }
    }

    private func grid(_ box: CGRect, step: CGFloat) -> Path {
        var path = Path()
        var x = box.minX
        while x < box.maxX {
            path.move(to: CGPoint(x: x, y: box.minY))
            path.addLine(to: CGPoint(x: x, y: box.maxY))
            x += step
        }
        var y = box.minY
        while y < box.maxY {
            path.move(to: CGPoint(x: box.minX, y: y))
            path.addLine(to: CGPoint(x: box.maxX, y: y))
            y += step
        }
        return path
    }
}
