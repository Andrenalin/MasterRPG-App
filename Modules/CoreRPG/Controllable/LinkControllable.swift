// @copyright André Trettin

import SwiftUI
import os.log

public enum LinkType: String, Equatable, Hashable, Sendable, CaseIterable {
    case play
    case remove
    case roll
    case share
    case show
    case favorite
    case generate
    
    var localizedTitle: LocalizedStringResource {
        switch self {
        case .play: LocalizedStringResource("Play", bundle: .module)
        case .remove: LocalizedStringResource("Remove", bundle: .module)
        case .roll: LocalizedStringResource("Roll", bundle: .module)
        case .share: LocalizedStringResource("Share", bundle: .module)
        case .show: LocalizedStringResource("Show", bundle: .module)
        case .favorite: LocalizedStringResource("Favorite", bundle: .module)
        case .generate: LocalizedStringResource("Generate", bundle: .module)
        }
    }
    
    var title: String {
        String(localized: localizedTitle)
    }
    
    var icon: String {
        switch self {
        case .play: "play.fill"
        case .remove: "trash.fill"
        case .roll: "dice.fill"
        case .share: "square.and.arrow.up.fill"
        case .show: "eye.fill"
        case .favorite: "star.fill"
        case .generate: "gear"
        }
    }
    
    public var linkNumberAddition: Int {
        switch self {
        case .play: 200
        case .remove: 300
        case .roll: 400
        case .share: 500
        case .show: 600
        case .favorite: 700
        case .generate: 800
        }
    }
}

public protocol LinkControllable: Sendable {
    var itemControllable: any ItemControllable { get }


    // MARK: - Handle Link
    @MainActor func handleTextLink(url: URL, in text: String, shareResult: ShareValueResult?, toggler: ((UUID, NetworkModules) async -> Void)?, editAction: ((ItemRowModel) -> Bool)?) -> String
    
    @MainActor func toggleTextLink(linkNumber: Int, itemId: UUID, entryId: UUID?, command: String?, in text: String, shareResult: ShareValueResult?, toggler: ((UUID, NetworkModules) async -> Void)?, editAction: ((ItemRowModel) -> Bool)?) -> String
    
    @MainActor func toggleLink(module: NetworkModules, linkNumber: Int, itemId: UUID, entryId: UUID?, command: String?) -> String
    @MainActor func toggleLink(linkNumber: Int, itemId: UUID, entryId: UUID?, command: String?) -> String
    
    // MARK: Generate Links
    @MainActor func generateLink(linkNumber: Int, itemId: UUID, entryId: UUID?) -> String

    // MARK: Repair
    @MainActor func repairLink(_ link: LinkReplaceModel, for content: String, for categories: [ItemListCategory]) -> String
    @MainActor func repairLinks(_ links: [LinkReplaceModel], in content: String) -> String

    // MARK: Validate
    @MainActor func validateLinks(reportModel: ValidateRepairModel) async
    @MainActor func validateLinks(on itemId: UUID)

    // Link
    @MainActor func link(for name: String, entryName: String?) -> String?
    @MainActor func name(for id: UUID, entryId: UUID?) -> String
        
    // Collect Links
    @MainActor func collectLinks(of module: NetworkModules, from itemId: UUID) -> [UUID]

    // Links of an unsaved item
    @MainActor func links(for item: any ItemDataAccessible) -> [LinkRegisterModel]
}

// MARK: - generate Links

public extension LinkControllable {
    @MainActor
    func generateLink(item: ItemRowTreeModel) -> String {
        generateLink(linkNumber: 0, itemId: item.model.itemId, entryId: item.model.entryId)
    }

    @MainActor
    func generateLink(model: ItemRowModel) -> String {
        generateLink(linkNumber: 0, itemId: model.itemId, entryId: model.entryId)
    }

    @MainActor
    func generateLink(itemId: UUID) -> String {
        generateLink(linkNumber: 0, itemId: itemId, entryId: nil)
    }

