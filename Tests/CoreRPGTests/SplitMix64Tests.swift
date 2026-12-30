// @copyright André Trettin

#if canImport(Testing)
import Testing

@testable import CoreRPG

/// CODE_AUDIT_32 §9.10: the one seeded random generator of the maps, the lightning and the creature picks.
@Suite("SplitMix64")
struct SplitMix64Tests {
    @Test("A seed gives the numbers of SplitMix64, so that saved seeds keep their maps")
    func referenceValues() {
        var random = SplitMix64(seed: 0)

        let numbers = [random.next(), random.next(), random.next()]

        #expect(numbers == [0xE220_A839_7B1D_CDAF, 0x6E78_9E6A_A1B9_65F4, 0x06C4_5D18_8009_454F])
    }
}

#endif
