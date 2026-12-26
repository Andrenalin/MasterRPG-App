// @copyright André Trettin

import CoreData
import Foundation
import os.log

public enum AppPersistentActor: String, CaseIterable, Sendable {
    case mainApp
    case sharingExtension
    // extensions that can read / write to the app group core database
    case rpgWidget
}

public struct PersistentHistoryCleaner {
    @MainActor public init(container: NSPersistentContainer) {
        self.container = container
        userDefault = UserDefaults.appGroup
    }

    let container: NSPersistentContainer
    // `nil` when the App Group entitlement/provisioning profile doesn't grant access — see
    // CODE_AUDIT §5.1. `clean()` is a periodic maintenance task, so it degrades to a no-op
    // rather than crashing.
    let userDefault: UserDefaults?
    let appActors = AppPersistentActor.allCases

    /// Delay before the first cleanup run, so it doesn't compete with launch.
    static let initialCleanupDelay: Duration = .seconds(5)
    /// Cadence for every cleanup run after the first.
    static let recurringCleanupInterval: Duration = .seconds(24 * 60 * 60)

    /// Runs `cleanup` once after `initialCleanupDelay`, then every
    /// `recurringCleanupInterval` until the returned task is cancelled.
    /// Shared by both `CoreDataPersistenceController` and
    /// `CloudKitCoreDataPersistenceController` so the schedule can't drift
    /// between the two setup paths.
    public static func scheduleRecurringCleanup(_ cleanup: @MainActor @escaping () async -> Void) -> Task<Void, Never> {
        Task {
            // `try?` swallowed the cancellation, so a cancelled (replaced) task still ran a
            // cleanup immediately. See CODE_AUDIT_15 §3.9.
            do {
                try await Task.sleep(for: initialCleanupDelay)
                await cleanup()
                while !Task.isCancelled {
                    try await Task.sleep(for: recurringCleanupInterval)
                    await cleanup()
                }
            } catch {
                return
            }
        }
    }

    /// `false` for a store that CloudKit mirrors. History deletion has no author filter, so it
    /// also deletes the transactions `NSCloudKitMirroringDelegate` still needs; its history token
    /// expires (Cocoa error 134301) and the store is wiped and re-imported from iCloud.
    static func mayDeleteHistory(of container: NSPersistentContainer) -> Bool {
        container.persistentStoreDescriptions.allSatisfy { $0.cloudKitContainerOptions == nil }
    }

    public func clean() async {
        guard Self.mayDeleteHistory(of: container) else {
            Logger.persistentHistory.info("Skipping history cleanup: CloudKit manages the history of this store")
            return
        }
        guard let userDefault else {
            Logger.persistentHistory.error("Skipping history cleanup: App Group container is unavailable")
            return
        }
        guard let timestamp = userDefault.lastCommonTransactionTimestamp(in: appActors) else {
            return
        }

        // Delete history before the safe timestamp — no actor filter, so CloudKit
        // mirroring transactions (author = NSCloudKitMirroringDelegate) are also cleaned.
        // The timestamp is capped at 7 days ago (see lastCommonTransactionTimestamp),
        // which is what protects transactions the mirroring delegate has not exported yet.
        let allActors = appActors
        let cleanupTimestamp = timestamp
        // Async `performBackgroundTask` instead of the completion form with a nested,
        // unowned `Task` for the timestamp update. See CODE_AUDIT_18 §4.2.
        do {
            try await container.performBackgroundTask { context in
                // Built on the background queue: the request isn't `Sendable`.
                let deleteHistoryRequest = NSPersistentHistoryChangeRequest.deleteHistory(before: cleanupTimestamp)
                try context.execute(deleteHistoryRequest)
            }
            Logger.persistentHistory.info("Cleaned history before \(cleanupTimestamp, privacy: .public)")
            await PersistentHistoryTimestampUpdater.shared.advanceTimestamps(for: allActors, to: cleanupTimestamp)
            Logger.persistentHistory.info("Updated timestamps for \(allActors.count) actors to \(cleanupTimestamp, privacy: .public)")
        } catch {
            Logger.persistentHistory.error("Clean History error: \(error.logIdentifier, privacy: .public) \(error.localizedDescription, privacy: .private)")
        }
    }
}

