// @copyright André Trettin

import CoreRPG
import SwiftUI

/// The dialog, the wizards and the edge buttons of opening maps from the map a view shows.
struct MapDrilldownPresentation: ViewModifier {
    @Bindable var model: MapDrilldownModel
    /// The map the view shows.
    let map: MapModel?
    /// Whether the view shows a running game: a map is then opened for everyone.
    let isGame: Bool
    /// The game's actions where the environment does not carry them.
    var actions: NetworkActions?
    /// Whether the view is the volume of the 3D table on visionOS, where the buttons hang in front of it.
    var isVolume = false
    /// Whether the button of the other maps stands over the view; a list shows only the dialogs.
    var showsBar = true
    /// Shows another map in the map editor the view is; `nil` routes to it in the Map list.
    var openInEditor: (@MainActor (UUID) -> Void)?

    @Environment(\.networkActions) private var environmentActions
    @Environment(\.routeActions) private var routeActions
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .modifier(MapDrilldownBarPlacement(model: model, map: showsBar ? map : nil, isGame: isGame, isVolume: isVolume))
            .confirmationDialog(
                title, isPresented: isOffering, titleVisibility: .visible, presenting: model.offer
            ) { offer in
                if let focus = offer.focus {
                    Button {
                        model.offer = nil
                        focus()
                    } label: {
                        Text("Focus", bundle: .module)
                    }
                }
                ForEach(offer.choices) { choice in
                    MapDrilldownChoiceButton(model: model, choice: choice)
                    // A tile can be given another map.
                    if !choice.exists || choice.target.isFrame {
                        MapDrilldownExistingButton(model: model, choice: choice)
                    }
                    if case let .frame(frame) = choice.target {
                        MapDrilldownFrameButtons(model: model, frame: frame, hasMap: choice.exists, map: offer.map)
                    }
                }
                Button(role: .cancel) {
                    model.offer = nil
                } label: {
                    Text("Cancel", bundle: .module)
                }
            }
            .modifier(MapDrilldownWizards(model: model))
            .modifier(MapDrilldownPictures(model: model))
            .modifier(MapAtlasPresentation(model: model, share: open))
            .sheet(item: $model.picking) { _ in
                MapLinkPickerView(model: model)
            }
            .onChange(of: model.request) { _, request in
                guard let request else { return }
                open(request)
            }
            .alert(
                Text("The map could not be opened", bundle: .module),
                isPresented: isFailed,
                presenting: model.failure
            ) { _ in
                Button {} label: {
                    Text("OK", bundle: .module)
                }
            } message: { failure in
                switch failure {
                case .missing: Text("It is no longer in your library.", bundle: .module)
                case .unreadable: Text("It could not be read.", bundle: .module)
                case .cannotContinue: Text("This landscape was resized, so no map can be made to fit it.", bundle: .module)
                }
            }
    }

    private func open(_ request: MapDrilldownModel.Request) {
        var request = request
        // The volume of the 3D table has no private view: what is opened there is opened for everyone.
        if isVolume { request.isPrivate = false }
        model.request = nil
        // The map looked at privately, where there is one, is the one the way leads from.
        model.went(request, from: model.peek?.mapId ?? map?.id)
        if !request.isPrivate { model.peek = nil }
        if isGame, request.isPrivate, request.mapId == map?.id {
            // Back on the map the players see.
            model.peek = nil
            model.root?.zoomArrival = request.arrival.map { MapZoomArrival(mapId: request.mapId, visible: $0) }
        } else if isGame, request.isPrivate {
            // Only the game master looks: "Show to Players" takes the others along.
            model.peek = MapZoomArrival(mapId: request.mapId, visible: request.arrival ?? CGRect(x: 0, y: 0, width: 1, height: 1))
        } else if isGame, let actions = actions ?? environmentActions {
            Task {
                await model.openInGame(request, share: actions.shareId)
            }
        } else if let openInEditor {
            model.root?.zoomArrival = request.arrival.map { MapZoomArrival(mapId: request.mapId, visible: $0) }
            withAnimation(reduceMotion ? nil : .easeInOut) {
                openInEditor(request.mapId)
            }
        } else {
            routeActions.routePage(.map, request.mapId, nil)
        }
    }

    private var title: Text {
        if let title = model.offer?.title, !title.isEmpty {
            Text(verbatim: title)
        } else {
            Text("This Area", bundle: .module)
        }
    }

    private var isOffering: Binding<Bool> {
        Binding(get: { model.offer != nil }, set: { if !$0 { model.offer = nil } })
    }

    private var isFailed: Binding<Bool> {
        Binding(get: { model.failure != nil }, set: { if !$0 { model.failure = nil } })
    }
}

private struct MapDrilldownWizards: ViewModifier {
    let model: MapDrilldownModel

