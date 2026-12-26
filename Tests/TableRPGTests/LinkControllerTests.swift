// @copyright André Trettin

import CoreRPG
import Foundation
import RPGResourcesDebug
import Testing

@testable import TableRPG

@MainActor
struct LinkControllerTests {
    @MainActor
    private final class GenerationActionSpy {
        var itemId: UUID?
    }

    @Test func toggleTextLink() async throws {
        let root = try await MockRoot.importTestData()
        
        let sut = root.linkController
        var result = sut.toggleTextLink(linkNumber: 0, itemId: UUID(), entryId: nil, command: nil, in: "", shareResult: nil, toggler: nil, editAction: nil)
        #expect(result.isEmpty)
        
        let firstItem = try root.itemController.itemOrEmpty(for: root.itemController.itemDataModel.items.required(0))
        let text = sut.generateLink(itemId: firstItem.id)
        result = sut.toggleTextLink(linkNumber: 0, itemId: firstItem.id, entryId: nil, command: nil, in: text, shareResult: nil, toggler: nil, editAction: nil)
        var expectedText = "\(text)➡️ W20 -- 20 Entries⬅️"
        #expect(result == expectedText)
        
        result = sut.toggleTextLink(linkNumber: 0, itemId: firstItem.id, entryId: nil, command: nil, in: result, shareResult: nil, toggler: nil, editAction: nil)
        expectedText = "\(text)➡️ W20 -- 20 Entries⬅️"
        #expect(result == text)
    }

    @Test func toggleWithShare() async throws {
        let root = try await MockRoot.importTestData()
        
        let sut = root.linkController
        let shareResult: ShareValueResult = ShareValueResult.preview()
        
        let firstItem = try root.itemController.itemOrEmpty(for: root.itemController.itemDataModel.items.required(0))
        let text = sut.generateLink(itemId: firstItem.id)
        var result = sut.toggleTextLink(linkNumber: 0, itemId: firstItem.id, entryId: nil, command: nil, in: text, shareResult: shareResult, toggler: nil, editAction: nil)
        var expectedText = "\(text)➡️[Share](RPG://TABLES/500/6E013A18-1A45-415C-95B1-A7BB07ABDDBE/share) W20 -- 20 Entries⬅️"
        #expect(result == expectedText)
                
        result = sut.toggleTextLink(linkNumber: LinkType.share.linkNumberAddition, itemId: firstItem.id, entryId: nil, command: LinkType.share.rawValue, in: result, shareResult: shareResult, toggler: nil, editAction: nil)
        expectedText = "\(text)➡️[Share](RPG://TABLES/500/6E013A18-1A45-415C-95B1-A7BB07ABDDBE/share) W20 -- 20 Entries⬅️"
        #expect(result.starts(with: expectedText))
    }

    @Test("A table link offers no Generate, and an older Generate link does nothing")
    func toggleWithGenerate() async throws {
        // Given
        let root = try await MockRoot.importTestData()
        let spy = GenerationActionSpy()
        let firstItem = try root.itemController.itemOrEmpty(
            for: root.itemController.itemDataModel.items.required(0)
        )
        let text = root.linkController.generateLink(itemId: firstItem.id)
        let shareResult = ShareValueResult(
            networkActions: NetworkActions(
                shareId: { _ in },
                send: { _ in },
                game: { _, _, _ in }
            ),
            resultCategory: ResultCategory(id: firstItem.id, module: .table),
            showGame: true,
            gameModus: .master,
            generationAction: ItemGenerationAction { itemId in
                spy.itemId = itemId
            }
        )

        // When
        let expanded = root.linkController.toggleTextLink(
            linkNumber: 0,
            itemId: firstItem.id,
            entryId: nil,
            command: nil,
            in: text,
            shareResult: shareResult,
            toggler: nil,
            editAction: nil
        )
        let afterStaleCommand = root.linkController.toggleTextLink(
            linkNumber: LinkType.generate.linkNumberAddition,
            itemId: firstItem.id,
            entryId: nil,
            command: LinkType.generate.rawValue,
            in: expanded,
            shareResult: shareResult,
            toggler: nil,
            editAction: nil
        )

        // Then
        // Generating is the job of the table's row and sheet, not of its link.
        #expect(!expanded.contains("/generate)"))
        #expect(expanded.contains("/share)"))
        #expect(afterStaleCommand == expanded)
        #expect(spy.itemId == nil)
    }
    
