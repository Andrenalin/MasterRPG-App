// @copyright André Trettin

import Foundation
import Testing

@testable import GeneratorRPG

@Suite("Adventure PDF progress")
struct AdventurePdfProgressTests {
    @Test("The weights of the steps add up to the whole run")
    func weights() {
        #expect(abs(AdventurePdfProgress.Step.allCases.reduce(0) { $0 + $1.weight } - 1) < 0.0001)
    }

    @Test("The fraction grows with the pages and with the steps")
    func fraction() {
        var last = -1.0
        for step in AdventurePdfProgress.Step.allCases {
            for completed in 0...4 {
                let fraction = AdventurePdfProgress(step: step, completed: completed, total: 4).fraction
                #expect(fraction >= last)
                #expect((0...1).contains(fraction))
                last = fraction
            }
        }
        #expect(AdventurePdfProgress(step: .readingText, completed: 0, total: 10).fraction == 0)
        #expect(abs(AdventurePdfProgress(step: .savingPictures, completed: 5, total: 5).fraction - 1) < 0.0001)
    }

    @Test("A step with nothing to do counts as done, a count that is too large as full")
    func edges() {
        let empty = AdventurePdfProgress(step: .readingText, completed: 0, total: 0).fraction
        #expect(abs(empty - AdventurePdfProgress.Step.readingText.weight) < 0.0001)
        let over = AdventurePdfProgress(step: .readingText, completed: 9, total: 3).fraction
        #expect(abs(over - AdventurePdfProgress.Step.readingText.weight) < 0.0001)
        #expect(AdventurePdfProgress(step: .readingText, completed: -2, total: 3).fraction == 0)
    }
}