    @MainActor
    func generateLink(linkNumber: Int, itemId: UUID, entryId: UUID?) -> String {
        guard let entryId else { return itemControllable.itemOrEmpty(for: itemId).url(linkNumber: linkNumber) }
        return itemControllable.itemOrEmpty(for: itemId).url(linkNumber: linkNumber, entryId: entryId)
    }

    @MainActor
    func generateLinks(itemId: UUID, into content: String) async -> String {
        generateLinks(itemId: itemId, entryId: nil, into: content)
    }

    @MainActor
    func generateLinks(itemId: UUID, entryId: UUID? = nil, into content: String) -> String {
        let link: String = generateLink(linkNumber: 0, itemId: itemId, entryId: entryId)
        if content.contains(link) {
            return content.replacing(link, with: "")
        }
        return content + "\(link)"
    }
    
    @MainActor
    func generateLinkAdr(linkNumber: Int, itemId: UUID, entryId: UUID?) -> String {
        guard let entryId else { return itemControllable.itemOrEmpty(for: itemId).urlAdr(linkNumber: linkNumber) }
        return itemControllable.itemOrEmpty(for: itemId).urlAdr(linkNumber: linkNumber, entryId: entryId)
    }
    
    @MainActor
    func specialLink(linkType: LinkType, linkNumber: Int, itemId: UUID, entryId: UUID?) -> String {
        let linkNumber = linkNumber >= 100 ? linkNumber : linkType.linkNumberAddition + linkNumber
        let urlAdr = generateLinkAdr(linkNumber: linkNumber, itemId: itemId, entryId: entryId)
        return "[\(linkType.title)](\(urlAdr)/\(linkType.rawValue))"
    }
}

// MARK: - Handle Links

public extension LinkControllable {
    @MainActor
    func handleTextLink(url: URL, in text: String, shareResult: ShareValueResult?, toggler: ((UUID, NetworkModules) async -> Void)?, editAction: ((ItemRowModel) -> Bool)?) -> String {
        let module = url.moduleIdentifier
        guard module == itemControllable.config.module else { return text }

        guard let itemId = url.itemId else { return text }
        guard let brokenLink = brokenTextLinkToggle(url: url, itemId: itemId, entryId: nil, in: text) else {
            let linkText = toggleTextLink(linkNumber: url.linkNumber, itemId: itemId, entryId: url.childId, command: url.commandKey, in: text, shareResult: shareResult, toggler: toggler, editAction: editAction)
            return linkText
        }
        return brokenLink
    }
    
}

// MARK: - Toggle Links

public extension LinkControllable {
    @MainActor
    func toggleLink(linkNumber: Int, itemId: UUID, entryId: UUID?, command: String?) -> String {
        let item = itemControllable.itemOrEmpty(for: itemId)
        if let entryId, let entry = item.entries.first(where: { $0.id == entryId }) {
            return entry.linkContent()
        } else {
            return item.description
        }
    }
    
    @MainActor
    func toggleLink(module: NetworkModules, linkNumber: Int, itemId: UUID, entryId: UUID?, command: String?) -> String {
        toggleLink(linkNumber: linkNumber, itemId: itemId, entryId: entryId, command: command)
    }
    
    @MainActor
    func brokenTextLinkToggle(url: URL, itemId: UUID, entryId: UUID?, in text: String) -> String? {
        guard !validateLink(itemId: itemId, entryId: entryId) else { return nil }
        // "(address)" with its parentheses: the bare address is a prefix of the item's entry
        // links and sits inside the markdown, so the note landed inside a link.
        // See CODE_AUDIT_30 §5.15.
        return text.toggleLink(url: "(\(url.absoluteString))", with: "🚨 \(String(localized: itemControllable.config.module.localizedTitle)) \(String(localized: "Link is broken", bundle: .module))")
    }

