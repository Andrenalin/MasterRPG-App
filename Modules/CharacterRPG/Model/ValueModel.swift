// @copyright André Trettin

import CoreRPG
import Foundation
import Observation

// MainActor-owned model. Sendable via global-actor isolation (no @unchecked):
// persistence crosses the Core Data boundary as ValueSnapshot,
// the .gmz wire format stays on this type's Codable (encode/decode on MainActor).
@MainActor @Observable
public final class ValueModel: nonisolated Identifiable {
    /// The category of a new Character and of a stored one without a known category. See
    /// CODE_AUDIT_29 §5.21.
    nonisolated public static let defaultCategory = ItemListCategory.character
    /// The level of a Character nobody has set one for.
    nonisolated public static let defaultLevel = 1
    nonisolated public static let levelRange = 1...AdventurePartyFacts.maximumLevel
    /// The body height of a Character nobody has set one for: the normal size. A map pin then takes its height from its size.
    nonisolated public static let defaultBodyHeight = BodyHeight.standard

    nonisolated public init(id: UUID, name: String, description: String = "", tags: [String] = [], category: ItemListCategory = ValueModel.defaultCategory, displayState: Int = 0, photoId: UUID? = nil, photos: [UUID] = [], entries: [ValueEntryModel] = [], parentId: UUID? = nil, diceId: UUID? = nil, groupId: UUID? = nil, level: Int = ValueModel.defaultLevel, bodyHeight: String = ValueModel.defaultBodyHeight, vision: CharacterVision = .normal) {
        self.id = id
        _vision_ = vision == .normal ? .initial(vision.rawValue) : CRDT(wrappedValue: vision.rawValue)
        // A new item's sheet is not read later: its values are given here.
        _level_ = level == Self.defaultLevel ? .initial(level) : CRDT(wrappedValue: level)
        _bodyHeight_ = bodyHeight == Self.defaultBodyHeight ? .initial(bodyHeight) : CRDT(wrappedValue: bodyHeight)
        _name_ = CRDT(wrappedValue: name)
        _description_ = CRDT(wrappedValue: description)
        _tags_ = CRDT(wrappedValue: tags)
        _category_ = CRDT(wrappedValue: category)
        self._displayState = displayState
        _photoId_ = CRDT(wrappedValue: photoId)
        _photos_ = CRDTDataUpdate(wrappedValue: photos)
        _entries_ = CRDTDataUpdate(wrappedValue: entries)
        self._parentId = parentId
        self._diceId = diceId
        self._groupId = groupId
    }

    nonisolated public init(id: UUID, name: CRDT<String>, description: CRDT<String>, tags: CRDT<[String]>, category: CRDT<ItemListCategory>, displayState: Int = 0, photoId: CRDT<UUID?>, photos: CRDTDataUpdate<[UUID]>, entries: CRDTDataUpdate<[ValueEntryModel]>, parentId: UUID?, diceId: UUID?, groupId: UUID? = nil, level: CRDT<Int> = .unset(ValueModel.defaultLevel), bodyHeight: CRDT<String> = .unset(ValueModel.defaultBodyHeight), vision: CRDT<Int> = .unset(CharacterVision.normal.rawValue)) {
        self.id = id
        _level_ = level
        _bodyHeight_ = bodyHeight
        _vision_ = vision
        _name_ = name
        _description_ = description
        _tags_ = tags
        _category_ = category
        self._displayState = displayState
        _photoId_ = photoId
        _photos_ = photos
        _entries_ = entries
        self._parentId = parentId
        self._diceId = diceId
        self._groupId = groupId
    }

