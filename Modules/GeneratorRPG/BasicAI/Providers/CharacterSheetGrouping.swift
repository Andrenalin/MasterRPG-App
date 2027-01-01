// @copyright André Trettin

#if !os(tvOS)

import Foundation

/// The values of one group of a sheet, in the order the sheet gives them.
public struct CharacterSheetGroup: Sendable, Equatable {
    public init(kind: CharacterSheetGroupKind?, title: String, pairs: [CharacterSheetPair], fromReference: Bool = false, fromSheet: Bool = false) {
        self.kind = kind
        self.title = title
        self.pairs = pairs
        self.fromReference = fromReference
        self.fromSheet = fromSheet
    }

    /// A section of a ruled sheet, with the sheet's own title and place.
    public let fromSheet: Bool

    /// The kind of group; `nil` for a group of the reference Character or one the sheet names
    /// itself (a table whose title is no common word).
    public let kind: CharacterSheetGroupKind?
    /// The group's name; empty for the Character's own entries.
    public let title: String
    public var pairs: [CharacterSheetPair]
    /// The group is one of the reference Character's (it has its title and its place).
    public let fromReference: Bool
}

public struct CharacterSheetGrouped: Sendable, Equatable {
    public let groups: [CharacterSheetGroup]
    public let language: CharacterSheetLanguage
}

/// Phase 2: puts the pairs of a sheet into groups (profile, attributes, battle values, weapons,
/// armor, talents, skills, spells, currency, equipment …). No model: a table is a group by its
/// title; a plain label is classified by the common words list (`CharacterSheetVocabulary`); a label
/// that is on no list takes the group of the label before it, because a sheet puts what belongs
/// together side by side.
///
/// A reference Character adds its words on top of the common list: a label that is an entry of
/// the reference goes into the reference's group of that entry. Everything works without one.
public enum CharacterSheetGrouping {
    /// - Parameter inheritsGroup: a label on no list takes the group of the label before it (a sheet puts what belongs
    ///   together side by side); `false` makes it an entry of the Character itself (a stat block's abilities follow its numbers,
    ///   they do not belong to the last of them).
    /// - Parameter usesVocabulary: a label the reference does not have goes into the group the common words list gives it
    ///   (`ST` is an attribute, `EP` is currency); `false` leaves it an entry of the Character itself, because the list is made for
    ///   the labels of a sheet, not for a stat block's abbreviations.
    /// - Parameter isStatBlock: the labels are those of a stat block and are read with its words
    ///   (`CharacterSheetVocabulary.kind(ofStatLabel:)`).
    public static func group(
        _ pairs: [CharacterSheetPair], template: CharacterTemplate? = nil, inheritsGroup: Bool = true, usesVocabulary: Bool = true,
        isStatBlock: Bool = false
    ) -> CharacterSheetGrouped {
        let kindOfLabel = isStatBlock ? CharacterSheetVocabulary.kind(ofStatLabel:) : CharacterSheetVocabulary.kind(ofLabel:)
        let language = Self.language(of: pairs, kindOfLabel: kindOfLabel)
        let templateGroups = Self.templateGroups(template)
        let templateKinds = Self.templateKinds(template)

        var order: [String] = []
        var members: [String: [CharacterSheetPair]] = [:]
        var descriptors: [String: (kind: CharacterSheetGroupKind?, title: String)] = [:]
        var previousKey: String?
        var previousPage = 0

        func add(_ pair: CharacterSheetPair, key: String, kind: CharacterSheetGroupKind?, title: String) {
            if members[key] == nil {
                order.append(key)
                descriptors[key] = (kind, title)
            }
            members[key, default: []].append(pair)
        }

        /// A group of a kind: the reference's group of that kind when it has one (its own title),
        /// otherwise the common one. The reference suggests, the sheet decides: a kind the
        /// reference does not have is a group of its own.
        func addKind(_ pair: CharacterSheetPair, _ kind: CharacterSheetGroupKind) -> String {
            if let title = templateKinds[kind] {
                let key = "template:" + title
                add(pair, key: key, kind: kind, title: title)
                return key
            }
            add(pair, key: kind.rawValue, kind: kind, title: kind.title(in: language))
            return kind.rawValue
        }

        let sectionKinds = Self.sectionKinds(pairs)

        for pair in pairs {
            // A ruled sheet names its sections itself: each is a group with the sheet's title.
            if let section = pair.section, templateGroups[CharacterSheetVocabulary.key(of: pair.label)] == nil {
                if section.isEmpty {
                    add(pair, key: CharacterSheetGroupKind.profile.rawValue, kind: .profile, title: CharacterSheetGroupKind.profile.title(in: language))
                } else {
                    let key = "section:" + CharacterSheetVocabulary.key(of: section)
                    add(pair, key: key, kind: sectionKinds[section], title: section)
                }
                continue
            }
            // The reference's entry wins: it is the user's own word for it.
            if let section = templateGroups[CharacterSheetVocabulary.key(of: pair.label)] {
                let key = "template:" + section
                add(pair, key: key, kind: templateKinds.first { $0.value == section }?.key, title: section)
                previousKey = key
                previousPage = pair.page
                continue
            }
            if !pair.table.isEmpty {
                if let hit = CharacterSheetVocabulary.kind(ofTable: pair.table) {
                    _ = addKind(pair, hit.kind)
                } else {
                    add(pair, key: "table:" + CharacterSheetVocabulary.key(of: pair.table), kind: nil, title: pair.table)
                }
                continue
            }
            if usesVocabulary, let hit = kindOfLabel(pair.label) {
                previousKey = addKind(pair, hit.kind)
                previousPage = pair.page
            } else if inheritsGroup, let key = previousKey, previousPage == pair.page, let descriptor = descriptors[key] {
                add(pair, key: key, kind: descriptor.kind, title: descriptor.title)
            } else {
                previousKey = addKind(pair, .profile)
                previousPage = pair.page
            }
        }
        let groups = order.compactMap { key -> CharacterSheetGroup? in
            guard let descriptor = descriptors[key], let pairs = members[key] else { return nil }
            return CharacterSheetGroup(
                kind: descriptor.kind, title: descriptor.title, pairs: pairs,
                fromReference: key.hasPrefix("template:"), fromSheet: key.hasPrefix("section:")
            )
        }
        return CharacterSheetGrouped(groups: groups, language: language)
    }

