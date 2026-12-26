// @copyright André Trettin

import Testing

extension Tag {
    /// Tests that call the real on-device model, and their preflight. `MasterEvaluations` runs exactly these.
    @Tag static var evaluation: Self
}

#if !os(tvOS)

import Foundation
import FoundationModels

/// The evaluations are disabled where the model cannot run, so one that was asked for would end green without having
/// run. This fails instead.
@Suite("Adventure evaluation preflight", .tags(.evaluation))
struct AdventureEvaluationPreflightTests {
    static let switches = ["ADVENTURE_GENERATOR_EVAL", "CHARACTER_GENERATOR_EVAL", "CHARACTER_RULE_ACTION_EVAL", "SOLO_STORY_EVAL"]

    @Test("A requested evaluation has the on-device model")
    func modelIsAvailable() {
        let requested = Self.switches.filter { ProcessInfo.processInfo.environment[$0] == "1" }
        #expect(requested.isEmpty || SystemLanguageModel.default.availability == .available, "\(requested) requested without Apple Intelligence")
    }
}

#endif
