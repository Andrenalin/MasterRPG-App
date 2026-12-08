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
        phase = .analyzing
    }

    func show(_ detection: MapWallDetection) {
        self.detection = detection
        phase = .result
    }

    func fail() {
        detection = .empty
        phase = .failed
    }

    /// Removes the overlay and the bar.
    func reset() {
        analysisTask?.cancel()
        analysisTask = nil
        detection = .empty
        phase = .idle
    }
}
