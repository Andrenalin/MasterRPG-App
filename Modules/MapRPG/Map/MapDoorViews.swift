// @copyright André Trettin

import CoreRPG
import SwiftUI

/// The doors of the map on the 2D canvas, closed or open, over the map picture and below the rooms and the fog. A generated
/// map's picture has no doors: they are drawn here, so that the game master can open them and the players see it. A closed
/// door is a slab in the wall; an open one is its leaf swung into the room, with the quarter circle it swept dashed.
struct MapDoorLayer: View {
    let session: MapEditorSession
    let transform: ViewportTransform
    let viewportSize: CGSize

    private static let slab = Color(red: 0.55, green: 0.34, blue: 0.16)
    private static let frame = Color(red: 0.12, green: 0.08, blue: 0.05)

    var body: some View {
        let doors = session.structures.filter { $0.roomType == .door }
        // The two halves of a double door turn on their outer ends.
        let hinges = MapDoorShape.hinges(of: doors)
        // Under the fog and the dark like the doors, so that a highlight never gives a hidden door away.
        let isHighlighted = session.doorHitTargetsAreEnabled
        Canvas(opaque: false, colorMode: .nonLinear, rendersAsynchronously: false) { context, _ in
            guard !doors.isEmpty else { return }
            context.translateBy(x: transform.offset.x, y: transform.offset.y)
            context.scaleBy(x: transform.scale, y: transform.scale)
            let lineWidth = 1.5 / max(transform.scale, 0.0001)
            for door in doors {
                guard let shape = MapDoorShape(coordinates: door.coordinates, hinge: hinges[door.id] ?? .natural) else { continue }
                if isHighlighted { Self.highlight(shape, isOpen: door.isOpenDoor, lineWidth: lineWidth, in: &context) }
                Self.draw(shape, isOpen: door.isOpenDoor, lineWidth: lineWidth, in: &context)
            }
        }
        .frame(width: viewportSize.width, height: viewportSize.height, alignment: .topLeading)
        .allowsHitTesting(false)
    }

    static func path(of outline: [CGPoint]) -> Path {
        var path = Path()
        path.addLines(outline)
        path.closeSubpath()
        return path
    }

    /// How thick the drawn slab or leaf is: as much as the door is wide, in a third.
    private static func drawnThickness(of shape: MapDoorShape) -> CGFloat {
        max(shape.thickness, shape.length * 0.3)
    }

    /// A yellow glow around a door that takes a tap, around the doorway and the leaf of an open one. The door is drawn over
    /// it, so that only the rim shows.
    private static func highlight(_ shape: MapDoorShape, isOpen: Bool, lineWidth: CGFloat, in context: inout GraphicsContext) {
        var outline = path(of: shape.closedOutline(thickness: drawnThickness(of: shape)))
        if isOpen { outline.addPath(path(of: shape.openOutline(thickness: shape.thickness * 1.2))) }
        context.stroke(outline, with: .color(.black.opacity(0.5)), style: StrokeStyle(lineWidth: lineWidth * 6, lineJoin: .round))
        context.stroke(outline, with: .color(.yellow), style: StrokeStyle(lineWidth: lineWidth * 4, lineJoin: .round))
        context.fill(outline, with: .color(.yellow.opacity(0.25)))
    }

