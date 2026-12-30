// @copyright André Trettin

#if !os(tvOS)

import AdventureRPG
import CoreRPG
import SwiftUI

/// The Co-Master card of the start screen: make a new story with the wizard and play it at once, or play the Adventure chosen
/// above when it is a decision tree (made by "New Solo Game…", or an imported one).
struct CoMasterStartView: View {
    let root: GameRoot

    @Environment(AppGameStateModel.self) private var appGameStateModel
    @Environment(\.supporterTier) private var supporterTier

    @State private var showsWizard = false
    /// Set in the button action itself, like `MasterStartView`: a second tap is refused before the first start has run.
    @State private var isStarting = false
    /// Whether the selected Adventure is a story, `nil` until it was looked at: that reads all of its entries, too much for
    /// every evaluation of the body.
    @State private var hasStory: Bool?

    var body: some View {
        VStack {
            Button {
                showsWizard = true
            } label: {
                Label {
                    Text("New Solo Game…", bundle: .module)
                } icon: {
                    Image(systemName: "wand.and.stars")
                        .imageScale(.large)
                }
                .padding()
            }
            .disabled(isStarting)

            if root.gameModel.selectedAdventure != nil {
                Button {
                    start(root.gameModel.selectedAdventure)
                } label: {
                    Label {
                        Text("Start Solo Game", bundle: .module)
                    } icon: {
                        Image(systemName: "play.square.stack")
                            .imageScale(.large)
                    }
                    .padding()
                }
                .disabled(isStarting || hasStory != true)
                if hasStory == false {
                    Text("This Adventure is no decision tree to play. Make one with “New Solo Game…”.", bundle: .module)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
        }
        // Also when the view comes back, after the Adventure was edited.
        .task(id: root.gameModel.selectedAdventure) {
            hasStory = root.gameModel.selectedAdventure.map { root.adventureRoot.coMasterTree(for: $0) != nil } ?? false
        }
        .coMasterWizard(isPresented: $showsWizard, root: root.adventureRoot) { adventureId in
            start(adventureId)
        }
    }

    private func start(_ adventureId: UUID?) {
        // A Solo Game needs a Character, whichever way it is started.
        guard let adventureId, !isStarting, root.hasSelectedCharacter else { return }
        isStarting = true
        Task {
            let started = await root.startCoMaster(adventureId: adventureId, supporterTier: supporterTier)
            appGameStateModel.gameModus = started ? .master : .edit
            isStarting = false
        }
    }
}

#endif
