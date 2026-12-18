// @copyright André Trettin

import Foundation
import Observation

// The guide that leads a user through detecting the rooms of a photo map: draw one wall, scan for the others, check them, add
// one door, scan, ask for windows, then scan for the rooms. It is offered once, on the first photo map without rooms.

/// Where the guide is. The steps follow each other in the order of the cases below; the wall, door and window steps repeat for
/// each type.
enum MapRoomOnboardingStep: Equatable, Sendable {
    /// Asks whether to detect rooms automatically.
    case offer
    /// Waits for the editor to draw this type: `.wall`, `.door`, `.window` or `.room`.
    case switchTo(MapRoomType)
    /// Waits for the user to outline one wall, door or window.
    case draw(MapRoomType)
    /// Waits for a scan for this type to end.
    case scan(MapRoomType)
    /// Waits for the user to look over the walls the scan found and delete the wrong ones.
    case reviewWalls(found: Int)
    /// Asks whether the map has windows.
    case askWindows
    /// The rooms were scanned for.
    case finished(found: Int)
}

/// What the guide reads from the editor to see which steps are done.
struct MapRoomOnboardingProgress: Equatable, Sendable {
    var drawingType: MapRoomType = .room
    /// The walls, doors and windows of the map that have a shape.
    var wallCount = 0
    var doorCount = 0
    var windowCount = 0
    /// The type and the count of a scan that has ended and whose dialog is still up.
    var finishedScanType: MapRoomType?
    var finishedScanFound = 0

    func count(of type: MapRoomType) -> Int {
        switch type {
        case .wall: wallCount
        case .door: doorCount
        case .window: windowCount
        default: 0
        }
    }
}

@MainActor @Observable
final class MapRoomOnboardingModel {
    /// The setting that remembers the guide was offered. It is offered once, on one device, and never again.
    static let doneKey = "mapRoomOnboardingDone.v1"
    /// A map with this many walls has its walls: the guide starts at the doors. It is the number the room search needs.
    static let wallsToSkipWalls = 4

    /// `nil` while the guide is not showing.
    private(set) var step: MapRoomOnboardingStep?
    /// What the editor showed when the guide last looked.
    private(set) var progress = MapRoomOnboardingProgress()
    /// Where the guide remembers it was offered. Tests give their own.
    @ObservationIgnored var defaults: UserDefaults = .standard

    var isActive: Bool { step != nil }

    /// Whether the guide was offered before. Tests and snapshots started with `-disable-tips` never see it.
    var isDone: Bool {
#if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-disable-tips") { return true }
#endif
        return defaults.bool(forKey: Self.doneKey)
    }

    // MARK: - Answers

    /// Asks whether to detect rooms automatically, unless the guide was offered before or is running.
    /// - Returns: whether the offer is up.
    @discardableResult
    func offer() -> Bool {
        guard !isDone, step == nil else { return false }
        step = .offer
        return true
    }

    /// "Yes": the guide starts at the first step the map still needs.
    func accept(_ progress: MapRoomOnboardingProgress) {
        guard step == .offer else { return }
        remember()
        self.progress = progress
        step = Self.resolved(Self.firstStep(for: progress), progress)
    }

    /// "No thanks", "Stop" at any step and "Done" end the guide; it is not offered again.
    func end() {
        remember()
        step = nil
    }

    /// "Continue", after the user looked over the walls.
    func continueAfterReview() {
        guard case .reviewWalls = step else { return }
        step = Self.resolved(.switchTo(.door), progress)
    }

    /// The answer to "Does the map have windows?": yes goes on with windows, no with the rooms, the last step.
    func answerWindows(_ hasWindows: Bool) {
        guard step == .askWindows else { return }
        step = Self.resolved(hasWindows ? .switchTo(.window) : .switchTo(.room), progress)
    }

    /// Looks at what the editor shows now, and goes on when the step is done, or back when the user left it.
    func update(_ progress: MapRoomOnboardingProgress) {
        self.progress = progress
        guard let step else { return }
        let next = Self.resolved(step, progress)
        guard next != step else { return }
        self.step = next
        // The last step ends the offer for good: nothing is left to guide.
        if case .finished = next { remember() }
    }

    private func remember() {
        defaults.set(true, forKey: Self.doneKey)
    }

    // MARK: - Steps

    /// Where the guide starts for a map that may have walls and doors already.
    static func firstStep(for progress: MapRoomOnboardingProgress) -> MapRoomOnboardingStep {
        guard progress.wallCount >= wallsToSkipWalls else { return .switchTo(.wall) }
        return progress.doorCount >= 1 ? .askWindows : .switchTo(.door)
    }

    /// `step`, or the step after it when it is done, and so on while the next is done too.
    static func resolved(_ step: MapRoomOnboardingStep, _ progress: MapRoomOnboardingProgress) -> MapRoomOnboardingStep {
        var current = step
        while true {
            let next = advanced(current, progress)
            if next == current { return current }
            current = next
        }
    }

    private static func advanced(_ step: MapRoomOnboardingStep, _ progress: MapRoomOnboardingProgress) -> MapRoomOnboardingStep {
        switch step {
        case .switchTo(let type):
            guard progress.drawingType == type else { return step }
            return type == .room ? .scan(.room) : .draw(type)
        case .draw(let type):
            // The user went to another type: back to asking for this one.
            guard progress.drawingType == type else { return .switchTo(type) }
            // A door or window sits between two walls, which the scan needs as well.
            let enough = progress.count(of: type) >= 1 && (type == .wall || progress.wallCount >= 2)
            return enough ? .scan(type) : step
        case .scan(let type):
            guard progress.drawingType == type else { return .switchTo(type) }
            guard progress.finishedScanType == type else { return step }
            switch type {
            case .wall: return .reviewWalls(found: progress.finishedScanFound)
            case .door: return .askWindows
            case .window: return .switchTo(.room)
            default: return .finished(found: progress.finishedScanFound)
            }
        case .offer, .reviewWalls, .askWindows, .finished:
            return step
        }
    }
}
