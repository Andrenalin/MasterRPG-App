// @copyright André Trettin

#if os(iOS)

import SnapshotTesting
import SwiftUI
import Testing
@testable import MapRPG

/// The cards of the guide that leads through detecting the rooms of a photo map.
@MainActor
@Suite(.serialized, .snapshots, .tags(.snapshot))
struct MapRoomOnboardingSnapshotTests {
    // snapshot-root: MapRPG::MapRoomOnboardingCardView
    @Test(
        "Room guide card",
        arguments: [
            ("Offer", MapRoomOnboardingStep.offer, 0),
            ("DrawDoor", .draw(.door), 1),
            ("ReviewWalls", .reviewWalls(found: 165), 165),
            ("AskWindows", .askWindows, 165),
            ("Finished", .finished(found: 14), 165)
        ]
    )
    func card(name: String, step: MapRoomOnboardingStep, wallCount: Int) {
        assertRepositorySnapshot(
            of: MapRoomOnboardingCardView(
                step: step,
                wallCount: wallCount,
                actions: MapRoomOnboardingActions(accept: {}, end: {}, continueAfterReview: {}, answerWindows: { _ in })
            )
            .deterministicSnapshotEnvironment()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contrastSnapshotBackground(),
            as: .screen(height: 420),
            named: name
        )
    }
}

#endif
