// @copyright André Trettin

import CoreRPG
import SwiftUI

// The furniture of the 2D editor: the handles of the piece being edited, and the catalog a piece is picked from.

/// The piece being edited: its outline, a handle in its middle that moves it and one before its front that turns it. In map
/// coordinates; the handles keep their size on the screen.
struct MapFurnitureHandleLayer: View {
    let session: MapEditorSession
    let piece: MapEntryModel
    let viewportScale: CGFloat

    @GestureState private var draggedCenter: CGPoint?
    @GestureState private var draggedAngle: Double?

    /// A turn by the handle goes in steps of 15 degrees.
    private static let angleStep = Double.pi / 12
    /// How far before the front of the piece the turning handle is, in points on the screen.
    private static let handleDistance: CGFloat = 36

    private var scale: CGFloat { max(viewportScale, 0.0001) }

    var body: some View {
        if let center = MapFurnitureShape.center(of: piece), piece.coordinates.count >= 3 {
            let shown = outline(around: center)
            let shownCenter = draggedCenter ?? center
            ZStack(alignment: .topLeading) {
                Path { path in
                    path.addLines(shown)
                    path.closeSubpath()
                }
                .stroke(MapRoomType.furniture.editorColor, lineWidth: 3 / scale)
                .allowsHitTesting(false)

#if !os(tvOS)
                MapFurnitureHandleView(systemImage: "arrow.up.and.down.and.arrow.left.and.right", title: Text("Move Furniture", bundle: .module))
                    // A small piece lies under this handle: it shows through.
                    .opacity(0.7)
                    .scaleEffect(1 / scale)
                    .position(shownCenter)
                    .gesture(moveGesture(from: center))
                    .accessibilityAction(named: Text("Move Left", bundle: .module)) { move(from: center, x: -1, y: 0) }
                    .accessibilityAction(named: Text("Move Right", bundle: .module)) { move(from: center, x: 1, y: 0) }
                    .accessibilityAction(named: Text("Move Up", bundle: .module)) { move(from: center, x: 0, y: -1) }
                    .accessibilityAction(named: Text("Move Down", bundle: .module)) { move(from: center, x: 0, y: 1) }

                if piece.coordinates.count == 4 {
                    MapFurnitureHandleView(systemImage: "arrow.clockwise", title: Text("Rotate Furniture", bundle: .module))
                        .scaleEffect(1 / scale)
                        .position(rotationHandle(of: shown))
                        .gesture(turnGesture(around: center))
                        .accessibilityAdjustableAction { direction in
                            let turn = direction == .increment ? Self.angleStep : -Self.angleStep
                            session.route(.rotateFurniture(entryId: piece.id, radians: turn))
                        }
                }
#endif
            }
        }
    }

    /// The outline as it is being dragged.
    private func outline(around center: CGPoint) -> [CGPoint] {
        if let draggedCenter {
            return piece.coordinates.map { CGPoint(x: $0.x + draggedCenter.x - center.x, y: $0.y + draggedCenter.y - center.y) }
        }
        guard let draggedAngle else { return piece.coordinates }
        return MapFurnitureShape.turned(piece.coordinates, by: draggedAngle, around: center)
    }

    /// Before the middle of the front edge, away from the piece. The front is the side of the third and fourth corner.
    private func rotationHandle(of outline: [CGPoint]) -> CGPoint {
        guard outline.count == 4 else { return .zero }
        let front = CGPoint(x: (outline[2].x + outline[3].x) / 2, y: (outline[2].y + outline[3].y) / 2)
        let back = CGPoint(x: (outline[0].x + outline[1].x) / 2, y: (outline[0].y + outline[1].y) / 2)
        let length = max(hypot(front.x - back.x, front.y - back.y), 0.0001)
        let distance = Self.handleDistance / scale
        return CGPoint(x: front.x + (front.x - back.x) / length * distance, y: front.y + (front.y - back.y) / length * distance)
    }

#if !os(tvOS)
    private func move(from center: CGPoint, x: CGFloat, y: CGFloat) {
        guard let copy = session.workingCopy else { return }
        // A quarter of a meter.
        let step = MapEditController.furnitureScale(of: copy, canvasSize: session.canvasSize) / 4
        session.route(.moveFurniture(entryId: piece.id, center: CGPoint(x: center.x + x * step, y: center.y + y * step)))
    }

    private func coordinate(of start: CGPoint, for value: DragGesture.Value) -> CGPoint {
        MapNeedleDragGeometry.coordinate(
            originalCoordinate: start,
            startViewportPoint: value.startLocation,
            currentViewportPoint: value.location,
            viewportGeometry: session.viewport.geometry,
            transform: session.viewport.transform
        )
    }

