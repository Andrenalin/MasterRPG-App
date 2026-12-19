// @copyright André Trettin

import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// The generated place from above, as the picture of the map: floors on a grid, walls, doors, windows, stairs and the room
/// numbers that the entries of the map carry in their names.
struct MapGeneratorFloorPlanView: View {
    let layout: RoomScanLayout
    let picture: MapGeneratorPicture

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
        Canvas { context, size in
            let palette = palette
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(palette.background))
            drawFloors(&context, palette: palette)
            drawGrid(&context)
            drawStairs(&context)
            drawWalls(&context, palette: palette)
            drawWindows(&context)
            drawDoors(&context, palette: palette)
            drawLabels(&context, palette: palette)
        }
        .frame(width: layout.canvasSize.width, height: layout.canvasSize.height)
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
        var path = Path()
        var last: CGPoint?
        for piece in layout.pieces where piece.kind == .wall {
            if let last, abs(last.x - piece.start.x) < 0.01, abs(last.y - piece.start.y) < 0.01 {
                path.addLine(to: piece.end)
            } else {
                if last != nil { path.closeSubpath() }
                path.move(to: piece.start)
                path.addLine(to: piece.end)
            }
            last = piece.end
        }
        if last != nil { path.closeSubpath() }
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
            var steps = Path()
            if maxX - minX >= maxY - minY {
                var x = minX + cell * 0.5
                while x < maxX - 1 {
                    steps.move(to: CGPoint(x: x, y: minY))
                    steps.addLine(to: CGPoint(x: x, y: maxY))
                    x += cell * 0.5
                }
            } else {
                var y = minY + cell * 0.5
                while y < maxY - 1 {
                    steps.move(to: CGPoint(x: minX, y: y))
                    steps.addLine(to: CGPoint(x: maxX, y: y))
                    y += cell * 0.5
                }
            }
            context.stroke(steps, with: .color(.black.opacity(0.45)), lineWidth: max(1, cell * 0.03))
        }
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
            let half = cell * 0.4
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

enum MapGeneratorImageRenderer {
    /// The PNG of the generated place, one pixel per canvas point so that the rooms and walls of the map lie on the picture.
    @MainActor
    static func pngData(of layout: RoomScanLayout, picture: MapGeneratorPicture) -> Data? {
        let renderer = ImageRenderer(content: MapGeneratorFloorPlanView(layout: layout, picture: picture))
        renderer.scale = 1
        renderer.isOpaque = true
        guard let image = renderer.cgImage else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}
