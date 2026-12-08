// @copyright André Trettin

import Foundation

/// The state of the room detection of one map editor: it analyses the map picture once, then
/// suggests the rooms one by one until none is left.
@MainActor @Observable
final class MapRoomDetectionModel {
    enum Phase: Equatable {
        case idle
        /// The picture is being analysed.
        case analyzing
        /// A suggested room is shown and waits for Accept, Skip or Stop.
        case reviewing
        /// The run is over. `acceptedCount` rooms were added.
        case finished
        /// The picture could not be analysed.
        case failed
    }

    /// The room being suggested: it is already in the editor's working copy as the room being
    /// edited, but is no part of the map until it is accepted.
    struct Suggestion: Equatable {
        let entryId: UUID
        let candidate: MapRoomCandidate
    }

    var phase: Phase = .idle
    private(set) var analysis = MapRoomAnalysis.empty
    private(set) var skipped: Set<UUID> = []
    private(set) var suggestion: Suggestion?
    /// The rooms accepted in this run.
    private(set) var acceptedCount = 0
    /// The suggestions that follow the current one.
    private(set) var remainingCount = 0
    /// While a suggestion is shown, edits of the editor (moving its pins) record no undo step:
    /// Accept records the one step of the whole room.
    private(set) var isHistorySuspended = false
    @ObservationIgnored var analysisTask: Task<Void, Never>?

    /// The editor is busy with a run: the map is analysed or a suggestion is shown.
    var isActive: Bool {
        phase == .analyzing || phase == .reviewing
    }

    /// The run needs the result sheet dismissed or has something to show over the map.
    var isVisible: Bool {
        phase != .idle
    }

    func begin() {
        analysisTask?.cancel()
        analysisTask = nil
        analysis = .empty
        skipped = []
        suggestion = nil
        acceptedCount = 0
        remainingCount = 0
        isHistorySuspended = false
        phase = .analyzing
    }

    func setAnalysis(_ analysis: MapRoomAnalysis) {
        self.analysis = analysis
    }

    func show(_ suggestion: Suggestion, remaining: Int) {
        self.suggestion = suggestion
        remainingCount = remaining
        isHistorySuspended = true
        phase = .reviewing
    }

    func clearSuggestion() {
        suggestion = nil
    }

    func markSkipped(_ candidateId: UUID) {
        skipped.insert(candidateId)
    }

    func markAccepted() {
        acceptedCount += 1
        suggestion = nil
    }

    func resumeHistory() {
        isHistorySuspended = false
    }

    func finish() {
        suggestion = nil
        remainingCount = 0
        isHistorySuspended = false
        phase = .finished
    }

    func fail() {
        suggestion = nil
        isHistorySuspended = false
        phase = .failed
    }

    /// Back to idle: nothing is shown.
    func reset() {
        analysisTask?.cancel()
        analysisTask = nil
        analysis = .empty
        skipped = []
        suggestion = nil
        acceptedCount = 0
        remainingCount = 0
        isHistorySuspended = false
        phase = .idle
    }
}
