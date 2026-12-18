// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import SwiftUI

/// Presents what follows "New Map from Room Scan…": the scanner, a progress sheet while the map is saved, and an alert that
/// offers to go to the new map or tells that it could not be saved.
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
            .alert(
                Text("Map Created", bundle: .module),
                isPresented: isFinished,
                presenting: finishedMapId
            ) { mapId in
                Button(role: .cancel) {} label: {
                    Text("Cancel", bundle: .module)
                }
                Button {
                    routeActions.routePage(.map, mapId, nil)
                } label: {
                    Text("Go to Map", bundle: .module)
                }
            } message: { _ in
                Text("The scanned building was saved as a map. Its rooms are not shown to the players until you reveal them. Go to the map?", bundle: .module)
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
        Binding(get: { model.phase == .saving }, set: { _ in })
    }

    private var finishedMapId: UUID? {
        guard case let .finished(mapId) = model.phase else { return nil }
        return mapId
    }

    private var isFinished: Binding<Bool> {
        Binding(get: { finishedMapId != nil }, set: { if !$0 { model.dismissResult() } })
    }

    private var isFailed: Binding<Bool> {
        Binding(get: { model.phase == .failed }, set: { if !$0 { model.dismissResult() } })
    }
}

#endif
