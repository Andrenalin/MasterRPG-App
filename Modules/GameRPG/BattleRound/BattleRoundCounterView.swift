// @copyright André Trettin

import MapRPG
import SwiftUI

/// A presentation-only round label for the game toolbar. The containing chrome decides whether
/// it is interactive. Compact only: its announcement style was never used, the game chrome
/// shows `BattleRoundAnnouncementCounter` itself. See CODE_AUDIT_30 §9.1.
struct BattleRoundCounterView: View {
    let model: BattleRoundModel

    var body: some View {
        BattleRoundCompactCounter(
            round: model.roundCounter
        )
        .accessibilityElement(children: .combine)
    }
}

#Preview("Compact Counter") {
    let model = BattleRoundPreviewData.model()
    BattleRoundCounterView(model: model)
        .padding()
}