    func body(content: Content) -> some View {
#if os(tvOS)
        content
#else
        content
            .modifier(MapSettlementPresentationModifier(model: model.villageWizard, open: model.created))
            .modifier(MapGeneratorPresentationModifier(model: model.houseWizard, open: model.created))
            .modifier(MapLandscapePresentationModifier(model: model.landscapeWizard, open: model.created))
#endif
    }
}

private struct MapDrilldownBarPlacement: ViewModifier {
    let model: MapDrilldownModel
    let map: MapModel?
    let isGame: Bool
    let isVolume: Bool

    func body(content: Content) -> some View {
#if os(visionOS)
        if isVolume {
            content.ornament(attachmentAnchor: .scene(.bottomFront)) {
                if let map {
                    MapDrilldownBar(model: model, map: map, isGame: isGame)
                }
            }
        } else {
            overlaid(content)
        }
#else
        overlaid(content)
#endif
    }

    private func overlaid(_ content: Content) -> some View {
        content.overlay(alignment: .top) {
            if let map {
                MapDrilldownBar(model: model, map: map, isGame: isGame)
            }
        }
    }
}

private struct MapDrilldownChoiceButton: View {
    let model: MapDrilldownModel
    let choice: MapDrilldownModel.Choice

    var body: some View {
        Button {
            model.choose(choice)
        } label: {
            title
        }
    }

    private var title: Text {
        switch choice.target {
        case .village:
            if choice.isTown {
                choice.exists ? Text("Open Town Map", bundle: .module) : Text("Create Town Map…", bundle: .module)
            } else {
                choice.exists ? Text("Open Village Map", bundle: .module) : Text("Create Village Map…", bundle: .module)
            }
        case .building:
            choice.exists ? Text("Open House Map", bundle: .module) : Text("Create House Map…", bundle: .module)
        case .frame:
            choice.exists ? Text("Open Map", bundle: .module) : Text("Create Map…", bundle: .module)
        case .area:
            switch choice.scale {
            case .world, .region: choice.exists ? Text("Open Region Map", bundle: .module) : Text("Create Region Map…", bundle: .module)
            case .local: choice.exists ? Text("Open Local Map", bundle: .module) : Text("Create Local Map…", bundle: .module)
            case .battlefield:
                choice.exists ? Text("Open Battlefield Map", bundle: .module) : Text("Create Battlefield Map…", bundle: .module)
            }
        }
    }
}

private struct MapDrilldownExistingButton: View {
    let model: MapDrilldownModel
    let choice: MapDrilldownModel.Choice

    var body: some View {
        Button {
            model.chooseExisting(choice)
        } label: {
            title
        }
    }

    private var title: Text {
        switch choice.target {
        case .village:
            choice.isTown ? Text("Choose Town Map…", bundle: .module) : Text("Choose Village Map…", bundle: .module)
        case .building:
            Text("Choose House Map…", bundle: .module)
        case .frame:
            Text("Choose Existing Map…", bundle: .module)
        case .area:
            switch choice.scale {
            case .world, .region: Text("Choose Region Map…", bundle: .module)
            case .local: Text("Choose Local Map…", bundle: .module)
            case .battlefield: Text("Choose Battlefield Map…", bundle: .module)
            }
        }
    }
}

/// The maps of the list, to link one of them to a spot.
private struct MapLinkPickerView: View {
    let model: MapDrilldownModel

    @State private var maps: [MapLinkChoice] = []
    @State private var search = ""
    @Environment(\.dismiss) private var dismiss

    private var found: [MapLinkChoice] {
        search.isEmpty ? maps : maps.filter { $0.name.localizedStandardContains(search) }
    }

    var body: some View {
        NavigationStack {
            List(found) { map in
                Button {
                    Task { await model.link(map.id) }
                } label: {
                    Label {
                        if map.name.isEmpty {
                            Text("Untitled", bundle: .module)
                        } else {
                            Text(verbatim: map.name)
                        }
                    } icon: {
                        Image(systemName: map.category == .landscape ? "globe.europe.africa" : "map")
                    }
                }
            }
            .overlay {
                if found.isEmpty {
                    ContentUnavailableView.search(text: search)
                }
            }
            .searchable(text: $search)
            .navigationTitle(Text("Choose Existing Map", bundle: .module))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) {
                        dismiss()
                    } label: {
                        Text("Cancel", bundle: .module)
                    }
                }
            }
        }
#if os(macOS)
        .frame(minWidth: 420, minHeight: 480)
#endif
        .onAppear { maps = model.pickableMaps() }
    }
}

/// Offers the next map when the party is near an edge of a landscape, and in a menu the other ways from this map.
private struct MapDrilldownBar: View {
    let model: MapDrilldownModel
    let map: MapModel
    let isGame: Bool

    @AppStorage(MapTileDisplay.storageKey) private var showsTiles = true

