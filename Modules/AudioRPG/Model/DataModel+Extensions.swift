// @copyright André Trettin

import CoreRPG
import CoreData
import CoreSpotlight

extension RPGAudio: CoreDataId {}
extension RPGAudioEntry: CoreDataId {}

extension RPGAudio {
    var entriesModel: [RPGAudioEntry] {
        get { RPGAudioEntry.sortedArray(from: entries) }
        set { entries = NSSet(array: newValue) }
    }
}

extension RPGAudio: SpotlightIndexerAttribute {
#if !os(tvOS)
    public func attributeSet() -> CSSearchableItemAttributeSet {
        let attributeSet = CSSearchableItemAttributeSet(contentType: .text)
        attributeSet.identifier = (uuid ?? UUID()).uuidString
        attributeSet.displayName = name ?? ""
        attributeSet.title = name ?? ""
        attributeSet.textContent = information ?? ""
        // See CODE_AUDIT_30 §5.18.
        attributeSet.keywords = StoredTags.keywords(tags)
        return attributeSet
    }
#endif
}
