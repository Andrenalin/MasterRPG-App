// @copyright André Trettin

import Foundation
import Testing

@testable import DiceRPG

/// The app, its intent and the widget write the widget's last roll; the newest one stays.
@Suite("Widget last roll", .serialized)
@MainActor
struct WidgetLastRollTests {
    private func roll(_ name: String, at date: Date) -> DiceResultModel {
        DiceResultModel(
            diceModel: DiceSnapshot(id: UUID(), name: name, dice: [DieModel.die(sides: 6)], modifier: 0),
            result: .rolled, values: "3", sum: 3, checked: false, timeStamp: date
        )
    }

    @Test("An older roll does not replace a newer one")
    func newestWins() {
        let original = DiceConfiguration.loadFromUserDefaults()
        defer { original.save() }
        let later = Date().addingTimeInterval(3_600)

        #expect(DiceConfiguration.recordLastRoll(roll("newer", at: later)))
        #expect(!DiceConfiguration.recordLastRoll(roll("older", at: later.addingTimeInterval(-60))))
        #expect(DiceConfiguration.loadFromUserDefaults().lastRoll?.diceModel.name == "newer")
        #expect(DiceConfiguration.loadFromUserDefaults().selectedDice.name == "newer")

        #expect(DiceConfiguration.recordLastRoll(roll("newest", at: later.addingTimeInterval(60))))
        #expect(DiceConfiguration.loadFromUserDefaults().lastRoll?.diceModel.name == "newest")
    }

    @Test("A free roll from an intent is recorded as the last roll")
    func intentRoll() {
        let original = DiceConfiguration.loadFromUserDefaults()
        defer { original.save() }
        var cleared = original
        cleared.lastRoll = nil
        cleared.save()

        let value = DiceIntentRoll.rollAndRecord(sides: 20, name: "From Siri")

        #expect((1...20).contains(value))
        let last = DiceConfiguration.loadFromUserDefaults().lastRoll
        #expect(last?.diceModel.name == "From Siri")
        #expect(last?.sum == value)
    }
}
