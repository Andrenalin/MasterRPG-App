// @copyright André Trettin

import Foundation
import Synchronization
import Testing

@testable import CoreRPG

@Suite("File storage follows the database")
struct FileStorageTests {
    @Test("The database setting decides the storage")
    func modeFollowsSetting() {
        #expect(FileStorageMode(useCloudKit: false) == .appGroup)
        #expect(FileStorageMode(useCloudKit: true) == .iCloud)
    }

    @Test("The local database stores in the App Group although iCloud Drive is there")
    func localDatabaseUsesAppGroup() throws {
        let fixture = try StorageFixture()
        defer { fixture.remove() }

        #expect(fixture.roots.rootUrl(for: .appGroup) == fixture.appGroup)
    }

    @Test("The iCloud database stores in the iCloud Drive folder of the app")
    func iCloudDatabaseUsesICloudDrive() throws {
        let fixture = try StorageFixture()
        defer { fixture.remove() }

        #expect(fixture.roots.rootUrl(for: .iCloud) == fixture.iCloud)
    }

    @Test("Without iCloud Drive or an App Group the next best folder is used")
    func fallbacks() throws {
        let fixture = try StorageFixture()
        defer { fixture.remove() }

        let withoutICloud = FileStorageRoots(appGroup: fixture.appGroup, iCloud: nil)
        #expect(withoutICloud.rootUrl(for: .iCloud) == fixture.appGroup)
        let without = FileStorageRoots(appGroup: nil, iCloud: nil)
        #expect(without.rootUrl(for: .iCloud) == URL.documentsDirectory)
        #expect(without.rootUrl(for: .appGroup) == URL.documentsDirectory)
    }

    @Test("A file of the other database's storage is recognised")
    func otherStorage() throws {
        let fixture = try StorageFixture()
        defer { fixture.remove() }
        let local = try fixture.write("local", to: "Documents/photo/a.png", in: fixture.appGroup)
        let cloud = try fixture.write("cloud", to: "Documents/photo/a.png", in: fixture.iCloud)
        let picked = try fixture.write("picked", to: "Elsewhere/a.png", in: fixture.folder)
        let roots = fixture.roots

        #expect(roots.belongsToOtherStorage(cloud, mode: .appGroup))
        #expect(!roots.belongsToOtherStorage(local, mode: .appGroup))
        #expect(!roots.belongsToOtherStorage(picked, mode: .appGroup))
        #expect(roots.belongsToOtherStorage(local, mode: .iCloud))
        #expect(!roots.belongsToOtherStorage(cloud, mode: .iCloud))
        #expect(!roots.belongsToOtherStorage(picked, mode: .iCloud))
        let withoutICloud = FileStorageRoots(appGroup: fixture.appGroup, iCloud: nil)
        #expect(!withoutICloud.belongsToOtherStorage(local, mode: .iCloud))
    }
}

@Suite("App Group files")
struct AppGroupFileStoreTests {
    /// What the database references, and how often it was asked.
    private final class Database: Sendable {
        private let state: Mutex<(paths: [String]?, reads: Int)>

        init(_ paths: [String]?) {
            state = Mutex((paths, 0))
        }

        var paths: [String]? {
            get { state.withLock { $0.paths } }
            set { state.withLock { $0.paths = newValue } }
        }

        var reads: Int { state.withLock { $0.reads } }

        func read() -> [String]? {
            state.withLock { state in
                state.reads += 1
                return state.paths
            }
        }
    }

    private func migrate(_ store: AppGroupFileStore, _ database: Database) async {
        await store.migrate { database.read() }
    }

    private func pending(_ folder: String, _ fixture: StorageFixture) -> Set<String> {
        AppGroupFileStore.pendingFileNames(in: folder, defaultsSuite: fixture.defaultsSuite)
    }

