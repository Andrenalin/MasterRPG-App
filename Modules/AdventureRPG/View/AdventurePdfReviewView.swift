// @copyright André Trettin

#if !os(tvOS)

import CharacterRPG
import CoreRPG
import GeneratorRPG
import MapRPG
import PdfRPG
import PhotoRPG
import SwiftUI
import TableRPG

extension AdventureReviewItem.Kind {
    /// The name of the step in the review.
    var title: String {
        switch self {
        case .photo: String(localized: "Photos", bundle: .module)
        case .map: String(localized: "Maps", bundle: .module)
        case .character: String(localized: "Characters", bundle: .module)
        case .table: String(localized: "Tables", bundle: .module)
        case .entry: String(localized: "Adventure", bundle: .module)
        }
    }

    /// The name of one item of the step.
    var singularTitle: String {
        switch self {
        case .photo: String(localized: "Photo", bundle: .module)
        case .map: String(localized: "Map", bundle: .module)
        case .character: String(localized: "Character", bundle: .module)
        case .table: String(localized: "Table", bundle: .module)
        case .entry: String(localized: "Entry", bundle: .module)
        }
    }
}

extension AdventureReviewItem.Kind {
    /// The icon of the module the item belongs to.
    var systemImage: String {
        switch self {
        case .photo: NetworkModules.photo.icon
        case .map: NetworkModules.map.icon
        case .character: NetworkModules.value.icon
        case .table: NetworkModules.table.icon
        case .entry: NetworkModules.adventure.icon
        }
    }

    var color: Color {
        switch self {
        case .photo: .pink
        case .map: .green
        case .character: .orange
        case .table: .blue
        case .entry: .purple
        }
    }
}

/// One item of the review, pushed from the list: the page of the PDF with the place of the item marked, and the editor of the
/// item's module. On iOS the editor fills the screen and the page is a panel at the bottom or the trailing edge, like the
/// panels of the game screen (`PdfSidePanelLayout.edge`). Elsewhere the page is left, the editor right. The primary
/// action of the toolbar shows or hides the page. On a compact width (`AppWindowSizeModel`) editing a header or an entry hides
/// it until editing ends.
struct AdventureReviewDetailView: View {
    let model: AdventurePdfReviewModel
    let root: AdventureRootModel
    /// The item that was tapped in the list.
    let itemId: UUID

    @Environment(AppWindowSizeModel.self) private var appSizeModel
    @Environment(AppNavigationModel.self) private var appNavigationModel
#if os(iOS)
    @Environment(\.verticalSizeClass) private var verticalSizeClass
#endif
    @State private var isEditorOverlayShown = false
    @State private var viewSize = CGSize.zero

    var body: some View {
        Group {
            if let panelEdge {
                AdventureReviewItemPanel(model: model, root: root)
                    .modifier(PdfSidePanelModifier(isShown: model.isPageShown || model.isInspectorShown, edge: panelEdge) {
                        AdventureReviewSideView(model: model, root: root)
                    })
            } else {
                HStack {
                    if model.isPageShown || model.isInspectorShown {
                        AdventureReviewSideView(model: model, root: root)
                    }
                    AdventureReviewItemPanel(model: model, root: root)
                }
            }
        }
        // The size the page is placed by, measured outside the panel so the panel does not change it.
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { size in
            viewSize = size
        }
        .animation(.default, value: model.isPageShown)
        .animation(.default, value: model.isInspectorShown)
        .navigationTitle(Text(verbatim: model.shownName))
        .navigationBarTitleDisplayModeAll(.inline)
        .toolbar {
            if canShowInspector {
                ToolbarItem(placement: .secondaryActionAll) {
                    Button {
                        model.toggleInspector()
                    } label: {
                        Label {
                            Text("Inspector", bundle: .module)
                        } icon: {
                            Image(systemName: "scope")
                        }
                    }
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    model.togglePage()
                } label: {
                    Label {
                        if model.isPageShown {
                            Text("Hide PDF Page", bundle: .module)
                        } else {
                            Text("Show PDF Page", bundle: .module)
                        }
                    } icon: {
                        Image(systemName: toolbarIcon)
                    }
                }
            }
        }
        .task(id: itemId) { await model.select(itemId) }
        // The editor overlays of the item detail (header, entry) tell the screen behind them that they are shown.
        .onPreferenceChange(EditorOverlayPresentedPreferenceKey.self) { isShown in
            isEditorOverlayShown = isShown
        }
        // On a compact screen the page makes room as soon as one of them is shown.
        .onChange(of: hidesPageForEditing) { _, isEditing in
            model.editingChanged(isEditing: isEditing)
        }
        // A window that is too narrow for the inspector takes it away, and the page comes back.
        .onChange(of: canShowInspector) { _, canShow in
            if !canShow { model.hideInspector() }
        }
        // The entry selected in the editor is marked on the page.
        .onChange(of: editorSelectedEntryId) { _, entryId in
            Task { await model.selectEntry(entryId) }
        }
    }

