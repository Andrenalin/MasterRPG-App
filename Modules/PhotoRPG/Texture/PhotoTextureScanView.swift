// @copyright André Trettin

#if !os(tvOS)

import SwiftUI

/// The sheet of the texture scan: choose the materials, watch the photos being read, choose the tiles to keep.
struct PhotoTextureScanView: View {
    @State private var model: PhotoTextureScanModel

    @Environment(\.dismiss) private var dismiss

    init(controller: PhotoTextureScanController) {
        _model = State(initialValue: PhotoTextureScanModel(controller: controller))
    }

    var body: some View {
        NavigationStack {
            Group {
                switch model.phase {
                case .ready:
                    PhotoTextureScanSetupView(model: model)
                case .added(let count):
                    PhotoTextureScanDoneView(count: count)
                case .scanning, .finished, .adding:
                    PhotoTextureScanResultsView(model: model)
                }
            }
            .navigationTitle(Text("Scan for Textures", bundle: .module))
            #if !os(macOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        if case .added = model.phase {
                            Text("Done", bundle: .module)
                        } else {
                            Text("Cancel", bundle: .module)
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    PhotoTextureScanActionButton(model: model)
                }
            }
        }
        .task { model.refreshPhotoCount() }
        // A scan that outlives its sheet would go on reading photos for nobody.
        .onDisappear { model.stop() }
        #if os(macOS)
        .frame(minWidth: 520, idealWidth: 640, minHeight: 460, idealHeight: 620)
        #endif
    }
}

/// The button of the sheet's confirmation slot: Scan, Stop or Add, by the phase.
private struct PhotoTextureScanActionButton: View {
    let model: PhotoTextureScanModel

    var body: some View {
        switch model.phase {
        case .ready:
            Button {
                model.start()
            } label: {
                Text("Scan", bundle: .module)
            }
            .disabled(!model.canStart || model.photosToScan == 0)
        case .scanning:
            Button {
                model.stop()
            } label: {
                Text("Stop", bundle: .module)
            }
        case .finished:
            Button {
                Task { await model.add() }
            } label: {
                Text("Add \(model.selectedCount)", bundle: .module)
            }
            .disabled(model.selectedCount == 0)
        case .adding:
            ProgressView()
        case .added:
            EmptyView()
        }
    }
}

/// The materials to look for and whether to read the photos an earlier scan read again.
private struct PhotoTextureScanSetupView: View {
    @Bindable var model: PhotoTextureScanModel

    var body: some View {
        Form {
            Section {
                ForEach(PhotoTextureMaterial.allCases) { material in
                    Toggle(isOn: binding(for: material)) {
                        Label(material.title, systemImage: material.systemImage)
                    }
                }
            } header: {
                Text("Materials", bundle: .module)
            } footer: {
                Text(
                    "The scan looks through every photo of the library for patches of these materials and makes a tile of each, one that repeats without a seam.",
                    bundle: .module
                )
            }
            Section {
                Toggle(isOn: $model.skipsScannedPhotos) {
                    Text("Skip Photos Scanned Before", bundle: .module)
                }
            } footer: {
                Text(
                    "^[\(model.photosToScan) photo](inflect: true) to read. Photos that are only in iCloud are skipped. Nothing is added until you choose the tiles.",
                    bundle: .module
                )
            }
        }
        .formStyle(.grouped)
    }

    private func binding(for material: PhotoTextureMaterial) -> Binding<Bool> {
        Binding {
            model.materials.contains(material)
        } set: { isOn in
            if isOn {
                model.materials.insert(material)
            } else {
                model.materials.remove(material)
            }
        }
    }
}

/// The progress of the scan and the tiles it found.
private struct PhotoTextureScanResultsView: View {
    let model: PhotoTextureScanModel

    var body: some View {
        ScrollView {
            PhotoTextureScanStatusView(model: model)
            if model.found.isEmpty, !model.isScanning {
                ContentUnavailableView {
                    Label {
                        Text("No Textures Found", bundle: .module)
                    } icon: {
                        Image(systemName: "square.dashed")
                    }
                } description: {
                    Text("None of the photos read has a patch of the chosen materials that looks the same all over.", bundle: .module)
                }
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140))]) {
                    ForEach(model.found) { tile in
                        PhotoTextureTileView(tile: tile, isSelected: model.selection.contains(tile.id)) {
                            model.toggle(tile)
                        }
                    }
                }
                .padding(.horizontal)
            }
        }
        .toolbar {
            ToolbarItem(placement: .secondaryAction) {
                Menu {
                    Button {
                        model.selectAll()
                    } label: {
                        Text("Select All", bundle: .module)
                    }
                    Button {
                        model.selectNone()
                    } label: {
                        Text("Select None", bundle: .module)
                    }
                } label: {
                    Label {
                        Text("Selection", bundle: .module)
                    } icon: {
                        Image(systemName: "checklist")
                    }
                }
                .disabled(model.found.isEmpty || model.phase != .finished)
            }
        }
    }
}

private struct PhotoTextureScanStatusView: View {
    let model: PhotoTextureScanModel

    var body: some View {
        VStack(alignment: .leading) {
            if model.isScanning {
                ProgressView(value: Double(model.photosDone), total: Double(max(model.photoTotal, 1)))
                Text("Photo \(model.photosDone) of \(model.photoTotal)", bundle: .module)
            } else {
                Text("^[\(model.photosDone) photo](inflect: true) read.", bundle: .module)
            }
            Text("^[\(model.found.count) texture](inflect: true) found.", bundle: .module)
            if model.unreadablePhotos > 0 {
                Text("^[\(model.unreadablePhotos) photo](inflect: true) could not be read, for example because the file is only in iCloud.", bundle: .module)
                    .foregroundStyle(.secondary)
            }
            if model.reachedLimit {
                Text("The scan stopped at \(PhotoTextureScanModel.maximumFound) textures. Add the ones you want and scan again for the rest.", bundle: .module)
                    .foregroundStyle(.secondary)
            }
        }
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
    }
}

/// A tile of the review: its picture, the material and the photo it comes from, ticked when it is going to be added.
private struct PhotoTextureTileView: View {
    let tile: PhotoTextureFound
    let isSelected: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            VStack(alignment: .leading) {
                Image(decorative: tile.hit.preview, scale: 1)
                    .resizable()
                    .scaledToFit()
                    .overlay(alignment: .topTrailing) {
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                            .symbolRenderingMode(.multicolor)
                            .font(.title2)
                            .padding(.horizontal)
                    }
                Text(tile.hit.material.title)
                    .font(.caption.bold())
                if !tile.sourceName.isEmpty {
                    Text(tile.sourceName)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            tile.sourceName.isEmpty
                ? Text("\(tile.hit.material.title) texture", bundle: .module)
                : Text("\(tile.hit.material.title) texture from \(tile.sourceName)", bundle: .module)
        )
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct PhotoTextureScanDoneView: View {
    let count: Int

    var body: some View {
        ContentUnavailableView {
            Label {
                Text("^[\(count) Texture](inflect: true) Added", bundle: .module)
            } icon: {
                Image(systemName: "checkmark.circle")
            }
        } description: {
            Text("They are Photos in the Textures folder. Choose them as the texture of a wall in the map editor.", bundle: .module)
        }
    }
}

#endif
