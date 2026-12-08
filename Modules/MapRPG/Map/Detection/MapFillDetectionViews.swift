// @copyright André Trettin

import CoreRPG
import SwiftUI

/// The rooms the fill tool found over the map picture, in the map's content coordinates.
struct MapFillDetectionOverlayLayer: View {
    let session: MapEditorSession
    /// The map's zoom, so that the pins and lines keep their size on screen.
    let viewportScale: CGFloat

    var body: some View {
        if !session.fillDetection.rooms.isEmpty {
            ZStack(alignment: .topLeading) {
                ForEach(Array(session.fillDetection.rooms.enumerated()), id: \.element.id) { index, room in
                    MapDetectedRoomView(
                        room: MapRoomCandidate(id: room.id, polygon: room.polygon, walls: [], doors: [], area: 0),
                        index: index,
                        viewportScale: viewportScale
                    )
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

/// The bar over the map while the fill tool is on: what to do, and how far a color may differ.
struct MapFillDetectionBar: View {
    @Bindable var detection: MapFillDetectionModel
    let onToleranceChanged: () -> Void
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
                        VStack(alignment: .leading) {
                            Text("Tap inside a room", bundle: .module)
                                .font(.headline)
                            Group {
                                if detection.lastTapMissed {
                                    Text("No room found there.", bundle: .module)
                                } else {
                                    Text("Rooms filled: \(detection.rooms.count)", bundle: .module)
                                }
                            }
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    case .failed:
                        Text("The map could not be analyzed.", bundle: .module)
                    }
                    Spacer()
                    if detection.phase == .ready {
                        Button(action: onClear) {
                            Text("Clear", bundle: .module)
                        }
                        .disabled(detection.rooms.isEmpty)
                    }
                    Button(action: onDismiss) {
                        Text("Done", bundle: .module)
                    }
                    .buttonStyle(.borderedProminent)
                }
#if !os(tvOS)
                if detection.phase == .ready {
                    LabeledContent {
                        Slider(value: $detection.tolerance, in: MapFillDetectionModel.toleranceRange) { isEditing in
                            guard !isEditing else { return }
                            onToleranceChanged()
                        }
                    } label: {
                        Text("Tolerance", bundle: .module)
                    }
                }
#endif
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

#Preview("Ready") {
    let detection = MapFillDetectionModel()
    detection.begin()
    detection.ready(with: MapFillPicture(width: 1, height: 1, pixels: [0, 0, 0], canvasSize: CGSize(width: 1, height: 1)))
    return MapFillDetectionBar(detection: detection, onToleranceChanged: {}, onClear: {}, onDismiss: {})
}
