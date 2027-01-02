// @copyright André Trettin

import CoreRPG
import SwiftUI

/// What a long press or a tile offers, as an opaque sheet of solid buttons: the system dialog draws its buttons on glass,
/// which cannot be read over a map.
struct MapDrilldownOfferPresentation: ViewModifier {
    let model: MapDrilldownModel

    @State private var isShown = false
    /// What was picked, run once the sheet is gone: it may present the next one.
    @State private var picked: (@MainActor () -> Void)?

    func body(content: Content) -> some View {
        content
            .onChange(of: model.offer != nil, initial: true) { _, isOffering in
                isShown = isOffering
            }
            .sheet(isPresented: $isShown, onDismiss: finish) {
                // The offer stays until the sheet is gone, so that it does not empty while it closes.
                if let offer = model.offer {
                    MapDrilldownOfferView(model: model, offer: offer) { action in
                        picked = action
                        isShown = false
                    }
                }
            }
    }

    private func finish() {
        let action = picked
        picked = nil
        if let action {
            action()
        } else {
            model.offer = nil
        }
    }
}

/// Closes the sheet and then does what was picked.
private typealias MapDrilldownPick = (@escaping @MainActor () -> Void) -> Void

private struct MapDrilldownOfferView: View {
    let model: MapDrilldownModel
    let offer: MapDrilldownModel.Offer
    let pick: MapDrilldownPick

    @State private var height: CGFloat = 0

    var body: some View {
        ScrollView {
            VStack {
                title
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                if let focus = offer.focus {
                    Button {
                        pick {
                            model.offer = nil
                            focus()
                        }
                    } label: {
                        Text("Focus", bundle: .module)
                    }
                }
                ForEach(offer.choices) { choice in
                    MapDrilldownChoiceButton(model: model, choice: choice, pick: pick)
                    // A tile can be given another map.
                    if !choice.exists || choice.target.isFrame {
                        MapDrilldownExistingButton(model: model, choice: choice, pick: pick)
                    }
                    if case let .frame(frame) = choice.target {
                        MapDrilldownFrameButtons(
                            model: model, frame: frame, hasMap: choice.exists, map: offer.map, pick: pick
                        )
                    }
                }
                Button(role: .cancel) {
                    pick { model.offer = nil }
                } label: {
                    Text("Cancel", bundle: .module)
                }
                .buttonStyle(.bordered)
            }
            .buttonStyle(.borderedProminent)
            .buttonSizing(.flexible)
            .controlSize(.large)
            .padding()
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { newHeight in
                height = newHeight
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        // iPad, Mac and Vision Pro size the sheet to this.
        .frame(minWidth: 320, idealHeight: height > 0 ? height : nil)
        .presentationSizing(.fitted)
        // iPhone takes the detent.
        .presentationDetents(height > 0 ? [.height(height)] : [.medium])
        .presentationBackground(.background)
    }

    private var title: Text {
        if offer.title.isEmpty {
            Text("This Area", bundle: .module)
        } else {
            Text(verbatim: offer.title)
        }
    }
}

private struct MapDrilldownChoiceButton: View {
    let model: MapDrilldownModel
    let choice: MapDrilldownModel.Choice
    let pick: MapDrilldownPick

    var body: some View {
        Button {
            pick { model.choose(choice) }
        } label: {
            title
        }
    }

    private var title: Text {
        switch choice.target {
        case .village:
            if choice.isTown {
                choice.exists ? Text("Open Town Map", bundle: .module) : Text("Create Town Map…", bundle: .module)
            } else {
                choice.exists ? Text("Open Village Map", bundle: .module) : Text("Create Village Map…", bundle: .module)
            }
        case .building:
            choice.exists ? Text("Open House Map", bundle: .module) : Text("Create House Map…", bundle: .module)
        case .frame:
            choice.exists ? Text("Open Map", bundle: .module) : Text("Create Map…", bundle: .module)
        case .area:
            switch choice.scale {
            case .world, .region: choice.exists ? Text("Open Region Map", bundle: .module) : Text("Create Region Map…", bundle: .module)
            case .local: choice.exists ? Text("Open Local Map", bundle: .module) : Text("Create Local Map…", bundle: .module)
            case .battlefield:
                choice.exists ? Text("Open Battlefield Map", bundle: .module) : Text("Create Battlefield Map…", bundle: .module)
            }
        }
    }
}

private struct MapDrilldownExistingButton: View {
    let model: MapDrilldownModel
    let choice: MapDrilldownModel.Choice
    let pick: MapDrilldownPick

    var body: some View {
        Button {
            pick { model.chooseExisting(choice) }
        } label: {
            title
        }
    }

    private var title: Text {
        switch choice.target {
        case .village:
            choice.isTown ? Text("Choose Town Map…", bundle: .module) : Text("Choose Village Map…", bundle: .module)
        case .building:
            Text("Choose House Map…", bundle: .module)
        case .frame:
            Text("Choose Existing Map…", bundle: .module)
        case .area:
            switch choice.scale {
            case .world, .region: Text("Choose Region Map…", bundle: .module)
            case .local: Text("Choose Local Map…", bundle: .module)
            case .battlefield: Text("Choose Battlefield Map…", bundle: .module)
            }
        }
    }
}

/// What a frame offers besides opening and choosing a map.
private struct MapDrilldownFrameButtons: View {
    let model: MapDrilldownModel
    let frame: MapAreaFrame
    let hasMap: Bool
    let map: MapModel
    let pick: MapDrilldownPick

    var body: some View {
#if !os(tvOS)
        if !hasMap {
            Button {
                pick { model.choosePicture(for: frame) }
            } label: {
                Text("From Picture or PDF…", bundle: .module)
            }
        }
        Button(role: .destructive) {
            pick { Task { await model.removeArea(frame, from: map) } }
        } label: {
            Text("Remove Tile", bundle: .module)
        }
        // The role alone leaves a prominent button in the tint of the module.
        .tint(.red)
#endif
    }
}
