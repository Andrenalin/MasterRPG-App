// @copyright André Trettin

import AdventureRPG
import SwiftUI

/// The host's orders in a Co-Master game: what to read, what to ask the party, and the buttons of the story.
struct CoMasterPanel: View {
    let root: GameRoot
    let model: CoMasterGameModel

    /// Keeps the panel clear of the Battle Round button in the corner.
    @ScaledMetric private var cornerClearance: CGFloat = 80

    var body: some View {
        let order = root.coMasterController.order(of: model)
        VStack(alignment: .leading) {
            Text(CoMasterPanelText.title(of: order, in: model.story, place: model.place))
                .font(.headline)
            if let detail = CoMasterPanelText.detail(of: order, in: model.story, place: model.place), !detail.isEmpty {
                Text(detail)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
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
            HStack {
                ForEach(CoMasterDirector.actions(for: order), id: \.self) { action in
                    Button {
                        root.coMasterController.perform(action)
                    } label: {
                        Text(CoMasterPanelText.title(of: action, order: order))
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.isWorking)
                }
            }
        }
        .padding()
        .frame(maxWidth: 480, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .padding(.trailing, cornerClearance)
        // The battle ends by itself when the last creature of the room falls.
        .onChange(of: order) { _, newOrder in
            if newOrder == .fight(allDown: true) { root.coMasterController.perform(.endBattle) }
        }
    }
}

/// The words of the panel.
enum CoMasterPanelText {
    static func title(of order: CoMasterOrder, in story: CoMasterStory, place: CoMasterStory.Place?) -> LocalizedStringResource {
        switch order {
        case .readIntro: LocalizedStringResource("Read the Introduction", bundle: .module)
        case .enterPlace: LocalizedStringResource("The party arrives: \(place?.name ?? "")", bundle: .module)
        case .startBattle: LocalizedStringResource("Foes in the room", bundle: .module)
        case .fight(let allDown): allDown ? LocalizedStringResource("The foes are down", bundle: .module) : LocalizedStringResource("Battle", bundle: .module)
        case .explore: LocalizedStringResource("Where does the party go?", bundle: .module)
        case .placeCleared: LocalizedStringResource("The place is cleared", bundle: .module)
        case .readEnding: LocalizedStringResource("Read the Ending", bundle: .module)
        case .finished: LocalizedStringResource("The End", bundle: .module)
        }
    }

    static func detail(of order: CoMasterOrder, in story: CoMasterStory, place: CoMasterStory.Place?) -> String? {
        switch order {
        case .readIntro: story.intro
        case .enterPlace: place?.text
        case .startBattle(let foes): foes.joined(separator: ", ")
        case .fight(let allDown):
            allDown
                ? String(localized: "The battle ends.", bundle: .module)
                : String(localized: "The players roll their attacks and tell you the damage. Enter it in the Battle Round.", bundle: .module)
        case .explore: String(localized: "Tap a door to open it. Tap the staircase the party stands in to take it.", bundle: .module)
        case .placeCleared(let isLast):
            isLast
                ? String(localized: "Nothing is left to fight here. Read the ending next.", bundle: .module)
                : String(localized: "Nothing is left to fight here. On to the next place.", bundle: .module)
        case .readEnding: story.ending
        case .finished: String(localized: "Thank you for playing.", bundle: .module)
        }
    }

    static func title(of action: CoMasterAction, order: CoMasterOrder) -> LocalizedStringResource {
        switch action {
        case .beginAdventure: LocalizedStringResource("The Party Takes the Adventure", bundle: .module)
        case .enterPlace: LocalizedStringResource("Enter the Map", bundle: .module)
        case .startBattle: LocalizedStringResource("Start Battle", bundle: .module)
        case .endBattle: LocalizedStringResource("End Battle", bundle: .module)
        case .leavePlace:
            if case .placeCleared(let isLast) = order {
                isLast ? LocalizedStringResource("To the Ending", bundle: .module) : LocalizedStringResource("Next Place", bundle: .module)
            } else {
                LocalizedStringResource("Leave This Place", bundle: .module)
            }
        case .finish: LocalizedStringResource("Finish", bundle: .module)
        }
    }

    static func message(of notice: CoMasterNotice) -> LocalizedStringResource {
        switch notice {
        case .lockedByFoes(let name):
            name.isEmpty
                ? LocalizedStringResource("The way is blocked: foes are still alive in the room.", bundle: .module)
                : LocalizedStringResource("The way is blocked: foes are still alive in \(name).", bundle: .module)
        case .battleRunning: LocalizedStringResource("No one leaves a battle.", bundle: .module)
        case .doorNotNextToParty: LocalizedStringResource("That door is not in the room the party stands in.", bundle: .module)
        case .nothingBehind: LocalizedStringResource("Nothing lies behind that door.", bundle: .module)
        case .noStairs: LocalizedStringResource("The party does not stand in a staircase. Use a door.", bundle: .module)
        case .battleNotStarted: LocalizedStringResource("The battle could not be started.", bundle: .module)
        }
    }
}
