// @copyright André Trettin

import AdventureRPG
import SwiftUI

/// The words of the panel.
enum CoMasterPanelText {
    /// What the co-master is told besides the text of the step.
    static func note(of phase: CoMasterPhase) -> String? {
        switch phase {
        case .reading, .arriving: nil
        case .foes(let names): String(localized: "Foes in the room: \(names.joined(separator: ", "))", bundle: .module)
        case .fight(let allDown):
            allDown
                ? String(localized: "The foes are down. The battle ends.", bundle: .module)
                : String(localized: "The players roll their attacks and tell you the damage. Enter it in the Battle Round.", bundle: .module)
        case .exploring: String(localized: "Where does the party go? Tap a door of the map or choose.", bundle: .module)
        }
    }

    static func title(of choice: CoMasterChoice) -> LocalizedStringResource {
        switch choice {
        case .enterMap: LocalizedStringResource("Enter the Map", bundle: .module)
        case .startBattle: LocalizedStringResource("Start Battle", bundle: .module)
        case .endBattle: LocalizedStringResource("End Battle", bundle: .module)
        case .stairs: LocalizedStringResource("Take the Stairs", bundle: .module)
        case .finish: LocalizedStringResource("Finish", bundle: .module)
        case .option(let option): LocalizedStringResource(stringLiteral: option.label)
        case .room(let exit): LocalizedStringResource("Go to \(exit.roomName)", bundle: .module)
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
