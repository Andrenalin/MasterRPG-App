// @copyright André Trettin

import CoreRPG
import Foundation
import RPGResourcesDebug
import Testing

@testable import AudioRPG

@MainActor
struct SheetControllerTests {
    /// A playlist of two tracks; the description of the first links to a third audio.
    private func makePlaylist(in root: AudioRootModel) throws -> (playlistId: UUID, trackId: UUID, linkedId: UUID, firstId: UUID, secondId: UUID) {
        let ids = (playlistId: UUID(), trackId: UUID(), linkedId: UUID(), firstId: UUID(), secondId: UUID())
        let rainId = UUID()
        func file(_ id: UUID) -> FileUrl {
            FileUrl(fileId: id, url: URL(filePath: "/tmp/\(id).m4a"), location: .local, module: "audio", relativeUrl: nil)
        }
        root.itemController.replace(model: AudioModel(id: ids.linkedId, name: "Thunder"), isInsert: true)
        let link = root.linkController.generateLink(itemId: ids.linkedId)
        root.itemController.replace(model: AudioModel(id: ids.trackId, name: "Battle", description: "Then \(link)", fileUrl: file(ids.trackId)), isInsert: true)
        root.itemController.replace(model: AudioModel(id: rainId, name: "Rain", fileUrl: file(rainId)), isInsert: true)
        let entries = [AudioEntryModel(id: ids.firstId, audioId: ids.trackId), AudioEntryModel(id: ids.secondId, audioId: rainId)]
        root.itemController.replace(model: AudioModel(id: ids.playlistId, name: "Evening", entries: entries), isInsert: true)
        try #require(root.itemController.itemSync(for: ids.playlistId)?.entries.count == 2)
        return ids
    }

    @Test func audioSheetBasic() async throws {
        let root = try await MockRoot.importTestData()

        let sut = SheetController(itemController: root.itemController)
        let itemId = root.itemController.itemDataModel.items.first
        try #require(itemId != nil)

        let rootManager = RootManager(anyRoot: root)

        let model = sut.sheet(root: rootManager, itemId: itemId!, destination: nil, level: 0, isShown: true, isEditor: false)

        #expect(model.isShown == true)
        #expect(model.level == 0)
        #expect(model.sheetType == SheetModelType.item)
        #expect(model.source.itemId == itemId)
        #expect(model.canAdd == false)
        // The name and the description show above the inline row, as a dice and a photo have them.
        #expect(model.showHeader == true)
    }

