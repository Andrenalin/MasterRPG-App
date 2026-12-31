// @copyright André Trettin

import CoreRPG
import SwiftUI

/// The settings and rooms of a map, and, once it has map tiles, a segment to list those instead of the rooms.
struct DetailEntriesView: View {
    private enum Segment {
        case rooms, tiles
    }

    let root: MapRootModel
    let model: MapModel

    @State private var segment = Segment.rooms
    /// Opening and linking the maps of the tiles from here.
    @State private var drilldown = MapDrilldownModel()

    var body: some View {
        // The settings are always there, so they carry the loading: a view of its own would add a gap to every map.
        DisplayConfigEditor(model: model)
            .onChange(of: model.id) {
                segment = .rooms
                load()
            }
            // The editor adds and links tiles.
            .onChange(of: model.generation) { load() }
            .onAppear(perform: load)

        if !drilldown.areas.isEmpty {
            Picker(selection: $segment) {
                Text("Rooms", bundle: .module).tag(Segment.rooms)
                Text("Map Tiles", bundle: .module).tag(Segment.tiles)
            } label: {
                Text("Show", bundle: .module)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .mapDrilldown(drilldown, map: model, isGame: false, showsBar: false)
        }

        if segment == .tiles, !drilldown.areas.isEmpty {
            DetailTilesView(model: model, drilldown: drilldown)
        } else if let sheetRootModel = root.editController.editorModel.sheetRootModel {
            SheetRootEditorView(
                root: root.rootController,
                sheetRootModel: sheetRootModel,
                headerTitle: String(localized: "Rooms", bundle: .module),
                linkTypes: LinkMapModuleTransferable.self
            )
        }
    }

    private func load() {
        drilldown.attach(root: root)
        drilldown.showAreas(of: model)
    }
}

/// The map tiles of a map, each with the map it opens.
private struct DetailTilesView: View {
    let model: MapModel
    let drilldown: MapDrilldownModel

    var body: some View {
        Section {
            ForEach(drilldown.areas) { area in
                DetailTileRow(model: model, drilldown: drilldown, area: area)
            }
        } header: {
            Text("Map Tiles", bundle: .module)
        }
    }
}

private struct DetailTileRow: View {
    let model: MapModel
    let drilldown: MapDrilldownModel
    let area: MapDrilldownModel.Area

    var body: some View {
        HStack {
            Button {
                Task { await drilldown.openArea(area, on: model) }
            } label: {
                Label {
                    Text(verbatim: area.title)
                } icon: {
                    Image(systemName: area.mapId == nil ? "plus.viewfinder" : "map")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
#if !os(tvOS)
            Menu {
                Button {
                    Task { await drilldown.pickMap(for: area, on: model) }
                } label: {
                    Label {
                        Text("Choose Existing Map…", bundle: .module)
                    } icon: {
                        Image(systemName: "link")
                    }
                }
                Button(role: .destructive) {
                    Task { await drilldown.removeArea(area.frame, from: model) }
                } label: {
                    Label {
                        Text("Remove Tile", bundle: .module)
                    } icon: {
                        Image(systemName: "rectangle.slash")
                    }
                }
            } label: {
                Label {
                    Text("Tile Actions", bundle: .module)
                } icon: {
                    Image(systemName: "ellipsis.circle")
                }
                .labelStyle(.iconOnly)
            }
            .buttonStyle(.borderless)
            .fixedSize()
#endif
        }
    }
}

#Preview(traits: .mockData) {
    @Previewable @Environment(MapRootModel.self) var root
    ScrollView {
        LazyVStack(alignment: .leading) {
            DetailEntriesView(root: root, model: root.itemController.itemOrEmpty(for: MapModel.previewId))
        }
    }
}
