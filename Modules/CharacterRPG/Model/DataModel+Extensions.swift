// @copyright André Trettin

import CoreRPG
import CoreData
import CoreSpotlight

extension RPGValue: CoreDataId {}
extension RPGValueEntry: CoreDataId {}
extension RPGValuePhoto: CoreDataId {}

extension RPGValue {
    var entriesModel: [RPGValueEntry] {
        get { RPGValueEntry.sortedArray(from: entries) }
        set { entries = NSSet(array: newValue) }
    }

    // MARK: Photos

    var photoIds: [RPGValuePhoto] {
        get { RPGValuePhoto.sortedArray(from: photos) }
        set { photos = NSSet(array: newValue) }
    }
}

extension RPGValue: SpotlightIndexerAttribute {
#if !os(tvOS)
    public func attributeSet() -> CSSearchableItemAttributeSet {
        let attributeSet = CSSearchableItemAttributeSet(contentType: .text)
        attributeSet.identifier = (uuid ?? UUID()).uuidString
        attributeSet.displayName = CRDT(wrappedValue: name ?? "").wrappedValue
        attributeSet.title = CRDT(wrappedValue: name ?? "").wrappedValue
        attributeSet.textContent = CRDT(wrappedValue: information ?? "").wrappedValue
        // See CODE_AUDIT_30 §5.18.
        attributeSet.keywords = StoredTags.keywords(tags)
        return attributeSet
    }
#endif
}

extension RPGValueEntry: SpotlightIndexerAttribute {
#if !os(tvOS)
    public func attributeSet() -> CSSearchableItemAttributeSet {
        let attributeSet = CSSearchableItemAttributeSet(contentType: .text)
        attributeSet.identifier = (uuid ?? UUID()).uuidString
        attributeSet.displayName = CRDT(wrappedValue: name ?? "").wrappedValue
        attributeSet.title = CRDT(wrappedValue: name ?? "").wrappedValue
        attributeSet.textContent = CRDT(wrappedValue: value ?? "").wrappedValue
        attributeSet.relate(to: CharacterEntity.self, itemId: rpgValue?.uuid)
        return attributeSet
    }
#endif
}
