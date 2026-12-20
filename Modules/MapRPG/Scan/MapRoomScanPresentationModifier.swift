// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import SwiftUI

/// Presents what follows "New Map from Room Scan…": the scanner, a progress sheet while the map is saved, then the new map
/// opens, or an alert tells that it could not be saved.
struct MapRoomScanPresentationModifier: ViewModifier {
    let model: MapRoomScanModel

    @Environment(\.routeActions) private var routeActions

    func body(content: Content) -> some View {
        content
#if os(iOS) && canImport(RoomPlan)
            .fullScreenCover(isPresented: isScanning) {
                if let session = model.session {
                    RoomScanView(session: session) {
                        model.cancel()
                    }
                }
            }
#endif
            .sizedSheet(isPresented: isSaving, idealSize: .panelSheet) {
                ProgressView {
                    Text("Creating the map…", bundle: .module)
                }
                .padding()
                .interactiveDismissDisabled()
            }
            .onChange(of: finishedMapId) { _, mapId in
                // The new map is selected as soon as it is saved. Its rooms stay hidden from the players until the
                // game master reveals them.
                guard let mapId else { return }
                routeActions.routePage(.map, mapId, nil)
                model.dismissResult()
            }
            .alert(
                Text("Room Scan", bundle: .module),
                isPresented: Binding(get: { model.needsRelaunch }, set: { model.needsRelaunch = $0 })
            ) {
                Button(role: .cancel) {} label: {
                    Text("OK", bundle: .module)
                }
            } message: {
                Text("Restart the app to scan rooms. A 3D view was already opened in this session and blocks the camera.", bundle: .module)
            }
            .alert(
                Text("The map could not be created", bundle: .module),
                isPresented: isFailed
            ) {
                Button {} label: {
                    Text("OK", bundle: .module)
                }
            } message: {
                Text("The scan could not be saved. Nothing was added to your library.", bundle: .module)
            }
    }

    private var isScanning: Binding<Bool> {
        Binding(get: { model.phase == .scanning }, set: { if !$0, model.phase == .scanning { model.cancel() } })
    }

    private var isSaving: Binding<Bool> {
        // The progress sheet stays up until the map is opened behind it, so the navigation does not race its dismissal.
        Binding(get: { model.phase == .saving || finishedMapId != nil }, set: { _ in })
    }

    private var finishedMapId: UUID? {
        guard case let .finished(mapId) = model.phase else { return nil }
        return mapId
    }

    private var isFailed: Binding<Bool> {
        Binding(get: { model.phase == .failed }, set: { if !$0 { model.dismissResult() } })
    }
}

#endif