    /// The entry selected in the editor of the shown item (an entry of the Adventure, a room of a Map, an entry of a Character
    /// or Table); `nil` when nothing is selected or the selected row is of another item, such as a linked one.
    private var editorSelectedEntryId: UUID? {
        guard let viewedId = model.viewedItemId else { return nil }
        guard let source = editorModel?.sheetRootModel?.selectedSource, source.itemId == viewedId else { return nil }
        return source.entryId
    }

    /// The editor of the module of the shown item.
    private var editorModel: ItemEditorModel? {
        guard let current = model.current else { return nil }
        switch current.kind {
        case .photo: return root.photoRoot.editControllable.editorModel
        case .map: return root.mapRoot.editControllable.editorModel
        case .character: return root.characterRoot.editControllable.editorModel
        case .table: return root.tableRoot.editControllable.editorModel
        case .entry: return root.editController.editorModel
        }
    }

    /// The editor of the item's header or of an entry is shown (an overlay of the item detail), on a compact screen. The entry
    /// editor is read from the editor model, the condition `EntryEditorView` shows itself by; the header editor tells the screen
    /// by the overlay preference.
    private var hidesPageForEditing: Bool {
        isCompact && (isEditorOverlayShown || isEntryEditorShown)
    }

    private var isEntryEditorShown: Bool {
        guard let editorModel else { return false }
        return editorModel.sheetEditorModel.isEntryEditorPresented && !editorModel.deactivateEntryEditor
    }

    private var isCompact: Bool {
        appSizeModel.mode == .compact
    }

    /// The inspector is offered where the library offers it (a regular window).
    private var canShowInspector: Bool {
        appNavigationModel.canShowInspector(appSizeModel: appSizeModel)
    }

    /// The edge the page slides in from on iOS; `nil` where the page is beside the editor.
    private var panelEdge: Edge? {
#if os(iOS)
        PdfSidePanelLayout.edge(isCompactWidth: isCompact, isCompactHeight: verticalSizeClass == .compact, size: viewSize)
#else
        nil
#endif
    }

    private var toolbarIcon: String {
        switch panelEdge {
        case .bottom: "rectangle.bottomthird.inset.filled"
        case .trailing: "rectangle.trailingthird.inset.filled"
        default: "rectangle.leadingthird.inset.filled"
        }
    }
}

/// What is beside the editor: the inspector of the shown item while the inspector is on, else the page of the PDF. The inspector
/// button and the page button switch between them.
struct AdventureReviewSideView: View {
    let model: AdventurePdfReviewModel
    let root: AdventureRootModel

    var body: some View {
        if model.isInspectorShown {
            AdventureReviewInspectorView(model: model, root: root)
        } else {
            AdventureReviewSourceView(model: model)
        }
    }
}

/// The inspector of the shown item, as the library shows it for the selected item (`ModuleInspectorView`), of the module the
/// item is in. The item is passed, so the selection of the library stays as it is.
struct AdventureReviewInspectorView: View {
    let model: AdventurePdfReviewModel
    let root: AdventureRootModel