/// The timestamp rules of the history cleanup, free of `UserDefaults` and Core Data so they can be
/// tested. See CODE_AUDIT_26 §10.8.
enum PersistentHistoryTimestamps {
    /// History younger than this is never deleted.
    static let retention: TimeInterval = 7 * 24 * 60 * 60

    /// The newest point history may be deleted up to: every actor that has a position has consumed
    /// it AND it is at least `retention` old. The CloudKit mirroring delegate is not tracked in the
    /// actors, so the floor is the only protection for its unconsumed transactions — deleting
    /// those invalidates its history token and forces a full re-mirror.
    static func safeCleanupTimestamp(actorTimestamps: [Date], now: Date) -> Date {
        let floor = now.addingTimeInterval(-retention)
        return min(actorTimestamps.min() ?? floor, floor)
    }

    /// The actors whose position holds the cleanup back. The share extension and the widget run
    /// only now and then, so their positions stay where their last run left them: after one share
    /// no history was ever deleted again, and the next run fetched every transaction since then
    /// inside the extension's memory budget. They read the store fresh on every run and fall back
    /// to the retention floor. See CODE_AUDIT_31 §5.8.
    static let cleanupActors: Set<AppPersistentActor> = [.mainApp]

    /// `safeCleanupTimestamp(actorTimestamps:now:)` over the positions of `cleanupActors` only.
    static func safeCleanupTimestamp(positions: [AppPersistentActor: Date], now: Date) -> Date {
        safeCleanupTimestamp(
            actorTimestamps: positions.compactMap { cleanupActors.contains($0.key) ? $0.value : nil },
            now: now
        )
    }

    /// The position to store after a cleanup to `timestamp`, or `nil` when the actor is already
    /// there or further: a position is never rewound, that would make the actor reprocess history
    /// it has already merged.
    static func advanced(current: Date?, to timestamp: Date) -> Date? {
        if let current, current >= timestamp { return nil }
        return timestamp
    }

    /// The position to store after a pass that found nothing to merge: up to the pass's start,
    /// never rewound. Only the first pass moved it, so without widget or extension writes the
    /// main app stayed at its first launch and the cleanup never passed it. See CODE_AUDIT_30 §5.22.
    static func positionAfterEmptyPass(current: Date?, passStart: Date) -> Date? {
        advanced(current: current, to: passStart)
    }
}

private actor PersistentHistoryTimestampUpdater {
    static let shared = PersistentHistoryTimestampUpdater()

    // Falls back to `.standard` when the App Group entitlement/provisioning profile doesn't
    // grant access, rather than crashing — see CODE_AUDIT §5.1. Timestamps then stay
    // per-device instead of shared across the app and its extensions, which only degrades
    // history-cleanup efficiency, not correctness.
    private let userDefault = UserDefaults.appGroupDefaults ?? .standard

    func advanceTimestamps(for actors: [AppPersistentActor], to timestamp: Date) {
        for actor in actors {
            // Never rewind an actor's position — that would make it reprocess history
            // it has already merged. Only advance actors that lag behind the cleanup point.
            let current = userDefault.lastHistoryTransactionTimestamp(for: actor)
            guard let advanced = PersistentHistoryTimestamps.advanced(current: current, to: timestamp) else { continue }
            userDefault.updateLastHistoryTransactionTimestamp(for: actor, to: advanced)
            // Its token points into the history just deleted. See CODE_AUDIT_29 §5.14.
            userDefault.updateLastHistoryToken(for: actor, to: nil)
        }
    }
}

