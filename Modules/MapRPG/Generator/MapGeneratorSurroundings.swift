// @copyright André Trettin

import CoreGraphics
import Foundation
import SwiftUI

/// The part of a generated picture that no room covers: solid rock around a dungeon or cave, the ground around a building.
/// The map hides it like a room, because the hidden rooms are fog: left uncovered, the picture would show the players the
/// shape of the place by the contrast between the fog and the rock.
enum MapGeneratorSurroundings {
    /// How far the rooms are grown, so that a hairline gap between two outlines that are meant to touch is not left as
    /// a line of fog across a floor. It stays inside the walls, which are wider.
    static let overlap: CGFloat = 2

    /// The polygon of the canvas without the rooms, as one list of points. The canvas and every piece of it that no
    /// room covers are closed loops, joined by lines that run to a point and back (these enclose no area). With the
    /// non-zero winding rule that the map uses for its rooms, the polygon covers exactly the surroundings. Empty when
    /// the rooms leave nothing of the canvas uncovered.
    /// - Parameter rooms: the outlines of the rooms, in canvas coordinates.
    static func coordinates(canvas: CGSize, rooms: [[CGPoint]]) -> [CGPoint] {
        var covered = Path()
        for outline in rooms where outline.count >= 3 {
            var room = Path()
            room.addLines(outline)
            room.closeSubpath()
            let edge = room.strokedPath(StrokeStyle(lineWidth: overlap * 2, lineJoin: .miter, miterLimit: 2))
            // One union after the other: rooms that overlap, wound the other way round, would cancel in a sum.
            covered = covered.union(room.union(edge))
        }
        let canvasPath = Path(CGRect(origin: .zero, size: canvas))
        let rock = canvasPath.subtracting(covered)
        // The rooms were grown, so the rock stops `overlap` short of them: it grows back to their edge, and a hair under it, or a
        // strip of the picture shows between the fog of the fill and the room.
        let reaching = rock.union(rock.strokedPath(StrokeStyle(lineWidth: MapFillOutline.reach * 2, lineJoin: .miter, miterLimit: 2)))
            .intersection(canvasPath)
        return joined(loops(of: reaching))
    }

    private static func loops(of path: Path) -> [[CGPoint]] {
        var loops: [[CGPoint]] = []
        var current: [CGPoint] = []
        func finish() {
            if current.count >= 3, abs(area(of: current)) > 4 { loops.append(current) }
            current = []
        }
        path.forEach { element in
            switch element {
            case let .move(to): finish(); current = [to]
            case let .line(to): current.append(to)
            case let .quadCurve(to, _): current.append(to)
            case let .curve(to, _, _): current.append(to)
            case .closeSubpath: finish()
            }
        }
        finish()
        return loops
    }

    private static func joined(_ loops: [[CGPoint]]) -> [CGPoint] {
        guard let first = loops.first, let anchor = first.first else { return [] }
        var points = first
        for loop in loops.dropFirst() {
            // Out to the loop, round it, and back: the way there and back encloses nothing.
            points.append(anchor)
            points.append(contentsOf: loop)
            points.append(loop[0])
        }
        return points
    }

    private static func area(of loop: [CGPoint]) -> CGFloat {
        var sum: CGFloat = 0
        for index in loop.indices {
            let next = loop[(index + 1) % loop.count]
            sum += loop[index].x * next.y - next.x * loop[index].y
        }
        return sum / 2
    }
}

/// The outline of a fill as it is stroked in the editor. `MapGeneratorSurroundings` joins the loops of a fill with lines that
/// run to a loop and back; they enclose no area, so the fog is right, but stroked they would show as lines from one corner of
/// the map to every room inside the fill. The outline leaves out every edge whose reverse is also in the polygon.
public enum MapFillOutline {
    private struct Edge: Hashable {
        var from: CGPoint
        var to: CGPoint
    }

    /// How far a fill reaches past the edge it is drawn to, in map units, so that no hairline of the picture shows between a
    /// fill and the room next to it: the 3D board strokes the outline of a fill this far (on each side) in the colour of the fog.
    public static let reach: CGFloat = MapGeneratorSurroundings.overlap + 1

    /// The outlines the canvases asked for last: they draw again on every pan and zoom frame, and a generated fill has
    /// many points.
    @MainActor private static var recent: [[CGPoint]: Path] = [:]
    private static let maximumRecent = 32

    /// `path(of:)`, built once for a fill the canvases keep drawing.
    @MainActor
    static func cachedPath(of polygon: [CGPoint]) -> Path {
        if let path = recent[polygon] { return path }
        if recent.count >= maximumRecent { recent.removeAll(keepingCapacity: true) }
        let path = path(of: polygon)
        recent[polygon] = path
        return path
    }

    /// The polygon's edges, without the ones that are walked in both directions.
    public static func path(of polygon: [CGPoint]) -> Path {
        var path = Path()
        guard polygon.count >= 3 else { return path }
        var edges: [Edge] = []
        edges.reserveCapacity(polygon.count)
        for index in polygon.indices {
            edges.append(Edge(from: polygon[index], to: polygon[(index + 1) % polygon.count]))
        }
        let all = Set(edges)
        var pen: CGPoint?
        for edge in edges where edge.from != edge.to {
            if all.contains(Edge(from: edge.to, to: edge.from)) {
                pen = nil
                continue
            }
            if pen != edge.from { path.move(to: edge.from) }
            path.addLine(to: edge.to)
            pen = edge.to
        }
        return path
    }
}
