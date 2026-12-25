// @copyright André Trettin

import CoreRPG
import Foundation

// MARK: - Version Digest
// Split out of ValueModel.swift — see CODE_AUDIT_Character §9.9.

extension ValueModel {
    /// Deterministic identity of the Character content exchanged during game
    /// setup. Linked asset identifiers are part of the Character, but their
    /// bytes, device-local availability, list hierarchy, and UI state are
    /// deliberately not represented.
    public var version: Int {
        StableVersionDigest.digest(CanonicalValueContent(self))
    }
}

private struct CanonicalValueContent: Codable, Sendable {
    let id: UUID
    let name: String
    let description: String
    let tags: [String]
    let category: ItemListCategory
    let photoId: UUID?
    let photos: [UUID]
    let entries: [CanonicalValueEntry]
    let diceId: UUID?
    /// Left out at their defaults, so the Characters of before keep their digest.
    let level: Int?
    let bodyHeight: String?
    let vision: Int?

    @MainActor
    init(_ model: ValueModel) {
        // Imports migrate a legacy Character category to `.entry` and add a
        // localized category tag. Recover that semantic category and remove
        // exactly the generated tag so pre- and post-import models fingerprint
        // identically while genuine user tags (including duplicates) remain.
        let (canonicalCategory, canonicalTags) = Self.categoryAndTags(for: model)

        id = model.id
        name = model.name
        description = model.description
        tags = canonicalTags
        category = canonicalCategory
        photoId = model.photoId
        photos = model.photos
        entries = model.entries.map(CanonicalValueEntry.init)
        diceId = model.diceId
        level = model.level == ValueModel.defaultLevel ? nil : model.level
        bodyHeight = model.bodyHeight == ValueModel.defaultBodyHeight ? nil : model.bodyHeight
        vision = model.vision == .normal ? nil : model.vision.rawValue
    }

    /// Every package category with its titles in every language, built once: the digest runs
    /// for every Character and rebuilt them each time. See CODE_AUDIT_30 §7.9.
    @MainActor
    private static let packageCategoryTitles: [(ItemListCategory, Set<String>)] =
        ItemListCategory.characterPackageCategories.map { ($0, Set($0.allLocalizedTitles)) }

    @MainActor
    private static func categoryAndTags(for model: ValueModel) -> (ItemListCategory, [String]) {
        var category = model.category
        var tags = model.tags

        // `.item` is the legacy plain item category. Import migrates it to `.entry` without a
        // category tag (and earlier Validate runs tagged it "Item"), so both forms fingerprint as
        // `.entry`.
        if category == .item || category == .entry {
            category = .entry
            tags = ImportItemRepair.removingItemCategoryTags(from: tags)
        }

        if category == .entry {
            for (legacyCategory, localizedTags) in packageCategoryTitles {
                guard let index = tags.firstIndex(where: localizedTags.contains) else { continue }
                category = legacyCategory
                tags.remove(at: index)
                break
            }
        }

        // Tags are semantically unordered. `String.<` is locale-independent,
        // unlike the localized ordering used by the persistence migration.
        return (category, tags.sorted())
    }
}

private extension ItemListCategory {
    static let characterPackageCategories: [ItemListCategory] = [
        .character,
        .gameMaster,
        .monster,
    ]

    @MainActor
    var allLocalizedTitles: Set<String> {
        var resource = localizedTitle
        var localizationIdentifiers = [resource.locale.identifier, "en"]

        let resourceBundle: Bundle? = switch resource.bundle {
        case .main:
            .main
        case let .forClass(bundleClass):
            Bundle(for: bundleClass)
        case let .atURL(url):
            Bundle(url: url)
        @unknown default:
            nil
        }
        localizationIdentifiers.append(contentsOf: resourceBundle?.localizations ?? [])

        return Set(localizationIdentifiers.map { identifier in
            resource.locale = Locale(identifier: identifier)
            return String(localized: resource)
        })
    }
}

private struct CanonicalValueEntry: Codable, Sendable {
    let id: UUID
    let name: String
    let type: ValueEntryModel.ValueType
    let isGenerator: Bool
    let value: String
    let diceId: UUID?
    let valueId: UUID?

    init(_ entry: ValueEntryModel) {
        id = entry.id
        name = entry.name
        type = entry.type
        isGenerator = entry.isGenerator
        value = entry.value
        diceId = entry.diceId
        valueId = entry.valueId
    }
}
