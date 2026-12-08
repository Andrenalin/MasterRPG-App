// @copyright André Trettin

import CoreRPG
import SwiftUI

/// The bar over the map while rooms are detected: it names the suggested room and offers
/// Accept, Skip and Stop; after the run it shows the result.
struct MapRoomDetectionReviewBar: View {
    let detection: MapRoomDetectionModel
    let onAccept: () -> Void
    let onSkip: () -> Void
    let onStop: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        GlassEffectContainerView {
            VStack {
                switch detection.phase {
                case .idle:
                    EmptyView()
                case .analyzing:
                    MapRoomDetectionAnalyzingContent(onStop: onStop)
                case .reviewing:
                    MapRoomDetectionReviewContent(
                        acceptedCount: detection.acceptedCount,
                        remainingCount: detection.remainingCount,
                        onAccept: onAccept,
                        onSkip: onSkip,
                        onStop: onStop
                    )
                case .finished:
                    MapRoomDetectionResultContent(
                        message: detection.acceptedCount > 0
                            ? Text("\(detection.acceptedCount) rooms added. No more rooms found.", bundle: .module)
                            : Text("No rooms found.", bundle: .module),
                        onDismiss: onDismiss
                    )
                case .failed:
                    MapRoomDetectionResultContent(
                        message: Text("The map could not be analyzed.", bundle: .module),
                        onDismiss: onDismiss
                    )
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

private enum MapRoomDetectionShortcut {
    /// Return.
    case accept
    /// Escape.
    case stop
}

private extension View {
    /// The keyboard shortcut of a button of the bar; tvOS has none.
    @ViewBuilder
    func roomDetectionShortcut(_ shortcut: MapRoomDetectionShortcut) -> some View {
#if os(tvOS)
        self
#else
        switch shortcut {
        case .accept: keyboardShortcut(.defaultAction)
        case .stop: keyboardShortcut(.cancelAction)
        }
#endif
    }
}

private struct MapRoomDetectionAnalyzingContent: View {
    let onStop: () -> Void

    var body: some View {
        HStack {
            ProgressView()
            Text("Looking for rooms…", bundle: .module)
            Spacer()
            Button(role: .cancel, action: onStop) {
                Text("Stop", bundle: .module)
            }
            .buttonStyle(.bordered)
        }
    }
}

private struct MapRoomDetectionReviewContent: View {
    let acceptedCount: Int
    let remainingCount: Int
    let onAccept: () -> Void
    let onSkip: () -> Void
    let onStop: () -> Void

    var body: some View {
        VStack {
            VStack {
                Text("Room \(acceptedCount + 1)", bundle: .module)
                    .font(.headline)
                Group {
                    if remainingCount > 0 {
                        Text("Move the pins if needed. \(remainingCount) more found.", bundle: .module)
                    } else {
                        Text("Move the pins if needed. This is the last room found.", bundle: .module)
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .accessibilityElement(children: .combine)

            HStack {
                Button(role: .cancel, action: onStop) {
                    Text("Stop", bundle: .module)
                }
                .roomDetectionShortcut(.stop)

                Button(action: onSkip) {
                    Text("Skip", bundle: .module)
                }

                Button(action: onAccept) {
                    Text("Accept", bundle: .module)
                }
                .buttonStyle(.borderedProminent)
                .roomDetectionShortcut(.accept)
                .accessibilityHint(Text("Keeps this room and shows the next one.", bundle: .module))
            }
            .buttonStyle(.bordered)
        }
    }
}

private struct MapRoomDetectionResultContent: View {
    let message: Text
    let onDismiss: () -> Void

    var body: some View {
        HStack {
            message
            Spacer()
            Button(action: onDismiss) {
                Text("Done", bundle: .module)
            }
            .buttonStyle(.borderedProminent)
            .roomDetectionShortcut(.accept)
        }
    }
}

#Preview("Reviewing") {
    let detection = MapRoomDetectionModel()
    detection.show(
        MapRoomDetectionModel.Suggestion(
            entryId: UUID(),
            candidate: MapRoomCandidate(
                id: UUID(),
                polygon: [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 100)],
                walls: [],
                doors: [],
                area: 5_000
            )
        ),
        remaining: 4
    )
    return MapRoomDetectionReviewBar(
        detection: detection,
        onAccept: {},
        onSkip: {},
        onStop: {},
        onDismiss: {}
    )
}