    @Test("Only the files the database references are copied, and iCloud Drive stays as it is")
    func copiesReferencedFilesOnly() async throws {
        let fixture = try StorageFixture()
        defer { fixture.remove() }
        try fixture.write("referenced", to: "Documents/pdf/Da/Rules.pdf", in: fixture.iCloud)
        try fixture.write("not referenced", to: "Documents/pdf/Da/Rules-1.pdf", in: fixture.iCloud)
        try fixture.write("not referenced", to: "Documents/photo/a.png", in: fixture.iCloud)
        let before = fixture.files(in: fixture.iCloud)

        await migrate(fixture.store(), Database(["pdf/Da/Rules.pdf"]))

        #expect(fixture.files(in: fixture.appGroup) == ["Documents/pdf/Da/Rules.pdf": "referenced"])
        #expect(fixture.files(in: fixture.iCloud) == before)
    }

    @Test("Folder and file names are the ones in iCloud Drive, not converted", arguments: [
        "photo/Map of the North.png",
        "photo/Überfall/Höhle 100%.jpg",
        "pdf/Rules #2/What? Who!.pdf",
        "audio/Theme%20Song.mp3",
        "space/Dungeon/Level 1/Room.usdz",
        "Photos/Legacy.PNG"
    ])
    func keepsNames(path: String) async throws {
        let fixture = try StorageFixture()
        defer { fixture.remove() }
        try fixture.write("file", to: "Documents/\(path)", in: fixture.iCloud)

        await migrate(fixture.store(), Database([path]))

        #expect(fixture.files(in: fixture.appGroup) == ["Documents/\(path)": "file"])
    }

    @Test("A file that is already in the App Group is not replaced")
    func keepsLocalFiles() async throws {
        let fixture = try StorageFixture()
        defer { fixture.remove() }
        try fixture.write("cloud version", to: "Documents/photo/a.png", in: fixture.iCloud)
        try fixture.write("local version", to: "Documents/photo/a.png", in: fixture.appGroup)

        await migrate(fixture.store(), Database(["photo/a.png"]))

        #expect(fixture.text(of: "Documents/photo/a.png", in: fixture.appGroup) == "local version")
    }

    @Test("The migration runs once: the database is not read again, and nothing comes back")
    func runsOnce() async throws {
        let fixture = try StorageFixture()
        defer { fixture.remove() }
        try fixture.write("first", to: "Documents/photo/a.png", in: fixture.iCloud)
        try fixture.write("second", to: "Documents/photo/b.png", in: fixture.iCloud)
        let database = Database(["photo/a.png"])
        await migrate(fixture.store(), database)
        try FileManager.default.removeItem(at: fixture.appGroup.appending(path: "Documents/photo/a.png"))
        database.paths = ["photo/a.png", "photo/b.png"]

        // A new store, as after the next launch.
        await migrate(fixture.store(), database)

        #expect(database.reads == 1)
        #expect(fixture.files(in: fixture.appGroup).isEmpty)
    }

    @Test("A file that cannot be copied yet stays listed until it arrives")
    func retriesFailedCopy() async throws {
        let fixture = try StorageFixture()
        defer { fixture.remove() }
        try fixture.write("photo", to: "Documents/photo/a.png", in: fixture.iCloud)
        let database = Database(["audio/song.mp3", "photo/a.png"])

        await migrate(fixture.store(), database)

        #expect(fixture.files(in: fixture.appGroup) == ["Documents/photo/a.png": "photo"])
        #expect(pending("audio", fixture) == ["song.mp3"])

        try fixture.write("song", to: "Documents/audio/song.mp3", in: fixture.iCloud)
        await migrate(fixture.store(), database)

        #expect(fixture.text(of: "Documents/audio/song.mp3", in: fixture.appGroup) == "song")
        #expect(pending("audio", fixture).isEmpty)
        #expect(database.reads == 1)
    }