    /// The kind of each section of a ruled sheet: by its title, else by the column names of its tables.
    private static func sectionKinds(_ pairs: [CharacterSheetPair]) -> [String: CharacterSheetGroupKind] {
        var result: [String: CharacterSheetGroupKind] = [:]
        for pair in pairs {
            guard let section = pair.section, !section.isEmpty else { continue }
            if let hit = CharacterSheetVocabulary.kind(ofTable: section) {
                result[section] = hit.kind
            } else if result[section] == nil, let hit = CharacterSheetVocabulary.kind(ofTable: pair.table) {
                result[section] = hit.kind
            }
        }
        return result
    }

    /// The language the sheet's common words are from; German when it cannot tell.
    static func language(
        of pairs: [CharacterSheetPair],
        kindOfLabel: (String) -> (kind: CharacterSheetGroupKind, language: CharacterSheetLanguage)? = CharacterSheetVocabulary.kind(ofLabel:)
    ) -> CharacterSheetLanguage {
        var german = 0
        var english = 0
        for pair in pairs {
            let hit = pair.table.isEmpty ? kindOfLabel(pair.label) : CharacterSheetVocabulary.kind(ofTable: pair.table)
            switch hit?.language {
            case .german: german += 1
            case .english: english += 1
            case nil: break
            }
        }
        return english > german ? .english : .german
    }

    /// The kinds of the reference's groups, by the common words of their titles: a group called
    /// `Zauber` is the reference's spells, so the sheet's spells go into it. A group whose title
    /// is no common word (`Sphären`) only takes the entries it names. The profile is the
    /// Character's own entries, never a group.
    private static func templateKinds(_ template: CharacterTemplate?) -> [CharacterSheetGroupKind: String] {
        var result: [CharacterSheetGroupKind: String] = [:]
        for section in template?.sections ?? [] where !section.title.isEmpty {
            guard let hit = CharacterSheetVocabulary.kind(ofTable: section.title) ?? CharacterSheetVocabulary.kind(ofLabel: section.title),
                  hit.kind != .profile, result[hit.kind] == nil else { continue }
            result[hit.kind] = section.title
        }
        return result
    }

    /// Entry name (folded) → the title of the reference's group that has it.
    private static func templateGroups(_ template: CharacterTemplate?) -> [String: String] {
        var result: [String: String] = [:]
        for section in template?.sections ?? [] {
            for entry in section.entries {
                let key = CharacterSheetVocabulary.key(of: entry.name)
                if !key.isEmpty, result[key] == nil { result[key] = section.title }
            }
        }
        return result
    }
}

#endif
