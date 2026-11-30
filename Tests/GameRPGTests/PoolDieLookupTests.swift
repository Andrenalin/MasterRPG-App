// @copyright André Trettin

#if os(visionOS)
import Testing

@testable import GameRPG

/// CODE_AUDIT_28 §9.4: the pool dice are looked up through one table, so a kind missing from it
/// would be a die that can be placed but not tossed.
@Suite("Pool die lookup", .tags(.table3D))
struct PoolDieLookupTests {
    @Test("Every die kind has exactly one die type in the lookup table")
    func everyKindHasOneType() {
        // The lookup order holds every kind once (CODE_AUDIT_30 §7.8 stores kinds, not types).
        for kind in TableDieKind.allCases {
            #expect(PoolDieLookup.kinds.filter { $0 == kind }.count == 1, "kind \(kind)")
            #expect(PoolDieLookup.type(of: kind).kind == kind)
        }
        #expect(PoolDieLookup.kinds.count == TableDieKind.allCases.count)
    }
}
#endif
