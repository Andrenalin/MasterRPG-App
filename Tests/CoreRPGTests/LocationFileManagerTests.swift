// @copyright André Trettin

import Foundation
import Testing

@testable import CoreRPG

struct LocationFileManagerTests {
    @Test func folders() async throws {
        let sut = LocationFileManager(moduleFolder: "TestsFolders")
        #expect(sut.moduleFolder == "TestsFolders")
        #expect(nil != sut.rootLocal)
        #expect(sut.rootLocal == URL.documentsDirectory)

        // Always nil in Test target, because the test target is not configure to have iCloud
        #expect(nil == sut.rootAppCloud)
        #expect(nil == sut.rootICloud)
    }

    @Test func fileLocation() async throws {
        let sut = LocationFileManager(moduleFolder: "TestsFileLocation")
        let docUrl = URL.documentsDirectory
        let docFileUrl = URL.documentsDirectory.appending(path: "test.txt")
        let downloadUrl = URL.downloadsDirectory

        #expect(sut.fileLocation(for: docUrl) == CoreRPG.FileLocation.local)
        #expect(sut.fileLocation(for: docFileUrl) == CoreRPG.FileLocation.local)
        #expect(sut.fileLocation(for: downloadUrl) == CoreRPG.FileLocation.newCloud)
    }

    @Test func absoluteUrl() async throws {
        let sut = LocationFileManager(moduleFolder: "TestsAbsolutUrl")
        let docFileUrl = URL.documentsDirectory.appending(path: "test.txt")
        // A legacy app-cloud reference is found in the storage of the database in use.
        let legacy = try #require(URL(string: "photo/test.png"))
        #expect(sut.absoluteUrl(for: legacy, at: .appCloud)?.path() == sut.rootNewCloud.appending(path: "photo/test.png").path())
        // nil because iCloud is not active
        #expect(nil == sut.absoluteUrl(for: docFileUrl, at: .icloud))
        #expect(sut.absoluteUrl(for: docFileUrl, at: .local) == docFileUrl)
        #expect(sut.absoluteUrl(for: docFileUrl, at: .other) == docFileUrl)
    }

    @Test func newCloudUrlIncludesMappedModuleDirectory() throws {
        let sut = LocationFileManager(moduleFolder: "Photos")
        let relative = try #require(URL(string: "Example/Elven-Druid.jpg"))
        let absolute = try #require(
            sut.absoluteUrl(
                for: relative,
                at: .newCloud,
                module: NetworkModules.photo.token
            )
        )

        #expect(
            absolute.pathComponents.suffix(3)
                == ["photo", "Example", "Elven-Druid.jpg"]
        )
    }

    @Test func relativeUrlKeepsLocalPaths() async throws {
        let sut = LocationFileManager(moduleFolder: "TestsRelativeUrl")
        let docFileUrl = URL.documentsDirectory.appending(path: "test.txt")

        #expect(sut.relativeUrl(for: docFileUrl) == docFileUrl)
    }
}
