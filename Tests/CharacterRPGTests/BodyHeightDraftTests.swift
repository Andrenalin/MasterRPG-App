// @copyright André Trettin

import Testing
@testable import CoreRPG

@Suite("Body height fields")
struct BodyHeightDraftTests {
    @Test("A single height opens as fixed, a range as range")
    func mode() {
        #expect(BodyHeightDraft(value: "175").mode == .fixed)
        #expect(BodyHeightDraft(value: "140-210").mode == .range)
        #expect(BodyHeightDraft(value: "tall").mode == .range)
        #expect(BodyHeightDraft(value: "tall").value == nil)
    }

    @Test("Switching to fixed takes the middle, and switching back keeps the range")
    func switching() {
        var draft = BodyHeightDraft(value: "150-200")
        draft.mode = .fixed
        #expect(draft.value == "175")
        draft.mode = .range
        #expect(draft.value == "150-200")
    }

    @Test("A typed fixed height is both ends of the range")
    func typedFixed() {
        var draft = BodyHeightDraft(value: "150-200")
        draft.mode = .fixed
        draft.fixed = 180
        draft.mode = .range
        #expect(draft.lower == 180)
        #expect(draft.upper == 180)
    }

    @Test("Ends typed the wrong way round are stored smaller first")
    func order() {
        var draft = BodyHeightDraft(value: "140-210")
        draft.lower = 220
        #expect(draft.value == "210-220")
    }

    @Test("An empty or implausible field stores nothing", arguments: [nil, 0, 5, 10, 99_999])
    func implausible(centimeters: Int?) {
        var draft = BodyHeightDraft(value: "175")
        draft.fixed = centimeters
        #expect(draft.value == nil)
    }

    @Test("A size fills the range in range mode and its middle in fixed mode")
    func sizes() {
        var draft = BodyHeightDraft(value: "140-210")
        draft.choose(.large)
        #expect(draft.value == "210-400")
        #expect(draft.size == .large)
        draft.mode = .fixed
        draft.choose(.normal)
        #expect(draft.value == "175")
        #expect(draft.size == .normal)
        for size in CreatureSize.allCases {
            draft.choose(size)
            #expect(draft.size == size)
        }
    }

    @Test("Feet and inches convert both ways")
    func imperial() {
        #expect(BodyHeight.feetAndInches(178) == (5, 10))
        #expect(BodyHeight.centimeters(feet: 5, inches: 10) == 178)
        #expect(BodyHeight.centimeters(feet: 6, inches: nil) == 183)
        #expect(BodyHeight.centimeters(feet: nil, inches: nil) == nil)
        for inches in 4...600 {
            let centimeters = BodyHeight.centimeters(feet: nil, inches: inches) ?? 0
            let shown = BodyHeight.feetAndInches(centimeters)
            #expect(shown.feet * 12 + shown.inches == inches)
        }
    }
}