    @Test("A folder that cannot be made keeps its files listed")
    func blockedFolderStaysPending() async throws {
        let fixture = try StorageFixture()
        defer { fixture.remove() }
        try fixture.write("photo", to: "Documents/photo/a.png", in: fixture.iCloud)
        try fixture.write("in the way", to: "Documents/photo", in: fixture.appGroup)

        await migrate(fixture.store(), Database(["photo/a.png"]))

        #expect(pending("photo", fixture) == ["a.png"])
    }

    @Test("A database that cannot be read is read again at the next launch")
    func unreadableDatabase() async throws {
        let fixture = try StorageFixture()
        defer { fixture.remove() }
        try fixture.write("photo", to: "Documents/photo/a.png", in: fixture.iCloud)
        let database = Database(nil)

        await migrate(fixture.store(), database)
        database.paths = ["photo/a.png"]
        await migrate(fixture.store(), database)

        #expect(fixture.text(of: "Documents/photo/a.png", in: fixture.appGroup) == "photo")
    }

    @Test("Without iCloud Drive nothing is recorded, so a later launch migrates")
    func waitsForICloudDrive() async throws {
        let fixture = try StorageFixture()
        defer { fixture.remove() }
        try fixture.write("photo", to: "Documents/photo/a.png", in: fixture.iCloud)
        let database = Database(["photo/a.png"])
        let appGroup = fixture.appGroup
        let offline = AppGroupFileStore(
            roots: { FileStorageRoots(appGroup: appGroup, iCloud: nil) },
            defaultsSuite: fixture.defaultsSuite
        )

        await migrate(offline, database)
        await migrate(fixture.store(), database)

        #expect(fixture.text(of: "Documents/photo/a.png", in: fixture.appGroup) == "photo")
    }

    @Test("Removing all files cleans the App Group only, and ends the migration")
    func removeAllFiles() async throws {
        let fixture = try StorageFixture()
        defer { fixture.remove() }
        try fixture.write("cloud", to: "Documents/photo/a.png", in: fixture.iCloud)
        try fixture.write("local", to: "Documents/photo/sub/b.png", in: fixture.appGroup)
        try fixture.write("database", to: "Stores/Local/local.sqlite", in: fixture.appGroup)
        try fixture.write("bookmarks", to: "photoBookmarks.json", in: fixture.appGroup)
        let before = fixture.files(in: fixture.iCloud)
        let store = fixture.store()

        await store.removeAllFiles()
        await migrate(store, Database(["photo/a.png"]))

        #expect(fixture.files(in: fixture.appGroup) == [
            "Stores/Local/local.sqlite": "database",
            "photoBookmarks.json": "bookmarks"
        ])
        #expect(fixture.files(in: fixture.iCloud) == before)
    }
}

@Suite("Referenced files")
struct ReferencedFilesTests {
    private func fileUrl(_ path: String, _ location: FileLocation) throws -> FileUrl {
        let url = try #require(URL(string: path))
        return FileUrl(fileId: UUID(), url: url, location: location, module: NetworkModules.pdf.token, relativeUrl: nil)
    }

    @Test("A file of the app is found below Documents, in its module folder")
    func appFiles() throws {
        let stored = try fileUrl("/Da/Dungeonslayers%204%20English.pdf", .newCloud)
        let legacy = try fileUrl("/Photos/Legacy.png", .appCloud)

        #expect(ReferencedFiles.path(of: stored, module: NetworkModules.pdf.token) == "pdf/Da/Dungeonslayers 4 English.pdf")
        #expect(ReferencedFiles.path(of: legacy, module: NetworkModules.photo.token) == "Photos/Legacy.png")
    }

    @Test("A web address or a file of the user's is not migrated", arguments: [
        FileLocation.url, .icloud, .local, .other
    ])
    func otherFiles(location: FileLocation) throws {
        let stored = try fileUrl("https://example.com/a.pdf", location)

        #expect(ReferencedFiles.path(of: stored, module: NetworkModules.pdf.token) == nil)
    }
}

