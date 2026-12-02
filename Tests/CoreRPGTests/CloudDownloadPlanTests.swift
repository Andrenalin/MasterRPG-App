// @copyright André Trettin

#if canImport(Testing)
import Foundation
import Testing
import UniformTypeIdentifiers

@testable import CoreRPG

struct CloudDownloadPlanTests {
    private func candidate(_ name: String, _ location: FileLocation, onDevice: Bool?) -> CloudDownloadCandidate {
        CloudDownloadCandidate(id: UUID(), name: name, location: location, detail: name, isOnDevice: onDevice)
    }

    @Test("iCloud files are listed when missing; URL files always, with whether they are cached")
    func splitsByLocation() {
        let plan = CloudDownloadPlan.make(from: [
            candidate("Cloud missing", .newCloud, onDevice: false),
            candidate("Cloud here", .newCloud, onDevice: true),
            candidate("Url missing", .url, onDevice: false),
            candidate("Url cached", .url, onDevice: true),
            candidate("Unknown", .newCloud, onDevice: nil),
            candidate("Picked", .other, onDevice: false)
        ])
        #expect(plan.cloudFiles.map(\.name) == ["Cloud missing"])
        #expect(plan.urlFiles.map(\.name) == ["Url cached", "Url missing"])
        #expect(plan.urlFiles.map(\.isOnDevice) == [true, false])
        #expect(plan.uncachedUrlFiles.map(\.name) == ["Url missing"])
    }

    @Test("Entries are sorted by name the way Finder does")
    func sortsByName() {
        let plan = CloudDownloadPlan.make(from: [
            candidate("Track 10", .newCloud, onDevice: false),
            candidate("Track 2", .newCloud, onDevice: false)
        ])
        #expect(plan.cloudFiles.map(\.name) == ["Track 2", "Track 10"])
    }

    @Test("Downloading a cached file and removing the cache of an uncached one do nothing; replacing always does")
    func effectiveActions() {
        let cached = CloudDownloadPlan.Entry(id: UUID(), name: "Cached", detail: "", isOnDevice: true)
        let uncached = CloudDownloadPlan.Entry(id: UUID(), name: "Uncached", detail: "", isOnDevice: false)
        #expect(!cached.isEffective(.download))
        #expect(cached.isEffective(.removeCache))
        #expect(cached.isEffective(.replace))
        #expect(uncached.isEffective(.download))
        #expect(!uncached.isEffective(.removeCache))
        #expect(uncached.isEffective(.replace))
    }

    @Test("A plan without missing files is empty")
    func emptyPlan() {
        #expect(CloudDownloadPlan.make(from: [candidate("Here", .newCloud, onDevice: true)]).isEmpty)
    }

    @Test("Deselected entries are removed from both sections")
    func restrictedPlan() throws {
        let plan = CloudDownloadPlan.make(from: [
            candidate("A", .newCloud, onDevice: false),
            candidate("B", .url, onDevice: false)
        ])
        let first = try #require(plan.cloudFiles.first)
        let restricted = plan.restricted(toDeselected: [first.id])
        #expect(restricted.cloudFiles.isEmpty)
        #expect(restricted.urlFiles.count == 1)
        #expect(plan.selectableIds.count == 2)
    }

    @Test("The copy of a remote file keeps the address's extension when the module takes that type")
    func extensionOfRemoteFile() throws {
        let types: [UTType] = [.audio]
        func ext(_ address: String) throws -> String {
            let fileUrl = FileUrl(fileId: UUID(), url: try #require(URL(string: address)), location: .url, module: "audios", relativeUrl: nil)
            return fileUrl.copyExtension(fileTypes: types, fallback: ".m4a")
        }
        #expect(try ext("https://example.com/a/song.mp3") == "mp3")
        #expect(try ext("https://example.com/download?id=7") == "m4a")
        #expect(try ext("https://example.com/page.html") == "m4a")
    }
}
#endif
