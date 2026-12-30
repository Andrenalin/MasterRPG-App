// @copyright André Trettin

import CoreRPG
import PhotoRPG
import SwiftUI

/// Over a running game: the closer and wider maps the game master looks at. The players see nothing of it until
/// "Show to Players". Over the whole screen, clear of the game's own bars and panels.
struct MapAtlasPresentation: ViewModifier {
    let model: MapDrilldownModel
    /// Opens a map, as the dialogs do.
    let share: (MapDrilldownModel.Request) -> Void

    func body(content: Content) -> some View {
#if os(macOS)
        content.sheet(isPresented: isPeeking) {
            MapAtlasStage(model: model, share: share)
                .frame(minWidth: 800, idealWidth: 1100, minHeight: 600, idealHeight: 800)
        }
#else
        content.fullScreenCover(isPresented: isPeeking) {
            MapAtlasStage(model: model, share: share)
        }
#endif
    }

    private var isPeeking: Binding<Bool> {
        Binding(get: { model.peek != nil }, set: { if !$0 { model.peek = nil } })
    }
}

/// The map looked at, fading into the next one.
private struct MapAtlasStage: View {
    let model: MapDrilldownModel
    let share: (MapDrilldownModel.Request) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let peek = model.peek {
                MapAtlasView(model: model, arrival: peek) {
                    model.peek = nil
                    share(MapDrilldownModel.Request(mapId: peek.mapId))
                }
                // A view of its own for every map, so that none shows the picture or the zoom of the one before.
                .id(peek.mapId)
                .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: model.peek?.mapId)
    }
}

/// One map of the library, to pan and zoom. Zooming into a frame shows its map, pinching out at the widest view goes back.
private struct MapAtlasView: View {
    let model: MapDrilldownModel
    let arrival: MapZoomArrival
    let showToPlayers: () -> Void

    @State private var map: MapModel?
    @State private var picture: (image: AKImage, degrees: Double)?
    /// The map has no picture, or it is not on this device.
    @State private var isUnavailable = false
    @State private var viewport = ViewportModel(configuration: ViewportConfiguration(
        id: UUID(), contentSize: .zero, containerSize: .zero, maximumScaleMultiplier: 8, panPolicy: .minimumVisible(44)
    ))
    @State private var container = CGSize.zero
    @State private var areas: [MapDrilldownModel.Area] = []
    @State private var isPlaced = false
    @GestureState private var interaction: ViewportTransform?

    private var shown: ViewportTransform { interaction ?? viewport.transform }

    private var content: CGSize {
        guard let map, let picture else { return .zero }
        return MapEditorSession.canvasSize(map: map, image: picture.image, degrees: picture.degrees)
    }

    var body: some View {
        Color.black
            .overlay(alignment: .topLeading) {
                if let picture {
                    MapOrientedImage(image: picture.image, degrees: picture.degrees, canvasSize: content)
                        .modifier(MapLogicalTransformModifier(transform: shown))
                        .allowsHitTesting(false)
                } else if isUnavailable {
                    ContentUnavailableView {
                        Label {
                            Text("The picture of this map could not be read.", bundle: .module)
                        } icon: {
                            Image(systemName: "photo.badge.exclamationmark")
                        }
                    }
                    .environment(\.colorScheme, .dark)
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .overlay(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    ForEach(areas) { area in
                        MapAreaFrameView(
                            area: area, shown: MapZoomSwitch.shownRect(of: area.frame.rect, content: content, transform: shown)
                        ) {
                            guard let map else { return }
                            Task { await model.openArea(area, on: map) }
                        }
                    }
                }
            }
            .contentShape(.rect)
#if !os(tvOS)
            .gesture(zoomAndPan)
#endif
            .coordinateSpace(name: MapViewportCoordinateSpace.name)
            .clipped()
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
                container = size
                place()
            }
            .overlay(alignment: .bottom) {
                MapAtlasBar(
                    name: map?.name ?? "",
                    zoomIn: { zoom(by: 1.5) },
                    zoomOut: { zoom(by: 0.6) },
                    showToPlayers: showToPlayers,
                    close: { model.peek = nil }
                )
            }
            .task {
                await load()
            }
    }

#if !os(tvOS)
    private var zoomAndPan: some Gesture {
        MagnifyGesture(minimumScaleDelta: 0)
            .simultaneously(with: DragGesture(minimumDistance: 3, coordinateSpace: .named(MapViewportCoordinateSpace.name)))
            .updating($interaction) { value, state, _ in
                state = transform(for: value)
            }
            .onEnded { value in
                let baseline = viewport.transform
                viewport.commit(transform(for: value))
                zoomed(value.first?.magnification ?? 1, from: baseline)
            }
    }

