// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CoreRPG
import Testing

@testable import RuleRPG

/// The steps code writes for a Table an imported step links, so that it works without a model.
@MainActor
@Suite("Rule PDF table steps")
struct RulePdfActionLineTests {
    private let link = "[Volk](RPG://TABLES/0/11111111-2222-3333-4444-555555555555)"

    @Test("A step with a dice Table chooses from it")
    func pick() {
        let step = RuleRootModel.tableStep(tableName: "Volk", link: link, rows: [], stepText: "Würfle dein Volk.")

        #expect(step == RuleStep(kind: .choice, name: "Volk", tables: [RuleStepTable(link: link)]))
    }

    @Test("A list whose rows have limits, named with a number of points, is a point pool")
    func pool() {
        let step = RuleRootModel.tableStep(
            tableName: "Attribute", link: link, rows: ["4-8", "4–8"], stepText: "Verteile 20 Punkte auf die Attribute."
        )

        #expect(step == RuleStep(kind: .pool, tables: [RuleStepTable(link: link)], amount: 20))
    }

    @Test("Without a number of points the list is chosen from, unless it is long")
    func noPoints() {
        let step = RuleRootModel.tableStep(tableName: "Attribute", link: link, rows: ["4-8"], stepText: "Wähle ein Attribut.")

        #expect(step?.kind == .choice)
        #expect(RuleRootModel.tableStep(tableName: "Waren", link: link, rows: Array(repeating: "", count: 30), stepText: "") == nil)
    }
}
#endif