    private func moveGesture(from center: CGPoint) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(MapViewportCoordinateSpace.name))
            .updating($draggedCenter) { value, state, _ in
                state = coordinate(of: center, for: value)
            }
            .onEnded { value in
                session.route(.moveFurniture(entryId: piece.id, center: coordinate(of: center, for: value)))
            }
    }

    private func turnGesture(around center: CGPoint) -> some Gesture {
        let start = rotationHandle(of: piece.coordinates)
        func turn(for value: DragGesture.Value) -> Double {
            let point = coordinate(of: start, for: value)
            let angle = atan2(point.y - center.y, point.x - center.x) - atan2(start.y - center.y, start.x - center.x)
            return (angle / Self.angleStep).rounded() * Self.angleStep
        }
        return DragGesture(minimumDistance: 3, coordinateSpace: .named(MapViewportCoordinateSpace.name))
            .updating($draggedAngle) { value, state, _ in
                state = turn(for: value)
            }
            .onEnded { value in
                session.route(.rotateFurniture(entryId: piece.id, radians: turn(for: value)))
            }
    }
#endif
}

private struct MapFurnitureHandleView: View {
    let systemImage: String
    let title: Text

    var body: some View {
        Image(systemName: systemImage)
            .foregroundStyle(.white)
            .frame(width: 32, height: 32)
            .background(MapRoomType.furniture.editorColor, in: .circle)
            .shadow(radius: 2)
            .frame(width: 44, height: 44)
            .contentShape(.circle)
            .accessibilityElement()
            .accessibilityLabel(title)
    }
}

/// The toolbar button that opens the catalog; it shows the piece a tap places.
struct MapFurnitureCatalogButtonView: View {
    let mapEditController: MapEditController
    let editorModel: MapEditorSession

    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented = true
        } label: {
            Label {
                Text("Furniture Catalog", bundle: .module)
            } icon: {
                Image(systemName: editorModel.furnitureKind.symbolName)
            }
        }
        .labelStyle(.iconOnly)
        .accessibilityValue(Text(editorModel.furnitureKind.title))
#if os(tvOS)
        // There are no popovers on tvOS.
        .sheet(isPresented: $isPresented) {
            MapFurnitureCatalogView(mapEditController: mapEditController, editorModel: editorModel)
        }
#else
        .popover(isPresented: $isPresented) {
            MapFurnitureCatalogView(mapEditController: mapEditController, editorModel: editorModel)
                .frame(minWidth: 320, idealWidth: 380, minHeight: 420, idealHeight: 700)
        }
#endif
    }
}

/// Every piece of a period, by what it is for.
private struct MapFurnitureCatalogView: View {
    let mapEditController: MapEditController
    let editorModel: MapEditorSession

    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    var body: some View {
        let period = mapEditController.furniturePeriod(editorModel: editorModel)
        let kinds = MapFurnitureKind.catalog(of: period).filter {
            search.isEmpty || String(localized: $0.title).localizedStandardContains(search)
        }
        NavigationStack {
            List {
                Picker(selection: Binding(get: { period }, set: { editorModel.furniturePeriod = $0 })) {
                    ForEach(MapPeriod.allCases) { period in
                        Text(period.title).tag(period)
                    }
                } label: {
                    Text("Time Period", bundle: .module)
                }
                ForEach(MapFurnitureCategory.allCases) { category in
                    let found = kinds.filter { $0.category == category }
                    if !found.isEmpty {
                        Section {
                            ForEach(found) { kind in
                                MapFurnitureCatalogRowView(kind: kind, isPicked: kind == editorModel.furnitureKind) {
                                    editorModel.furnitureKind = kind
                                    dismiss()
                                }
                            }
                        } header: {
                            Text(category.title)
                        }
                    }
                }
            }
            .searchable(text: $search)
            .navigationTitle(Text("Furniture Catalog", bundle: .module))
#if os(iOS) || os(visionOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Cancel", bundle: .module)) { dismiss() }
                }
            }
        }
    }
}

private struct MapFurnitureCatalogRowView: View {
    let kind: MapFurnitureKind
    let isPicked: Bool
    let pick: () -> Void

    var body: some View {
        Button(action: pick) {
            LabeledContent {
                if isPicked {
                    Image(systemName: "checkmark")
                }
            } label: {
                Label {
                    Text(kind.title)
                } icon: {
                    Image(systemName: kind.symbolName)
                }
            }
        }
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }
}
