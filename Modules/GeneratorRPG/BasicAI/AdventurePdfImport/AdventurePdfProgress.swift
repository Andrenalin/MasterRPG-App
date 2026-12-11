// @copyright André Trettin

import Foundation

/// Where "New Adventure from PDF" is while it reads a PDF, for a progress bar: a step, and how far
/// that step is (page by page, picture by picture).
public struct AdventurePdfProgress: Sendable, Equatable {
    public enum Step: Int, Sendable, CaseIterable {
        /// The text layer of each page, with its place.
        case readingText
        /// Text the PDF draws as pictures (Vision on each page); the slow step.
        case readingImageText
        /// The images of each page.
        case findingPictures
        /// The pixels of each picture that was chosen.
        case extractingPictures
        /// The on-device model looks at the pictures: a map, a creature, a stat block, an illustration.
        case classifyingPictures
        /// The dice tables and lists on the pages whose text is labelled as a table.
        case readingTables
        /// The Photos, the Tables and the Adventure are saved.
        case savingPictures
        /// "Extract Information" runs on what was saved: name, description and tags in the language of the PDF.
        case describing

        /// The share of the whole run a step takes, as measured on the fixtures (Vision takes most).
        var weight: Double {
            switch self {
            case .readingText: 0.04
            case .readingImageText: 0.4
            case .findingPictures: 0.04
            case .extractingPictures: 0.1
            case .classifyingPictures: 0.04
            case .readingTables: 0.04
            case .savingPictures: 0.06
            case .describing: 0.28
            }
        }
    }

    public var step: Step
    /// Pages, or pictures, done in this step.
    public var completed: Int
    public var total: Int

    public init(step: Step, completed: Int, total: Int) {
        self.step = step
        self.completed = completed
        self.total = total
    }

    /// 0...1 of the whole run. A step that has nothing to do counts as done.
    public var fraction: Double {
        let before = Step.allCases.filter { $0.rawValue < step.rawValue }.reduce(0) { $0 + $1.weight }
        let inStep = total > 0 ? min(1, Double(max(0, completed)) / Double(total)) : 1
        return min(1, before + step.weight * inStep)
    }
}

/// Gets the progress on the main actor, where the screen shows it. The readers `await` it, so the
/// calls come in order.
public typealias AdventurePdfProgressHandler = @MainActor @Sendable (AdventurePdfProgress) -> Void
