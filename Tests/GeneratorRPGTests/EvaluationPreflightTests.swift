// @copyright André Trettin

#if !os(tvOS)

import Foundation
import FoundationModels
import Testing

@testable import GeneratorRPG

/// The evaluations are disabled where the model cannot run, so one that was asked for would end green without having
/// run. These fail instead.
@Suite("Evaluation preflight", .tags(.evaluation))
struct EvaluationPreflightTests {
    static let textSwitches = [
        "ADVENTURE_ASSISTANT_EVAL", "ADVENTURE_SUMMARY_EVAL", "ADVENTURE_TEXT_EVAL", "CHARACTER_SUMMARY_EVAL",
        "CONVERSATION_SUMMARY_EVAL", "GENERATOR_INTENT_EVAL", "MAP_PLACE_EVAL", "MAP_ROOM_EVAL", "MAP_SUMMARY_EVAL",
        "PDF_TAG_EVAL", "PDF_TEXT_EVAL", "RULE_STEP_EVAL", "TABLE_OUTCOME_EVAL", "TABLE_SUMMARY_EVAL"
    ]
    static let imageSwitches = ["PHOTO_TAG_EVAL", "PICTURE_KIND_EVAL"]

    static func requested(_ switches: [String]) -> [String] {
        switches.filter { ProcessInfo.processInfo.environment[$0] == "1" }
    }

    @Test("A requested evaluation has the on-device model")
    func modelIsAvailable() {
        let requested = Self.requested(Self.textSwitches + Self.imageSwitches)
        #expect(requested.isEmpty || SystemLanguageModel.default.availability == .available, "\(requested) requested without Apple Intelligence")
    }

    @Test("A requested picture evaluation has the model with image input")
    func imageInputIsAvailable() {
        let requested = Self.requested(Self.imageSwitches)
        #expect(requested.isEmpty || PdfPictureClassifier.isAvailable, "\(requested) requested without image input")
    }
}

#endif
