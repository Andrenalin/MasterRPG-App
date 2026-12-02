// @copyright André Trettin

import Foundation
import Observation
import SwiftUI

/// Identifies one character value entry: the item that directly contains the entry (a group's
/// item for a nested entry) and the entry itself, as `ResultCategory.id` and `.childId` do.
public struct EntryRollKey: Hashable, Sendable {
    public let itemId: UUID
    public let entryId: UUID

    public init(itemId: UUID, entryId: UUID) {
        self.itemId = itemId
        self.entryId = entryId
    }

    /// The entry a dice roll belongs to, or `nil` for a roll that is not tied to an entry.
    public init?(resultCategory: ResultCategory?) {
        guard let resultCategory, resultCategory.module == .value, let entryId = resultCategory.childId else { return nil }
        self.init(itemId: resultCategory.id, entryId: entryId)
    }
}

/// The last roll of a character value entry's dice.
public struct EntryRollRecord: Equatable, Sendable {
    /// The battle round the roll was made in; `0` is the surprise round. `nil` when no battle was
    /// running.
    public let round: Int?
    public let resultText: String

    public init(round: Int?, resultText: String) {
        self.round = round
        self.resultText = resultText
    }
}

/// Remembers, for the length of a game session, the last roll of each character value entry's
/// dice together with the battle round it was made in. Memory only: nothing is persisted or
/// sent over the network.
///
/// `DiceRPG` writes the records and `GameRPG` feeds `battleRound`, because neither can see the
/// other's module (the battle round lives in `MapRPG`).
@MainActor @Observable
public final class EntryRollModel {
    /// The running battle's round, `0` for the surprise round, or `nil` when no battle is running.
    public var battleRound: Int?
    public private(set) var records: [EntryRollKey: EntryRollRecord] = [:]

    public init() {}

    /// Stores the roll of `key` with the current `battleRound`, replacing an earlier one.
    public func record(resultText: String, for key: EntryRollKey) {
        records[key] = EntryRollRecord(round: battleRound, resultText: resultText)
    }

    public func record(for key: EntryRollKey) -> EntryRollRecord? {
        records[key]
    }

    /// Forgets every roll and the round, when a game starts or ends.
    public func reset() {
        records = [:]
        battleRound = nil
    }
}

public extension EnvironmentValues {
    /// `nil` where no game session exists, so such views keep only the transient result.
    @Entry var entryRolls: EntryRollModel? = nil
}
