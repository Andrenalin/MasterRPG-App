// @copyright André Trettin

#if os(iOS) && canImport(RoomPlan)

import RoomPlan
import SwiftUI

/// Hosts RoomPlan's own scanning view; it is a UIKit view and has no SwiftUI counterpart.
private struct RoomCaptureViewRepresentable: UIViewRepresentable {
    let captureView: RoomCaptureView

    func makeUIView(context: Context) -> RoomCaptureView {
        captureView
    }

    func updateUIView(_ uiView: RoomCaptureView, context: Context) {}
}

/// The scan of a building: RoomPlan's camera view with the buttons to finish a room, scan the next, and finish the building.
struct RoomScanView: View {
    let session: RoomScanSession
    let onCancel: () -> Void

    var body: some View {
        RoomCaptureViewRepresentable(captureView: session.captureView)
            .ignoresSafeArea()
            .overlay(alignment: .top) {
                RoomScanHeader(roomCount: session.rooms.count, onCancel: onCancel)
            }
            .overlay(alignment: .bottom) {
                RoomScanControls(session: session)
            }
            .overlay {
                if session.phase == .processing || session.phase == .building {
                    ProgressView()
                        .controlSize(.extraLarge)
                        .padding()
                        .glassEffect()
                }
            }
            .alert(
                Text("The scan failed", bundle: .module),
                isPresented: Binding(
                    get: { failureMessage != nil },
                    set: { if !$0 { session.recoverFromFailure() } }
                ),
                presenting: failureMessage
            ) { _ in
                Button {} label: {
                    Text("OK", bundle: .module)
                }
            } message: { message in
                Text(message)
            }
    }

    private var failureMessage: String? {
        guard case let .failed(message) = session.phase else { return nil }
        return message
    }
}

private struct RoomScanHeader: View {
    let roomCount: Int
    let onCancel: () -> Void

    var body: some View {
        HStack {
            Button(role: .cancel, action: onCancel) {
                Text("Cancel", bundle: .module)
            }
            .buttonStyle(.glass)
            Spacer()
            if roomCount > 0 {
                Text("Rooms scanned: \(roomCount)", bundle: .module)
                    .padding()
                    .glassEffect()
            }
        }
        .padding()
    }
}

private struct RoomScanControls: View {
    let session: RoomScanSession

    var body: some View {
        HStack {
            switch session.phase {
            case .scanning:
                Button {
                    session.finishRoom()
                } label: {
                    Text("Finish Room", bundle: .module)
                }
                .buttonStyle(.glassProminent)
            case .reviewing:
                @Bindable var session = session
                Picker(selection: $session.floorTexture) {
                    Text("Plain Floor", bundle: .module).tag(MapGeneratorFloorTexture?.none)
                    ForEach(MapGeneratorFloorTexture.Category.allCases.flatMap(\.textures)) { texture in
                        Text(texture.title).tag(Optional(texture))
                    }
                } label: {
                    Text("Floor", bundle: .module)
                }
                .pickerStyle(.menu)
                .buttonStyle(.glass)
                Button {
                    session.scanAnotherRoom()
                } label: {
                    Text("Scan Another Room", bundle: .module)
                }
                .buttonStyle(.glass)
                Button {
                    session.finish()
                } label: {
                    Text("Create Map", bundle: .module)
                }
                .buttonStyle(.glassProminent)
            case .processing, .building, .failed:
                EmptyView()
            }
        }
        .padding()
    }
}

#endif
