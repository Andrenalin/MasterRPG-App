// @copyright André Trettin

import CoreGraphics
import Foundation

/// The state of the fill tool of one map editor: the picture is prepared once, then every tap
/// into a room fills it and shows its outline with pins. Nothing of it is saved with the map.
@MainActor @Observable
final class MapFillDetectionModel {
    enum Phase: Equatable {
        case idle
        /// The picture is being prepared.
        case preparing
        /// Taps fill rooms.
        case ready
        /// The picture could not be prepared.
        case failed
    }

    private(set) var phase: Phase = .idle
    private(set) var picture: MapFillPicture?
    /// The rooms filled so far, in the order of the taps.
    private(set) var rooms: [MapFilledRoom] = []
    /// The points tapped, in map (content) coordinates; the rooms are filled again from them
    /// when the tolerance changes.
    private(set) var seeds: [CGPoint] = []
    /// The last tap found no room.
    private(set) var lastTapMissed = false
    /// How far a color may differ from the tapped one; 1 is the default.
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
        rooms = []
        seeds = []
        lastTapMissed = false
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

    /// Remembers a tap and the room it filled (`nil` when it found none).
    func add(seed: CGPoint, room: MapFilledRoom?) {
        lastTapMissed = room == nil
        guard let room else { return }
        seeds.append(seed)
        rooms.append(room)
    }

    /// Replaces the rooms after the tolerance changed. A seed that finds no room any more
    /// is dropped.
    func replace(seeds: [CGPoint], rooms: [MapFilledRoom]) {
        self.seeds = seeds
        self.rooms = rooms
        lastTapMissed = false
    }

    func clearRooms() {
        task?.cancel()
        task = nil
        rooms = []
        seeds = []
        lastTapMissed = false
    }

    /// Leaves the tool: no bar, no rooms.
    func reset() {
        task?.cancel()
        task = nil
        picture = nil
        rooms = []
        seeds = []
        lastTapMissed = false
        phase = .idle
    }
}
