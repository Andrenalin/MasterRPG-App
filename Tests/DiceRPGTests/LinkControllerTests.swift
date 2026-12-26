// @copyright André Trettin

import CoreRPG
import Foundation
import RPGResourcesDebug
import Synchronization
import Testing

@testable import DiceRPG

@MainActor
struct LinkControllerTests {
    private static let diceId = "2201FBB7-0403-4A18-A361-CAD5A76A637D"

    @Test func toggleTextLink() async throws {
        let root = try await MockRoot.importTestData()
        
        let sut = root.linkController
        var result = sut.toggleTextLink(linkNumber: 0, itemId: UUID(), entryId: nil, command: nil, in: "", shareResult: nil, toggler: nil, editAction: nil)
        #expect(result.isEmpty)
        
        let firstItem = try root.itemController.itemOrEmpty(for: root.itemController.itemDataModel.items.required(0))
        let text = sut.generateLink(itemId: firstItem.id)
        // Roll and share are no link actions: the expanded link is the description alone.
        result = sut.toggleTextLink(linkNumber: 0, itemId: firstItem.id, entryId: nil, command: nil, in: text, shareResult: nil, toggler: nil, editAction: nil)
        #expect(result == "\(text)➡️ \(firstItem.description)⬅️")
        #expect(!result.contains("[Roll]"))

        result = sut.toggleTextLink(linkNumber: 0, itemId: firstItem.id, entryId: nil, command: nil, in: result, shareResult: nil, toggler: nil, editAction: nil)
        #expect(result == text)
    }
    
    @Test func shareAndRollAreNoLinkActions() async throws {
        let root = try await MockRoot.importTestData()
        
        let sut = root.linkController
        let shareResult: ShareValueResult = ShareValueResult.preview()
        
        let firstItem = try root.itemController.itemOrEmpty(for: root.itemController.itemDataModel.items.required(0))
        let text = sut.generateLink(itemId: firstItem.id)
        let result = sut.toggleTextLink(linkNumber: 0, itemId: firstItem.id, entryId: nil, command: nil, in: text, shareResult: shareResult, toggler: toggler(), editAction: editAction())
        #expect(!result.contains("[Share]"))
        #expect(!result.contains("[Roll]"))

        // A link of an older text that still carries them does nothing.
        let staleRoll = "\(text)➡️[Roll](RPG://DICE/400/\(Self.diceId)/roll)⬅️"
        let rolled = sut.toggleTextLink(linkNumber: LinkType.roll.linkNumberAddition, itemId: firstItem.id, entryId: nil, command: LinkType.roll.rawValue, in: staleRoll, shareResult: shareResult, toggler: nil, editAction: nil)
        #expect(rolled == staleRoll)
        let shared = sut.toggleTextLink(linkNumber: LinkType.share.linkNumberAddition, itemId: firstItem.id, entryId: nil, command: LinkType.share.rawValue, in: staleRoll, shareResult: shareResult, toggler: nil, editAction: nil)
        #expect(shared == staleRoll)
    }
    
    /// The link opens its inline row at once and closes it with the next tap: the toggler runs on
    /// every tap, and there is no Show action to tap.
    @Test func everyTapTogglesTheInlineRow() async throws {
        let root = try await MockRoot.importTestData()

        let sut = root.linkController
        let shareResult: ShareValueResult = ShareValueResult.preview()
        let calls = Mutex(0)
        let counting: (UUID, NetworkModules) async -> Void = { _, _ in calls.withLock { $0 += 1 } }

        let firstItem = try root.itemController.itemOrEmpty(for: root.itemController.itemDataModel.items.required(0))
        let text = sut.generateLink(itemId: firstItem.id)
        var result = sut.toggleTextLink(linkNumber: 0, itemId: firstItem.id, entryId: nil, command: nil, in: text, shareResult: shareResult, toggler: counting, editAction: nil)
        #expect(result == "\(text)➡️ \(firstItem.description)⬅️")
        #expect(!result.contains("[Show]"))
        #expect(await awaitCondition { calls.withLock { $0 } == 1 })

        result = sut.toggleTextLink(linkNumber: 0, itemId: firstItem.id, entryId: nil, command: nil, in: result, shareResult: shareResult, toggler: counting, editAction: nil)
        #expect(result == text)
        #expect(await awaitCondition { calls.withLock { $0 } == 2 })
    }

    @Test func toggleWithTogglerAndEditAction() async throws {
        let root = try await MockRoot.importTestData()
        
        let sut = root.linkController
        let shareResult: ShareValueResult = ShareValueResult.preview()
                
        let firstItem = try root.itemController.itemOrEmpty(for: root.itemController.itemDataModel.items.required(0))
        let text = sut.generateLink(itemId: firstItem.id)
        var result = sut.toggleTextLink(linkNumber: 0, itemId: firstItem.id, entryId: nil, command: nil, in: text, shareResult: shareResult, toggler: toggler(), editAction: editAction())
        // In the editor the link only offers Remove: opening is not tied to the tap there.
        let expectedText = "\(text)➡️ \(firstItem.description) [Remove](RPG://DICE/300/\(Self.diceId)/remove)⬅️"
        #expect(result == expectedText)

        result = sut.toggleTextLink(linkNumber: LinkType.remove.linkNumberAddition, itemId: firstItem.id, entryId: nil, command: LinkType.remove.rawValue, in: result, shareResult: shareResult, toggler: toggler(), editAction: editAction())
        #expect(result == "CoC")
    }

    @Test func handleDoubleLink() async throws {
        let root = try await MockRoot.importTestData()
        let sut = root.linkController

        let firstItem = try root.itemController.itemOrEmpty(for: root.itemController.itemDataModel.items.required(0))
        let diceLink = sut.generateLink(itemId: firstItem.id)

        let text = "**17**: \(diceLink)➡️[Roll](RPG://DICE/400/\(firstItem.id)/roll)➡️4 ∑4⬅️⬅️ KM"
        let result = sut.handleTextLink(url: URL(string: "RPG://DICE/0/\(firstItem.id)")!, in: text, shareResult: nil, toggler: nil, editAction: nil)
        let exp = "**17**: \(diceLink) KM"
        #expect(result == exp)
    }
    
    private func toggler() -> ((UUID, NetworkModules) async -> Void) {
        { _, _ in }
    }
    
    private func editAction() -> ((ItemRowModel) -> Bool) {
        { _ in true }
    }
}