    var body: some View {
        if let current = model.current, let itemId = model.viewedItemId {
            Group {
                switch current.kind {
                case .photo:
                    ModuleInspectorView(rootController: root.photoRoot.rootController, itemId: itemId)
                        .environment(root.photoRoot)
                case .map:
                    ModuleInspectorView(rootController: root.mapRoot.rootController, itemId: itemId)
                        .environment(root.mapRoot)
                case .character:
                    ModuleInspectorView(rootController: root.characterRoot.rootController, itemId: itemId)
                        .environment(root.characterRoot)
                case .table:
                    ModuleInspectorView(rootController: root.tableRoot.rootController, itemId: itemId)
                        .environment(root.tableRoot)
                case .entry:
                    ModuleInspectorView(rootController: root.rootController, itemId: itemId)
                        .environment(root)
                }
            }
            .id(current.id)
        }
    }
}

/// What the item was made from, to compare it with the data: the page of the PDF with the place of the item marked, for every
/// kind of item (a Photo too; the Photo itself is in the form). It zooms with a pinch.
struct AdventureReviewSourceView: View {
    let model: AdventurePdfReviewModel

    var body: some View {
        VStack(spacing: 0) {
            PdfZoomView {
                PdfReviewPageView(snapshot: model.snapshot, areas: model.areasOnPage, highlighted: model.highlightedAreas)
            }
            .id("\(model.current?.id.uuidString ?? "")-\(model.shownPage ?? 0)")
            PdfPagePicker(pages: model.pages, shownPage: model.shownPage) { await model.showPage($0) }
        }
    }
}

/// What the shown item is in its module, in the review: the editor the detail of the library shows for it (`DetailListView`),
/// so the name, description, tags and content are changed where the module changes them. It scrolls by itself.
struct AdventureReviewItemEditor: View {
    let root: AdventureRootModel
    let kind: AdventureReviewItem.Kind
    let itemId: UUID

    var body: some View {
        switch kind {
        case .photo:
            root.photoRoot.viewController.detailEditorView(root: root.photoRoot, itemId: itemId)
                .environment(root.photoRoot)
        case .map:
            root.mapRoot.viewController.detailEditorView(root: root.mapRoot, itemId: itemId)
                .environment(root.mapRoot)
        case .character:
            root.characterRoot.viewController.detailEditorView(root: root.characterRoot, itemId: itemId)
                .environment(root.characterRoot)
        case .table:
            root.tableRoot.viewController.detailEditorView(root: root.tableRoot, itemId: itemId)
                .environment(root.tableRoot)
        case .entry:
            root.viewController.detailEditorView(root: root, itemId: itemId)
                .environment(root)
        }
    }
}

/// The item that is shown: the editor of its module, as the user edits the item in the library, and nothing else.
struct AdventureReviewItemPanel: View {
    let model: AdventurePdfReviewModel
    let root: AdventureRootModel

    var body: some View {
        if let current = model.current, let itemId = model.viewedItemId {
            AdventureReviewItemEditor(root: root, kind: current.kind, itemId: itemId)
                .id(current.id)
        }
    }
}

/// The type of an item of a row, as a segmented control: the type it has now is on, a tap on another one changes the item into
/// it. A Photo made a Character or Map asks who gets it first (`AdventureReviewOwnerSheet`).
struct AdventureReviewTypePicker: View {
    let model: AdventurePdfReviewModel
    /// The item of the row the control is in.
    let item: AdventureReviewItem

