// @copyright André Trettin

import Foundation

@MainActor @Observable
public final class SheetModel: Identifiable, Sendable, Equatable, Hashable {
    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
    
    public init(id: UUID = UUID(), source: ItemRowModel, destination: ItemRowModel? = nil, linkNumber: Int? = nil, level: Int = 0, type: SheetModelType = .item, isShown: Bool = true, isFolded: Bool = false, isShareable: Bool = true, canAdd: Bool = true, editType: SheetModelEditType = .none, showHeader: Bool = true, name: String, description: String, inlineEntries: [SheetModel] = [], entries: [SheetModel]) {
        self.id = id
        self.source = source
        self.destination = destination ?? source
        self.linkNumber = linkNumber
        self.level = level
        self.sheetType = type
        self.isShown = isShown
        self.isFolded = isFolded
        self.isShareable = isShareable
        self.name = name
        self.description = description
        self.inlineEntries = inlineEntries
        self.entries = entries

        self.canAdd = canAdd
        self.editType = editType
        self.showHeader = showHeader
        // A row created while a search is active (or any later reconcile) restores to the state it
        // was created with. See CODE_AUDIT_26 §5.62.
        self.lastIsShown = isShown
    }

    /// Stable identity for this occurrence in a sheet tree.
    ///
    /// Domain identifiers are deliberately not used: the same item can appear in
    /// multiple branches, while mutable sources such as inline media can change
    /// without replacing the occurrence.
    public let id: UUID
    
    public var source: ItemRowModel
    public var destination: ItemRowModel
    /// The occurrence number from the source markdown link, when this sheet was
    /// materialized from linked text.
    public var linkNumber: Int?
    public var level: Int

    public var sheetType: SheetModelType
    public var isShown: Bool
    public var lastIsShown: Bool = false
    public var isHidden: Bool = false
    public var isFolded: Bool = false
    public var isShareable: Bool = true
    
    public var name: String
    public var description: String
            
    public var inlineEntries: [SheetModel]
    public var entries: [SheetModel]
        
    // MARK: Editor
    public var editType: SheetModelEditType
    public var isEditing: Bool = false
    public var hasChanged: Bool = false
    public var note: SheetEntryNote?

    // MARK: - AI streaming generation
    public var aiPreviewEntry: SheetModel?
    public var aiGeneratedEntries: [SheetModel] = []
    /// The running extraction's drafts by position; `nil` where the user took a draft over or
    /// deleted it, so a later snapshot does not bring it back. See CODE_AUDIT_31 §5.29.
    @ObservationIgnored public var aiDraftSlots: [SheetModel?] = []

    // MARK: Generated answer preview
    public var isGeneratedAnswer: Bool = false
    public var isGeneratedSelected: Bool = false
    public var isGeneratedHidden: Bool = false

    // MARK: Selection
    /// Exclusive row selection across the SheetModel tree, managed by SheetRootModel.setSelected(_:parent:).
    /// Drives the selection border and feeds the FocusedValues-based menu-bar wiring.
    /// Distinct from `isGeneratedAnswer`/`isGeneratedSelected` — do not conflate.
    public var isSelected: Bool = false

    // MARK: Import review
    /// Entry-version review is intentionally independent from normal row selection and
    /// generated-answer selection. It is populated only for structured import sheets.
    var entryReviewModel: SheetEntryReviewModel?
    var isReviewPlaceholder: Bool = false

    public var canAdd: Bool
    /// Whether the viewer shows the name row and the description. A character or an adventure
    /// can hide them with its display state.
    public var showHeader: Bool

    /// The name row and the description: always in the editor, in the viewer only with a header.
    func showsHeaderRows(isEditor: Bool) -> Bool {
        showHeader || isEditor
    }

    /// The module's own inline rows (an audio's playback control, a photo, a PDF). They show
    /// without the header too: a sheet in a game is viewed, not edited, and a character or
    /// adventure that hides its header still shows its inline rows.
    var showsInlineRows: Bool {
        !isFolded && !inlineEntries.isEmpty
    }

    func filter(searchText: String, shouldRestoreState: Bool = false) -> Bool {
        var hasResult: Bool = false
        entries.forEach {
            let subResult = $0.filter(searchText: searchText, shouldRestoreState: shouldRestoreState)
            hasResult = hasResult || subResult
        }
        if searchText.isEmpty {
            isHidden = false
            // Only restore state when clearing an active search
            if shouldRestoreState {
                isShown = lastIsShown
            }
        } else {
            // During search: first restore to original state, then expand if needed
            // This ensures we start from the saved state for each search query change
            isShown = lastIsShown

            // Set isHidden based on match
            let result = name.localizedStandardContains(searchText) || description.localizedStandardContains(searchText)
            isHidden = !result && !hasResult

            // If any child matches, expand this entry to show the matching child
            if hasResult {
                isShown = true
            }
        }
        return !isHidden
    }
    
    public static var empty: SheetModel {
        SheetModel(source: .empty, level: 0, name: "", description: "", entries: [])
    }
    
    public static func == (lhs: SheetModel, rhs: SheetModel) -> Bool {
        lhs.id == rhs.id
    }
}

public enum SheetModelEditType: Equatable, Hashable, Sendable, CaseIterable, Identifiable {
    case none
    case number
    case decimal
    case selection
    case text

    public var id: Self { self }
    
    var isEditable: Bool {
        self != .none
    }
    
    var icon: String {
        switch self {
            case .text: "doc.text"
            case .number: "textformat.12"
            case .decimal: "number"
            case .selection: "checkmark.square"
            case .none: ""
        }
    }

    var localizedTitle: LocalizedStringResource {
        switch self {
        case .text: LocalizedStringResource("Text", bundle: .module)
        case .number: LocalizedStringResource("Number", bundle: .module)
        case .decimal: LocalizedStringResource("Decimal", bundle: .module)
        case .selection: LocalizedStringResource("Selection", bundle: .module)
        case .none: LocalizedStringResource("None", bundle: .module)
        }
    }
}

public enum SheetModelType: Equatable, Hashable, Sendable {
    // general
    case item
    case group // only for character module to simulate folders

    // module specific
    case audio
    case dice
    case pdf
    case photo
    case space
    case weather
}

public enum SheetInsertionPosition: Equatable, Hashable, Sendable {
    case end
    case after(UUID)
}

public extension SheetModel {
    /// Takes the linked sheets of `fresh`, built from the entry's current text, when the links
    /// changed; `false` when they are the same, and the open sheets are kept. An entry's update
    /// refreshed only the sheets it had, so a link added to or removed from its text never
    /// showed or left. See CODE_AUDIT_31 §5.53.
    @discardableResult
    func adoptLinkedSheets(of fresh: SheetModel) -> Bool {
        func keys(_ sheets: [SheetModel]) -> [String] {
            sheets.map { "\($0.source.typeId.rawValue)|\($0.source.itemId)|\($0.source.entryId?.uuidString ?? "")|\($0.linkNumber ?? -1)" }
        }
        guard keys(entries) != keys(fresh.entries) else { return false }
        entries = fresh.entries
        return true
    }
}
