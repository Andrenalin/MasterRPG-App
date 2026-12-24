// @copyright André Trettin

import SwiftUI

// The roofs of villages and cities, and the plaster and timber of their walls. A picture of these textures repeats without a
// seam, so every pattern fits a whole number of times into a square of the plan.
extension MapGeneratorTextureBrush {
    /// Overlapping rows of tiles, slates or shingles, every row shifted by half a piece.
    func drawRows(_ context: inout GraphicsContext, box: CGRect, seed: Int, line: CGFloat, height: Double, width: Double, isRound: Bool) {
        let rowHeight = cell / CGFloat(max(1, (1 / height).rounded()))
        let pieceWidth = cell / CGFloat(max(1, (1 / width).rounded()))
        var row = 0
        var y = box.minY
        while y < box.maxY {
            var x = box.minX - (row.isMultiple(of: 2) ? 0 : pieceWidth / 2)
            var column = 0
            while x < box.maxX {
                let piece = CGRect(x: x, y: y, width: pieceWidth, height: rowHeight)
                var path = Path()
                if isRound {
                    path.move(to: CGPoint(x: piece.minX, y: piece.minY))
                    path.addLine(to: CGPoint(x: piece.minX, y: piece.midY))
                    path.addQuadCurve(to: CGPoint(x: piece.maxX, y: piece.midY), control: CGPoint(x: piece.midX, y: piece.maxY + rowHeight * 0.35))
                    path.addLine(to: CGPoint(x: piece.maxX, y: piece.minY))
                } else {
                    path.addRect(piece.insetBy(dx: line * 0.3, dy: 0))
                }
                let tone = Self.noise(seed, row % 8, column % 8)
                context.fill(path, with: .color((tone < 0.5 ? Color.black : Color.white).opacity(0.02 + tone * 0.16)))
                context.stroke(path, with: .color(.black.opacity(0.35)), lineWidth: line)
                x += pieceWidth
                column += 1
            }
            y += rowHeight
            row += 1
        }
    }

    /// Short strokes of straw running down, bound in a few rows.
    func drawThatch(_ context: inout GraphicsContext, box: CGRect, seed: Int, line: CGFloat) {
        var dark = Path()
        var light = Path()
        let squares = box.width * box.height / (cell * cell)
        for index in 0..<min(Int(squares * 260), 4000) {
            let x = box.minX + Self.noise(seed, index, 400) * box.width
            let y = box.minY + Self.noise(seed, index, 401) * box.height
            let length = cell * (0.08 + Self.noise(seed, index, 402) * 0.12)
            let lean = cell * (Self.noise(seed, index, 403) - 0.5) * 0.04
            var path = Path()
            path.move(to: CGPoint(x: x, y: y))
            path.addLine(to: CGPoint(x: x + lean, y: y + length))
            if index.isMultiple(of: 2) { dark.addPath(path) } else { light.addPath(path) }
        }
        context.stroke(dark, with: .color(.black.opacity(0.28)), lineWidth: line)
        context.stroke(light, with: .color(.white.opacity(0.4)), lineWidth: line)
        var bands = Path()
        var y = box.minY + cell * 0.25
        while y < box.maxY {
            bands.addRect(CGRect(x: box.minX, y: y, width: box.width, height: cell * 0.04))
            y += cell * 0.5
        }
        context.fill(bands, with: .color(.black.opacity(0.18)))
    }

    /// Upright waves of sheet metal.
    func drawRidges(_ context: inout GraphicsContext, box: CGRect, line: CGFloat) {
        let step = cell / 8
        var x = box.minX
        while x < box.maxX {
            context.fill(Path(CGRect(x: x, y: box.minY, width: step * 0.45, height: box.height)), with: .color(.black.opacity(0.18)))
            context.fill(Path(CGRect(x: x + step * 0.55, y: box.minY, width: step * 0.2, height: box.height)), with: .color(.white.opacity(0.35)))
            x += step
        }
        var y = box.minY + cell
        while y < box.maxY {
            context.fill(Path(CGRect(x: box.minX, y: y, width: box.width, height: line * 1.5)), with: .color(.black.opacity(0.35)))
            y += cell
        }
    }

    /// Gritty sheets with their laps.
    func drawFelt(_ context: inout GraphicsContext, box: CGRect, seed: Int, line: CGFloat) {
        var grit = Path()
        var light = Path()
        let squares = box.width * box.height / (cell * cell)
        for index in 0..<min(Int(squares * 160), 2600) {
            let size = cell * (0.01 + Self.noise(seed, index, 410) * 0.015)
            let spot = CGRect(x: box.minX + Self.noise(seed, index, 411) * box.width, y: box.minY + Self.noise(seed, index, 412) * box.height, width: size, height: size)
            if index.isMultiple(of: 3) { light.addEllipse(in: spot) } else { grit.addEllipse(in: spot) }
        }
        context.fill(grit, with: .color(.black.opacity(0.35)))
        context.fill(light, with: .color(.white.opacity(0.25)))
        var y = box.minY
        while y < box.maxY {
            context.fill(Path(CGRect(x: box.minX, y: y, width: box.width, height: line * 1.5)), with: .color(.black.opacity(0.3)))
            y += cell / 2
        }
    }

    /// Uneven render with a few soft patches.
    func drawPlaster(_ context: inout GraphicsContext, box: CGRect, seed: Int) {
        let squares = box.width * box.height / (cell * cell)
        for index in 0..<min(Int(squares * 30), 500) {
            let size = cell * (0.05 + Self.noise(seed, index, 420) * 0.22)
            let spot = CGRect(
                x: box.minX + Self.noise(seed, index, 421) * box.width - size / 2,
                y: box.minY + Self.noise(seed, index, 422) * box.height - size / 2, width: size, height: size * 0.7
            )
            context.fill(Path(ellipseIn: spot), with: .color((index.isMultiple(of: 2) ? Color.white : Color.black).opacity(0.07)))
        }
    }

    /// Dark beams over light infill: posts, rails and a brace in every other field.
    func drawTimberFrame(_ context: inout GraphicsContext, box: CGRect, line: CGFloat) {
        let field = cell / 2
        let beam = field * 0.13
        let color = GraphicsContext.Shading.color(Color(red: 0.32, green: 0.2, blue: 0.12))
        var row = 0
        var y = box.minY
        while y < box.maxY {
            var column = 0
            var x = box.minX
            while x < box.maxX {
                var brace = Path()
                if (row + column).isMultiple(of: 2) {
                    brace.move(to: CGPoint(x: x, y: y + field))
                    brace.addLine(to: CGPoint(x: x + field, y: y))
                    context.stroke(brace, with: color, lineWidth: beam * 0.8)
                }
                context.fill(Path(CGRect(x: x, y: y, width: beam, height: field)), with: color)
                x += field
                column += 1
            }
            context.fill(Path(CGRect(x: box.minX, y: y, width: box.width, height: beam)), with: color)
            y += field
            row += 1
        }
    }
}