    nonisolated public init(from decoder: Decoder) throws {
        let container: KeyedDecodingContainer<ValueModel.CodingKeys> = try decoder.container(keyedBy: ValueModel.CodingKeys.self)

        self.id = try container.decode(UUID.self, forKey: ValueModel.CodingKeys._id)
        self._name_ = try container.decode(CRDT<String>.self, forKey: ValueModel.CodingKeys._name_)
        self._description_ = try container.decode(CRDT<String>.self, forKey: ValueModel.CodingKeys._description_)
        self._tags_ = try container.decode(CRDT<[String]>.self, forKey: ValueModel.CodingKeys._tags_)
        self._category_ = try container.decode(CRDT<ItemListCategory>.self, forKey: ValueModel.CodingKeys._category_)
        let decodedDisplayState = try container.decode(Int.self, forKey: ValueModel.CodingKeys._displayState)
        self._displayState = decodedDisplayState
        self._photoId_ = try container.decode(CRDT<UUID?>.self, forKey: ValueModel.CodingKeys._photoId_)
        self._photos_ = try container.decode(CRDTDataUpdate<[UUID]>.self, forKey: ValueModel.CodingKeys._photos_)
        self._entries_ = try container.decode(CRDTDataUpdate<[ValueEntryModel]>.self, forKey: ValueModel.CodingKeys._entries_)
        let decodedParentId = try container.decodeIfPresent(UUID.self, forKey: ValueModel.CodingKeys._parentId)
        self._diceId = try container.decodeIfPresent(UUID.self, forKey: ValueModel.CodingKeys._diceId)
        let decodedGroupId = try container.decodeIfPresent(UUID.self, forKey: ValueModel.CodingKeys._groupId)
        // Packages and peers of older versions have neither.
        self._level_ = try container.decodeIfPresent(CRDT<Int>.self, forKey: ValueModel.CodingKeys._level_) ?? .unset(Self.defaultLevel)
        self._bodyHeight_ = try container.decodeIfPresent(CRDT<String>.self, forKey: ValueModel.CodingKeys._bodyHeight_) ?? .unset(Self.defaultBodyHeight)
        self._vision_ = try container.decodeIfPresent(CRDT<Int>.self, forKey: ValueModel.CodingKeys._vision_) ?? .unset(CharacterVision.normal.rawValue)
        // Migrate pre-groupId data: items with displayState == DisplayStateMask.groupHidden.rawValue used parentId for group membership
        if decodedGroupId == nil && decodedDisplayState == 1, let parentId = decodedParentId {
            self._parentId = nil
            self._groupId = parentId
        } else {
            self._parentId = decodedParentId
            self._groupId = decodedGroupId
        }
    }

    // `let`: nonisolated access (Identifiable, hashing) per SE-0434.
    public let id: UUID

    public var name: String {
        get { name_.wrappedValue }
        set { name_.wrappedValue = newValue }
    }
    var name_: CRDT<String>

    public var description: String {
        get { description_.wrappedValue }
        set { description_.wrappedValue = newValue }
    }
    public var description_: CRDT<String>

    public var tags: [String] {
        get { tags_.wrappedValue }
        set { tags_.wrappedValue = newValue }
    }
    var tags_: CRDT<[String]>

    public var category: ItemListCategory {
        get { category_.wrappedValue }
        set { category_.wrappedValue = newValue }
    }
    var category_: CRDT<ItemListCategory>

    public var displayState: Int

    public var photoId: UUID? {
        get { photoId_.wrappedValue }
        set { photoId_.wrappedValue = newValue }
    }
    var photoId_: CRDT<UUID?>

    public var photos: [UUID] {
        get { photos_.wrappedValue }
        set { photos_.wrappedValue = newValue }
    }
    var photos_: CRDTDataUpdate<[UUID]>

    /// The photos the editor lists. The portrait is always the first photo, but data from before the
    /// list existed, or whose list was lost, has a `photoId` and no `photos`. The sheet shows that
    /// portrait, so the editor lists it too instead of offering to drop a photo.
    public var editorPhotos: [UUID] {
        guard photos.isEmpty, let photoId else { return photos }
        return [photoId]
    }

