// @copyright André Trettin

import Synchronization

/// Scores per fixture of one model evaluation, so a fixture that always fails cannot hide in the average of the others.
/// A run that gave no answer records nothing and so counts as 0.
final class FixtureTally: Sendable {
    private let scores = Mutex<[String: Double]>([:])

    func record(_ fixture: String, score: Double) {
        scores.withLock { $0[fixture, default: 0] += score }
    }

    /// The fixtures whose mean score over `runs` runs is under `floor`. Nothing with fewer than three runs: one or two
    /// runs of a model cannot tell a fixture that always fails from a bad draw.
    func fixtures(_ fixtures: [String], under floor: Double, runs: Int) -> [String] {
        guard runs >= 3 else { return [] }
        return scores.withLock { scores in fixtures.filter { scores[$0, default: 0] / Double(runs) < floor } }
    }
}
