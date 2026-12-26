// @copyright André Trettin

import AudioRPG
import AVFoundation
import CoreRPG
import Foundation
import GroupActivities
import os.log
import SwiftUI

#if os(visionOS)
import TabletopKit
#endif

/// What the handling of the Journal needs of an attachment. A test stands in for `GroupSessionJournal.Attachment`, which
/// only the Journal can make.
protocol SharePlayJournalItem: Sendable {
    var id: UUID { get }
    /// What the debug list keeps; `nil` for a stand-in.
    var attachment: GroupSessionJournal.Attachment? { get }
    func loadGameMetadata() async throws -> GameNetworkModel
    func loadData() async throws -> Data
}

extension GroupSessionJournal.Attachment: SharePlayJournalItem {
    var attachment: GroupSessionJournal.Attachment? { self }

    func loadGameMetadata() async throws -> GameNetworkModel {
        try await loadMetadata(of: GameNetworkModel.self)
    }

    func loadData() async throws -> Data {
        try await load(Data.self)
    }
}

extension RPGSharePlayController {

    // MARK: - Journal attachment handling

    /// Longest a single attachment load may stay suspended before the player falls back to the
    /// Messenger recovery request. Large modules legitimately take longer to download. A load
    /// that is still suspended at the deadline is not started again (see `loadJournalAttachment`).
    static func journalAttachmentLoadDeadline(for module: NetworkModules) -> Duration {
        switch module {
        // The same ceiling a Journal add waits for these modules. See CODE_AUDIT §9.16.
        // A map or photo carries a video photo of up to ~75 MB, which the relay uploads at about
        // 250 KB/s: the sender waits up to this long for it, so the receiver must too. A fixed
        // 30 s gave up on a 40 MB animated map halfway through its upload.
        case .pdf, .space, .audio, .map, .photo: GameLimits.SharePlay.journalAddMaximumTimeout
        default: .seconds(30)
        }
    }

    /// Longest `loadMetadata` of one attachment may stay suspended. The metadata is small, but
    /// the call is as unbounded as `load`: the snapshots are handled one after the other, so a
    /// call that never returns would keep every later publication from being looked at.
    static let journalMetadataLoadDeadline: Duration = .seconds(20)

    /// Key of the Journal snapshot drain task in `tasks`.
    static let journalDrainTaskKey = UUID(uuidString: "5A1F0E6C-3D2B-4C7A-9B14-2E8D6F0A7C31") ?? UUID()

    /// Records the newest full Journal snapshot and makes sure one drain task processes it.
    /// Older unprocessed snapshots are dropped: every snapshot lists all current attachments.
    func receiveJournalSnapshot(
        _ snapshot: [any SharePlayJournalItem],
        sessionId: UUID
    ) {
        currentJournalAttachmentIds = Set(snapshot.map(\.id))
        pendingJournalSnapshot = snapshot
        guard journalDrainTask == nil else { return }
        let task = Task { @MainActor [weak self] in
            while let self,
                  !Task.isCancelled,
                  self.sessionLifecycle.isCurrent(sessionId: sessionId),
                  let next = self.pendingJournalSnapshot {
                self.pendingJournalSnapshot = nil
                await self.handle(next, sessionId: sessionId)
            }
            // No suspension between the loop's last check and this assignment.
            if let self, self.sessionLifecycle.isCurrent(sessionId: sessionId) {
                self.journalDrainTask = nil
            }
        }
        journalDrainTask = task
        // One fixed key: a finished drain's handle is replaced by the next one instead of
        // piling up for the whole session (CODE_AUDIT_Game_Shareplay §3.11).
        trackSessionTask(task, key: Self.journalDrainTaskKey)
    }

    /// How many attachments' metadata are loaded at once.
    static let journalMetadataLoadConcurrency = 4

