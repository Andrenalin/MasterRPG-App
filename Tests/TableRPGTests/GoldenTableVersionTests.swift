// @copyright André Trettin

import CoreRPG
import Foundation
import Testing

@testable import TableRPG

/// A Table's version decides whether players get it again, so it has a value written down: change it only on purpose.
@Suite("Golden Table version value")
@MainActor
struct GoldenTableVersionTests {
    @Test("The version of a Table is the same in every build")
    func version() {
        let table = TableModel.empty(UUID(uuid: (1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16)))
        table.name = "Loot"
        table.description = "What they carry."

        #expect(table.version == -8_239_989_072_951_327_515)
    }
}
