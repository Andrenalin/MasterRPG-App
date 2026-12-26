// @copyright André Trettin

#if canImport(Testing)
import CoreData
import CoreRPG
import Foundation
import Testing

@testable import GameRPG

/// What the user decides about their statistics: collecting them at all, and deleting them.
@MainActor
@Suite("Game statistics opt-out and deletion")
struct GameStatisticsPrivacyTests {
    private let store: Store

    init() throws {
        store = try Store()
    }

    /// A game of one hour, long enough to be kept.
    private func draft(id: UUID = UUID(), participant: UUID = UUID()) -> GameStatisticSessionDraft {
        GameStatisticSessionDraft(
            id: id, startedAt: .now.addingTimeInterval(-3600), role: .gameMaster, localParticipantId: participant, localName: "Master",
            characterId: nil, characterName: "", adventureId: nil, adventureTitle: "", masterId: participant, masterName: "Master",
            isDemo: false, participants: []
        )
    }

    private func message(from sender: UUID) -> GameNetworkModel {
        GameNetworkModel(
            counter: 1, proxyCounter: 0, type: .reveal, subType: .show, masterId: sender,
            sender: GameSenderModel(id: sender, role: .master, name: "Master", characterId: nil),
            data: NetworkCodableDataType(id: UUID(), type: .map, version: 1, data: Data([1]))
        )
    }

    @Test("Turning collection off ends the running game and records nothing after it")
    func optOutRecordsNothing() async throws {
        let suiteName = "GameStatisticsPrivacyTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = GameStatisticsModel(defaults: defaults)
        model.setUp(context: store.context)
        let participant = UUID()
        await model.beginSession(draft(participant: participant))
        model.record(message(from: participant), direction: .outgoing, origin: .direct(nil))

        await model.setCollectionEnabled(false)
        let sessions = try store.count("RPGGameStatisticSession")
        let events = try store.count("RPGGameStatisticEvent")
        model.record(message(from: participant), direction: .outgoing, origin: .direct(nil))
        await model.beginSession(draft())
        await model.flushPendingEvents()

        #expect(sessions == 1, "the game played while collecting is kept")
        #expect(events == 1)
        #expect(try store.count("RPGGameStatisticSession") == sessions)
        #expect(try store.count("RPGGameStatisticEvent") == events)
        #expect(!GameStatisticsModel(defaults: defaults).isCollectionEnabled, "the choice survives a restart")
    }

    @Test("Deleting chosen games removes them with their events and keeps the others")
    func deleteChosenSessions() async throws {
        let suiteName = "GameStatisticsPrivacyTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = GameStatisticsModel(defaults: defaults)
        model.setUp(context: store.context)
        let ids = [UUID(), UUID(), UUID()]
        for id in ids {
            let participant = UUID()
            await model.beginSession(draft(id: id, participant: participant))
            model.record(message(from: participant), direction: .outgoing, origin: .direct(nil))
            await model.finishSession()
        }
        try #require(try store.count("RPGGameStatisticSession") == 3)

        await model.deleteSessions(ids: [ids[0], ids[1]])

        #expect(model.errorMessage == nil)
        #expect(try store.sessionIds() == [ids[2]])
        #expect(try store.count("RPGGameStatisticEvent") == 1)
        #expect(try store.count("RPGGameStatisticParticipant") == 1)
    }

    @Test("Delete All empties a store on disk except for the running game")
    func deleteAllOnDisk() async throws {
        let suiteName = "GameStatisticsPrivacyTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = GameStatisticsModel(defaults: defaults)
        model.setUp(context: store.context)
        let finished = UUID(), running = UUID(), participant = UUID()
        await model.beginSession(draft(id: finished, participant: participant))
        model.record(message(from: participant), direction: .outgoing, origin: .direct(nil))
        await model.finishSession()
        await model.beginSession(draft(id: running, participant: participant))
        model.record(message(from: participant), direction: .outgoing, origin: .direct(nil))

        await model.deleteAll()

        #expect(model.errorMessage == nil)
        #expect(try store.sessionIds() == [running])
        #expect(try store.count("RPGGameStatisticEvent") == 1)
        await model.finishSession()
    }

    /// A SQLite store in a folder of its own: an in-memory one has no batch delete.
    private final class Store {
        let context: NSManagedObjectContext
        private let folder: URL
        private let container: NSPersistentContainer

        @MainActor
        init() throws {
            folder = URL.temporaryDirectory.appending(path: "GameStatisticsPrivacy-\(UUID())", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let model = try #require(NSManagedObjectModel.mergedModel(from: [GameRPG.Resources.bundle]))
            container = NSPersistentContainer(name: "GameStatisticsPrivacy", managedObjectModel: model)
            let description = NSPersistentStoreDescription(url: folder.appending(path: "statistics.sqlite"))
            description.shouldAddStoreAsynchronously = false
            container.persistentStoreDescriptions = [description]
            var loadError: (any Error)?
            container.loadPersistentStores { _, error in loadError = error }
            if let loadError { throw loadError }
            context = container.viewContext
        }

        deinit {
            try? FileManager.default.removeItem(at: folder)
        }

        /// A new context each time, so that what is read is what the store holds.
        func count(_ entityName: String) throws -> Int {
            let reader = container.newBackgroundContext()
            return try reader.performAndWait {
                try reader.count(for: NSFetchRequest<NSManagedObject>(entityName: entityName))
            }
        }

        func sessionIds() throws -> [UUID] {
            let reader = container.newBackgroundContext()
            return try reader.performAndWait {
                try reader.fetch(NSFetchRequest<NSManagedObject>(entityName: "RPGGameStatisticSession"))
                    .compactMap { $0.value(forKey: "uuid") as? UUID }
            }
        }
    }
}
#endif