    /// The `.remove`/`.show` command handling shared byte-for-byte by every module's
    /// `toggleTextLink`. Returns the text to return immediately if `command` was one of
    /// these two; `nil` if the caller should keep dispatching (`.share`, or a
    /// module-specific command like Audio's `.play`). See CODE_AUDIT_Link.md §9.3 —
    /// extracted to stop this block from being hand-copied (and drifting, as the
    /// `generateLink`/share-guard bugs it once masked showed) into 9 module files.
    @MainActor
    func standardCommand(linkNumber: Int, itemId: UUID, entryId: UUID?, command: String, in text: String, toggler: ((UUID, NetworkModules) async -> Void)?) -> String? {
        if command == LinkType.remove.rawValue {
            let url = generateLink(linkNumber: linkNumber - LinkType.remove.linkNumberAddition, itemId: itemId, entryId: entryId)
            return text.toggleLink(url: url, with: name(for: itemId, entryId: entryId), remove: true)
        }
        if command == LinkType.show.rawValue {
            LinkActionTasks.run {
                await toggler?(itemId, itemControllable.config.module)
            }
            return text
        }
        return nil
    }

    /// The toggler auto-trigger (fires once, when an item-level link with no explicit
    /// `editAction` is first expanded) plus the trailing "remove" affordance, shared by
    /// every module's `toggleTextLink` else-branch. Each module still assembles its own
    /// `result` string with its own ordering/detail text — only this common tail is
    /// centralized. `removeActionSpacing` defaults to the majority modules' leading
    /// space; pass `""` for the modules that render without one (Space, Weather), so
    /// this refactor changes zero modules' rendered output. See CODE_AUDIT_Link.md §9.3.
    @MainActor
    func autoToggleAndRemoveAction(linkNumber: Int, itemId: UUID, entryId: UUID?, toggler: ((UUID, NetworkModules) async -> Void)?, editAction: ((ItemRowModel) -> Bool)?, removeActionSpacing: String = " ") -> String {
        if let toggler, entryId == nil, editAction == nil {
            LinkActionTasks.run {
                await toggler(itemId, itemControllable.config.module)
            }
        }
        let editLine = editAction?(ItemRowModel(itemId: itemId, entryId: entryId, typeId: itemControllable.config.module)) ?? false
        return editLine ? "\(removeActionSpacing)\(specialLink(linkType: .remove, linkNumber: linkNumber, itemId: itemId, entryId: entryId))" : ""
    }

    /// The share/show/description/remove-action assembly shared by every module's
    /// `toggleTextLink` no-command branch — only the description text and its exact spacing
    /// vary per module (Photo/Space share this verbatim; Pdf/Dice/Weather diverge enough,
    /// e.g. entry-content lookup or a roll link, to keep their own inline assembly rather
    /// than adopt this). `descriptionSpacing`/`removeActionSpacing` default to the majority
    /// modules' leading space; pass `""` for the modules that render without one, so adopting
    /// this changes zero modules' rendered output. See CODE_AUDIT §9.2.
    @MainActor
    func standardToggleResult(
        linkNumber: Int,
        itemId: UUID,
        entryId: UUID?,
        in text: String,
        shareResult: ShareValueResult?,
        toggler: ((UUID, NetworkModules) async -> Void)?,
        editAction: ((ItemRowModel) -> Bool)?,
        description: String,
        descriptionSpacing: String = " ",
        removeActionSpacing: String = " "
    ) -> String {
        let sendAction = ((shareResult?.showGame ?? false) && shareResult?.networkActions != nil) ? specialLink(linkType: .share, linkNumber: linkNumber, itemId: itemId, entryId: entryId) : ""
        let showAction = toggler != nil ? specialLink(linkType: .show, linkNumber: linkNumber, itemId: itemId, entryId: entryId) : ""
        let removeAction = autoToggleAndRemoveAction(linkNumber: linkNumber, itemId: itemId, entryId: entryId, toggler: toggler, editAction: editAction, removeActionSpacing: removeActionSpacing)
        let result = "\(sendAction)\(showAction)\(descriptionSpacing)\(description)\(removeAction)"
        let url = generateLink(linkNumber: linkNumber, itemId: itemId, entryId: entryId)
        return text.toggleLink(url: url, with: result)
    }
}

