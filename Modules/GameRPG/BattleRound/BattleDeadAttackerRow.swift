// @copyright André Trettin

import MapRPG
import PhotoRPG
import SwiftUI

/// The collapsed card of a fallen attacker: its pin photo, its name and the
/// "Mark Alive" button, on one row. See `BattleRoundCardPresentation.isCollapsed`.
struct BattleDeadAttackerRow: View {
    let combatant: BattleCombatant
    let controller: BattleRoundController

    /// Matches the height of the caption name line, so the row takes no more
    /// space than its button needs. Scales with Dynamic Type.
    @ScaledMetric(relativeTo: .caption2) private var avatarSize: CGFloat = 24

    var body: some View {
        HStack(spacing: BattleRoundSpacing.standard) {
            controller.root.photoRoot.viewController.mapImage(
                root: controller.root.photoRoot,
                for: combatant.photoId,
                size: CGSize(width: avatarSize, height: avatarSize),
                color: combatant.color
            )
            .frame(width: avatarSize, height: avatarSize)
            .clipShape(.circle)
            .opacity(0.62)
            .accessibilityHidden(true)

            Text(combatant.name)
                .font(.caption2)
                .lineLimit(1)
                .foregroundStyle(.secondary)
                .help(Text(verbatim: combatant.name))

            Spacer(minLength: BattleRoundSpacing.tight)

            BattleDeadToggleButton(toggle: BattleDeadToggle(isDead: combatant.isDead), action: markAlive)
        }
        .accessibilityElement(children: .combine)
    }

    private func markAlive() {
        controller.setDead(combatant.id, false)
    }
}

#Preview("Dead attacker row", traits: .mockData) {
    let controller = BattleRoundController.preview()

    if let card = controller.model.cardPresentations.first(where: \.isCollapsed) {
        BattleDeadAttackerRow(
            combatant: card.attacker.combatant,
            controller: controller
        )
        .frame(width: 300)
        .padding()
    }
}
