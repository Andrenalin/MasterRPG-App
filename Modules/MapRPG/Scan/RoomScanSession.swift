// @copyright André Trettin

#if os(iOS) && canImport(RoomPlan)

import CoreGraphics
import Foundation
import Observation
import RoomPlan
import os

/// Scans the rooms of a building one after the other, the way "Scanning the rooms of a single structure" of RoomPlan does it:
/// every room is stopped with the AR session kept running, so that all rooms share one coordinate space, and the rooms are
/// merged into one structure at the end.
@MainActor @Observable
final class RoomScanSession {
    enum Phase: Equatable {
        /// The device is looking at a room.
        case scanning
        /// A room was stopped and RoomPlan builds it.
        case processing
        /// A room is built and shown; scan another or finish.
        case reviewing
        /// The rooms are merged and the 3D model is written.
        case building
        case failed(String)
    }

    private(set) var phase: Phase = .scanning
    private(set) var rooms: [CapturedRoom] = []
    /// The floor the picture of the map gets in every room; the person picks it while looking at the scanned rooms.
    var floorTexture: MapGeneratorFloorTexture?

    @ObservationIgnored let captureView: RoomCaptureView
    @ObservationIgnored private let delegate = RoomScanDelegate()
    @ObservationIgnored private var onFinished: (@MainActor (RoomScanOutcome) -> Void)?

    static var isSupported: Bool {
        RoomCaptureSession.isSupported
    }

    init() {
        captureView = RoomCaptureView(frame: .zero)
        delegate.session = self
        captureView.delegate = delegate
        captureView.captureSession.delegate = delegate
    }

    // MARK: - Controls

    /// Starts the scan of the first room. `onFinished` is called once with the merged building.
    func start(onFinished: @escaping @MainActor (RoomScanOutcome) -> Void) {
        self.onFinished = onFinished
        phase = .scanning
        captureView.captureSession.run(configuration: RoomCaptureSession.Configuration())
    }

    /// The room in front of the device is complete: RoomPlan builds it, and the AR session keeps running for the next room.
    func finishRoom() {
        guard phase == .scanning else { return }
        phase = .processing
        captureView.captureSession.stop(pauseARSession: false)
    }

    func scanAnotherRoom() {
        guard phase == .reviewing else { return }
        phase = .scanning
        captureView.captureSession.run(configuration: RoomCaptureSession.Configuration())
    }

    /// The last room was reviewed: merge the rooms and write the model.
    func finish() {
        guard phase == .reviewing, !rooms.isEmpty else { return }
        phase = .building
        let rooms = rooms
        // A merge that RoomPlan never finishes must not leave the spinner up for ever: after the deadline the scan fails and
        // the rooms stay, so that the person can try again. A late result is dropped.
        let watchdog = Task {
            try await Task.sleep(for: Self.buildDeadline)
            guard phase == .building else { return }
            Logger.roomScan.error("Merging the rooms took longer than the deadline")
            phase = .failed(String(localized: "Merging the rooms took too long.", bundle: .module))
        }
        Task {
            do {
                Logger.roomScan.info("Merging \(rooms.count) rooms")
                var outcome = try await Self.build(from: rooms)
                watchdog.cancel()
                guard phase == .building else { return }
                Logger.roomScan.info("Merged the rooms, floor \(String(describing: self.floorTexture), privacy: .public)")
                outcome.floorTexture = floorTexture
                captureView.captureSession.stop()
                onFinished?(outcome)
            } catch {
                watchdog.cancel()
                Logger.roomScan.error("Merging the rooms failed: \(error.localizedDescription, privacy: .public)")
                phase = .failed(error.localizedDescription)
            }
        }
    }

    /// How long merging the rooms and writing the model may take.
    private static let buildDeadline: Duration = .seconds(180)

    /// Ends the scan without a result.
    func cancel() {
        captureView.captureSession.stop()
        onFinished = nil
    }

    /// Leaves the failed state: the rooms that were scanned stay.
    func recoverFromFailure() {
        phase = rooms.isEmpty ? .scanning : .reviewing
        if rooms.isEmpty { captureView.captureSession.run(configuration: RoomCaptureSession.Configuration()) }
    }

    // MARK: - Results of RoomPlan

    fileprivate func roomBuilt(_ room: CapturedRoom) {
        rooms.append(room)
        phase = .reviewing
    }

    fileprivate func roomFailed(_ error: Error) {
        Logger.roomScan.error("A room could not be built: \(error.localizedDescription, privacy: .public)")
        // RoomPlan can report one failure twice, and a scan that is already merging is not stopped by it.
        guard phase == .scanning || phase == .processing else { return }
        phase = .failed(error.localizedDescription)
    }

    // MARK: - Merging

    /// Merges the rooms into one structure and writes its 3D model; the work leaves the main actor.
    @concurrent
    private static func build(from rooms: [CapturedRoom]) async throws -> RoomScanOutcome {
        let builder = StructureBuilder(options: [.beautifyObjects])
        let structure = try await builder.capturedStructure(from: rooms)
        let folder = FileManager.default.temporaryDirectory.appending(path: "RoomScan-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let modelUrl = folder.appending(path: "Rooms.usdz")
        try structure.export(to: modelUrl, metadataURL: nil, modelProvider: nil, exportOptions: [.mesh])
        return RoomScanOutcome(plan: RoomScanPlan(structure: structure), modelUrl: modelUrl, roomCount: rooms.count)
    }
}

extension Logger {
    fileprivate static let roomScan = Logger(subsystem: "de.AndreTrettin.GameMaster", category: "RoomScan")
}

/// RoomPlan calls its delegates on its own queue; the results go back to the session on the main actor.
@MainActor
@objc(MapRPGRoomScanDelegate)
final class RoomScanDelegate: NSObject, RoomCaptureViewDelegate, RoomCaptureSessionDelegate {
    weak var session: RoomScanSession?

    override init() {
        super.init()
    }

    nonisolated required init?(coder: NSCoder) {
        super.init()
    }

    nonisolated func encode(with coder: NSCoder) {}

    nonisolated func captureView(shouldPresent roomDataForProcessing: CapturedRoomData, error: (any Error)?) -> Bool {
        guard let error else { return true }
        // RoomPlan then presents nothing for this room: without the error the scanner stays on "Finish Room", and the only
        // way out throws all scanned rooms away. See CODE_AUDIT_32 §5.6.
        Task { @MainActor in session?.roomFailed(error) }
        return false
    }

    /// RoomPlan ends a scan on its own when the scene grows too large, tracking is lost or the device is too hot.
    nonisolated func captureSession(_ captureSession: RoomCaptureSession, didEndWith data: CapturedRoomData, error: (any Error)?) {
        guard let error else { return }
        Task { @MainActor in session?.roomFailed(error) }
    }

    nonisolated func captureView(didPresent processedResult: CapturedRoom, error: (any Error)?) {
        Task { @MainActor in
            if let error {
                session?.roomFailed(error)
            } else {
                session?.roomBuilt(processedResult)
            }
        }
    }
}

#endif
