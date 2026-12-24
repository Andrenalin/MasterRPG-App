// @copyright André Trettin

import CoreRPG
import Foundation

/// The level and body height the entries of a Character's sheet say, `nil` where no entry says one. Read once, for a
/// Character that has none of its own yet; after that only its own properties count.
struct CharacterSheetTraits: Equatable {
    var level: Int?
    /// Centimeters or a range of them.
    var bodyHeight: String?

    /// The names of an entry that holds the level. A challenge rating stands for it where there is no level.
    private static let levelNames = [
        "level", "lvl", "lv", "stufe", "charakterstufe", "heldenstufe", "erfahrungsstufe", "character level", "niveau",
        "nivel", "livello", "poziom"
    ]
    private static let ratingNames = ["cr", "hg", "challenge rating", "challengerating", "challenge", "herausforderungsgrad"]
    /// A measure wins over a size category ("Size", "Größenkategorie").
    private static let heightNames = [
        "height", "body height", "größe", "körpergröße", "taille", "altura", "altezza",
        "size", "size category", "größenkategorie"
    ]

    init(level: Int? = nil, bodyHeight: String? = nil) {
        self.level = level
        self.bodyHeight = bodyHeight
    }

    /// The entries of `character` and of the groups in it; `group` gives the item an entry points to.
    @MainActor
    init(of character: ValueModel, group: (UUID) -> ValueModel?) {
        var entries: [ValueEntryModel] = []
        /// What a group entry holds, by the entry's id: Foundry writes `level` → `value`.
        var members: [UUID: [ValueEntryModel]] = [:]
        entries += character.entries
        for entry in character.entries {
            guard let groupId = entry.valueId, groupId != character.id,
                  let found = group(groupId), found.groupId != nil else { continue }
            members[entry.id] = found.entries
            entries += found.entries
        }
        // A group inside a group only counts for the entry it stands for.
        for entry in entries where entry.valueId != nil && members[entry.id] == nil {
            guard let groupId = entry.valueId, let found = group(groupId), found.groupId != nil else { continue }
            members[entry.id] = found.entries
        }

        func first<Value>(named names: [String], _ read: (String) -> Value?) -> Value? {
            for name in names {
                for entry in entries where Self.name(of: entry) == name {
                    if entry.valueId == nil {
                        if let value = read(Self.text(of: entry)) { return value }
                    } else {
                        for member in members[entry.id] ?? [] {
                            if let value = read(Self.text(of: member)) { return value }
                        }
                    }
                }
            }
            return nil
        }
        level = first(named: Self.levelNames, Self.level(from:)) ?? first(named: Self.ratingNames, Self.level(from:))
        bodyHeight = first(named: Self.heightNames) { BodyHeight.centimeters(of: $0).map { BodyHeight.stored($0) } }
    }

    private static func name(of entry: ValueEntryModel) -> String {
        entry.name.withoutLink().trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// A number's modifier is no part of its value.
    private static func text(of entry: ValueEntryModel) -> String {
        entry.supportsDice ? ValueEntryModel.baseText(of: entry.value) : entry.value
    }

    /// The level a value starts with: "9", "9 (5000 XP)", "1/4" and "0.5" (both level 1); `nil` for anything else, also a
    /// number above the highest level.
    static func level(from value: String) -> Int? {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        // The lookahead keeps "100" from reading as 10.
        guard let match = text.prefixMatch(of: #/(\d{1,2})(\s*/\s*\d{1,2}|[.,]\d{1,3})?(?!\d)/#),
              let whole = Int(match.1) else { return nil }
        // A fraction of a challenge rating is below level 1.
        let level = max(whole, ValueModel.levelRange.lowerBound)
        if match.2?.contains("/") == true { return ValueModel.levelRange.lowerBound }
        return ValueModel.levelRange.contains(level) ? level : nil
    }
}

extension ValueModel {
    /// Takes level and body height from the sheet where nobody has given them yet, and marks them as read.
    func readSheetTraits(group: (UUID) -> ValueModel?) {
        guard level_.isUnset || bodyHeight_.isUnset else { return }
        // A folder or a group of a sheet has no sheet of its own.
        let traits = specialCategory ? nil : CharacterSheetTraits(of: self, group: group)
        if level_.isUnset { level_ = .initial(traits?.level ?? level) }
        if bodyHeight_.isUnset { bodyHeight_ = .initial(traits?.bodyHeight ?? bodyHeight) }
    }

    /// Takes what the sheet of an item that is being made says.
    func takeSheetTraits(group: (UUID) -> ValueModel?) {
        let traits = CharacterSheetTraits(of: self, group: group)
        if let level = traits.level { self.level = level }
        if let bodyHeight = traits.bodyHeight { self.bodyHeight = bodyHeight }
    }

    /// Lets `CharacterRootModel.readSheetTraits()` take level and body height from the sheet, once the item and its groups
    /// are saved. For an importer of another module.
    public func markSheetTraitsUnread() {
        level_ = .unset(Self.defaultLevel)
        bodyHeight_ = .unset(Self.defaultBodyHeight)
    }
}
