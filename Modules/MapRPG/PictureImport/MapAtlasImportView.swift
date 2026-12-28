// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import SwiftUI
import UniformTypeIdentifiers

/// Presents "Add Maps from Files": the choice of the files, then the review of where their pictures were found.
struct MapAtlasImportPresentation: ViewModifier {
    @Bindable var model: MapAtlasImportModel
    /// The overview map files are being chosen for.
    @Binding var choosingFor: UUID?

    func body(content: Content) -> some View {
        content
            .fileImporter(isPresented: isChoosing, allowedContentTypes: [.image, .pdf], allowsMultipleSelection: true) { result in
                guard let mapId = choosingFor, case let .success(urls) = result else { return }
                choosingFor = nil
                model.start(mapId: mapId, urls: urls)
            } onCancellation: {
                choosingFor = nil
            }
            .sizedSheet(isPresented: isPresented, idealSize: .pickerSheet) {
                MapAtlasImportView(model: model)
            }
    }

    private var isChoosing: Binding<Bool> {
        Binding(get: { choosingFor != nil }, set: { _ in })
    }

    private var isPresented: Binding<Bool> {
        Binding(get: { model.isPresented }, set: { if !$0 { model.cancel() } })
    }
}

/// Progress while the files are read, then the found places to check before the maps are made.
struct MapAtlasImportView: View {
    @Bindable var model: MapAtlasImportModel

    var body: some View {
        NavigationStack {
            Group {
                switch model.phase {
                case .idle:
                    EmptyView()
                case .reading:
                    MapAtlasProgressView(
                        title: Text("Looking for the pictures on the map", bundle: .module),
                        completed: model.completed, total: model.total
                    )
                case .saving:
                    MapAtlasProgressView(title: Text("Saving the maps", bundle: .module), completed: model.completed, total: model.total)
                case .review:
                    MapAtlasReviewList(model: model)
                case let .failed(failure):
                    MapAtlasFailureView(failure: failure)
                }
            }
            .navigationTitle(Text("Add Maps from Files", bundle: .module))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) {
                        model.cancel()
                    } label: {
                        Text("Cancel", bundle: .module)
                    }
                }
                if model.phase == .review {
                    ToolbarItem(placement: .confirmationAction) {
                        Button {
                            model.create()
                        } label: {
                            Text("Create \(model.chosenCount) Maps", bundle: .module)
                        }
                        .disabled(model.chosenCount == 0)
                    }
                }
            }
        }
#if os(macOS)
        .frame(minWidth: 560, minHeight: 620)
#endif
    }
}

private struct MapAtlasProgressView: View {
    let title: Text
    let completed: Int
    let total: Int

    var body: some View {
        VStack {
            if total > 0 {
                ProgressView(value: Double(min(completed, total)), total: Double(total)) {
                    title
                } currentValueLabel: {
                    Text("\(completed) of \(total) pictures", bundle: .module)
                }
            } else {
                ProgressView { title }
            }
        }
        .padding()
    }
}

private struct MapAtlasFailureView: View {
    let failure: MapAtlasImportModel.Failure

    var body: some View {
        ContentUnavailableView {
            Label {
                Text("No Maps Added", bundle: .module)
            } icon: {
                Image(systemName: "map")
            }
        } description: {
            switch failure {
            case .noOverview:
                Text("The picture of this map could not be read.", bundle: .module)
            case .noPictures:
                Text("The chosen files hold no picture large enough for a map.", bundle: .module)
            }
        }
    }
}

private struct MapAtlasReviewList: View {
    @Bindable var model: MapAtlasImportModel

    var body: some View {
        List {
            if let overview = model.overview {
                MapAtlasOverviewImage(image: overview.image, entries: model.entries)
            }
            Section {
                ForEach($model.entries) { $entry in
                    if entry.canBeIncluded {
                        Toggle(isOn: $entry.isIncluded) {
                            MapAtlasRow(entry: entry, thumbnail: model.thumbnails[entry.id])
                        }
                    }
                }
            } header: {
                Text("Found on the Map", bundle: .module)
            }
            if model.entries.contains(where: { !$0.canBeIncluded }) {
                Section {
                    ForEach(model.entries.filter { !$0.canBeIncluded }) { entry in
                        MapAtlasRow(entry: entry, thumbnail: model.thumbnails[entry.id])
                    }
                } header: {
                    Text("Left Out", bundle: .module)
                } footer: {
                    Text("To add one of these by hand, draw an area on the map and choose its picture.", bundle: .module)
                }
            }
        }
    }
}

/// The overview map with a frame for every chosen picture.
private struct MapAtlasOverviewImage: View {
    let image: CGImage
    let entries: [MapAtlasEntry]

    var body: some View {
        Image(decorative: image, scale: 1)
            .resizable()
            .scaledToFit()
            .overlay {
                Canvas { context, size in
                    for entry in entries where entry.isIncluded && entry.canBeIncluded {
                        guard let rect = entry.picture.match?.rect else { continue }
                        let frame = Path(CGRect(
                            x: rect.minX * size.width, y: rect.minY * size.height,
                            width: rect.width * size.width, height: rect.height * size.height
                        ))
                        context.stroke(frame, with: .color(.black), lineWidth: 3)
                        context.stroke(frame, with: .color(.yellow), lineWidth: 1.5)
                    }
                }
            }
            .clipped()
            .accessibilityLabel(Text("Overview map with the areas of the chosen maps", bundle: .module))
    }
}

private struct MapAtlasRow: View {
    let entry: MapAtlasEntry
    let thumbnail: CGImage?

    var body: some View {
        HStack {
            if let thumbnail {
                Image(decorative: thumbnail, scale: 1)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 64, height: 64)
            }
            VStack(alignment: .leading) {
                Text(verbatim: entry.picture.name)
                status
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var status: Text {
        switch entry.status {
        case .placed:
            entry.picture.isPrintedOver
                ? Text("Something is printed over it", bundle: .module)
                : Text("Found", bundle: .module)
        case let .sameArea(name):
            Text("Same area as \(name)", bundle: .module)
        case .notFound:
            Text("Not found on the map", bundle: .module)
        case .illustration:
            Text("A drawing, not a map", bundle: .module)
        }
    }
}

#Preview(traits: .mockData) {
    MapAtlasImportView(model: .preview)
}

#endif