    /// Loads the metadata of `attachments`, `journalMetadataLoadConcurrency` at a time. An attachment
    /// whose load fails is logged and left out. Returns `nil` when the task was cancelled or the
    /// session ended meanwhile.
    private func loadJournalMetadata(
        of attachments: [any SharePlayJournalItem],
        sessionId: UUID
    ) async -> [(any SharePlayJournalItem, GameNetworkModel)]? {
        var loaded: [(any SharePlayJournalItem, GameNetworkModel)] = []
        var index = 0
        while index < attachments.count {
            let batch = attachments[index..<min(index + Self.journalMetadataLoadConcurrency, attachments.count)]
            index += batch.count
            let results = await withTaskGroup(
                of: (any SharePlayJournalItem, GameNetworkModel)?.self,
                returning: [(any SharePlayJournalItem, GameNetworkModel)].self
            ) { group in
                for attachment in batch {
                    group.addTask { [weak self] in
                        do {
                            let attachmentId = attachment.id
                            let metadata = try await SharePlayAttachmentLoadRetry.load(
                                deadline: Self.journalMetadataLoadDeadline,
                                isStillWanted: { [weak self] in
                                    await self?.currentJournalAttachmentIds.contains(attachmentId) ?? false
                                },
                                operation: { try await attachment.loadGameMetadata() }
                            )
                            return (attachment, metadata)
                        } catch is CancellationError {
                            return nil
                        } catch let error {
                            guard !Task.isCancelled else { return nil }
                            Logger.sharePlay.error("Exception in load attachment metaData \(error.logIdentifier, privacy: .public) \(error.localizedDescription, privacy: .private)")
                            return nil
                        }
                    }
                }
                var collected: [(any SharePlayJournalItem, GameNetworkModel)] = []
                for await result in group {
                    if let result { collected.append(result) }
                }
                return collected
            }
            guard !Task.isCancelled, sessionLifecycle.isCurrent(sessionId: sessionId) else { return nil }
            loaded.append(contentsOf: results)
        }
        return loaded
    }

    func handle(_ attachments: [any SharePlayJournalItem], sessionId: UUID) async {
        guard !Task.isCancelled,
              sessionLifecycle.isCurrent(sessionId: sessionId)
        else { return }
        journalLedger.reconcile(attachmentIds: Set(attachments.map(\.id)))
        var currentAttachments: [NetworkModules: GroupSessionJournal.Attachment] = [:]
        var entries: [(attachment: any SharePlayJournalItem, metadata: GameNetworkModel)] = []

        let attachmentIds = Set(attachments.map(\.id))
        journalMetadataCache = journalMetadataCache.filter { attachmentIds.contains($0.key) }
        var uncached: [any SharePlayJournalItem] = []
        for attachment in attachments {
            if let cached = journalMetadataCache[attachment.id] {
                entries.append((attachment, cached))
            } else {
                uncached.append(attachment)
            }
        }
        // The metadata of the attachments not seen before is loaded a few at a time instead of
        // one after the other, so a late join with many publications waits for the slowest of
        // each batch and not for the sum. See CODE_AUDIT_26 §7.49.
        guard let loaded = await loadJournalMetadata(of: uncached, sessionId: sessionId) else { return }
        for (attachment, metadata) in loaded {
            journalMetadataCache[attachment.id] = metadata
            entries.append((attachment, metadata))
        }

        // A late join observes several publications at once. The message counter orders them,
        // so the player's last presentation is the one the game master showed last.
        entries.sort {
            Self.journalMetadataComesBefore(
                metadata: $0.metadata,
                attachmentId: $0.attachment.id,
                metadata: $1.metadata,
                attachmentId: $1.attachment.id
            )
        }

        let summary = entries.map { "\($0.metadata.counter) \($0.metadata.data.type.token)" }.joined(separator: ", ")
        Logger.sharePlay.debug("Journal: snapshot of \(attachments.count, privacy: .public) attachments: \(summary, privacy: .public)")

        // The snapshot is the full current set: the debug list starts over with it, so removed
        // publications leave it. It was never cleared. See CODE_AUDIT_31 §5.48.
        gameModel?.metaDataAttachments = [:]

        // What this snapshot asks to load, in message order.
        var toLoad: [(attachment: any SharePlayJournalItem, metadata: GameNetworkModel)] = []
        for entry in entries {
            guard !Task.isCancelled,
                  sessionLifecycle.isCurrent(sessionId: sessionId)
            else { return }
            let attachment = entry.attachment
            let metadata = entry.metadata
            if let journalAttachment = attachment.attachment {
                currentAttachments[metadata.data.type] = journalAttachment
            }
            // Recorded for every attachment currently in the journal — including
            // our own — so the debug attachments list reflects what's actually
            // published, regardless of who authored it. Sorted processing leaves
            // the newest publication in each module slot.
            gameModel?.metaDataAttachments[metadata.data.type] = metadata.data.id
            // journal.attachments emits the FULL current set on every change.
            // A removed/re-added item gets a new attachment ID and is therefore
            // processed again.
            guard journalLedger.shouldProcess(attachmentId: attachment.id) else { continue }
            if metadata.sender.id == gameModel?.gameConfig.id { continue }
            Logger.sharePlay.debug("Attachments \(metadata.counter, privacy: .public)")
            // The Journal hands every participant every attachment, whoever needs it. A device
            // that already holds the file answered the reference and skips the download.
            if await delegate?.shouldLoadFile(metadata) == false {
                Logger.sharePlay.debug("Journal: skipped attachment \(attachment.id, privacy: .public) of message \(metadata.counter, privacy: .public) (\(metadata.data.type.token, privacy: .public) \(metadata.data.id, privacy: .public)), the file is already here")
                continue
            }
            toLoad.append((attachment, metadata))
        }
        startJournalLoads(toLoad, snapshotCount: attachments.count, sessionId: sessionId)

        guard !Task.isCancelled,
              sessionLifecycle.isCurrent(sessionId: sessionId)
        else { return }
        gameModel?.attachments = currentAttachments
    }

