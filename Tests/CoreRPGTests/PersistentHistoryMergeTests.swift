// @copyright André Trettin

#if canImport(Testing)
import CoreData
import Foundation
import Testing

@testable import CoreRPG

/// What another process (widget, share extension) wrote to the store reaches the app's context through the persistent history.
@Suite("Persistent history merge")
@MainActor
struct PersistentHistoryMergeTests {
    /// An entity of its own, so the test needs no model of the app.
    private static func model() -> NSManagedObjectModel {
        let title = NSAttributeDescription()
        title.name = "title"
        title.attributeType = .stringAttributeType
        title.isOptional = true
        let note = NSEntityDescription()
        note.name = "Note"
        note.managedObjectClassName = NSStringFromClass(NSManagedObject.self)
        note.properties = [title]
        let model = NSManagedObjectModel()
        model.entities = [note]
        return model
    }

    private static func makeContainer(at url: URL, model: NSManagedObjectModel) throws -> NSPersistentContainer {
        let container = NSPersistentContainer(name: "History", managedObjectModel: model)
        let description = NSPersistentStoreDescription(url: url)
        description.setOption(true as NSNumber, forKey: NSPersistentHistoryTrackingKey)
        description.setOption(true as NSNumber, forKey: NSPersistentStoreRemoteChangeNotificationPostOptionKey)
        description.shouldAddStoreAsynchronously = false
        container.persistentStoreDescriptions = [description]
        var loadError: (any Error)?
        container.loadPersistentStores { _, error in loadError = error }
        if let loadError { throw loadError }
        return container
    }

    @Test("A change another actor saved is merged into the app's context, and the position moves on")
    func otherActorsChangesAreMerged() async throws {
        let directory = URL.temporaryDirectory.appending(path: "History-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let suiteName = "PersistentHistoryMergeTests-\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }
        let container = try Self.makeContainer(at: directory.appending(path: "store.sqlite"), model: Self.model())

        let app = container.viewContext
        app.transactionAuthor = AppPersistentActor.mainApp.rawValue
        let note = NSEntityDescription.insertNewObject(forEntityName: "Note", into: app)
        note.setValue("app", forKey: "title")
        try app.save()

        let manager = PersistentHistoryTrackerManager(
            container: container, currentActor: .mainApp, viewBackupContext: app, userDefaults: UserDefaults(suiteName: suiteName)
        )
        defer { withExtendedLifetime(manager) {} }

        let widget = container.newBackgroundContext()
        widget.transactionAuthor = AppPersistentActor.rpgWidget.rawValue
        let noteId = note.objectID
        try await widget.perform {
            try widget.existingObject(with: noteId).setValue("widget", forKey: "title")
            try widget.save()
        }
        // The app's context still holds what it read: only the history merge refreshes it.
        #expect(note.value(forKey: "title") as? String == "app")

        #expect(await awaitCondition { note.value(forKey: "title") as? String == "widget" })
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        #expect(await awaitCondition { defaults.object(forKey: "PersistentHistoryTracker.lastToken.mainApp") is Date })
    }
}
#endif
