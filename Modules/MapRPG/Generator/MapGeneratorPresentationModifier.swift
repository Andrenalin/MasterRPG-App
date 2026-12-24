// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import SwiftUI

/// Presents "New Map from Generator…": the questions with their preview, then the new map opens, or an alert tells that it
/// could not be saved.
struct MapGeneratorPresentationModifier: ViewModifier {
    let model: MapGeneratorModel
    /// Opens the new map; `nil` routes to it in the Map list.
    var open: (@MainActor (UUID) -> Void)?

    @Environment(\.routeActions) private var routeActions

    func body(content: Content) -> some View {
        content
            .sizedSheet(isPresented: isAsking, idealSize: .pickerSheet) {
                MapGeneratorView(model: model)
            }
            .onChange(of: model.mapIdToOpen) { _, mapId in
                guard let mapId else { return }
                if let open { open(mapId) } else { routeActions.routePage(.map, mapId, nil) }
                model.dismissResult()
            }
            .alert(
                Text("The map could not be created", bundle: .module),
                isPresented: isFailed
            ) {
                Button {} label: {
                    Text("OK", bundle: .module)
                }
            } message: {
                Text("The generated map could not be saved. Nothing was added to your library.", bundle: .module)
            }
    }

    private var isAsking: Binding<Bool> {
        // The sheet stays up until the new map is opened behind it, so the navigation does not race its dismissal.
        Binding(get: { model.isAsking || finishedMapId != nil }, set: { if !$0 { model.cancelAsking() } })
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
