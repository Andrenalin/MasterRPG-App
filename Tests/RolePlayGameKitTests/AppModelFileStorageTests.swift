// @copyright André Trettin

import CoreData
import Foundation
import PdfRPG
import Testing

@testable import CoreRPG
@testable import RolePlayGameKit

/// Reset Data and the file migration, on an App Group and iCloud Drive of the test's own.
///
/// Everything is arranged before the first suspension: `AppModel.preview` also starts preparing
/// the file storage in a task, which must see the same state as the call of the test.
@MainActor
@Suite("AppModel file storage")
struct AppModelFileStorageTests {
    private struct Containers {
        let folder = URL.temporaryDirectory.appending(path: "AppModelStorage-\(UUID().uuidString)", directoryHint: .isDirectory)
        let defaultsSuite = "AppModelStorage-\(UUID().uuidString)"
        var appGroupFile: URL { folder.appending(path: "AppGroup/Documents/photo/local.png") }
        var iCloudFile: URL { folder.appending(path: "iCloud/Documents/pdf/Da/Rules.pdf") }
        var otherICloudFile: URL { folder.appending(path: "iCloud/Documents/pdf/Da/Unused.pdf") }
        var copiedFile: URL { folder.appending(path: "AppGroup/Documents/pdf/Da/Rules.pdf") }
        var otherCopiedFile: URL { folder.appending(path: "AppGroup/Documents/pdf/Da/Unused.pdf") }

        init() throws {
            for file in [appGroupFile, iCloudFile, otherICloudFile] {
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data("file".utf8).write(to: file)
            }
        }

        func store() -> AppGroupFileStore {
            let roots = FileStorageRoots(appGroup: folder.appending(path: "AppGroup"), iCloud: folder.appending(path: "iCloud"))
            return AppGroupFileStore(roots: { roots }, defaultsSuite: defaultsSuite)
        }

        func exists(_ url: URL) -> Bool {
            FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
        }

        func remove() {
            try? FileManager.default.removeItem(at: folder)
            UserDefaults().removePersistentDomain(forName: defaultsSuite)
        }
    }

    /// A library with one PDF, whose file is `Da/Rules.pdf`.
    private func appModelWithPdf() throws -> AppModel {
        let appModel = AppModel.preview
        let context = try #require(appModel.databaseModel.context)
        let pdf = NSEntityDescription.insertNewObject(forEntityName: "RPGPdf", into: context)
        let fileUrl = FileUrl(
            fileId: UUID(),
            url: try #require(URL(string: "/Da/Rules.pdf")),
            location: .newCloud,
            module: NetworkModules.pdf.token,
            relativeUrl: nil
        )
        pdf.setValue(fileUrl.rawValue, forKey: "fileUrl")
        try context.save()
        return appModel
    }

    private func reset(_ appModel: AppModel) async -> DataResetOutcome {
        var outcome = DataResetOutcome.busy
        // The data-mutation token is process-wide and other suites take it in parallel.
        _ = await awaitCondition(pollInterval: .milliseconds(20)) {
            outcome = await appModel.resetData()
            return outcome != .busy
        }
        return outcome
    }

    @Test("A preview or test model never touches the files of the device")
    func inMemoryModelHasNoFileStore() {
        #expect(AppModel.preview.appGroupFiles == nil)
    }

    @Test("Every database entity with a file is part of the migration")
    func migrationKnowsEveryFileEntity() throws {
        let model = try #require(AppModel.preview.databaseModel.context?.persistentStoreCoordinator?.managedObjectModel)
        let entities = model.entities.filter { $0.attributesByName["fileUrl"] != nil }.compactMap(\.name)

        #expect(Set(entities) == Set(ReferencedFiles.modules.keys))
    }

    @Test("The local database gets the files it references from iCloud Drive, and no other")
    func localDatabaseCopiesReferencedFiles() async throws {
        let containers = try Containers()
        defer { containers.remove() }
        let appModel = try appModelWithPdf()
        appModel.appGroupFiles = containers.store()

        await appModel.prepareFileStorage()

        #expect(containers.exists(containers.copiedFile))
        #expect(!containers.exists(containers.otherCopiedFile))
        #expect(containers.exists(containers.iCloudFile))
    }

    @Test("A first launch migrates too: the local database can hold items of an earlier version")
    func firstLaunchMigrates() async throws {
        let containers = try Containers()
        defer { containers.remove() }
        let appModel = try appModelWithPdf()
        appModel.settingsModel.firstLaunch = true
        appModel.appGroupFiles = containers.store()

        await appModel.prepareFileStorage()

        #expect(containers.exists(containers.copiedFile))
    }

    @Test("The iCloud database copies nothing into the App Group")
    func iCloudDatabaseCopiesNothing() async throws {
        let containers = try Containers()
        defer { containers.remove() }
        let appModel = try appModelWithPdf()
        appModel.databaseModel.hasCloudKit = true
        appModel.appGroupFiles = containers.store()

        await appModel.prepareFileStorage()

        #expect(!containers.exists(containers.copiedFile))
        #expect(containers.exists(containers.appGroupFile))
    }

    @Test("Reset with the local database deletes its files, never those in iCloud Drive")
    func resetCleansAppGroup() async throws {
        let containers = try Containers()
        defer { containers.remove() }
        let appModel = try appModelWithPdf()
        appModel.appGroupFiles = containers.store()

        let outcome = await reset(appModel)

        #expect(outcome == .completed)
        #expect(!containers.exists(containers.appGroupFile))
        #expect(!containers.exists(containers.copiedFile))
        #expect(containers.exists(containers.iCloudFile))
    }

    @Test("Reset keeps the files when the database rows cannot be deleted")
    func failedResetKeepsFiles() async throws {
        let containers = try Containers()
        defer { containers.remove() }
        let appModel = try appModelWithPdf()
        appModel.appGroupFiles = containers.store()
        appModel.pdfRoot.itemControllable.itemDataModel.dataController = UndeletablePersistence()

        let outcome = await reset(appModel)

        #expect(outcome == .failed)
        #expect(containers.exists(containers.appGroupFile))
    }

    @Test("Reset with the iCloud database deletes no file")
    func resetInICloudKeepsFiles() async throws {
        let containers = try Containers()
        defer { containers.remove() }
        let appModel = AppModel.preview
        appModel.databaseModel.hasCloudKit = true
        appModel.appGroupFiles = containers.store()

        let outcome = await reset(appModel)

        #expect(outcome == .completed)
        #expect(containers.exists(containers.appGroupFile))
        #expect(containers.exists(containers.iCloudFile))
    }
}

/// A database whose rows cannot be deleted.
private struct UndeletablePersistence: DataPersistenceControllable {
    private struct Failure: Error {}

    func fetch(id: UUID) async throws -> ModelType? { nil }
    func fetchAll() async throws -> [any ModelType] { [] }
    func fetchIds() async throws -> [UUID] { [] }
    func delete(id: UUID) async throws { throw Failure() }
    func batchDelete(ids: [UUID]) async throws { throw Failure() }
    @MainActor func replaceSync(id: UUID, with viewModel: any ModelType) throws {}
    func replace(id: UUID, with viewModel: any ModelType) async throws {}
    func save() async throws {}
    func flushPendingOperations() async throws {}
    func removePendingOperations(for id: UUID) async {}
}
