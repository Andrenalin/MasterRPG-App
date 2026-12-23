// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import os.log

/// The rooms of a place in requests of a few rooms each: what the small models can keep track of.
enum AdventureRoomChunks {
    /// Calls `request` for each chunk of `rooms`. A request that fails is handed to `failed` and the next one is sent, unless
    /// every further one would fail the same way (see `AdventureWriterFailure.stopsTheRun`): then the failure is thrown.
    static func write<Room>(
        _ rooms: [Room], perRequest size: Int, writer: String,
        request: ([Room]) async throws -> Void, failed: ([Room]) -> Void
    ) async throws {
        for start in stride(from: 0, to: rooms.count, by: max(1, size)) {
            try Task.checkCancellation()
            let chunk = Array(rooms[start..<min(start + max(1, size), rooms.count)])
            do {
                try await request(chunk)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                let failure = AdventureWriterFailure(error)
                Logger.generatorRPG.notice("Adventure \(writer, privacy: .public) writer: request failed: \(error.localizedDescription, privacy: .private)")
                guard !failure.stopsTheRun else { throw failure }
                failed(chunk)
            }
        }
    }
}

#endif
