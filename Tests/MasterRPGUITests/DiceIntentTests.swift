// @copyright André Trettin

import AppIntentsTesting
import XCTest

/// The Dice module's roll intents and its dice-type `AppEnum`. The create / query / delete round
/// trip is shared with the other modules in `ItemIntentTests`.
@available(iOS 27, macOS 27, *)
final class DiceIntentTests: AppIntentsUITestCase {
    private static let diceTypes = ["D4", "D6", "D8", "D10", "D12", "D20", "D100"]

    private static func sides(of diceType: String) -> Int {
        Int(diceType.dropFirst()) ?? 0
    }

    // MARK: Roll

    func testRollDiceRunsForEveryDiceType() async throws {
        for diceType in Self.diceTypes {
            let result = try await definitions.intents["RollDiceIntent"].makeIntent(diceType: diceType).run()
            let sum: Int = try result.value
            XCTAssertTrue((1...Self.sides(of: diceType)).contains(sum), "\(diceType) rolled \(sum)")
        }
    }

    func testRollDiceDefaultsToATwentySidedDie() async throws {
        // Thirty rolls: a smaller die as the default would never pass 12, a d20 nearly always does.
        var highest = 0
        for _ in 0..<30 {
            let result = try await definitions.intents["RollDiceIntent"].makeIntent().run()
            let sum: Int = try result.value
            XCTAssertTrue((1...20).contains(sum), "rolled \(sum)")
            highest = max(highest, sum)
        }
        XCTAssertGreaterThan(highest, 12)
    }

    func testRollDiceAcceptsAnEnumCase() async throws {
        let diceType = definitions.enums["IntentDiceType"]
        XCTAssertEqual(diceType.typeIdentifier, "IntentDiceType")

        for rawValue in Self.diceTypes {
            let value = diceType.makeCase(rawValue)
            XCTAssertEqual(value.rawValue, rawValue)
            let result = try await definitions.intents["RollDiceIntent"].makeIntent(diceType: value).run()
            let sum: Int = try result.value
            XCTAssertTrue((1...Self.sides(of: rawValue)).contains(sum), "\(rawValue) rolled \(sum)")
        }
    }

    func testRollDiceExpressionRunsForNotation() async throws {
        for (expression, totals) in [("3d6+2", 5...20), ("2 W 20", 2...40), ("d20 plus 5", 6...25)] {
            let result = try await definitions.intents["RollDiceExpressionIntent"].makeIntent(expression: expression).run()
            let sum: Int = try result.value
            XCTAssertTrue(totals.contains(sum), "\(expression) rolled \(sum)")
        }
    }

    func testShowDiceHistoryRunsAfterARoll() async throws {
        try await definitions.intents["RollDiceIntent"].makeIntent(diceType: "D6").run()
        try await definitions.intents["ShowDiceHistoryIntent"].makeIntent().run()
    }

    func testShowDiceHistoryRunsWithoutAnyRoll() async throws {
        // A fresh install has no last roll; the intent answers instead of failing.
        try await definitions.intents["ShowDiceHistoryIntent"].makeIntent().run()
    }

    // MARK: Dice sets

    func testRollSpecificDiceRollsACreatedSet() async throws {
        // A new set has one twenty-sided die.
        let (dice, _) = try await createItem(.dice)
        for _ in 0..<3 {
            let result = try await definitions.intents["RollSpecificDiceIntent"].makeIntent(dice: dice).run()
            let sum: Int = try result.value
            XCTAssertTrue((1...20).contains(sum), "rolled \(sum)")
        }
    }

    func testRollSpecificDiceFailsForADeletedSet() async throws {
        let (dice, _) = try await createItem(.dice)
        try await delete(.dice, [dice])

        do {
            try await definitions.intents["RollSpecificDiceIntent"].makeIntent(dice: dice).run()
            XCTFail("A deleted dice set must not be rolled.")
        } catch {
            // Expected.
        }
    }

    func testCreateDiceAcceptsEveryDiceType() async throws {
        for diceType in Self.diceTypes {
            let name = uniqueName("Dice \(diceType)")
            let result = try await definitions.intents["CreateDiceIntent"]
                .makeIntent(name: name, diceType: diceType, openWhenCreated: false)
                .run()
            let dice: AnyAppEntity = try result.value

            let roll = try await definitions.intents["RollSpecificDiceIntent"].makeIntent(dice: dice).run()
            let sum: Int = try roll.value
            XCTAssertTrue((1...Self.sides(of: diceType)).contains(sum), "A \(diceType) set rolled \(sum)")
            try await delete(.dice, [dice])
        }
    }

    func testAddDieToDiceRunsOnAReturnedEntity() async throws {
        let (dice, _) = try await createItem(.dice)
        for _ in 0..<6 {
            try await definitions.intents["AddDieToDiceIntent"]
                .makeIntent(target: dice, diceType: "D100")
                .run()
        }

        // The set's one d20 alone never passes 20; with six d100 more the total practically always does.
        let roll = try await definitions.intents["RollSpecificDiceIntent"].makeIntent(dice: dice).run()
        let sum: Int = try roll.value
        XCTAssertTrue((21...620).contains(sum), "rolled \(sum)")
    }

    func testAddDieToDiceFailsForADeletedSet() async throws {
        let (dice, _) = try await createItem(.dice)
        try await delete(.dice, [dice])

        do {
            try await definitions.intents["AddDieToDiceIntent"].makeIntent(target: dice, diceType: "D8").run()
            XCTFail("A die must not be added to a deleted dice set.")
        } catch {
            // Expected.
        }
    }
}
