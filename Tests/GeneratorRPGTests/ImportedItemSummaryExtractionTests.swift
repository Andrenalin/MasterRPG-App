// @copyright André Trettin

#if !os(tvOS)

import Testing

@testable import GeneratorRPG

@Suite("Extract information after an import")
struct ImportedItemSummaryExtractionTests {
    @Test("The generated description comes first, the source line and what to check stay under it")
    func keepsOldDescription() {
        let merged = ImportedItemSummaryExtraction.mergedDescription(
            generated: "Loot of a cave.",
            existing: "From page 4 of Regeln.\nCheck the table: no entry for the roll 3."
        )
        #expect(merged == "Loot of a cave.\nFrom page 4 of Regeln.\nCheck the table: no entry for the roll 3.")
    }

    @Test("An empty old description adds nothing")
    func emptyOld() {
        #expect(ImportedItemSummaryExtraction.mergedDescription(generated: "Loot.", existing: " \n") == "Loot.")
    }

    @Test("An old description that the generated one already contains is not repeated")
    func notRepeated() {
        #expect(ImportedItemSummaryExtraction.mergedDescription(generated: "Loot. From page 4.", existing: "From page 4.") == "Loot. From page 4.")
    }
}

#endif
