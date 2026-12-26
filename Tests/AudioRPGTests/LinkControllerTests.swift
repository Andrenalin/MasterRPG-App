// @copyright André Trettin

import CoreRPG
import Foundation
import RPGResourcesDebug
import Synchronization
import Testing

@testable import AudioRPG

@MainActor
struct LinkControllerTests {
    @Test func toggleTextLink() async throws {
        let root = try await MockRoot.importTestData()
        
        let sut = root.linkController
        var result = sut.toggleTextLink(linkNumber: 0, itemId: UUID(), entryId: nil, command: nil, in: "", shareResult: nil, toggler: nil, editAction: nil)
        #expect(result.isEmpty)
                
        let firstItem = try root.itemController.itemOrEmpty(for: root.itemController.itemDataModel.items.required(0))
        let text = sut.generateLink(itemId: firstItem.id)
        result = sut.toggleTextLink(linkNumber: 0, itemId: firstItem.id, entryId: nil, command: nil, in: text, shareResult: nil, toggler: nil, editAction: nil)
        // Play and share are no link actions: the expanded link is the description alone.
        let expectedText = "\(text)➡️ Rolling 2d20 sound for testing Audio⬅️"
        #expect(result == expectedText)
        #expect(!result.contains("[Play]"))

        result = sut.toggleTextLink(linkNumber: 0, itemId: firstItem.id, entryId: nil, command: nil, in: result, shareResult: nil, toggler: nil, editAction: nil)
        #expect(result == text)
    }

    @Test func playAndShareCommandsOfOlderLinksDoNothing() async throws {
        let root = try await MockRoot.importTestData()
        let sut = root.linkController
        let shareResult = ShareValueResult.preview()
        let firstItem = try root.itemController.itemOrEmpty(for: root.itemController.itemDataModel.items.required(0))
        let text = sut.generateLink(itemId: firstItem.id)
        let stale = "\(text)➡️[Play](RPG://AUDIOS/200/\(firstItem.id.uuidString)/play) description⬅️"

        let played = sut.toggleTextLink(linkNumber: LinkType.play.linkNumberAddition, itemId: firstItem.id, entryId: nil, command: LinkType.play.rawValue, in: stale, shareResult: shareResult, toggler: nil, editAction: nil)
        #expect(played == stale)
        let shared = sut.toggleTextLink(linkNumber: LinkType.share.linkNumberAddition, itemId: firstItem.id, entryId: nil, command: LinkType.share.rawValue, in: stale, shareResult: shareResult, toggler: nil, editAction: nil)
        #expect(shared == stale)
        #expect(root.audioController.model.playList.isEmpty)
    }

    /// The link opens its inline row at once and closes it with the next tap: the toggler runs on
    /// every tap, and there is no Show action to tap.
    @Test func everyTapTogglesTheInlineRow() async throws {
        let root = try await MockRoot.importTestData()
        let sut = root.linkController
        let calls = Mutex(0)
        let counting: (UUID, NetworkModules) async -> Void = { _, _ in calls.withLock { $0 += 1 } }
        let firstItem = try root.itemController.itemOrEmpty(for: root.itemController.itemDataModel.items.required(0))
        let link = sut.generateLink(itemId: firstItem.id)

        var result = sut.toggleTextLink(linkNumber: 0, itemId: firstItem.id, entryId: nil, command: nil, in: link, shareResult: nil, toggler: counting, editAction: nil)
        #expect(result == "\(link)➡️ \(firstItem.description)⬅️")
        #expect(!result.contains("[Show]"))
        #expect(await awaitCondition { calls.withLock { $0 } == 1 })

        result = sut.toggleTextLink(linkNumber: 0, itemId: firstItem.id, entryId: nil, command: nil, in: result, shareResult: nil, toggler: counting, editAction: nil)
        #expect(result == link)
        #expect(await awaitCondition { calls.withLock { $0 } == 2 })
    }

    @Test func toggleTextLinkAddsRemoveActionInTheEditor() async throws {
        let root = try await MockRoot.importTestData()
        let sut = root.linkController
        let shareResult = ShareValueResult.preview()
        let firstItem = try root.itemController.itemOrEmpty(for: root.itemController.itemDataModel.items.required(0))
        let link = sut.generateLink(itemId: firstItem.id)

        var text = sut.toggleTextLink(
            linkNumber: 0,
            itemId: firstItem.id,
            entryId: nil,
            command: nil,
            in: link,
            shareResult: shareResult,
            toggler: toggler(),
            editAction: editAction()
        )

        #expect(!text.contains("[Share]"))
        #expect(!text.contains("[Play]"))
        #expect(!text.contains("[Show]"))
        #expect(text.contains("[Remove]"))
        #expect(text.contains(firstItem.description))

        let showText = sut.toggleTextLink(
            linkNumber: LinkType.show.linkNumberAddition,
            itemId: firstItem.id,
            entryId: nil,
            command: LinkType.show.rawValue,
            in: text,
            shareResult: shareResult,
            toggler: toggler(),
            editAction: editAction()
        )
        #expect(showText == text)

        let shareText = sut.toggleTextLink(
            linkNumber: LinkType.share.linkNumberAddition,
            itemId: firstItem.id,
            entryId: nil,
            command: LinkType.share.rawValue,
            in: text,
            shareResult: shareResult,
            toggler: toggler(),
            editAction: editAction()
        )
        #expect(shareText == text)

        text = sut.toggleTextLink(
            linkNumber: LinkType.remove.linkNumberAddition,
            itemId: firstItem.id,
            entryId: nil,
            command: LinkType.remove.rawValue,
            in: text,
            shareResult: shareResult,
            toggler: toggler(),
            editAction: editAction()
        )
        #expect(text == firstItem.name)

        try await Task.sleep(for: .milliseconds(1))
    }

    private func toggler() -> ((UUID, NetworkModules) async -> Void) {
        { _, _ in }
    }

    private func editAction() -> ((ItemRowModel) -> Bool) {
        { _ in true }
    }
}
