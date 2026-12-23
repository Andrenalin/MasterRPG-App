// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import Testing

@testable import RuleRPG

/// The lines code writes for the steps of an imported Rule, so that it works without a model.
@MainActor
@Suite("Rule PDF action lines")
struct RulePdfActionLineTests {
    private let link = "[Volk](RPG://TABLES/0/11111111-2222-3333-4444-555555555555)"

    @Test("A step with a dice Table picks from it")
    func pick() {
        let line = RuleRootModel.actionLine(tableName: "Volk", link: link, rows: [], stepText: "Würfle dein Volk.")

        #expect(line == "⚙ pick Volk from \(link)")
    }

    @Test("A list whose rows have limits, named with a number of points, is a point pool")
    func pool() {
        let line = RuleRootModel.actionLine(
            tableName: "Attribute", link: link, rows: ["4-8", "4–8"], stepText: "Verteile 20 Punkte auf die Attribute."
        )

        #expect(line == "⚙ spread 20 on \(link)")
    }

    @Test("Without a number of points the list is picked from")
    func noPoints() {
        let line = RuleRootModel.actionLine(tableName: "Attribute", link: link, rows: ["4-8"], stepText: "Wähle ein Attribut.")

        #expect(line == "⚙ pick Attribute from \(link)")
    }
}
#endif