final class PersistentHistoryTrackerManager {
    /// `userDefaults` keeps the actors' positions in the history; tests pass their own suite.
    init(
        container: NSPersistentContainer,
        currentActor: AppPersistentActor,
        viewBackupContext: NSManagedObjectContext?,
        userDefaults: sending UserDefaults? = nil
    ) {
        // Falls back to `.standard` when the App Group entitlement/provisioning profile
        // doesn't grant access, rather than crashing — see CODE_AUDIT §5.1.
        let processor = PersistentHistoryProcessor(
            container: container,
            currentActor: currentActor,
            viewBackupContext: viewBackupContext,
            userDefaults: userDefaults ?? UserDefaults.appGroupDefaults ?? .standard
        )
        self.processor = processor

        // One ordered consumer instead of a `Task` per notification. See CODE_AUDIT_18 §4.2.
        // The sequence is created here, synchronously, so it is registered before `init`
        // returns; one startup pass covers a remote change posted before that (widget or
        // share-extension writes, the first CloudKit import). See CODE_AUDIT_19 §3.6.
        let coordinator = container.persistentStoreCoordinator
        let remoteChanges = NotificationCenter.default.notifications(named: .NSPersistentStoreRemoteChange, object: coordinator)
        remoteChangeTask = Task {
            await processor.schedule()
            for await _ in remoteChanges {
                await processor.schedule()
            }
        }
    }

    deinit {
        remoteChangeTask?.cancel()
        let processor = processor
        Task {
            await processor.cancel()
        }
    }

    private let processor: PersistentHistoryProcessor
    private var remoteChangeTask: Task<Void, Never>?
}