    public var entries: [ValueEntryModel] {
        get { entries_.wrappedValue }
        set { entries_.wrappedValue = newValue }
    }
    var entries_: CRDTDataUpdate<[ValueEntryModel]>
    
    public var parentId: UUID?
    public var diceId: UUID?
    public var groupId: UUID?

    /// The character level, or the level of a monster. What the level search and the generators read.
    public var level: Int {
        // Bounded where it is read: a package or a synced row can hold any number, which the level search and Level Up
        // would overflow on.
        get { Self.clamped(level: level_.wrappedValue) }
        set { level_.wrappedValue = Self.clamped(level: newValue) }
    }

    private static func clamped(level: Int) -> Int {
        min(max(level, levelRange.lowerBound), levelRange.upperBound)
    }
    var level_: CRDT<Int>

    /// The body height as typed: centimeters ("175"), a range ("155-200") or a size word ("Large"). The map pins read it.
    public var bodyHeight: String {
        get { bodyHeight_.wrappedValue }
        set { bodyHeight_.wrappedValue = newValue }
    }
    var bodyHeight_: CRDT<String>

    /// How the Character sees in the dark. Its map pin takes it along.
    public var vision: CharacterVision {
        get { CharacterVision(rawValue: vision_.wrappedValue) ?? .normal }
        set { vision_.wrappedValue = newValue.rawValue }
    }
    var vision_: CRDT<Int>
}

extension ValueModel: nonisolated Comparable {
    nonisolated public static func < (lhs: ValueModel, rhs: ValueModel) -> Bool {
        return assumeMainActorIsolated {
            lhs.name < rhs.name
    
        }
    }
}

// A plain conformance to the `@MainActor` protocol. See CODE_AUDIT_Edit_Save §4.1.
extension ValueModel: ItemDiffComparable {
    public func merge(_ other: ValueModel) -> ValueModel {
        let mergedCategory = category_.merged(other: other.category_)
        // Folders union their members, other categories last-writer-wins. See CODE_AUDIT_Folder §9.8.
        let mergedEntries = FolderEntryMerge.mergedEntries(category: mergedCategory.wrappedValue, local: entries_, remote: other.entries_, id: \.id, name: \.name, childId: \.childId)
        return ValueModel(
            id: id,
            name: name_.merged(other: other.name_),
            description: description_.merged(other: other.description_),
            tags: tags_.merged(other: other.tags_),
            category: mergedCategory,
            displayState: other.displayState,
            photoId: photoId_.merged(other: other.photoId_),
            photos: photos_.merged(other: other.photos_),
            entries: mergedEntries,
            parentId: other.parentId,
            diceId: other.diceId,
            groupId: other.groupId,
            level: level_.merged(other: other.level_),
            bodyHeight: bodyHeight_.merged(other: other.bodyHeight_),
            vision: vision_.merged(other: other.vision_)
        )
    }

