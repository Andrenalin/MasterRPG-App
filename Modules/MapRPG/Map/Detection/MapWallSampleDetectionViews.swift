// @copyright André Trettin

import CoreRPG
import SwiftUI

/// The walls, doors and rooms the wall picking tool found, with a marker on each spot the user
/// tapped, over the map picture in the map's content coordinates.
struct MapWallSampleOverlayLayer: View {
    let session: MapEditorSession
    /// The map's zoom, so that the markers and lines keep their size on screen.
    let viewportScale: CGFloat

    var body: some View {
        let sampling = session.sampleDetection
        if sampling.isVisible, !sampling.samples.isEmpty {
            ZStack(alignment: .topLeading) {
                if let overlay = sampling.detection.overlay {
                    Image(decorative: overlay, scale: 1)
                        .resizable()
                        .interpolation(.medium)
                }
                ForEach(Array(sampling.detection.rooms.enumerated()), id: \.element.id) { index, room in
                    MapDetectedRoomView(room: room, index: index, viewportScale: viewportScale)
                }
                ForEach(sampling.samples) { sample in
                    MapWallSampleMarker(kind: sample.kind, viewportScale: viewportScale)
                        .position(sample.seed)
                }
            }
            .frame(
                width: session.mapCanvasSize.width,
                height: session.mapCanvasSize.height,
                alignment: .topLeading
            )
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// A tapped spot: a ring in the color its walls or doors are shown in.
private struct MapWallSampleMarker: View {
    let kind: MapWallSampleKind
    let viewportScale: CGFloat

    var body: some View {
        let scale = max(viewportScale, 0.0001)
        Circle()
            .fill(.white.opacity(0.9))
            .overlay(Circle().stroke(kind == .door ? Color.blue : Color.red, lineWidth: 3 / scale))
            .frame(width: 14 / scale, height: 14 / scale)
    }
}

/// The bar over the map while walls are picked: whether the next tap marks a wall or a door, what
/// was found, and how far a color may differ.
struct MapWallSampleBar: View {
    @Bindable var detection: MapWallSampleDetectionModel
    let onToleranceChanged: () -> Void
    let onUndo: () -> Void
    let onClear: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        GlassEffectContainerView {
            VStack(alignment: .leading) {
                HStack {
                    switch detection.phase {
                    case .idle:
                        EmptyView()
                    case .preparing:
                        ProgressView()
                        Text("Preparing the picture…", bundle: .module)
                    case .ready:
                        MapWallSampleStatus(detection: detection)
                    case .failed:
                        Text("The map could not be analyzed.", bundle: .module)
                    }
                    Spacer()
                    if detection.phase == .ready {
                        Button(action: onUndo) {
                            Text("Undo", bundle: .module)
                        }
                        .disabled(detection.samples.isEmpty)
                        Button(action: onClear) {
                            Text("Clear", bundle: .module)
                        }
                        .disabled(detection.samples.isEmpty)
                    }
                    Button(action: onDismiss) {
                        Text("Done", bundle: .module)
                    }
                    .buttonStyle(.borderedProminent)
                }
                if detection.phase == .ready {
                    Picker(selection: $detection.kind) {
                        Text("Wall", bundle: .module).tag(MapWallSampleKind.wall)
                        Text("Door", bundle: .module).tag(MapWallSampleKind.door)
                    } label: {
                        Text("Next tap marks a", bundle: .module)
                    }
                    .pickerStyle(.segmented)
#if !os(tvOS)
                    LabeledContent {
                        Slider(value: $detection.tolerance, in: MapWallSampleDetectionModel.toleranceRange) { isEditing in
                            guard !isEditing else { return }
                            onToleranceChanged()
                        }
                    } label: {
                        Text("Tolerance", bundle: .module)
                    }
#endif
                }
            }
            .padding()
            .frame(maxWidth: 520)
#if !os(visionOS)
            .glassEffect(.regular)
#endif
        }
        .padding(.horizontal)
        .accessibilityElement(children: .contain)
    }
}

/// The headline and the counts of the bar.
private struct MapWallSampleStatus: View {
    let detection: MapWallSampleDetectionModel

    var body: some View {
        VStack(alignment: .leading) {
            Group {
                if detection.kind == .door {
                    Text("Tap on a door", bundle: .module)
                } else {
                    Text("Tap on a wall", bundle: .module)
                }
            }
            .font(.headline)
            Group {
                if detection.isCalculating {
                    Text("Looking for walls…", bundle: .module)
                } else if detection.samples.isEmpty {
                    Text("Walls and doors of that color are found.", bundle: .module)
                } else {
                    Text("Samples: \(detection.samples.count) · Room suggestions: \(detection.detection.rooms.count)", bundle: .module)
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview("Ready") {
    let detection = MapWallSampleDetectionModel()
    detection.begin()
    detection.ready(with: MapFillPicture(width: 1, height: 1, pixels: [0, 0, 0], canvasSize: CGSize(width: 1, height: 1)))
    return MapWallSampleBar(detection: detection, onToleranceChanged: {}, onUndo: {}, onClear: {}, onDismiss: {})
}