    static func draw(_ shape: MapDoorShape, isOpen: Bool, lineWidth: CGFloat, in context: inout GraphicsContext) {
        let thickness = drawnThickness(of: shape)
        guard isOpen else {
            let slab = path(of: shape.closedOutline(thickness: thickness))
            context.fill(slab, with: .color(Self.slab))
            context.stroke(slab, with: .color(Self.frame), lineWidth: lineWidth)
            return
        }
        // The two jambs the leaf left, the swing, and the leaf.
        for end in [shape.hinge, shape.latch] {
            let jamb = path(of: MapDoorShape.jamb(at: end, shape: shape, thickness: thickness))
            context.fill(jamb, with: .color(Self.frame))
        }
        // The leaf turns a quarter around the hinge, from along the wall to across it, whichever way `across` lies.
        var swing = Path()
        let first = atan2(shape.along.dy, shape.along.dx)
        let turn: CGFloat = shape.along.dx * shape.across.dy - shape.along.dy * shape.across.dx >= 0 ? 1 : -1
        for step in 0...12 {
            let angle = first + turn * CGFloat(step) / 12 * .pi / 2
            let point = CGPoint(x: shape.hinge.x + cos(angle) * shape.length, y: shape.hinge.y + sin(angle) * shape.length)
            if step == 0 { swing.move(to: point) } else { swing.addLine(to: point) }
        }
        context.stroke(swing, with: .color(Self.frame.opacity(0.6)), style: StrokeStyle(lineWidth: lineWidth, dash: [lineWidth * 4, lineWidth * 3]))
        let leaf = path(of: shape.openOutline(thickness: shape.thickness * 1.2))
        context.fill(leaf, with: .color(Self.slab))
        context.stroke(leaf, with: .color(Self.frame), lineWidth: lineWidth)
    }
}

extension MapDoorShape {
    /// A short post at one end of the door's opening.
    fileprivate static func jamb(at point: CGPoint, shape: MapDoorShape, thickness: CGFloat) -> [CGPoint] {
        let along = shape.along
        let across = shape.across
        let halfAlong = shape.length * 0.04
        let halfAcross = thickness / 2
        return [(-1.0, -1.0), (1.0, -1.0), (1.0, 1.0), (-1.0, 1.0)].map { corner in
            CGPoint(
                x: point.x + along.dx * halfAlong * corner.0 + across.dx * halfAcross * corner.1,
                y: point.y + along.dy * halfAlong * corner.0 + across.dy * halfAcross * corner.1
            )
        }
    }
}

/// Taps on the doors of the map for the game master: a tap opens a closed door and closes an open one, and the players see it.
/// The target is a little larger than the door, so that a finger finds it.
struct MapDoorHitLayer: View {
    let session: MapEditorSession
    let isEnabled: Bool
    let interactionTransform: GestureState<ViewportTransform?>

    var body: some View {
        if isEnabled {
            let doors = session.structures.filter { $0.roomType == .door }
            let hinges = MapDoorShape.hinges(of: doors)
            ForEach(doors, id: \.id) { door in
                if let shape = MapDoorShape(coordinates: door.coordinates, hinge: hinges[door.id] ?? .natural) {
                    MapDoorHitTarget(door: door, shape: shape, session: session, interactionTransform: interactionTransform)
                }
            }
        }
    }
}

private struct MapDoorHitTarget: View {
    let door: MapEntryModel
    let shape: MapDoorShape
    let session: MapEditorSession
    let interactionTransform: GestureState<ViewportTransform?>

    /// Over the door, and over the leaf while it is open.
    private var path: Path {
        var result = MapDoorLayer.path(of: shape.closedOutline(thickness: shape.length * 0.6))
        if door.isOpenDoor { result.addPath(MapDoorLayer.path(of: shape.openOutline(thickness: shape.length * 0.4))) }
        return result
    }

    var body: some View {
        path
            .fill(.white.opacity(0.001))
            .contentShape(path)
            .onTapGesture { session.route(.toggleDoor(door.id)) }
            .modifier(
                MapViewportGestureModifier(
                    session: session,
                    interactionTransform: interactionTransform,
                    isEnabled: true,
                    surface: .content(session.mapCanvasSize)
                )
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Door", bundle: .module))
            .accessibilityValue(door.isOpenDoor ? Text("Open", bundle: .module) : Text("Closed", bundle: .module))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(named: door.isOpenDoor ? Text("Close Door", bundle: .module) : Text("Open Door", bundle: .module)) {
                session.route(.toggleDoor(door.id))
            }
    }
}