    public func isSame(_ other: ValueModel) -> Bool {
        guard entries.count == other.entries.count else { return false }
        // By id with the entry's own comparator, as `PdfModel.isSame`: `==` includes CRDT clocks
        // that every load regenerates, and a position compare failed for a reordered list.
        // First-wins, since imported data can repeat an entry id. See CODE_AUDIT_29 §5.10.
        let otherEntriesById = Dictionary(other.entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return name == other.name &&
        description == other.description &&
        tags == other.tags &&
        category == other.category &&
        photoId == other.photoId &&
        photos_.update == other.photos_.update &&
        entries_.update == other.entries_.update &&
        parentId == other.parentId &&
        diceId == other.diceId &&
        groupId == other.groupId &&
        level == other.level &&
        bodyHeight == other.bodyHeight &&
        vision == other.vision &&
        entries.allSatisfy { otherEntriesById[$0.id]?.isSame($0) == true }
    }
}

// MARK: - Review Properties

extension ValueModel {
    @MainActor public var reviewProperties: [ReviewCustomProperty] {
        [
            ReviewCustomProperty(displayName: String(localized: "Photo", bundle: .module)) { ReviewPropertyValue(photoId: ($0 as? ValueModel)?.photoId) },
            ReviewCustomProperty(displayName: String(localized: "Dice", bundle: .module)) { ReviewPropertyValue(diceId: ($0 as? ValueModel)?.diceId) },
            ReviewCustomProperty(displayName: String(localized: "Photos", bundle: .module)) { ReviewPropertyValue(($0 as? ValueModel)?.photos.count ?? 0) },
            ReviewCustomProperty(displayName: String(localized: "Level", bundle: .module)) { ReviewPropertyValue(($0 as? ValueModel)?.level ?? ValueModel.defaultLevel) },
            ReviewCustomProperty(displayName: String(localized: "Body Height", bundle: .module)) { ReviewPropertyValue(($0 as? ValueModel)?.bodyHeight ?? "") },
            ReviewCustomProperty(displayName: String(localized: "Sight", bundle: .module)) { ReviewPropertyValue(String(localized: (($0 as? ValueModel)?.vision ?? .normal).title)) }
        ]
    }
}

extension ValueModel: ItemDuplicatable {
    /// Shared clone construction for `duplicate()` and `duplicateWithoutCopy()` —
    /// both always mint a new id and re-duplicate entries; they only differ in
    /// whether the name is renamed and whether `parentId`/`groupId` carry over.
    /// See CODE_AUDIT_Character §9.18.
    private func cloned(name: String, parentId: UUID?, groupId: UUID?) -> ValueModel {
        ValueModel(id: UUID(), name: name, description: description, tags: tags, category: category, displayState: displayState, photoId: photoId, photos: photos, entries: entries.map { $0.duplicate() }, parentId: parentId, diceId: diceId, groupId: groupId, level: level, bodyHeight: bodyHeight, vision: vision)
    }

    public func duplicate() -> ValueModel {
        cloned(name: duplicateName(from: name), parentId: nil, groupId: nil)
    }

    public func duplicateWithoutCopy() -> ValueModel {
        cloned(name: name, parentId: parentId, groupId: groupId)
    }

    public func duplicateSubValueIds() -> [UUID] {
        entries.compactMap { $0.valueId }
    }
}


extension ValueModel: nonisolated ItemDataAccessible {
    public var fileUrl: FileUrl? {
        get { nil }
        set(newValue) {}
    }

    nonisolated public static var empty: ValueModel { empty(UUID()) }
    nonisolated public static func empty(_ id: UUID) -> ValueModel {
        ValueModel(id: id, name: "", description: "", tags: [], category: .item, displayState: 0, entries: [])
    }
    nonisolated public static let typeId: NetworkModules = .value

    public func copy() -> ValueModel {
        ValueModel(id: id, name: name_, description: description_, tags: tags_, category: category_, displayState: displayState, photoId: photoId_, photos: photos_, entries: entries_, parentId: parentId, diceId: diceId, groupId: groupId, level: level_, bodyHeight: bodyHeight_, vision: vision_)
    }

    public func filter(filter: String, includeEntries: Bool) -> Bool {
        guard !filter.isEmpty else { return true }
        guard !(name.localizedStandardContains(filter) || description.localizedStandardContains(filter)) else { return true }
        guard includeEntries, specialCategory == false else { return false }
        return entries.contains {
            $0.filter(with: filter)
        }
    }

    public func isEqual(other: ValueModel) -> Bool {
        self == other
    }

    public var isGroupHiddenToggle: Bool {
        get { isGroupHidden }
        set {
            if newValue {
                displayState = DisplayStateMask.groupHidden.set(on: displayState)
            } else {
                displayState = DisplayStateMask.groupHidden.reset(on: displayState)
            }
        }
    }

