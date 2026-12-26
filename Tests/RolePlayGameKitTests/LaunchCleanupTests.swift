// @copyright André Trettin

import CoreRPG
import Foundation
import Testing

@testable import RolePlayGameKit
@testable import TableRPG

/// The cleanup every launch runs deletes items for good: only what nobody can reach may go.
///
/// The data-mutation token is process-wide, so these tests wait for it like `AppModelResetDataTests`.
@MainActor
@Suite("Launch cleanup", .serialized)
struct LaunchCleanupTests {
    private struct Items {
        let hidden = UUID()
        let visible = UUID()
        let nameHidden = UUID()
        let member = UUID()
        var all: [UUID] { [hidden, visible, nameHidden, member] }
    }

    private func addItems(to appModel: AppModel) -> Items {
        let items = Items()
        let states: [(UUID, DisplayStateMask)] = [(items.hidden, .totalHidden), (items.visible, .fullVisible), (items.nameHidden, .nameHidden), (items.member, .groupHidden)]
        for (id, state) in states {
            let model = TableModel(id: id, name: "Cleanup", displayState: state.rawValue, entries: [])
            appModel.tableRoot.itemController.replace(model: model, isInsert: true)
        }
        return items
    }

    private func remaining(_ items: Items, in appModel: AppModel) -> [UUID] {
        items.all.filter { appModel.tableRoot.itemController.itemSync(for: $0) != nil }
    }

    private func cleanDatabase(of appModel: AppModel) async -> Bool {
        await awaitCondition(pollInterval: .milliseconds(20)) {
            await appModel.cleanDatabase()
            return appModel.didCleanDatabaseThisLaunch
        }
    }

    @Test("Only an item hidden everywhere is deleted, and only once per launch")
    func purgesHiddenItemsOnce() async throws {
        let appModel = AppModel.preview
        let items = addItems(to: appModel)
        try #require(remaining(items, in: appModel) == items.all)

        #expect(await cleanDatabase(of: appModel))

        #expect(remaining(items, in: appModel) == [items.visible, items.nameHidden, items.member])

        // A second appearance of the window cleans nothing.
        let later = addItems(to: appModel)
        await appModel.cleanDatabase()
        #expect(remaining(later, in: appModel) == later.all)
    }

    @Test("Nothing is deleted while another operation holds the data-mutation token, and the next call cleans")
    func waitsForTheDataLock() async throws {
        let appModel = AppModel.preview
        let items = addItems(to: appModel)
        var token: UUID?
        #expect(await awaitCondition(pollInterval: .milliseconds(20)) {
            token = appModel.beginExclusiveDataMutation()
            return token != nil
        })

        await appModel.cleanDatabase()

        #expect(!appModel.didCleanDatabaseThisLaunch)
        #expect(remaining(items, in: appModel) == items.all)
        appModel.endExclusiveDataMutation(try #require(token))
        #expect(await cleanDatabase(of: appModel))
        #expect(!remaining(items, in: appModel).contains(items.hidden))
    }
}
