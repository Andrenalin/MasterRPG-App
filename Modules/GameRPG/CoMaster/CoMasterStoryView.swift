// @copyright André Trettin

import AdventureRPG
import SwiftUI

/// The Story View of a Solo Game: the step of the story the party is in, its text and the buttons that lead on. It is a view of
/// the game screen's sidebar, next to the Character View, so the player screen stays the one screen of the game.
struct CoMasterStoryView: View {
    let root: GameRoot
    let model: CoMasterGameModel

    var body: some View {
        let phase = root.coMasterController.phase(of: model)
        let choices = root.coMasterController.choices(of: model)
        ScrollView {
            VStack(alignment: .leading) {
                if model.isFinished {
                    Text("The End", bundle: .module)
                        .font(.headline)
                    Text("Thank you for playing.", bundle: .module)
                        .font(.callout)
                } else {
                    Text(model.node.name)
                        .font(.headline)
                    if !model.node.text.isEmpty {
                        Text(model.node.text)
                            .font(.callout)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let note = CoMasterPanelText.note(of: phase) {
                        Text(note)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if let notice = model.notice {
                    Label {
                        Text(CoMasterPanelText.message(of: notice))
                    } icon: {
                        Image(systemName: "exclamationmark.triangle")
                    }
                    .font(.callout)
                    .foregroundStyle(.orange)
                }
                ForEach(choices) { choice in
                    Button {
                        root.coMasterController.perform(choice)
                    } label: {
                        Text(CoMasterPanelText.title(of: choice))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.isWorking)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

/// What the game screen does about the story while the Story View may be out of sight.
struct CoMasterStoryEffectsModifier: ViewModifier {
    let root: GameRoot
    let model: CoMasterGameModel?
    let gameScreenModel: GameScreenModel

    func body(content: Content) -> some View {
        if let model {
            let phase = root.coMasterController.phase(of: model)
            content
                // The battle ends by itself when the last creature of the room falls, whichever view is shown.
                .onChange(of: phase) { _, newPhase in
                    if newPhase == .fight(allDown: true) { root.coMasterController.perform(.endBattle) }
                }
                // A tap on the map that the story does not allow says why in the Story View: show it.
                .onChange(of: model.notice) { _, notice in
                    guard notice != nil else { return }
                    gameScreenModel.showStoryView()
                }
        } else {
            content
        }
    }
}
