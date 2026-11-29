// @copyright André Trettin

import CoreRPG
import Foundation
import os.log
import DiceRPG
import PdfRPG

struct ExportController: Sendable {
    @MainActor init(diceRoot: DiceRootModel, pdfRoot: PdfRootModel, itemController: ItemController, rootManagerBox: TableGenerationRootManagerBox) {
        self.diceRoot = diceRoot
        self.pdfRoot = pdfRoot
        self.itemController = itemController
        self.rootManagerBox = rootManagerBox
        self.exportModel = ExportModel()
    }

    let exportModel: ExportModel
    let diceRoot: DiceRootModel
    let pdfRoot: PdfRootModel
    let itemController: ItemController
    /// The app's root manager once `TableRootModel.setUp` ran: how a link into a module TableRPG
    /// does not depend on (a Foundry result image is a Photo link) is exported. See CODE_AUDIT_30 §5.9.
    let rootManagerBox: TableGenerationRootManagerBox

    /// Modules whose items an entry link takes along through the root manager. Only modules
    /// that never link back to a Table: their exporters cannot recurse into this one.
    static let linkedLeafModules: Set<NetworkModules> = [.photo, .audio, .weather]
}

extension ExportController: ExportModelBacked {
    var itemControllable: any ItemControllable { itemController }

    public func exportingAll() -> ItemModuleIds {
        var allIds = diceRoot.exportControllable.exportingAll()
        allIds.merge(other: pdfRoot.exportControllable.exportingAll())
        allIds.merge(other: ItemModuleIds(dictionary: [itemController.config.module: itemController.itemDataModel.items.filter { itemController.itemSync(for: $0)?.isHidden != true }]))

        return allIds
    }
    
    @MainActor public func exporting(itemIds: ItemModuleIds) -> ItemModuleIds {
        var diceIds: Set<UUID> = []
        var pdfIds: Set<UUID> = []
        var leafIds: [NetworkModules: Set<UUID>] = [:]
        let rootManager = rootManagerBox.rootManager

        let results = bfsExportResults(seedIds: itemIds.ids[itemController.config.module, default: []]) { id in
            guard let item = itemController.itemSync(for: id) else { return nil }

            if let diceId = item.diceId, diceRoot.linkControllable.validateLink(itemId: diceId) {
                diceIds.insert(diceId)
            }

            if item.specialCategory {
                return item.entries.compactMap { entryId in
                    itemController.itemSync(for: entryId.childId) != nil ? entryId.childId : nil
                }
            }

            var childIds: [UUID] = []
            let links = item.entries.flatMap { entry in
                LinkReplaceController.links(for: entry.content)
            }

            links.forEach {
                switch $0.module {
                case .dice:
                    if diceRoot.linkControllable.validateLink(itemId: $0.itemId) {
                        diceIds.insert($0.itemId)
                    }
                case .pdf:
                    if pdfRoot.linkControllable.validateLink(itemId: $0.itemId) {
                        pdfIds.insert($0.itemId)
                    }
                case .table:
                    if itemController.itemSync(for: $0.itemId) != nil {
                        childIds.append($0.itemId)
                    }
                case let module where Self.linkedLeafModules.contains(module):
                    if let root = rootManager?.rootModel(for: module), root.linkControllable.validateLink(itemId: $0.itemId) {
                        leafIds[module, default: []].insert($0.itemId)
                    }
                default:
                    Logger.exportController.error("Table \(item.name, privacy: .private) export is not handling link \($0.markDown, privacy: .private)")
                }
            }
            return childIds
        }

        var allIds = finalizeExportResults(results, into: itemIds)
        let newDiceIds = diceRoot.exportControllable.exporting(ids: diceIds)
        allIds.merge(other: newDiceIds)
        let newPdfIds = pdfRoot.exportControllable.exporting(ids: pdfIds)
        allIds.merge(other: newPdfIds)
        for (module, ids) in leafIds {
            if let root = rootManager?.rootModel(for: module) {
                allIds.merge(other: root.exportControllable.exporting(ids: ids))
            }
        }
        return allIds
    }
}