    @MainActor public func replace(with model: ValueModel) -> Bool {
        guard self != model else { return false }
        name_ <=> model.name_
        description_ <=> model.description_
        tags_ <=> model.tags_
        category_ <=> model.category_
        displayState <=> model.displayState
        photoId_ <=> model.photoId_
        photos_ <=> model.photos_
        entries_ <=> model.entries_
        parentId <=> model.parentId
        diceId <=> model.diceId
        groupId <=> model.groupId
        level_ <=> model.level_
        bodyHeight_ <=> model.bodyHeight_
        vision_ <=> model.vision_
        return true
    }

    public subscript(id: UUID) -> ValueEntryModel {
        get {
            // A formula that names the level links to the Character itself: there is no entry for it.
            if id == CharacterLevelLink.entryId {
                return ValueEntryModel(id: id, name: String(localized: "Level", bundle: .module), type: .number, value: String(level))
            }
            guard let index = entries.firstIndex(where: { $0.id == id }) else { return .empty(id) }
            return entries[index]
        }
        set {
            guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
            entries[index] = newValue
        }
    }
}

// See CODE_AUDIT_EditItem §9.5 — lets `EditController`'s orphan-handling trio
// (`isOrphanedHidden`/`willRepairOrphan`/`willRestore`) use the shared
// `GroupableModel`-constrained default in `EditControllable` instead of its own copy.
extension ValueModel: nonisolated GroupableModel {}

extension ValueModel {
    public var traits: CharacterTraits {
        CharacterTraits(level: level, bodyHeight: bodyHeight, vision: vision)
    }
}

extension ValueModel: nonisolated Codable {
    enum CodingKeys: CodingKey {
        case _id
        case _name_
        case _description_
        case _tags_
        case _category_
        case _displayState
        case _photoId_
        case _photos_
        case _entries_
        case _parentId
        case _diceId
        case _groupId
        case _level_
        case _bodyHeight_
        case _vision_
    }

    nonisolated public final func encode(to encoder: Encoder) throws {
        try encoder.encodeOnMainActor { encoder in
            var container: KeyedEncodingContainer<ValueModel.CodingKeys> = encoder.container(keyedBy: ValueModel.CodingKeys.self)

            try container.encode(self.id, forKey: ValueModel.CodingKeys._id)
            try container.encode(self._name_, forKey: ValueModel.CodingKeys._name_)
            try container.encode(self._description_, forKey: ValueModel.CodingKeys._description_)
            try container.encode(self._tags_, forKey: ValueModel.CodingKeys._tags_)
            try container.encode(self._category_, forKey: ValueModel.CodingKeys._category_)
            try container.encode(self._displayState, forKey: ValueModel.CodingKeys._displayState)
            try container.encode(self._photoId_, forKey: ValueModel.CodingKeys._photoId_)
            try container.encode(self._photos_, forKey: ValueModel.CodingKeys._photos_)
            try container.encode(self._entries_, forKey: ValueModel.CodingKeys._entries_)
            try container.encodeIfPresent(self._parentId, forKey: ValueModel.CodingKeys._parentId)
            try container.encodeIfPresent(self._diceId, forKey: ValueModel.CodingKeys._diceId)
            try container.encodeIfPresent(self._groupId, forKey: ValueModel.CodingKeys._groupId)
            try container.encode(self._level_, forKey: ValueModel.CodingKeys._level_)
            try container.encode(self._bodyHeight_, forKey: ValueModel.CodingKeys._bodyHeight_)
            try container.encode(self._vision_, forKey: ValueModel.CodingKeys._vision_)
    
        }
    }
}

extension ValueModel: nonisolated Equatable, nonisolated Hashable {
    nonisolated public static func == (lhs: ValueModel, rhs: ValueModel) -> Bool {
        return assumeMainActorIsolated {
            lhs.id == rhs.id && lhs.isSame(rhs) && lhs.displayState == rhs.displayState
    
        }
    }

    nonisolated public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