    var body: some View {
        let canContinue = MapDrilldown.canContinue(map)
        // The frames have their own menu.
        let linked = model.linkedMaps(of: map).filter { !$0.spot.hasPrefix("area:") }
        HStack {
#if !os(tvOS)
                if model.isDrawingArea {
                    Button {
                        model.isDrawingArea = false
                    } label: {
                        Text("Drag to draw a tile – Cancel", bundle: .module)
                    }
                    .buttonStyle(.borderedProminent)
                }
#endif
                if isGame {
                    ForEach(MapDrilldown.edgesReached(on: map), id: \.self) { direction in
                        MapDrilldownContinueButton(model: model, map: map, direction: direction, isGame: isGame)
                            .buttonStyle(.borderedProminent)
                    }
                }
                Menu {
                    if !model.areas.isEmpty {
                        Toggle(isOn: $showsTiles) {
                            Label {
                                Text("Show Map Tiles", bundle: .module)
                            } icon: {
                                Image(systemName: "rectangle.dashed")
                            }
                        }
                    }
                    MapAreaMenuItems(model: model, map: map)
                    if canContinue {
                        ForEach(MapDirection.allCases, id: \.self) { direction in
                            MapDrilldownContinueButton(model: model, map: map, direction: direction, isGame: isGame)
                        }
                    }
                    if !linked.isEmpty {
                        Menu {
                            ForEach(linked, id: \.spot) { item in
                                Button {
                                    Task { await model.unlink(item.spot, from: map) }
                                } label: {
                                    Text("Unlink “\(item.name)”", bundle: .module)
                                }
                            }
                        } label: {
                            Label {
                                Text("Linked Maps", bundle: .module)
                            } icon: {
                                Image(systemName: "link")
                            }
                        }
                    }
                    if model.parent(of: map) != nil {
                        Button {
                            Task { await model.goBack(from: map) }
                        } label: {
                            Label {
                                Text("Back to the Previous Map", bundle: .module)
                            } icon: {
                                Image(systemName: "arrow.uturn.backward")
                            }
                        }
                    }
                } label: {
                    Label {
                        Text("More Maps", bundle: .module)
                    } icon: {
                        Image(systemName: "map")
                    }
                    .labelStyle(.iconOnly)
                }
                .buttonStyle(.bordered)
        }
        .background(.regularMaterial, in: .capsule)
        .padding(.top)
    }
}

/// Draws a new frame, or takes one off the map.
private struct MapAreaMenuItems: View {
    let model: MapDrilldownModel
    let map: MapModel

    var body: some View {
#if !os(tvOS)
        Button {
            model.isDrawingArea = true
        } label: {
            Label {
                Text("Draw Map Tile", bundle: .module)
            } icon: {
                Image(systemName: "plus.viewfinder")
            }
        }
        if !model.areas.isEmpty {
            Menu {
                ForEach(Array(model.areas.enumerated()), id: \.element.id) { index, area in
                    Button(role: .destructive) {
                        Task { await model.removeArea(area.frame, from: map) }
                    } label: {
                        if area.name.isEmpty {
                            Text("Remove Tile \(index + 1)", bundle: .module)
                        } else {
                            Text("Remove “\(area.name)”", bundle: .module)
                        }
                    }
                }
            } label: {
                Label {
                    Text("Remove Tile", bundle: .module)
                } icon: {
                    Image(systemName: "rectangle.slash")
                }
            }
        }
#endif
    }
}

/// What a frame offers besides opening and choosing a map.
private struct MapDrilldownFrameButtons: View {
    let model: MapDrilldownModel
    let frame: MapAreaFrame
    let hasMap: Bool
    let map: MapModel

    var body: some View {
#if !os(tvOS)
        if !hasMap {
            Button {
                model.choosePicture(for: frame)
            } label: {
                Text("From Picture or PDF…", bundle: .module)
            }
        }
        Button(role: .destructive) {
            Task { await model.removeArea(frame, from: map) }
        } label: {
            Text("Remove Tile", bundle: .module)
        }
#endif
    }
}

private struct MapDrilldownContinueButton: View {
    let model: MapDrilldownModel
    let map: MapModel
    let direction: MapDirection
    let isGame: Bool

    var body: some View {
        Button {
            Task { await model.continueLandscape(toward: direction, from: map, isGame: isGame) }
        } label: {
            Label {
                Text(direction.title)
            } icon: {
                Image(systemName: direction.systemImage)
            }
        }
    }
}

extension View {
    /// Adds opening maps from `map` to a view that shows it to the game master.
    public func mapDrilldown(
        _ model: MapDrilldownModel, map: MapModel?, isGame: Bool, actions: NetworkActions? = nil, isVolume: Bool = false,
        showsBar: Bool = true, openInEditor: (@MainActor (UUID) -> Void)? = nil
    ) -> some View {
        modifier(MapDrilldownPresentation(
            model: model, map: map, isGame: isGame, actions: actions, isVolume: isVolume, showsBar: showsBar,
            openInEditor: openInEditor
        ))
    }
}
