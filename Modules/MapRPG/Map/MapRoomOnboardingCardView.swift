// @copyright André Trettin

import SwiftUI

/// What the buttons of the room guide's card do.
struct MapRoomOnboardingActions {
    var accept: () -> Void
    /// "No thanks", "Stop" and "Done": the guide ends.
    var end: () -> Void
    var continueAfterReview: () -> Void
    var answerWindows: (Bool) -> Void
}

/// The guide's card for the editor: its buttons answer the guide of the session. Shows nothing while there is no step.
struct MapRoomOnboardingOverlayView: View {
    let editorModel: MapEditorSession
    let mapEditController: MapEditController

    var body: some View {
        if let step = editorModel.roomOnboarding.step {
            MapRoomOnboardingCardView(
                step: step,
                wallCount: editorModel.roomOnboarding.progress.wallCount,
                actions: MapRoomOnboardingActions(
                    accept: { mapEditController.acceptRoomOnboarding(editorModel: editorModel) },
                    end: { editorModel.roomOnboarding.end() },
                    continueAfterReview: { editorModel.roomOnboarding.continueAfterReview() },
                    answerWindows: { editorModel.roomOnboarding.answerWindows($0) }
                )
            )
        }
    }
}

/// The card at the bottom of the map editor that leads a user through detecting the rooms of a photo map: what to do now, and
/// the buttons for the steps that wait for an answer. Every step has a way to stop.
struct MapRoomOnboardingCardView: View {
    let step: MapRoomOnboardingStep
    /// The walls the map has, for the hint that a door needs two.
    let wallCount: Int
    let actions: MapRoomOnboardingActions

    var body: some View {
        VStack {
            MapRoomOnboardingTitleView(step: step)
                .font(.headline)
            MapRoomOnboardingMessageView(step: step, wallCount: wallCount)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                // The whole text, however narrow the card is: it never ends in an ellipsis.
                .fixedSize(horizontal: false, vertical: true)
            MapRoomOnboardingButtonsView(step: step, actions: actions)
        }
        .padding()
        .frame(maxWidth: 360)
#if os(visionOS)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
#else
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24))
#endif
        .accessibilityElement(children: .contain)
    }
}

private struct MapRoomOnboardingTitleView: View {
    let step: MapRoomOnboardingStep

    var body: some View {
        switch step {
        case .offer: Text("Detect Rooms Automatically?", bundle: .module)
        case .switchTo(let type):
            switch type {
            case .door: Text("Switch to Doors", bundle: .module)
            case .window: Text("Switch to Windows", bundle: .module)
            case .room: Text("Switch to Rooms", bundle: .module)
            default: Text("Switch to Walls", bundle: .module)
            }
        case .draw(let type):
            switch type {
            case .door: Text("Draw One Door", bundle: .module)
            case .window: Text("Draw One Window", bundle: .module)
            default: Text("Draw One Wall", bundle: .module)
            }
        case .scan(let type):
            switch type {
            case .door: Text("Scan for Doors", bundle: .module)
            case .window: Text("Scan for Windows", bundle: .module)
            case .room: Text("Scan for Rooms", bundle: .module)
            default: Text("Scan for Walls", bundle: .module)
            }
        case .reviewWalls: Text("Check the Walls", bundle: .module)
        case .askWindows: Text("Does the Map Have Windows?", bundle: .module)
        case .finished: Text("All Done", bundle: .module)
        }
    }
}

private struct MapRoomOnboardingMessageView: View {
    let step: MapRoomOnboardingStep
    let wallCount: Int

