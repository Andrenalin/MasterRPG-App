// @copyright André Trettin

import CoreRPG
import SwiftUI

/// The detected walls and the rooms between them over the map picture, in the map's content
/// coordinates.
struct MapWallDetectionOverlayLayer: View {
    let session: MapEditorSession
    /// The map's zoom, so that the pins and lines keep their size on screen.
    let viewportScale: CGFloat

    var body: some View {
        if let overlay = session.wallDetection.detection.overlay {
            ZStack(alignment: .topLeading) {
                Image(decorative: overlay, scale: 1)
                    .resizable()
                    .interpolation(.medium)
                ForEach(Array(session.wallDetection.detection.rooms.enumerated()), id: \.element.id) { index, room in
                    MapDetectedRoomView(room: room, index: index, viewportScale: viewportScale)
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

/// A suggested room: its area in a color of its own and a pin on each corner.
struct MapDetectedRoomView: View {
    let room: MapRoomCandidate
    let index: Int
    let viewportScale: CGFloat

    private var color: Color {
        Color(hue: (Double(index) * 0.17).truncatingRemainder(dividingBy: 1), saturation: 0.7, brightness: 0.95)
    }

    var body: some View {
        let scale = max(viewportScale, 0.0001)
        ZStack(alignment: .topLeading) {
            MapDetectedRoomShape(polygon: room.polygon)
                .fill(color.opacity(0.35))
            MapDetectedRoomShape(polygon: room.polygon)
                .stroke(color, lineWidth: 3 / scale)
            ForEach(Array(room.polygon.enumerated()), id: \.offset) { _, point in
                Circle()
                    .fill(.white)
                    .overlay(Circle().stroke(color, lineWidth: 3 / scale))
                    .frame(width: 14 / scale, height: 14 / scale)
                    .position(point)
            }
        }
    }
}

private struct MapDetectedRoomShape: Shape {
    let polygon: [CGPoint]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addLines(polygon)
        path.closeSubpath()
        return path
    }
}

/// The bar over the map while walls are detected: it explains the colors of the overlay, saves the
/// walls on the map and removes the walls saved earlier.
struct MapWallDetectionBar: View {
    let detection: MapWallDetectionModel
    /// How many walls are saved on the map now.
    let savedCount: Int
    let onSave: () -> Void
    let onRemoveSaved: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        GlassEffectContainerView {
            HStack {
                switch detection.phase {
                case .idle:
                    EmptyView()
                case .analyzing:
                    ProgressView()
                    Text("Looking for walls…", bundle: .module)
                case .result:
                    VStack(alignment: .leading) {
                        Text("Walls found", bundle: .module)
                            .font(.headline)
                        Text("Red marks the walls.", bundle: .module)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text("Wall pieces: \(detection.detection.polygons.count)", bundle: .module)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        if let note = detection.note {
                            Text(note)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        if savedCount > 0 {
                            Text("Saved walls: \(savedCount)", bundle: .module)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                case .failed:
                    VStack(alignment: .leading) {
                        if let message = detection.failureMessage {
                            Text(message)
                        } else {
                            Text("No walls found on this map.", bundle: .module)
                        }
                        if savedCount > 0 {
                            Text("Saved walls: \(savedCount)", bundle: .module)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                Spacer()
                if savedCount > 0, !detection.isAnalyzing {
                    Button(action: onRemoveSaved) {
                        Text("Remove Saved Walls", bundle: .module)
                    }
                    .buttonStyle(.bordered)
                }
                if detection.phase == .result, !detection.detection.polygons.isEmpty {
                    Button(action: onSave) {
                        Text("Save", bundle: .module)
                    }
                    .buttonStyle(.borderedProminent)
                }
                Button(action: onDismiss) {
                    detection.phase == .analyzing
                        ? Text("Stop", bundle: .module)
                        : Text("Done", bundle: .module)
                }
                .buttonStyle(.bordered)
            }
            .padding()
            .frame(maxWidth: 560)
#if !os(visionOS)
            .glassEffect(.regular)
#endif
        }
        .padding(.horizontal)
        .accessibilityElement(children: .contain)
    }
}

#Preview("Result") {
    let detection = MapWallDetectionModel()
    var result = MapWallDetection.empty
    result.polygons = [
        [CGPoint(x: 20, y: 20), CGPoint(x: 180, y: 20), CGPoint(x: 180, y: 24), CGPoint(x: 20, y: 24)],
        [CGPoint(x: 20, y: 96), CGPoint(x: 180, y: 96), CGPoint(x: 180, y: 100), CGPoint(x: 20, y: 100)]
    ]
    detection.show(result)
    return MapWallDetectionBar(detection: detection, savedCount: 3, onSave: {}, onRemoveSaved: {}, onDismiss: {})
}