    var body: some View {
        Picker(selection: selection) {
            ForEach(model.typeChoices(of: item), id: \.self) { target in
                title(of: target)
                    .tag(target)
            }
        } label: {
            Text("Change Type", bundle: .module)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .font(.caption)
    }

    /// The segment that is on; choosing another one changes the item.
    private var selection: Binding<AdventurePdfReviewController.Retype> {
        Binding {
            model.type(of: item)
        } set: { target in
            Task { await model.choose(target, for: item) }
        }
    }

    /// A Photo is an Adventure picture in the control, as it was in the menu of the type before; text of the Adventure is short,
    /// so that four segments fit.
    private func title(of target: AdventurePdfReviewController.Retype) -> Text {
        switch target {
        case .photo: Text("Adventure", bundle: .module)
        case .text: Text("Text", bundle: .module)
        default: Text(target.title)
        }
    }
}

/// Who gets a Photo that the import did not recognise as a Character or a Map: one of the Characters or Maps the import made
/// that has no Photo, or a new one, made from the Photo and the text boxes next to it. Confirming makes it, with its
/// description, like the import does; the Character or Map is checked afterwards in its step of the review.
struct AdventureReviewOwnerSheet: View {
    let model: AdventurePdfReviewModel
    let target: AdventurePdfReviewController.Retype

    @State private var choice: AdventurePdfReviewController.PhotoOwner?
    /// For a Map: the text of the Adventure that becomes its rooms (review ids).
    @State private var rooms: Set<UUID> = []

    private var owners: [AdventureReviewItem] {
        model.owners(for: target)
    }

    private var isCharacter: Bool { target == .character }

    var body: some View {
        NavigationStack {
            Form {
                Picker(selection: selection) {
                    ForEach(owners) { owner in
                        Text(owner.name).tag(AdventurePdfReviewController.PhotoOwner.existing(owner.id))
                    }
                    Label {
                        if isCharacter {
                            Text("New Character", bundle: .module)
                        } else {
                            Text("New Map", bundle: .module)
                        }
                    } icon: {
                        Image(systemName: "plus")
                    }
                    .tag(AdventurePdfReviewController.PhotoOwner.new)
                } label: {
                    if isCharacter {
                        Text("Character for This Photo", bundle: .module)
                    } else {
                        Text("Map for This Photo", bundle: .module)
                    }
                }
                .pickerStyle(.inline)
                if choice ?? defaultChoice == .new {
                    Section {
                    } footer: {
                        if isCharacter {
                            Text("The Character is made from the Photo and the text next to it. Check it in the step of the Characters.", bundle: .module)
                        } else {
                            Text("The Map is made from the Photo. Check it in the step of the Maps.", bundle: .module)
                        }
                    }
                }
                if !isCharacter {
                    AdventureReviewRoomTextSections(model: model, rooms: $rooms)
                }
            }
            .formStyle(.grouped)
            .disabled(model.isWorking)
            .overlay {
                if model.isWorking {
                    ProgressView()
                        .padding()
                        .background(.regularMaterial, in: .rect(cornerRadius: 12))
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        model.assignmentTarget = nil
                    } label: {
                        Text("Cancel", bundle: .module)
                    }
                    .disabled(model.isWorking)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        let selected = model.roomTexts.next + model.roomTexts.others
                        let roomIds = selected.map(\.id).filter { rooms.contains($0) }
                        Task { await model.assignCurrentPhoto(as: target, to: choice ?? defaultChoice, rooms: isCharacter ? [] : roomIds) }
                    } label: {
                        Text("Confirm", bundle: .module)
                    }
                    .disabled(model.isWorking)
                }
            }
        }
        .interactiveDismissDisabled(model.isWorking)
    }

    /// The first Character or Map without a Photo; a new one when there is none.
    private var defaultChoice: AdventurePdfReviewController.PhotoOwner {
        owners.first.map { .existing($0.id) } ?? .new
    }

    private var selection: Binding<AdventurePdfReviewController.PhotoOwner> {
        Binding { choice ?? defaultChoice } set: { choice = $0 }
    }
}

/// The text of the Adventure the Map made from a Photo can take as its rooms: the text next to the Photo first, then the rest.
/// Each one chosen becomes a new entry of the Map; the entry of the Adventure keeps a link to the Map.
struct AdventureReviewRoomTextSections: View {
    let model: AdventurePdfReviewModel
    @Binding var rooms: Set<UUID>

