// @copyright André Trettin

import SwiftUI
import WidgetKit

/// The entry point of the extension, in its own file so that the snapshot tests can compile the
/// widget views without it.
@main
struct DiceRollerWidgetBundle: WidgetBundle {
    var body: some Widget {
        DiceRollerWidget()
        CharacterContentWidget()
        AdventureContentWidget()
        #if os(iOS)
        DiceRollerAccessoryWidget()
        DiceRollerControl()
        NextTurnControl()
        #endif
    }
}