private actor PersistentHistoryProcessor {
    init(
        container: NSPersistentContainer,
        currentActor: AppPersistentActor,
        viewBackupContext: NSManagedObjectContext?,
        userDefaults: UserDefaults
    ) {
        self.currentActor = currentActor
        self.viewBackupContext = viewBackupContext
        self.userDefaults = userDefaults
        self.backgroundContext = container.newBackgroundContext()
    }

    deinit {
        debounceTask?.cancel()
    }

    private let currentActor: AppPersistentActor
    private let viewBackupContext: NSManagedObjectContext?
    private let userDefaults: UserDefaults
    private let backgroundContext: NSManagedObjectContext
    private var debounceTask: Task<Void, Never>?
    /// A pass already past its debounce sleep ignores the next `schedule()`'s cancellation,
    /// and actor reentrancy at `perform`/merge let a second pass start from the same
    /// `loadDate()` and merge the same transactions twice. Passes are serialized instead; a
    /// request that arrives mid-pass runs one more pass afterwards. See CODE_AUDIT_18 §3.14.
    private var isProcessing = false
    private var needsAnotherPass = false

    /// Debounce before processing a burst of remote-change notifications into one history
    /// fetch/merge pass, rather than one per notification. See CODE_AUDIT §9.14.
    private static let remoteChangeDebounce: Duration = .seconds(1)

    func schedule() {
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            do {
                try await Task.sleep(for: Self.remoteChangeDebounce)
                await self?.process()
            } catch is CancellationError {
            } catch {
                Logger.persistentHistory.error("Persistent history debounce failed: \(error.logIdentifier, privacy: .public) \(error.localizedDescription, privacy: .private)")
            }
        }
    }

    func cancel() {
        debounceTask?.cancel()
        debounceTask = nil
    }

    private func process() async {
        guard !isProcessing else {
            needsAnotherPass = true
            return
        }
        isProcessing = true
        repeat {
            needsAnotherPass = false
            await processPass()
        } while needsAnotherPass
        isProcessing = false
    }

    private func processPass() async {
        // Taken before the fetch: a transaction committed during the pass is newer and is
        // fetched by the next one.
        let passStart = Date()
        let fromDate = loadDate()
        // The token of the last merged transaction: transactions with the same timestamp as it
        // were skipped or merged twice by the date cursor. The date stays the fallback (first
        // run, a token from a swapped store) and drives the history cleanup.
        // See CODE_AUDIT_29 §5.14.
        let fromToken = userDefaults.lastHistoryToken(for: currentActor)
        let currentActor = currentActor
        let userDefaults = userDefaults
        let viewContext = viewBackupContext
        let backgroundContext = backgroundContext

        do {
            // Converted to Sendable object-ID snapshots on the background queue: the
            // `NSPersistentHistoryTransaction` objects themselves must not cross into the view
            // context's queue. See CODE_AUDIT_18 §3.18.
            let transactions: [HistoryChanges]
            // The store's position before the fetch: an empty pass moves the token there. It kept
            // the old token, which the cleanup then expired, so the next pass failed.
            // See CODE_AUDIT_31 §5.46.
            let tokenBeforeFetch: Data?
            do {
                (transactions, tokenBeforeFetch) = try await backgroundContext.perform {
                    let token = backgroundContext.persistentStoreCoordinator?.currentPersistentHistoryToken(fromStores: nil)
                    let tokenData = token.flatMap { try? NSKeyedArchiver.archivedData(withRootObject: $0, requiringSecureCoding: true) }
                    let changes = try Self.fetcher(date: fromDate, token: fromToken, currentActor: currentActor, backgroundContext: backgroundContext)
                        .map(HistoryChanges.init)
                    return (changes, tokenData)
                }
            } catch where fromToken != nil {
                // A token of another store (local and iCloud swap) is not valid here: the
                // next pass starts from the date again.
                userDefaults.updateLastHistoryToken(for: currentActor, to: nil)
                throw error
            }
            if transactions.isEmpty {
                // Nothing to merge up to the pass's start: the position moves there, so the
                // cleanup can pass it. See CODE_AUDIT_30 §5.22.
                let current = fromDate == Date.distantPast ? nil : fromDate
                if let advanced = PersistentHistoryTimestamps.positionAfterEmptyPass(current: current, passStart: passStart) {
                    userDefaults.updateLastHistoryTransactionTimestamp(for: currentActor, to: advanced)
                }
                if let tokenBeforeFetch {
                    userDefaults.updateLastHistoryToken(for: currentActor, to: tokenBeforeFetch)
                }
                // Don't log when empty - reduces noise
            } else {
                await Self.merge(transactions: transactions, into: viewContext, userDefaults: userDefaults, currentActor: currentActor)
                Logger.persistentHistory.info("Processed \(transactions.count, privacy: .public) transactions")
            }
        } catch {
            Logger.persistentHistory.error("Failed to fetch history: \(error.logIdentifier, privacy: .public) \(error.localizedDescription, privacy: .private)")
        }
    }
    
    enum Error: String, Swift.Error {
        case historyTransactionConversionFailed
    }

    private static func fetcher(
        date fromDate: Date,
        token tokenData: Data?,
        currentActor: AppPersistentActor,
        backgroundContext: NSManagedObjectContext
    ) throws -> [NSPersistentHistoryTransaction] {
        let historyFetchRequest: NSPersistentHistoryChangeRequest
        if let tokenData,
           let token = try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSPersistentHistoryToken.self, from: tokenData) {
            historyFetchRequest = NSPersistentHistoryChangeRequest.fetchHistory(after: token)
        } else {
            historyFetchRequest = NSPersistentHistoryChangeRequest.fetchHistory(after: fromDate)
        }
        if let fetchRequest = NSPersistentHistoryTransaction.fetchRequest {
            // Only OTHER actors' transactions ever need to be merged back into this actor's
            // contexts — this actor's own regular-context changes are already reflected in
            // its own contexts and never need reprocessing, so the current actor is simply
            // excluded rather than special-cased. (A dedicated "batchContext" used to exist
            // for capturing this actor's own history for that purpose, but nothing ever wrote
            // through it — removed along with the predicate that referenced it. See
            // CODE_AUDIT §9.1.)
            let predicates = AppPersistentActor.allCases
                .filter { $0 != currentActor }
                .map { appActor in
                    NSPredicate(format: "%K = %@", #keyPath(NSPersistentHistoryTransaction.author), appActor.rawValue)
                }

            let compoundPredicate = NSCompoundPredicate(type: .or, subpredicates: predicates)
            fetchRequest.predicate = compoundPredicate
            historyFetchRequest.fetchRequest = fetchRequest
        }

        guard let historyResult = try backgroundContext.execute(historyFetchRequest) as? NSPersistentHistoryResult, let history = historyResult.result as? [NSPersistentHistoryTransaction] else { throw Error.historyTransactionConversionFailed }
        return history
    }
    
    private func loadDate() -> Date {
        userDefaults.lastHistoryTransactionTimestamp(for: currentActor) ?? Date.distantPast
    }

    /// The object IDs a history transaction changed, extracted on the fetching queue.
    private struct HistoryChanges: Sendable {
        let inserted: Set<NSManagedObjectID>
        let updated: Set<NSManagedObjectID>
        let deleted: Set<NSManagedObjectID>
        let timestamp: Date
        /// The archived `NSPersistentHistoryToken` of the transaction.
        let tokenData: Data?

        init(_ transaction: NSPersistentHistoryTransaction) {
            let userInfo = transaction.objectIDNotification().userInfo ?? [:]
            inserted = userInfo[NSInsertedObjectIDsKey] as? Set<NSManagedObjectID> ?? []
            updated = userInfo[NSUpdatedObjectIDsKey] as? Set<NSManagedObjectID> ?? []
            deleted = userInfo[NSDeletedObjectIDsKey] as? Set<NSManagedObjectID> ?? []
            timestamp = transaction.timestamp
            tokenData = try? NSKeyedArchiver.archivedData(withRootObject: transaction.token, requiringSecureCoding: true)
        }

        var remoteSaveUserInfo: [AnyHashable: Any] {
            [NSInsertedObjectIDsKey: inserted, NSUpdatedObjectIDsKey: updated, NSDeletedObjectIDsKey: deleted]
        }
    }

    private static func merge(
        transactions: [HistoryChanges],
        into viewBackupContext: NSManagedObjectContext?,
        userDefaults: UserDefaults,
        currentActor: AppPersistentActor
    ) async {
        guard let viewContext = viewBackupContext else { return }
        await viewContext.perform {
            transactions.forEach { transaction in
                NSManagedObjectContext.mergeChanges(fromRemoteContextSave: transaction.remoteSaveUserInfo, into: [viewContext])
            }
        }

        guard let last = transactions.last else { return }
        userDefaults.updateLastHistoryTransactionTimestamp(for: currentActor, to: last.timestamp)
        userDefaults.updateLastHistoryToken(for: currentActor, to: last.tokenData)
    }
}

