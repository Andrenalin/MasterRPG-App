// @copyright André Trettin

import CoreRPG
import SwiftUI

struct AdditionalEntryRow: View, Equatable {
    let source: ItemRowModel
    let entry: any EntryDataAccessible
    /// Pre-resolved by the caller where available — see `ViewControllable`'s
    /// doc comment / CODE_AUDIT_10 §8.1. Falls back to `itemOrEmpty` when
    /// nil, so this stays correct for any call site not yet updated.
    var resolvedModel: MapModel? = nil

    @Environment(MapRootModel.self) private var root

    var body: some View {
        VStack(alignment: .trailing) {
            if let entryId = source.entryId {
                HStack {
                    Toggle(isOn: isShown(entryId)) {
                        Text("Shown", bundle: .module)
                    }
                    .labelsHidden()

                    Text("Shown", bundle: .module)
                }
            }
            Text("\(pinsCounter) pins", bundle: .module)
            if missingCharacterCounter > 0 {
                Text("\(missingCharacterCounter) missing", bundle: .module)
                    .foregroundStyle(.red)
            }
        }
    }

    private var model: MapModel {
        resolvedModel ?? root.itemController.itemOrEmpty(for: source.itemId)
    }
    
    private var mapEntryModel: MapEntryModel? {
        entry as? MapEntryModel ?? model.entries.first { $0.id == source.entryId }
    }

    /// Saved and, in a running game, shared like every other change of the map.
    private func isShown(_ entryId: UUID) -> Binding<Bool> {
        Binding {
            model[entryId].isShown
        } set: { isShown in
            root.editController.setRoomShown(isShown, entryId: entryId, itemId: source.itemId)
        }
    }

    private var pinsInEntry: [MapPinModel] {
        guard let entryRect = mapEntryModel?.rect else { return [] }
        return model.mapPins.filter { entryRect.contains($0.location) }
    }

    private var pinsCounter: Int {
        pinsInEntry.count
    }

    /// Pins without a linked character — the editor outlines them in red.
    private var missingCharacterCounter: Int {
        pinsInEntry.filter { $0.characterId == nil }.count
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.source == rhs.source
    }
}

#Preview(traits: .mockData) {
    AdditionalEntryRow(
        source: ItemRowModel(
            itemId: MapModel.previewId,
            entryId: MapEntryModel.previewId,
            typeId: .map
        ),
        entry: MapEntryModel.preview
    )
    .environment(MapRootModel.previewFixture())
}
