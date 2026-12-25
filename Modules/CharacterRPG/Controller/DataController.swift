// @copyright André Trettin

import CoreRPG
import Foundation
import CoreData

struct DataController: DataPersistenceControllable {
    @MainActor init(context: NSManagedObjectContext, token: String) {
        self.dataController = CoreDataController<ValueModel, RPGValue>(context: context, relationshipKeyPaths: ["entries", "photos"])
        self.token = token
    }
    
    let dataController: CoreDataController<ValueModel, RPGValue>
    let token: String
}

extension DataController: CoreDataSnapshotPersistable {
    // MARK: managed object -> snapshot (context queue)
    
    @Sendable
    func mapSnapshot(_ model: RPGValue, token: String) -> ValueSnapshot {
        ValueSnapshot(
            id: repairedUuid(of: model, at: \.uuid),
            name: CRDT(wrappedValue: model.name ?? ""),
            description: CRDT(wrappedValue: model.information ?? ""),
            tags: CRDT(string: model.tags ?? "", defaultValue: tags(from: model.tags)),
            category: CRDT(string: model.valueCategory ?? "", defaultValue: ValueModel.defaultCategory),
            displayState: Int(model.displayState),
            photoId: CRDT(string: model.photoUUID ?? "", defaultValue: nil),
            photos: CRDTDataUpdate(wrappedValue: model.photoIds.compactMap { $0.uuid }, update: CRDT(string: model.photosUpdate ?? "", defaultValue: UUID())),
            entries: CRDTDataUpdate(wrappedValue: model.entriesModel.map { map($0) }, update: CRDT(string: model.entriesUpdate ?? "", defaultValue: UUID())),
            parentId: model.parentUUID,
            diceId: model.diceUUID,
            groupId: model.groupUUID,
            // Rows stored before these properties existed hold no text.
            level: model.level.flatMap { $0.isEmpty ? nil : CRDT(string: $0, defaultValue: ValueModel.defaultLevel) }
                ?? .unset(ValueModel.defaultLevel),
            bodyHeight: model.bodyHeight.flatMap { $0.isEmpty ? nil : CRDT(string: $0, defaultValue: ValueModel.defaultBodyHeight) }
                ?? .unset(ValueModel.defaultBodyHeight),
            vision: model.vision.flatMap { $0.isEmpty ? nil : CRDT(string: $0, defaultValue: CharacterVision.normal.rawValue) }
                ?? .unset(CharacterVision.normal.rawValue)
        )
    }
    
    // MARK: snapshot -> managed object (context queue)
    
    @Sendable
    func applySnapshot(_ snapshot: ValueSnapshot, into model: RPGValue) {
        model.uuid <=> snapshot.id
        model.name <=> snapshot.name.rawValue
        model.information <=> snapshot.description.rawValue
        model.tags <=> snapshot.tags.rawValue
        model.valueCategory <=> snapshot.category.rawValue
        model.displayState <=> Int32(clamping: snapshot.displayState)
        model.photoUUID <=> snapshot.photoId.rawValue
        unequalSet(lhs: &model.photosUpdate, rhs: snapshot.photos.$update.rawValue) {
            model.photoIds = model.syncEntries(
                incoming: snapshot.photos.wrappedValue,
                current: model.photoIds,
                childId: { $0 },
                map: { uuid, entry, index in
                    entry.uuid = uuid
                    entry.index = Int16(clamping: index)
                }
            )
        }
        unequalSet(lhs: &model.entriesUpdate, rhs: snapshot.entries.$update.rawValue) {
            model.entriesModel = model.syncEntries(
                incoming: snapshot.entries.wrappedValue,
                current: model.entriesModel,
                childId: { $0.id },
                map: { self.map($0, into: $1, index: $2) }
            )
        }
        model.parentUUID <=> snapshot.parentId
        model.diceUUID <=> snapshot.diceId
        model.groupUUID <=> snapshot.groupId
        // Empty for a value nobody has set: the row is still to be read from its sheet, see `idsWithoutTraits`.
        model.level <=> (snapshot.level.isUnset ? "" : snapshot.level.rawValue)
        model.bodyHeight <=> (snapshot.bodyHeight.isUnset ? "" : snapshot.bodyHeight.rawValue)
        model.vision <=> (snapshot.vision.isUnset ? "" : snapshot.vision.rawValue)
    }

    /// The items stored without a level or body height: from before Characters had them, from an older package or from a
    /// device that does not know them.
    func idsWithoutTraits() async throws -> [UUID] {
        try await dataController.fetchIds(emptyAnyOf: ["level", "bodyHeight"])
    }

    /// Writes level and body height into the stored rows and nothing else.
    func storeTraits(_ traits: [UUID: (level: String, bodyHeight: String)]) async throws {
        try await dataController.updateRows(uuids: Array(traits.keys)) { id, row in
            guard let traits = traits[id] else { return }
            row.level <=> traits.level
            row.bodyHeight <=> traits.bodyHeight
        }
    }


    // MARK: model <-> snapshot (MainActor)

    @MainActor
    func makeModel(from snapshot: ValueSnapshot) -> ValueModel {
        snapshot.makeModel()
    }

    @MainActor
    func makeSnapshot(from model: ValueModel) -> ValueSnapshot {
        ValueSnapshot(model)
    }

    // MARK: - ValueEntryModel
    
    private func map(_ model: [RPGValueEntry]) -> [ValueEntryModel] {
        model.sorted { $0.index < $1.index }.map { map($0) }
    }
    
    private func map(_ model: RPGValueEntry) -> ValueEntryModel {
        ValueEntryModel(
            id: repairedUuid(of: model, at: \.uuid),
            name: CRDT(wrappedValue: model.name ?? ""),
            type: CRDT(string: model.type ?? "", defaultValue: ValueEntryModel.ValueType.text),
            isGenerator: CRDT(string: model.isGenerator ?? "", defaultValue: false),
            value: CRDT(wrappedValue: model.value ?? ""),
            diceId: CRDT(string: model.diceUUID ?? "", defaultValue: nil),
            valueId: CRDT(string: model.valueUUID ?? "", defaultValue: nil)
        )
    }
    
    private func map(_ viewModel: ValueEntryModel, into valueEntry: RPGValueEntry, index: Int) {
        valueEntry.uuid <=> viewModel.id
        valueEntry.name <=> viewModel.$name.rawValue
        valueEntry.type <=> viewModel.$type.rawValue
        valueEntry.isGenerator <=> viewModel.$isGenerator.rawValue
        valueEntry.value <=> viewModel.$value.rawValue
        valueEntry.index <=> Int16(clamping: index)
        valueEntry.diceUUID <=> viewModel.$diceId.rawValue
        valueEntry.valueUUID <=> viewModel.$valueId.rawValue
    }
}
