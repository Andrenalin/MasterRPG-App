// @copyright André Trettin

import Foundation

/// The state of the wall detection of one map editor: it analyses the map picture once and
/// shows the walls it found as an overlay on the map. Nothing of it is saved with the map.
@MainActor @Observable
final class MapWallDetectionModel {
    enum Phase: Equatable {
        case idle
        /// The picture is being analysed.
        case analyzing
        /// The walls found are shown over the map.
        case result
        /// The picture could not be analysed.
        case failed
    }

    private(set) var phase: Phase = .idle
    private(set) var detection = MapWallDetection.empty
    /// Why the analysis failed, when the reason is more than "no walls": shown instead of the
    /// plain message.
    private(set) var failureMessage: String?
    /// What the AI wall finder said about the map, shown in the bar while testing it.
    private(set) var note: String?
    @ObservationIgnored var analysisTask: Task<Void, Never>?

    var isAnalyzing: Bool {
        phase == .analyzing
    }

    /// The bar over the map is shown.
    var isVisible: Bool {
        phase != .idle
    }

    func begin() {
        analysisTask?.cancel()
        analysisTask = nil
        detection = .empty
        failureMessage = nil
        note = nil
        phase = .analyzing
    }

    func show(_ detection: MapWallDetection, note: String? = nil) {
        self.detection = detection
        self.note = note
        phase = .result
    }

    func fail(message: String? = nil) {
        detection = .empty
        failureMessage = message
        note = nil
        phase = .failed
    }

    /// Removes the overlay and the bar.
    func reset() {
        analysisTask?.cancel()
        analysisTask = nil
        detection = .empty
        failureMessage = nil
        note = nil
        phase = .idle
    }
}
