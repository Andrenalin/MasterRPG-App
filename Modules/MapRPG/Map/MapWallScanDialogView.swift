// @copyright André Trettin

import SwiftUI

/// The dialog over the map editor while the Scan button looks for walls, doors, windows or rooms: what is searched, how many
/// were found so far, and Stop while the scan runs or OK once it is done.
struct MapWallScanDialogView: View {
    let scan: MapWallScan
    let stop: () -> Void
    let done: () -> Void

    private var isFinished: Bool { scan.phase == .finished }
    private var found: Int { scan.found }

    var body: some View {
        VStack {
            HStack {
                if !isFinished {
                    ProgressView()
                }
                MapWallScanDialogTitleView(type: scan.type)
                    .font(.headline)
            }
            MapWallScanDialogCounterView(type: scan.type, found: found)
                .font(.title3.monospacedDigit())
                .contentTransition(.numericText(value: Double(found)))
                .animation(.default, value: found)
            if isFinished, found == 0 {
                MapWallScanDialogEmptyHintView(type: scan.type)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            if isFinished {
                Button(action: done) {
                    Text("OK", bundle: .module)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
#if !os(tvOS)
                .keyboardShortcut(.defaultAction)
#endif
            } else {
                Button(role: .cancel, action: stop) {
                    Text("Stop", bundle: .module)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
#if !os(tvOS)
                .keyboardShortcut(.cancelAction)
#endif
            }
        }
        .padding()
        .frame(maxWidth: 320)
#if os(visionOS)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
#else
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24))
#endif
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }
}

private struct MapWallScanDialogTitleView: View {
    let type: MapRoomType

    var body: some View {
        switch type {
        case .door: Text("Search for Doors", bundle: .module)
        case .window: Text("Search for Windows", bundle: .module)
        case .room: Text("Search for Rooms", bundle: .module)
        default: Text("Search for Walls", bundle: .module)
        }
    }
}

private struct MapWallScanDialogCounterView: View {
    let type: MapRoomType
    let found: Int

    var body: some View {
        switch type {
        case .door: Text("Doors found: \(found)", bundle: .module)
        case .window: Text("Windows found: \(found)", bundle: .module)
        case .room: Text("Rooms found: \(found)", bundle: .module)
        default: Text("Walls found: \(found)", bundle: .module)
        }
    }
}

#Preview("Searching, revealing, done, nothing found") {
    VStack {
        MapWallScanDialogView(scan: MapWallScan(type: .wall, phase: .searching, found: 0), stop: {}, done: {})
        MapWallScanDialogView(scan: MapWallScan(type: .door, phase: .revealing, found: 42), stop: {}, done: {})
        MapWallScanDialogView(scan: MapWallScan(type: .wall, phase: .finished, found: 165), stop: {}, done: {})
        MapWallScanDialogView(scan: MapWallScan(type: .room, phase: .finished, found: 0), stop: {}, done: {})
    }
    .padding()
    .background(Color.gray.gradient)
}

/// Why a finished scan found nothing, and what to do about it.
private struct MapWallScanDialogEmptyHintView: View {
    let type: MapRoomType

    var body: some View {
        if type == .room {
            Text("No closed room was found. Rooms need walls, doors and windows that enclose them.", bundle: .module)
        } else {
            Text("No more walls, doors or windows like the last one were found in the map picture.", bundle: .module)
        }
    }
}