// MARK: - Repair Links

public extension LinkControllable {
    @MainActor func repairLinks(_ links: [LinkReplaceModel], in content: String) -> String { content }

    /// `content` with each of `links` that points into this module repaired, in all categories.
    /// What `repairLinks` does for a module whose content links to no other module. See
    /// CODE_AUDIT §9.9.
    @MainActor func repairingOwnModuleLinks(_ links: [LinkReplaceModel], in content: String) -> String {
        links.reduce(content) { result, link in
            repairLink(link, for: result, for: [.all])
        }
    }

    @MainActor func repairLink(_ link: LinkReplaceModel, for content: String, for categories: [ItemListCategory]) -> String {

        guard link.module == itemControllable.config.module else { return content }
        guard !validateLink(itemId: link.itemId, entryId: link.entryId) else { return content }
        // Every replacement targets the link as the text holds it (`originalMarkDown`): with a
        // stale stored number the renumbered `markDown` is not in the text. See CODE_AUDIT_30 §5.15.

        Logger.linkController.info("\(itemControllable.config.module.token, privacy: .public) \(link.markDown, privacy: .private) is gone")

        if let entryId = link.entryId {
            // A moved entry keeps its id: follow it to the item that holds it now (a group, or the
            // item the group belongs to), before falling back to the entry's name.
            if let owner = itemControllable.itemDataModel.items.lazy
                .compactMap({ itemControllable.itemSync(for: $0) })
                .first(where: { $0.entries.contains { $0.id == entryId } }) {
                return content.replacing(link.originalMarkDown, with: owner.url(linkNumber: link.linkNumber, entryId: entryId))
            }

            // Is item available for the entry? If not recovery not possible
            guard let model = itemControllable.itemSync(for: link.itemId) else {
                Logger.linkController.warning("\(itemControllable.config.module.token, privacy: .public) \(link.markDown, privacy: .private) cannot recover entry because item is missing.")
                return content.replacing(link.originalMarkDown, with: link.name)
            }

            guard let entry = model.entries.first(where: { model.urlName(entryId: $0.id) == link.name }) else {
                Logger.linkController.warning("\(itemControllable.config.module.token, privacy: .public) \(link.markDown, privacy: .private) cannot recover entry because entry name is missing.")
                return content.replacing(link.originalMarkDown, with: link.name)
            }
            return content.replacing(link.originalMarkDown, with: model.url(linkNumber: link.linkNumber, entryId: entry.id))
        } else {
            let all = categories.contains(.all)
            var items: [(any ItemDataAccessible, Int)] = []
            for itemId in itemControllable.itemDataModel.items {
                if let model = itemControllable.itemSync(for: itemId), let index = all ? 0 : categories.firstIndex(of: model.category) {
                    items.append((model, index))
                }
            }
            items.sort { $0.1 < $1.1}

            guard let newItem = items.first(where: { $0.0.urlName() == link.name })?.0 else {
                Logger.linkController.warning("\(itemControllable.config.module.token, privacy: .public) \(link.markDown, privacy: .private) cannot recover item because it is missing.")
                return content.replacing(link.originalMarkDown, with: link.name)
            }

            return content.replacing(link.originalMarkDown, with: newItem.url(linkNumber: link.linkNumber))
        }
    }
}

// MARK: - Validate Links

public extension LinkControllable {
    @MainActor func validateLinks(reportModel: ValidateRepairModel) async {
        reportModel.update(phase: .validateLinks)
        for inspectedId in itemControllable.itemDataModel.items {
            reportModel.increaseCurrent()
            await Task.yield()
            guard !Task.isCancelled else { return }
            validateLinks(on: inspectedId)
        }
    }

    @MainActor func validateLinks(on itemId: UUID) {}