    var body: some View {
        let texts = model.roomTexts
        if !texts.next.isEmpty {
            Section {
                ForEach(texts.next) { entry in
                    AdventureReviewRoomTextToggle(model: model, entry: entry, rooms: $rooms)
                }
            } header: {
                Text("Text for the Rooms of the Map", bundle: .module)
            } footer: {
                Text("The text next to the Photo. Each one you choose becomes a room of the Map; the entry of the Adventure links to the Map instead.", bundle: .module)
            }
        }
        if !texts.others.isEmpty {
            Section {
                ForEach(texts.others) { entry in
                    AdventureReviewRoomTextToggle(model: model, entry: entry, rooms: $rooms)
                }
            } header: {
                if texts.next.isEmpty {
                    Text("Text for the Rooms of the Map", bundle: .module)
                } else {
                    Text("More Text of the Adventure", bundle: .module)
                }
            }
        }
    }
}

struct AdventureReviewRoomTextToggle: View {
    let model: AdventurePdfReviewModel
    let entry: AdventureReviewItem
    @Binding var rooms: Set<UUID>

    var body: some View {
        Toggle(isOn: Binding {
            rooms.contains(entry.id)
        } set: { isOn in
            if isOn { rooms.insert(entry.id) } else { rooms.remove(entry.id) }
        }) {
            Text(verbatim: model.name(of: entry))
        }
    }
}

/// Where the text of an entry of the Adventure goes when it is made a Map, Table or Character: one of the ones the import made,
/// which gets the text as a new entry, or a new one with the title of the text and the text as its entry.
struct AdventureReviewTextTargetSheet: View {
    let model: AdventurePdfReviewModel
    let target: AdventurePdfReviewController.Retype

    @State private var choice: AdventurePdfReviewController.TextDestination?

    private var targets: [AdventureReviewItem] {
        model.textTargets(for: target)
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker(selection: selection) {
                    ForEach(targets) { item in
                        Text(item.name).tag(AdventurePdfReviewController.TextDestination.existing(item.id))
                    }
                    Label {
                        switch target {
                        case .map: Text("New Map", bundle: .module)
                        case .table: Text("New Table", bundle: .module)
                        default: Text("New Character", bundle: .module)
                        }
                    } icon: {
                        Image(systemName: "plus")
                    }
                    .tag(AdventurePdfReviewController.TextDestination.new)
                } label: {
                    switch target {
                    case .map: Text("Add the Text to a Map", bundle: .module)
                    case .table: Text("Add the Text to a Table", bundle: .module)
                    default: Text("Add the Text to a Character", bundle: .module)
                    }
                }
                .pickerStyle(.inline)
                if choice ?? defaultChoice == .new {
                    Section {
                    } footer: {
                        Text("The new item has the title of the text. The text becomes its entry, and the entry of the Adventure links to the new item.", bundle: .module)
                    }
                } else {
                    Section {
                    } footer: {
                        Text("The text becomes a new entry of it. The entry of the Adventure links to it.", bundle: .module)
                    }
                }
            }
            .formStyle(.grouped)
            .disabled(model.isWorking)
            .overlay {
                if model.isWorking {
                    ProgressView()
                        .padding()
                        .background(.regularMaterial, in: .rect(cornerRadius: 12))
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        model.assignmentTarget = nil
                    } label: {
                        Text("Cancel", bundle: .module)
                    }
                    .disabled(model.isWorking)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await model.addCurrentText(as: target, to: choice ?? defaultChoice) }
                    } label: {
                        Text("Confirm", bundle: .module)
                    }
                    .disabled(model.isWorking)
                }
            }
        }
        .interactiveDismissDisabled(model.isWorking)
    }

    /// The first one the import made; a new one when there is none.
    private var defaultChoice: AdventurePdfReviewController.TextDestination {
        targets.first.map { .existing($0.id) } ?? .new
    }

    private var selection: Binding<AdventurePdfReviewController.TextDestination> {
        Binding { choice ?? defaultChoice } set: { choice = $0 }
    }
}

#endif