    var body: some View {
        switch step {
        case .offer:
            Text("I can guide you through finding the walls, doors and rooms of this map picture. It takes a few minutes, and you can stop at any time.", bundle: .module)
        case .switchTo(let type):
            switch type {
            case .door: Text("Set the draw type to Doors.", bundle: .module)
            case .window: Text("Set the draw type to Windows.", bundle: .module)
            case .room: Text("Set the draw type to Rooms.", bundle: .module)
            default: Text("Set the draw type to Walls.", bundle: .module)
            }
        case .draw(let type):
            VStack {
                switch type {
                case .door: Text("Add a door with + and outline one door in a wall opening. A door sits between two walls.", bundle: .module)
                case .window: Text("Add a window with + and outline one window in a wall. A window sits between two walls.", bundle: .module)
                default: Text("Add a wall with + and outline one wall of the map picture. The scanner learns what a wall looks like from it.", bundle: .module)
                }
                if type != .wall, wallCount < 2 {
                    Text("The map needs at least two walls for that.", bundle: .module)
                        .fontWeight(.semibold)
                }
            }
        case .scan(let type):
            switch type {
            case .door: Text("Tap the Scan button. It finds doors like yours between the walls.", bundle: .module)
            case .window: Text("Tap the Scan button. It finds windows like yours between the walls.", bundle: .module)
            case .room: Text("Tap the Scan button. It finds the rooms that your walls, doors and windows enclose.", bundle: .module)
            default: Text("Tap the Scan button. It looks for all walls like yours in the map picture.", bundle: .module)
            }
        case .reviewWalls(let found):
            if found > 0 {
                VStack {
                    Text("Walls found: \(found)", bundle: .module)
                    Text("They were added to the map. Look them over and delete the ones that are wrong.", bundle: .module)
                }
            } else {
                Text("No walls were found. Draw another wall of the map and scan again, or continue.", bundle: .module)
            }
        case .askWindows:
            Text("If it does, we find them next. If not, the rooms are the last step.", bundle: .module)
        case .finished(let found):
            if found > 0 {
                VStack {
                    Text("Rooms found: \(found)", bundle: .module)
                    Text("They were added to the map. Look them over and delete the ones that are wrong.", bundle: .module)
                }
            } else {
                Text("No closed room was found. Rooms need walls, doors and windows that enclose them.", bundle: .module)
            }
        }
    }
}

private struct MapRoomOnboardingButtonsView: View {
    let step: MapRoomOnboardingStep
    let actions: MapRoomOnboardingActions

    var body: some View {
        switch step {
        case .offer:
            MapRoomOnboardingProminentButton(action: actions.accept) { Text("Yes", bundle: .module) }
            MapRoomOnboardingPlainButton(action: actions.end) { Text("No Thanks", bundle: .module) }
        case .reviewWalls:
            MapRoomOnboardingProminentButton(action: actions.continueAfterReview) { Text("Continue", bundle: .module) }
            MapRoomOnboardingPlainButton(action: actions.end) { Text("Stop Guide", bundle: .module) }
        case .askWindows:
            MapRoomOnboardingProminentButton(action: { actions.answerWindows(true) }) {
                Text("Yes, It Has Windows", bundle: .module)
            }
            MapRoomOnboardingPlainButton(action: { actions.answerWindows(false) }) { Text("No Windows", bundle: .module) }
            MapRoomOnboardingPlainButton(action: actions.end) { Text("Stop Guide", bundle: .module) }
        case .finished:
            MapRoomOnboardingProminentButton(action: actions.end) { Text("Done", bundle: .module) }
        case .switchTo, .draw, .scan:
            MapRoomOnboardingPlainButton(action: actions.end) { Text("Stop Guide", bundle: .module) }
        }
    }
}

private struct MapRoomOnboardingProminentButton<Label: View>: View {
    let action: () -> Void
    @ViewBuilder let label: Label

    var body: some View {
        Button(action: action) {
            label.frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
    }
}

private struct MapRoomOnboardingPlainButton<Label: View>: View {
    let action: () -> Void
    @ViewBuilder let label: Label

    var body: some View {
        Button(action: action) {
            label.frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
    }
}

#Preview("Offer, scan, review, windows, done") {
    VStack {
        MapRoomOnboardingCardView(step: .offer, wallCount: 0, actions: MapRoomOnboardingPreviewActions.actions)
        MapRoomOnboardingCardView(step: .draw(.door), wallCount: 1, actions: MapRoomOnboardingPreviewActions.actions)
        MapRoomOnboardingCardView(step: .reviewWalls(found: 165), wallCount: 165, actions: MapRoomOnboardingPreviewActions.actions)
        MapRoomOnboardingCardView(step: .askWindows, wallCount: 165, actions: MapRoomOnboardingPreviewActions.actions)
        MapRoomOnboardingCardView(step: .finished(found: 14), wallCount: 165, actions: MapRoomOnboardingPreviewActions.actions)
    }
    .padding()
    .background(Color.gray.gradient)
}

private enum MapRoomOnboardingPreviewActions {
    static var actions: MapRoomOnboardingActions {
        MapRoomOnboardingActions(accept: {}, end: {}, continueAfterReview: {}, answerWindows: { _ in })
    }
}
