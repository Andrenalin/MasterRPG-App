// @copyright André Trettin

import CoreGraphics
import Foundation

/// The state of the wall picking tool of one map editor: the picture is prepared once, then every
/// tap on a wall or a door adds a sample, and the walls and the rooms between them are found
/// again from all the samples. Nothing of it is saved with the map.
@MainActor @Observable
final class MapWallSampleDetectionModel {
    enum Phase: Equatable {
        case idle
        /// The picture is being prepared.
        case preparing
        /// Taps add samples.
        case ready
        /// The picture could not be prepared.
        case failed
    }

    private(set) var phase: Phase = .idle
    private(set) var picture: MapFillPicture?
    /// The spots the user tapped, in the order of the taps.
    private(set) var samples: [MapWallSample] = []
    /// The walls, doors and rooms found from the samples.
    private(set) var detection = MapWallDetection.empty
    /// The walls are being found again.
    private(set) var isCalculating = false
    /// What the next tap marks.
    var kind: MapWallSampleKind = .wall
    /// How far a color may differ from a tapped one; 1 is the default.
    var tolerance: Double = 1
    @ObservationIgnored var task: Task<Void, Never>?

    static let toleranceRange: ClosedRange<Double> = 0.4...2.5

    var isReady: Bool {
        phase == .ready && picture != nil
    }

    /// The bar over the map is shown.
    var isVisible: Bool {
        phase != .idle
    }

    func begin() {
        task?.cancel()
        task = nil
        picture = nil
        samples = []
        detection = .empty
        isCalculating = false
        kind = .wall
        phase = .preparing
    }

    func ready(with picture: MapFillPicture) {
        self.picture = picture
        phase = .ready
    }

    func fail() {
        picture = nil
        phase = .failed
    }

    func add(_ sample: MapWallSample) {
        samples.append(sample)
    }

    /// Takes the last sample back; `false` when there is none.
    @discardableResult
    func removeLastSample() -> Bool {
        guard !samples.isEmpty else { return false }
        samples.removeLast()
        return true
    }

    func startCalculating() {
        isCalculating = true
    }

    func show(_ detection: MapWallDetection) {
        self.detection = detection
        isCalculating = false
    }

    /// Forgets the samples and what they found; the picture stays.
    func clearSamples() {
        task?.cancel()
        task = nil
        samples = []
        detection = .empty
        isCalculating = false
    }

    /// Leaves the tool: no bar, no overlay.
    func reset() {
        task?.cancel()
        task = nil
        picture = nil
        samples = []
        detection = .empty
        isCalculating = false
        kind = .wall
        phase = .idle
    }
}
