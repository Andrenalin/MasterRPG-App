// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import Observation

/// "New Map from Room Scan": scan the rooms of a building, then save them as a map. The scanner exists on iPhones and iPads
/// with a LiDAR scanner; on every other device the choice is not offered.
@MainActor @Observable
final class MapRoomScanModel {
    static let choiceId = "roomScan"

    enum Phase: Equatable {
        case idle
        case scanning
        case saving
        case finished(UUID)
        case failed
    }

    private(set) var phase: Phase = .idle

    /// Set when the scanner was asked for after a `RealityView` (the 3D viewer, the 3D game table) was made in this process.
    /// The scan gets no camera feed then, like the 3D object scanner, so it asks for a relaunch instead.
    /// See `RealityViewPresence`.
    var needsRelaunch = false

#if os(iOS) && canImport(RoomPlan)
    private(set) var session: RoomScanSession?
#endif

    /// Whether this device can scan.
    static var isAvailable: Bool {
#if os(iOS) && canImport(RoomPlan)
        RoomScanSession.isSupported
#else
        false
#endif
    }

    private let save: @MainActor (RoomScanOutcome, String) async -> UUID?

    /// - Parameter save: saves the scan as a map and gives its id; `nil` when the map could not be saved.
    init(save: @escaping @MainActor (RoomScanOutcome, String) async -> UUID?) {
        self.save = save
    }

    func begin() {
#if os(iOS) && canImport(RoomPlan)
        guard Self.isAvailable, phase == .idle else { return }
        guard !RealityViewPresence.wasCreated else {
            needsRelaunch = true
            return
        }
        let session = RoomScanSession()
        self.session = session
        phase = .scanning
        session.start { [weak self] outcome in
            self?.scanFinished(outcome)
        }
#endif
    }

    /// The scanner was closed without a map.
    func cancel() {
#if os(iOS) && canImport(RoomPlan)
        session?.cancel()
        session = nil
#endif
        phase = .idle
    }

    func dismissResult() {
        phase = .idle
    }

    private func scanFinished(_ outcome: RoomScanOutcome) {
#if os(iOS) && canImport(RoomPlan)
        session = nil
#endif
        phase = .saving
        let name = String(localized: "Scanned Building", bundle: .module)
        Task {
            if let mapId = await save(outcome, name) {
                phase = .finished(mapId)
            } else {
                phase = .failed
            }
        }
    }
}

#endif
