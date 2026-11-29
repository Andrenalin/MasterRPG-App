// @copyright André Trettin

import CoreRPG
import CoreData
import CoreSpotlight

extension RPGPhoto: CoreDataId {}
extension RPGPhotoEntry: CoreDataId {}

extension RPGPhoto {
    var entriesModel: [RPGPhotoEntry] {
        get { RPGPhotoEntry.sortedArray(from: entries) }
        set { entries = NSSet(array: newValue) }
    }
}


extension RPGPhoto: SpotlightIndexerAttribute {
#if !os(tvOS)
    public func attributeSet() -> CSSearchableItemAttributeSet {
        let attributeSet = CSSearchableItemAttributeSet(contentType: .image)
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