    // MARK: - Concurrent loading

    /// Starts the loads a snapshot asks for without waiting for them, so a slow attachment keeps
    /// neither the next snapshot nor the other attachments from being looked at.
    ///
    /// The first snapshot with something to load (what a late joiner finds in the Journal) keeps
    /// the message order, so the last presentation the game master showed is the one applied last.
    /// Every later snapshot loads concurrently; only the loads of the same item wait for each
    /// other, which keeps a newer publication of an item behind its older one. A load whose
    /// attachment left the Journal ends on its own. See `SharePlayJournalLoadSequencer`.
    private func startJournalLoads(
        _ loads: [(attachment: any SharePlayJournalItem, metadata: GameNetworkModel)],
        snapshotCount: Int,
        sessionId: UUID
    ) {
        journalLoadSequencer.start(
            loads.map { load in
                SharePlayJournalLoadSequencer.Load(load.metadata.data.id) { @MainActor [weak self] in
                    await self?.loadJournalAttachment(
                        load.attachment,
                        metadata: load.metadata,
                        snapshotCount: snapshotCount,
                        sessionId: sessionId
                    )
                }
            },
            isCurrent: { [weak self] in self?.sessionLifecycle.isCurrent(sessionId: sessionId) ?? false }
        )
    }

    /// Downloads one attachment and hands it to the game, or reports that it did not arrive.
    private func loadJournalAttachment(
        _ attachment: any SharePlayJournalItem,
        metadata initialMetadata: GameNetworkModel,
        snapshotCount: Int,
        sessionId: UUID
    ) async {
        var metadata = initialMetadata
        let attachmentId = attachment.id
        let loadStartedAt = ContinuousClock.now
        // Nothing says how large an attachment is before it is loaded, so a participant's load
        // reserves the largest size from its budget and gives back what it did not use.
        // The game master's own files are not counted. See CODE_AUDIT_Game_Shareplay §6.2.
        // `isMaster` is what the attachment's metadata claims: no authenticated source exists, so
        // the exemption can be claimed by any participant. Accepted, see `journalLoadBudget`.
        let senderId = metadata.sender.id
        let countsAgainstBudget = !metadata.sender.isMaster
        var reservedBytes = 0
        if countsAgainstBudget {
            guard journalLoadBudget.admit(GameLimits.maximumMessageBytes, from: senderId) else {
                // Retried with the next snapshot, once the loads in flight gave their bytes back.
                journalLedger.retryProcessing(attachmentId: attachmentId)
                Logger.sharePlay.debug("Journal: attachment \(attachmentId, privacy: .public) of \(senderId, privacy: .public) waits, the sender is over its load budget")
                return
            }
            reservedBytes = GameLimits.maximumMessageBytes
        }
        var loadedBytes = 0
        defer {
            if countsAgainstBudget {
                journalLoadBudget.release(reservedBytes - loadedBytes, from: senderId)
            }
        }
        let loadLabel = "attachment \(attachmentId) of message \(metadata.counter) (\(metadata.data.type.token) \(metadata.data.id) v\(metadata.data.effectiveAssetVersion))"
        Logger.sharePlay.debug("Journal: loading \(loadLabel, privacy: .public); snapshot held \(snapshotCount, privacy: .public) attachments, session has \(self.groupSession?.activeParticipants.count ?? 0, privacy: .public) participants")
        // The item's row shows the download: started now, then every heartbeat, then its outcome.
        // A load that ends any other way (replaced, cancelled) takes the entry away again.
        let transferModel = metadata
        var transferEnded = false
        delegate?.sharePlayTransferChanged(ItemTransferStatus(state: .loading), for: transferModel)
        defer {
            if !transferEnded {
                delegate?.sharePlayTransferChanged(nil, for: transferModel)
            }
        }
        // A load gives no progress. This says how long it has been waiting and whether the
        // attachment is still in the Journal, until it ends.
        let heartbeat = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                guard !Task.isCancelled, let self else { return }
                self.delegate?.sharePlayTransferChanged(
                    ItemTransferStatus(state: .loading, duration: loadStartedAt.duration(to: .now)),
                    for: transferModel
                )
                let elapsed = Self.formattedDuration(loadStartedAt.duration(to: .now))
                let stillInJournal = self.currentJournalAttachmentIds.contains(attachmentId)
                Logger.sharePlay.debug("Journal: still loading \(loadLabel, privacy: .public) after \(elapsed, privacy: .public); in the Journal: \(stillInJournal, privacy: .public), Journal holds \(self.currentJournalAttachmentIds.count, privacy: .public) attachments")
            }
        }
        defer { heartbeat.cancel() }
        do {
            let delays = journalUploadWaitDelays
            let data = try await SharePlayAttachmentLoadRetry.load(
                deadline: Self.journalAttachmentLoadDeadline(for: metadata.data.type),
                isStillWanted: { [weak self] in
                    await self?.currentJournalAttachmentIds.contains(attachmentId) ?? false
                },
                operation: {
                    try await SharePlayAttachmentLoadRetry.loadWhileUploading(delays: delays) {
                        do {
                            return try await attachment.loadData()
                        } catch {
                            // The retry swallows these: they show what the Journal said.
                            let elapsed = Self.formattedDuration(loadStartedAt.duration(to: .now))
                            Logger.sharePlay.warning("Journal: load of \(loadLabel, privacy: .public) threw after \(elapsed, privacy: .public): \(error.logIdentifier, privacy: .public) \(error.localizedDescription, privacy: .private)")
                            throw error
                        }
                    }
                }
            )
            guard !Task.isCancelled,
                  sessionLifecycle.isCurrent(sessionId: sessionId)
            else { return }
            // A participant can publish a blob of any size; the Messenger path refuses more
            // than this. See CODE_AUDIT_23 §6.5.
            loadedBytes = min(data.count, reservedBytes)
            guard GameLimits.fitsJournalAttachment(byteCount: data.count) else {
                Logger.sharePlay.warning("Journal: attachment \(attachment.id, privacy: .public) of message \(metadata.counter, privacy: .public) exceeds the size limit; ignored")
                return
            }
            let size = Self.formattedByteCount(data.count)
            let loadDuration = loadStartedAt.duration(to: .now)
            let seconds = max(0.001, Double(loadDuration.components.seconds) + Double(loadDuration.components.attoseconds) / 1e18)
            let rate = Self.formattedByteCount(Int(Double(data.count) / seconds))
            transferEnded = true
            delegate?.sharePlayTransferChanged(
                ItemTransferStatus(state: .done, duration: loadDuration, byteCount: data.count),
                for: transferModel
            )
            Logger.sharePlay.debug("Journal ✓: received message \(metadata.counter, privacy: .public) attachment \(attachment.id, privacy: .public), size \(size, privacy: .public) in \(Self.formattedDuration(loadDuration), privacy: .public) (\(rate, privacy: .public)/s)")
            metadata.data = NetworkCodableDataType(
                id: metadata.data.id,
                type: metadata.data.type,
                version: metadata.data.version,
                data: data,
                assetVersion: metadata.data.assetVersion,
                contentVersion: metadata.data.contentVersion
            )
            guard await performSessionCallback(sessionId: sessionId, operation: {
                await delegate?.handleFileUpdate(metadata)
            }) else { return }
        } catch is CancellationError {
            return
        } catch SharePlayAttachmentLoadAbort.noLongerCurrent {
            // The publisher replaced this attachment while it was loading. The newer
            // snapshot already carries its successor, which is processed next.
            guard !Task.isCancelled,
                  sessionLifecycle.isCurrent(sessionId: sessionId)
            else { return }
            let elapsed = Self.formattedDuration(loadStartedAt.duration(to: .now))
            Logger.sharePlay.debug("Journal: attachment \(attachment.id, privacy: .public) of message \(metadata.counter, privacy: .public) was replaced while loading (after \(elapsed, privacy: .public)); skipped")
            // An audio is never superseded by a successor of itself (every track of a playlist
            // uses the one audio slot): the game master waits for this file, so it is told it
            // did not arrive. A show of anything else needs no word, its successor follows.
            // See CODE_AUDIT_Game_Photo_Audio §5.1.
            if metadata.data.type == .audio {
                _ = await performSessionCallback(sessionId: sessionId, operation: {
                    await delegate?.handleFileLoadFailure(metadata)
                })
            }
            return
        } catch let error {
            guard !Task.isCancelled,
                  sessionLifecycle.isCurrent(sessionId: sessionId)
            else { return }
            // GroupSessionJournal can publish developer metadata while the
            // CloudAsset still reports `uploadInProgress`. Keep this ID
            // retryable for the next journal snapshot after the short local
            // retry window, and tell the game the bytes did not arrive. A load
            // that stayed suspended until its deadline is not started again: a
            // second one stalled the same way and held up the loads behind it.
            if (error as? SharePlayAttachmentLoadAbort) != .deadlineExceeded {
                journalLedger.retryProcessing(attachmentId: attachment.id)
            }
            transferEnded = true
            delegate?.sharePlayTransferChanged(
                ItemTransferStatus(state: .failed, duration: loadStartedAt.duration(to: .now)),
                for: transferModel
            )
            let elapsed = Self.formattedDuration(loadStartedAt.duration(to: .now))
            let stillInJournal = currentJournalAttachmentIds.contains(attachment.id)
            Logger.sharePlay.warning("Journal attachment \(attachment.id, privacy: .public) (\(loadLabel, privacy: .public)) remained unavailable after \(elapsed, privacy: .public): \(error.logIdentifier, privacy: .public) \(error.localizedDescription, privacy: .private); in the Journal: \(stillInJournal, privacy: .public), Journal holds \(self.currentJournalAttachmentIds.count, privacy: .public) attachments, session has \(self.groupSession?.activeParticipants.count ?? 0, privacy: .public) participants")
            guard await performSessionCallback(sessionId: sessionId, operation: {
                await delegate?.handleFileLoadFailure(metadata)
            }) else { return }
        }
    }

    /// Orders the attachments of one snapshot: by the sender's message counter, with the
    /// sender and the attachment id as stable tie-breaks across senders.
    static func journalMetadataComesBefore(
        metadata lhs: GameNetworkModel,
        attachmentId lhsAttachmentId: UUID,
        metadata rhs: GameNetworkModel,
        attachmentId rhsAttachmentId: UUID
    ) -> Bool {
        if lhs.sender.id != rhs.sender.id {
            // The game master's publications are processed last, so its presentation wins.
            if lhs.sender.isMaster != rhs.sender.isMaster {
                return rhs.sender.isMaster
            }
            return lhs.sender.id.uuidString < rhs.sender.id.uuidString
        }
        if lhs.counter != rhs.counter {
            return lhs.counter < rhs.counter
        }
        return lhsAttachmentId.uuidString < rhsAttachmentId.uuidString
    }
}