@Suite("Bookmarks per storage")
struct StorageBookmarkTests {
    private final class ModeBox: Sendable {
        private let value = Mutex(FileStorageMode.appGroup)
        var mode: FileStorageMode {
            get { value.withLock { $0 } }
            set { value.withLock { $0 = newValue } }
        }
    }

    private func controller(_ name: String, box: ModeBox, fixture: StorageFixture) -> FileBookmarkController {
        let roots = fixture.roots
        return FileBookmarkController(name: name, priority: .userInitiated, mode: { box.mode }, roots: { roots })
    }

    private func removeStores(_ name: String) {
        let folder = FileManager.groupURL ?? URL.documentsDirectory
        for store in [name, FileBookmarkController.iCloudName(of: name)] {
            try? FileManager.default.removeItem(at: folder.appending(path: "\(store).json"))
        }
    }

    @Test("The App Group and iCloud each have their own bookmarks")
    func separateStores() async throws {
        let fixture = try StorageFixture()
        let name = "StorageBookmarkTest-\(UUID().uuidString)"
        defer {
            fixture.remove()
            removeStores(name)
        }
        let box = ModeBox()
        let sut = controller(name, box: box, fixture: fixture)
        let localId = UUID()
        let cloudId = UUID()

        try await sut.saveBookmark(fileId: localId, fileUrl: fixture.write("a", to: "Picked/a.png", in: fixture.folder))
        box.mode = .iCloud
        // The iCloud store is seeded with what was there when it is first read.
        #expect(await sut.loadBookmark(fileId: localId) != nil)
        try await sut.saveBookmark(fileId: cloudId, fileUrl: fixture.write("b", to: "Picked/b.png", in: fixture.folder))
        box.mode = .appGroup

        #expect(await sut.loadBookmark(fileId: cloudId) == nil)
        #expect(await sut.loadBookmark(fileId: localId) != nil)
    }

    @Test("Bookmarks of the one earlier store are taken over by the iCloud store, once")
    func iCloudStoreIsSeeded() async throws {
        let fixture = try StorageFixture()
        let name = "StorageBookmarkTest-\(UUID().uuidString)"
        defer {
            fixture.remove()
            removeStores(name)
        }
        let box = ModeBox()
        let fileId = UUID()
        let picked = try fixture.write("a", to: "Picked/a.png", in: fixture.folder)
        try await controller(name, box: box, fixture: fixture).saveBookmark(fileId: fileId, fileUrl: picked)

        box.mode = .iCloud
        #expect(await controller(name, box: box, fixture: fixture).loadBookmark(fileId: fileId) != nil)
        // Removed from the iCloud store only, and not seeded a second time.
        await controller(name, box: box, fixture: fixture).fileBookmarkModel.removeBookmark(fileId: fileId)

        #expect(await controller(name, box: box, fixture: fixture).loadBookmark(fileId: fileId) == nil)
        box.mode = .appGroup
        #expect(await controller(name, box: box, fixture: fixture).loadBookmark(fileId: fileId) != nil)
    }

    @Test("A bookmark into the other storage is ignored")
    func otherStorageBookmarkIsIgnored() async throws {
        let fixture = try StorageFixture()
        let name = "StorageBookmarkTest-\(UUID().uuidString)"
        defer {
            fixture.remove()
            removeStores(name)
        }
        let box = ModeBox()
        let sut = controller(name, box: box, fixture: fixture)
        let cloudFileId = UUID()
        let localFileId = UUID()
        let cloudFile = try fixture.write("cloud", to: "Documents/photo/a.png", in: fixture.iCloud)
        let localFile = try fixture.write("local", to: "Documents/photo/a.png", in: fixture.appGroup)

        try await sut.saveBookmark(fileId: cloudFileId, fileUrl: cloudFile)
        #expect(await sut.loadBookmark(fileId: cloudFileId) == nil)
        box.mode = .iCloud
        try await sut.saveBookmark(fileId: localFileId, fileUrl: localFile)

        #expect(await sut.loadBookmark(fileId: localFileId) == nil)
    }
}