    @Test func audioSheetShowsDescriptionAndNoHeaderShareForAnAudioWithFile() async throws {
        let root = try await MockRoot.importTestData()

        let sut = SheetController(itemController: root.itemController)
        let itemId = try #require(root.itemController.itemDataModel.items.first {
            root.itemController.itemSync(for: $0)?.hasAudio == true
        })
        let item = root.itemController.itemOrEmpty(for: itemId)

        let model = sut.sheet(root: RootManager(anyRoot: root), itemId: itemId, destination: nil, level: 0, isShown: true, isEditor: false)

        #expect(model.name == item.name)
        #expect(model.description == item.description)
        #expect(model.inlineEntries.count == 1)
        // The inline row plays and shares; a second share in the header would only repeat it.
        #expect(model.isShareable == false)
    }

    @Test("An audio with a file has an inline player row; a playlist without one has none")
    func audioSheetWithAudioInline() async throws {
        let root = try await MockRoot.importTestData()
        let fixture = try makePlaylist(in: root)
        let sut = SheetController(itemController: root.itemController)

        let playlist = sut.sheet(root: RootManager(anyRoot: root), itemId: fixture.playlistId, destination: nil, level: 0, isShown: true, isEditor: false)
        let track = sut.sheet(root: RootManager(anyRoot: root), itemId: fixture.trackId, destination: nil, level: 0, isShown: true, isEditor: false)

        #expect(playlist.inlineEntries.isEmpty)
        let row = try #require(track.inlineEntries.first)
        #expect(track.inlineEntries.count == 1)
        #expect(row.sheetType == SheetModelType.audio)
        #expect(row.source.itemId == fixture.trackId)
    }

    @Test("A playlist has one row per track, in order, named after the tracks")
    func audioSheetEntries() async throws {
        let root = try await MockRoot.importTestData()
        let fixture = try makePlaylist(in: root)
        let sut = SheetController(itemController: root.itemController)

        let model = sut.sheet(root: RootManager(anyRoot: root), itemId: fixture.playlistId, destination: nil, level: 0, isShown: true, isEditor: false)

        #expect(model.entries.map(\.source.entryId) == [fixture.firstId, fixture.secondId])
        #expect(model.entries.map(\.name) == ["Battle", "Rain"])
        #expect(model.entries.allSatisfy { $0.sheetType == SheetModelType.audio && $0.level == 0 })
    }

    @Test("A track's description that links another audio gives one hidden sheet a level down")
    func audioSheetWithLinks() async throws {
        let root = try await MockRoot.importTestData()
        let fixture = try makePlaylist(in: root)
        let sut = SheetController(itemController: root.itemController)

        let entries = sut.sheetEntries(root: RootManager(anyRoot: root), itemId: fixture.playlistId, level: 0, moduleDepth: 0, isEditor: false)

        try #require(entries.count == 2)
        #expect(entries[0].entries.count == 1)
        let link = try #require(entries[0].entries.first)
        #expect(link.source.itemId == fixture.linkedId)
        #expect(link.isShown == false) // Links default to hidden
        #expect(link.level == 1)
        #expect(link.isFolded)
        #expect(entries[1].entries.isEmpty)
    }

    @Test func audioSheetIsShownPropagation() async throws {
        let root = try await MockRoot.importTestData()

        let sut = SheetController(itemController: root.itemController)
        let itemId = root.itemController.itemDataModel.items.first
        try #require(itemId != nil)

        let rootManager = RootManager(anyRoot: root)

        let modelShown = sut.sheet(root: rootManager, itemId: itemId!, destination: nil, level: 0, isShown: true, isEditor: false)
        #expect(modelShown.isShown == true)

        let modelHidden = sut.sheet(root: rootManager, itemId: itemId!, destination: nil, level: 0, isShown: false, isEditor: false)
        #expect(modelHidden.isShown == false)
    }

    @Test func audioSheetLevelLimit() async throws {
        let root = try await MockRoot.importTestData()

        let sut = SheetController(itemController: root.itemController)
        let itemId = root.itemController.itemDataModel.items.first
        try #require(itemId != nil)

        let rootManager = RootManager(anyRoot: root)

        // Test isFolded at moduleDepth >= 1
        let modelFolded = sut.sheet(root: rootManager, itemId: itemId!, destination: nil, level: 0, isShown: true, moduleDepth: 1, isEditor: false)
        #expect(modelFolded.isFolded == true)
        #expect(modelFolded.entries.isEmpty)

        let modelNotFolded = sut.sheet(root: rootManager, itemId: itemId!, destination: nil, level: 0, isShown: true, moduleDepth: 0, isEditor: false)
        #expect(modelNotFolded.isFolded == false)

        // Test isFolded in editor mode at level > 0
        let modelFoldedEditor = sut.sheet(root: rootManager, itemId: itemId!, destination: nil, level: 1, isShown: true, moduleDepth: 0, isEditor: true)
        #expect(modelFoldedEditor.isFolded == true)
        #expect(modelFoldedEditor.entries.isEmpty)
    }

    @Test func audioSheetDestination() async throws {
        let root = try await MockRoot.importTestData()

        let sut = SheetController(itemController: root.itemController)
        let itemId = root.itemController.itemDataModel.items.first
        try #require(itemId != nil)

        let rootManager = RootManager(anyRoot: root)

        let destination = ItemRowModel(itemId: Foundation.UUID(), typeId: NetworkModules.map)
        let model = sut.sheet(root: rootManager, itemId: itemId!, destination: destination, level: 1, isShown: false, isEditor: false)

        #expect(model.destination.itemId == destination.itemId)
    }

    @Test func audioUpdateRefreshesInlineTrackEntriesAndRemovesDeletedEntries() async throws {
        let root = try await MockRoot.importTestData()
        let rootManager = RootManager(anyRoot: root)
        let sut = SheetController(itemController: root.itemController)
        let itemId = UUID()
        let keptTrackId = UUID()
        let removedTrackId = UUID()
        let newTrackId = UUID()
        let originalFileUrl = FileUrl(fileId: itemId, url: URL(filePath: "/tmp/original.m4a"), location: .local, module: "audio", relativeUrl: nil)
        let updatedFileUrl = FileUrl(fileId: itemId, url: URL(filePath: "/tmp/updated.m4a"), location: .local, module: "audio", relativeUrl: nil)
        let keptEntry = AudioEntryModel(id: UUID(), audioId: keptTrackId)
        let removedEntry = AudioEntryModel(id: UUID(), audioId: removedTrackId)

        root.itemController.replace(
            model: AudioModel(
                id: keptTrackId,
                name: "Old Track",
                description: "Old track description",
                fileUrl: originalFileUrl
            ),
            isInsert: true
        )
        root.itemController.replace(
            model: AudioModel(
                id: removedTrackId,
                name: "Removed Track",
                description: "Removed track description",
                fileUrl: originalFileUrl
            ),
            isInsert: true
        )
        root.itemController.replace(
            model: AudioModel(
                id: itemId,
                name: "Old Playlist",
                description: "Old playlist description",
                fileUrl: originalFileUrl,
                entries: [keptEntry, removedEntry]
            ),
            isInsert: true
        )

        let sheetModel = sut.sheet(root: rootManager, itemId: itemId, destination: nil, level: 0, isShown: true, isEditor: false)

        let newEntry = AudioEntryModel(id: UUID(), audioId: newTrackId)
        root.itemController.itemOrEmpty(for: keptTrackId).name = "Updated Track"
        root.itemController.itemOrEmpty(for: keptTrackId).description = "Updated track description"
        root.itemController.replace(
            model: AudioModel(
                id: newTrackId,
                name: "New Track",
                description: "New track description",
                fileUrl: updatedFileUrl
            ),
            isInsert: true
        )
        let item = root.itemController.itemOrEmpty(for: itemId)
        item.name = "Updated Playlist"
        item.description = "Updated playlist description"
        item.fileUrl = updatedFileUrl
        item.entries = [keptEntry, newEntry]

        sut.update(root: rootManager, sheetModel: sheetModel, isEditor: false)

        #expect(sheetModel.name == "Updated Playlist")
        #expect(sheetModel.inlineEntries.first?.name == "Updated Playlist")
        #expect(sheetModel.inlineEntries.first?.description == "Updated playlist description")
        #expect(sheetModel.entries.map(\.source.entryId).contains(keptEntry.id))
        #expect(!sheetModel.entries.map(\.source.entryId).contains(removedEntry.id))
        #expect(sheetModel.entries.map(\.source.entryId).contains(newEntry.id))
        #expect(sheetModel.entries.first { $0.source.entryId == keptEntry.id }?.name == "Updated Track")
        #expect(sheetModel.entries.first { $0.source.entryId == keptEntry.id }?.description == "Updated track description")
    }

    @Test func audioUpdateLeavesFoldedEntriesCollapsed() async throws {
        let root = try await MockRoot.importTestData()
        let rootManager = RootManager(anyRoot: root)
        let sut = SheetController(itemController: root.itemController)
        let itemId = UUID()
        let trackId = UUID()

        root.itemController.replace(
            model: AudioModel(
                id: trackId,
                name: "Folded Track",
                description: "Folded track description",
                fileUrl: FileUrl(fileId: trackId, url: URL(filePath: "/tmp/track.m4a"), location: .local, module: "audio", relativeUrl: nil)
            ),
            isInsert: true
        )
        root.itemController.replace(
            model: AudioModel(
                id: itemId,
                name: "Folded Playlist",
                description: "Folded playlist description",
                entries: [AudioEntryModel(id: UUID(), audioId: trackId)]
            ),
            isInsert: true
        )

        let sheetModel = sut.sheet(root: rootManager, itemId: itemId, destination: nil, level: 0, isShown: true, moduleDepth: 1, isEditor: false)
        root.itemController.itemOrEmpty(for: itemId).name = "Folded Updated"

        sut.update(root: rootManager, sheetModel: sheetModel, isEditor: false)

        #expect(sheetModel.name == "Folded Updated")
        #expect(sheetModel.isFolded)
        #expect(sheetModel.entries.isEmpty)
    }
}