    private func transform(for value: SimultaneousGesture<MagnifyGesture, DragGesture>.Value) -> ViewportTransform {
        viewport.geometry.interacting(
            from: viewport.transform,
            translation: value.second?.translation ?? .zero,
            magnification: value.first?.magnification ?? 1,
            anchor: value.first?.startLocation ?? viewport.geometry.containerCenter
        )
    }
#endif

    private func zoom(by factor: CGFloat) {
        let baseline = viewport.transform
        viewport.zoom(by: factor)
        zoomed(factor, from: baseline)
    }

    private func zoomed(_ magnification: CGFloat, from baseline: ViewportTransform) {
        guard let map, abs(magnification - 1) > 0.02 else { return }
        model.zoomed(
            magnification, wasAtFit: viewport.geometry.isAtFit(baseline, tolerance: 0.02), map: map, areas: areas,
            content: content, container: container, transform: viewport.transform
        )
    }

    private func load() async {
        guard let root = model.root, let found = await root.itemControllable.item(for: arrival.mapId) as? MapModel else {
            model.peek = nil
            model.failure = .missing
            return
        }
        map = found
        // Only the frames that lead on: filling one is done on the map itself.
        areas = model.loadAreas(of: found.id, else: found.generation).filter { $0.mapId != nil }
        guard let fetched = await root.photoRoot.fetchPhotoImage(for: found.photoId, useGame: false) else {
            isUnavailable = true
            return
        }
        picture = (fetched.0, fetched.1)
        place()
    }

    /// Fits the viewport to the map and the view, the first time showing the part the zoom led to.
    private func place() {
        guard content.isValidViewportSize, container.isValidViewportSize else { return }
        let configuration = ViewportConfiguration(
            id: arrival.mapId, contentSize: content, containerSize: container,
            maximumScaleMultiplier: MapZoomSwitch.maximumZoom(for: areas.map(\.frame)),
            panPolicy: .minimumVisible(44)
        )
        if isPlaced {
            viewport.resize(to: configuration)
        } else {
            viewport.configure(configuration)
            viewport.commit(MapZoomSwitch.transform(showing: arrival.visible, geometry: viewport.geometry))
            isPlaced = true
        }
    }
}

private struct MapAtlasBar: View {
    let name: String
    let zoomIn: () -> Void
    let zoomOut: () -> Void
    let showToPlayers: () -> Void
    let close: () -> Void

    var body: some View {
        VStack {
            if !name.isEmpty {
                Text(verbatim: name)
                    .font(.headline)
            }
            Text("Only you see this map.", bundle: .module)
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Button(action: zoomOut) {
                    Label {
                        Text("Zoom Out", bundle: .module)
                    } icon: {
                        Image(systemName: "minus.magnifyingglass")
                    }
                    .labelStyle(.iconOnly)
                }
                Button(action: zoomIn) {
                    Label {
                        Text("Zoom In", bundle: .module)
                    } icon: {
                        Image(systemName: "plus.magnifyingglass")
                    }
                    .labelStyle(.iconOnly)
                }
                Button(action: showToPlayers) {
                    Text("Show to Players", bundle: .module)
                }
                .buttonStyle(.borderedProminent)
                Button(role: .cancel, action: close) {
                    Text("Close", bundle: .module)
                }
            }
            .buttonStyle(.bordered)
        }
        .padding()
        .background(.regularMaterial, in: .rect(cornerRadius: 20))
        .padding()
    }
}