fileprivate extension UserDefaults {
    func lastCommonTransactionTimestamp(in appActors: [AppPersistentActor]) -> Date? {
        var positions: [AppPersistentActor: Date] = [:]
        for actor in appActors {
            positions[actor] = lastHistoryTransactionTimestamp(for: actor)
        }
        return PersistentHistoryTimestamps.safeCleanupTimestamp(positions: positions, now: Date())
    }

    func lastHistoryTransactionTimestamp(for appActor: AppPersistentActor) -> Date? {
        let key = "PersistentHistoryTracker.lastToken.\(appActor.rawValue)"
        return object(forKey: key) as? Date
    }

    func updateLastHistoryTransactionTimestamp(for appActor: AppPersistentActor, to newDate: Date?) {
        let key = "PersistentHistoryTracker.lastToken.\(appActor.rawValue)"
        set(newDate, forKey: key)
    }

    /// The archived history token of the last merged transaction. The `lastToken` key above
    /// holds a date for historical reasons. See CODE_AUDIT_29 §5.14.
    func lastHistoryToken(for appActor: AppPersistentActor) -> Data? {
        data(forKey: "PersistentHistoryTracker.lastHistoryToken.\(appActor.rawValue)")
    }

    func updateLastHistoryToken(for appActor: AppPersistentActor, to tokenData: Data?) {
        set(tokenData, forKey: "PersistentHistoryTracker.lastHistoryToken.\(appActor.rawValue)")
    }
}