    /// Repairs the links of item `itemId` with `repair`, which returns the repaired copy of the
    /// item it is given, or `nil` to leave it alone. Link repair follows deletes, entry moves and
    /// Validate, which are permanent, so the library copy is repaired and persisted also during a
    /// game; a loaded game copy is repaired in game memory on its own, keeping its session state.
    /// The register is rebuilt from the library value: it describes the library. Repairing only
    /// the game copy (memory-only) while resetting the register left the library with dead links
    /// the register no longer listed, so nothing repaired them later.
    /// Returns the repaired library value. See CODE_AUDIT_Edit_Save §5.18.
    @discardableResult
    @MainActor func repairItemLinks<Model: ItemDataAccessible & ItemDiffComparable & ItemLinkRegistrable & ModelType>(
        itemId: UUID,
        as _: Model.Type,
        _ repair: (Model) -> Model?
    ) -> Model? {
        let library = itemControllable.itemSync(for: itemId, noGame: true) as? Model
        var repairedLibrary: Model?
        if let library, !library.isHidden, let repaired = repair(library) {
            if !repaired.isSame(library) {
                Logger.linkController.info("\(itemControllable.config.module.token, privacy: .public): \(repaired.name, privacy: .private) will be replaced from repairing links.")
                itemControllable.replace(model: repaired, isInsert: false, forceSave: true, syncGameMemory: false)
            }
            resetLinkRegister(repaired)
            repairedLibrary = repaired
        }
        if let game = itemControllable.itemSync(for: itemId) as? Model,
           (game as AnyObject) !== (library as AnyObject?),
           !game.isHidden,
           let repaired = repair(game),
           !repaired.isSame(game) {
            itemControllable.replaceInGameMemory(model: repaired)
        }
        return repairedLibrary
    }

    /// Clears all registered links whose source is `item`, then re-registers `item.linkRegisterModels`.
    /// Call unconditionally inside `validateLinks(on:)` — safe no-op when the item has no links.
    @MainActor func resetLinkRegister<M: ItemLinkRegistrable>(_ item: M) {
        let register = itemControllable.linkRegisterController
        // The per-source index, not a scan of every destination's links. See CODE_AUDIT_Folder §7.3.
        register.deregister(links: register.model.sourceItems[item.id] ?? [])
        register.register(links: item.linkRegisterModels)
    }

    @MainActor func validateLink(itemId: UUID) -> Bool {
        validateLink(itemId: itemId, entryId: nil)
    }

    @MainActor func validateLink(itemId: UUID, entryId: UUID? = nil) -> Bool {
        guard let item = itemControllable.itemSync(for: itemId) else { return false }
        if let entryId {
            return item.entries.firstIndex(where: { $0.id == entryId }) != nil
        }
        return true
    }
}

// MARK: - Links

public extension LinkControllable {
    @MainActor func link(for name: String, entryName: String?) -> String? { nil }
    
    @MainActor
    func name(for id: UUID, entryId: UUID? = nil) -> String {
        if let entryId {
            guard let item = itemControllable.itemSync(for: id) else { return "" }
            return item[entryId].name
        }
        return itemControllable.nameSync(itemId: id)
    }
}

// MARK: - Collect Links

public extension LinkControllable {
    @MainActor func collectLinks(of module: NetworkModules, from itemId: UUID) -> [UUID] { [] }
}

// MARK: - Links of an unsaved item

public extension LinkControllable {
    /// All links embedded in `item`, with `item` as source. Works for items that are not
    /// in the database yet, e.g. during import review.
    @MainActor func links(for item: any ItemDataAccessible) -> [LinkRegisterModel] {
        (item as? any ItemLinkRegistrable)?.linkRegisterModels ?? []
    }
}

// MARK: - Format Inline Description

public extension LinkControllable {
    @MainActor func formatInlineDescription(description: String, entryCount: Int) -> String {
        let entriesText: String
        if entryCount == 0 {
            entriesText = String(localized: "has no entries", bundle: .module)
        } else if entryCount == 1 {
            entriesText = String(localized: "1 Entry", bundle: .module)
        } else {
            entriesText = String(localized: "\(entryCount) Entries", bundle: .module)
        }

        // An item without a description shows just its entry count.
        return description.isEmpty ? entriesText : "\(description) -- \(entriesText)"
    }
}