    @Test func toggleWithShareAndToggler() async throws {
        let root = try await MockRoot.importTestData()
        
        let sut = root.linkController
        let shareResult: ShareValueResult = ShareValueResult.preview()
                
        let firstItem = try root.itemController.itemOrEmpty(for: root.itemController.itemDataModel.items.required(0))
        let text = sut.generateLink(itemId: firstItem.id)
        var result = sut.toggleTextLink(linkNumber: 0, itemId: firstItem.id, entryId: nil, command: nil, in: text, shareResult: shareResult, toggler: toggler(), editAction: nil)
        var expectedText = "\(text)➡️[Share](RPG://TABLES/500/6E013A18-1A45-415C-95B1-A7BB07ABDDBE/share) W20 -- 20 Entries⬅️"
        #expect(result == expectedText)
        
        result = sut.toggleTextLink(linkNumber: LinkType.share.linkNumberAddition, itemId: firstItem.id, entryId: nil, command: LinkType.share.rawValue, in: result, shareResult: shareResult, toggler: toggler(), editAction: nil)
        expectedText = "\(text)➡️[Share](RPG://TABLES/500/6E013A18-1A45-415C-95B1-A7BB07ABDDBE/share) W20 -- 20 Entries⬅️"
        #expect(result == expectedText)
    }

    @Test func toggleWithShareTogglerAndEditAction() async throws {
        let root = try await MockRoot.importTestData()
        
        let sut = root.linkController
        let shareResult: ShareValueResult = ShareValueResult.preview()
                
        let firstItem = try root.itemController.itemOrEmpty(for: root.itemController.itemDataModel.items.required(0))
        let text = sut.generateLink(itemId: firstItem.id)
        var result = sut.toggleTextLink(linkNumber: 0, itemId: firstItem.id, entryId: nil, command: nil, in: text, shareResult: shareResult, toggler: toggler(), editAction: editAction())
        var expectedText = "\(text)➡️[Share](RPG://TABLES/500/6E013A18-1A45-415C-95B1-A7BB07ABDDBE/share) W20 -- 20 Entries [Remove](RPG://TABLES/300/6E013A18-1A45-415C-95B1-A7BB07ABDDBE/remove)⬅️"
        #expect(result == expectedText)
        
        result = sut.toggleTextLink(linkNumber: LinkType.share.linkNumberAddition, itemId: firstItem.id, entryId: nil, command: LinkType.share.rawValue, in: result, shareResult: shareResult, toggler: toggler(), editAction: editAction())
        expectedText = "\(text)➡️[Share](RPG://TABLES/500/6E013A18-1A45-415C-95B1-A7BB07ABDDBE/share) W20 -- 20 Entries [Remove](RPG://TABLES/300/6E013A18-1A45-415C-95B1-A7BB07ABDDBE/remove)⬅️"
        #expect(result == expectedText)

        result = sut.toggleTextLink(linkNumber: LinkType.remove.linkNumberAddition, itemId: firstItem.id, entryId: nil, command: LinkType.remove.rawValue, in: result, shareResult: shareResult, toggler: toggler(), editAction: editAction())
        #expect(result == "Abenteuerhooks")
    }
    
    @Test func toogleBrokenLink() async throws {
        let root = try await MockRoot.importTestData()
        let sut = root.linkController
        let text = "**1-3**: [Axt](RPG://TABLES/0/307BF818-787A-41E2-91A7-7397AE9BB36F/E940E958-3152-41A3-9EF5-A456A5EE17C8)"
        let result = sut.handleTextLink(url: URL(string: "RPG://TABLES/0/307BF818-787A-41E2-91A7-7397AE9BB36F/E940E958-3152-41A3-9EF5-A456A5EE17C8")!, in: text, shareResult: nil, toggler: nil, editAction: nil)
        #expect(result == "**1-3**: [Axt](RPG://TABLES/0/307BF818-787A-41E2-91A7-7397AE9BB36F/E940E958-3152-41A3-9EF5-A456A5EE17C8)➡️🚨 Table Link is broken⬅️", "after the link, not inside it (CODE_AUDIT_30 §5.15)")
    }

    @Test func handleLink() async throws {
        let root = try await MockRoot.importTestData()
        let sut = root.linkController
        let text = "**4**: [Dolch](RPG://TABLES/0/84087225-BF5D-4398-B5F3-FDE0A0B79250/EDB0E646-8F15-4D2B-A63C-B31C11E0F1E1)"
        let result = sut.handleTextLink(url: URL(string: "RPG://TABLES/0/84087225-BF5D-4398-B5F3-FDE0A0B79250/EDB0E646-8F15-4D2B-A63C-B31C11E0F1E1")!, in: text, shareResult: nil, toggler: nil, editAction: nil)
        #expect(result == "**4**: [Dolch](RPG://TABLES/0/84087225-BF5D-4398-B5F3-FDE0A0B79250/EDB0E646-8F15-4D2B-A63C-B31C11E0F1E1)➡️🚨 Table Link is broken⬅️", "after the link, not inside it (CODE_AUDIT_30 §5.15)")
    }

    @MainActor
    private func shareResult() -> ShareValueResult {
        ShareValueResult.preview()
    }
    
    private func toggler() -> ((UUID, NetworkModules) async -> Void) {
        { _, _ in }
    }
    
    private func editAction() -> ((ItemRowModel) -> Bool) {
        { _ in true }
    }
}
