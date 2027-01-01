// @copyright André Trettin

#if !os(tvOS)

import CharacterRPG
import CoreRPG
import GeneratorRPG
import PdfRPG
import SwiftUI
import TableRPG

/// Where one item of the review is shown: pushed from the list. The review model and the root come from the environment of
/// the flow, since a pushed screen takes its environment from outside the stack.
enum RuleReviewRoute: Hashable {
    case detail(UUID)
}

extension RuleReviewRoute: NavigationDestination {
    var body: some View {
        switch self {
        case .detail(let itemId):
            RuleReviewRouteView(itemId: itemId)
        }
    }
}

private struct RuleReviewRouteView: View {
    let itemId: UUID

    @Environment(RulePdfReviewModel.self) private var model: RulePdfReviewModel?
    @Environment(RuleRootModel.self) private var root: RuleRootModel?

    var body: some View {
        if let model, let root, let tableRoot = root.tableRoot, let characterRoot = root.characterRoot {
            RuleReviewDetailView(model: model, root: root, tableRoot: tableRoot, characterRoot: characterRoot, itemId: itemId)
        }
    }
}

/// What the import made: the Rules, the Characters and the Tables. A row shows whether the item is kept or removed; a tap on it opens the
/// item with its page. It is the last part of the import flow, whose toolbar has Cancel and Done.
struct RulePdfReviewView: View {
    let model: RulePdfReviewModel
    let root: RuleRootModel
    var notes: [RulePdfImportNote] = []

    var body: some View {
        List {
            if !notes.isEmpty {
                Section {
                    ForEach(notes, id: \.self) { note in
                        RulePdfNoteView(note: note)
                    }
                }
            }
            ForEach(model.groups, id: \.kind) { group in
                Section {
                    ForEach(group.items) { item in
                        RuleReviewRow(model: model, item: item)
                            .listRowBackground(item.kind.color.opacity(0.12))
                    }
                } header: {
                    HStack {
                        Label {
                            Text(group.kind.title)
                        } icon: {
                            Image(systemName: group.kind.systemImage)
                        }
                        Text("(\(group.items.count))", bundle: .module)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .foregroundStyle(group.kind.color)
                }
            }
        }
        .themedListSurface()
        .overlay {
            if model.isWorking {
                ProgressView()
                    .padding()
                    .background(.regularMaterial, in: .rect(cornerRadius: 12))
            }
        }
        .disabled(model.isWorking)
    }
}

private struct RulePdfNoteView: View {
    let note: RulePdfImportNote

    var body: some View {
        Label {
            switch note {
            case .missingChapter(.creation):
                Text("No chapter on creating a character was found.", bundle: .module)
            case .missingChapter(.levelUp):
                Text("No chapter on level-up was found.", bundle: .module)
            case .plainText(.unavailable):
                Text("No language model was available: the chapters are saved as they are written in the book.", bundle: .module)
            case .plainText(.quotaReached):
                Text("The daily limit of Private Cloud Compute is reached: the chapters are saved as they are written in the book.", bundle: .module)
            case .plainText(.failed):
                Text("The model could not write every step: those parts are saved as they are written in the book.", bundle: .module)
            case .cutChapter:
                Text("A chapter is very long: only its beginning was read.", bundle: .module)
            case .textWarnings:
                Text("The text may be incomplete or in the wrong order. Check the rules.", bundle: .module)
            }
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.yellow)
        }
        .font(.callout)
    }
}

/// One item: its name and page, and the switch that keeps or removes it.
private struct RuleReviewRow: View {
    let model: RulePdfReviewModel
    let item: RuleReviewItem

    var body: some View {
        let isRemoved = model.isRemoved(item)
        VStack(alignment: .leading) {
            NavigationLink(to: RuleReviewRoute.detail(item.id)) {
                VStack(alignment: .leading) {
                    Text(verbatim: model.name(of: item))
                        .font(.headline)
                    Text("Page \(item.page)", bundle: .module)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .opacity(isRemoved ? 0.5 : 1)
            if let badge = PdfImportReuseText.badge(for: model.reuse.origin(of: item.itemId)) {
                Label {
                    Text(badge)
                } icon: {
                    Image(systemName: "books.vertical")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Toggle(isOn: Binding(get: { !model.isRemoved(item) }, set: { model.setRemoved(!$0, for: item) })) {
                Text("Keep", bundle: .module)
            }
        }
    }
}

/// One item of the review: the page of the PDF with the place of the item marked, and the editor of the item's module. On iOS
/// the editor fills the screen and the page is a panel at the bottom or the trailing edge; elsewhere the page is left, the
/// editor right. The place of the step selected in the editor is marked in another color.
private struct RuleReviewDetailView: View {
    let model: RulePdfReviewModel
    let root: RuleRootModel
    let tableRoot: TableRootModel
    let characterRoot: CharacterRootModel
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
                RuleReviewEditor(model: model, root: root, tableRoot: tableRoot, characterRoot: characterRoot)
                    .modifier(PdfSidePanelModifier(isShown: model.isPageShown || model.isInspectorShown, edge: panelEdge) {
                        RuleReviewSideView(model: model, root: root, tableRoot: tableRoot, characterRoot: characterRoot)
                    })
            } else {
                HStack {
                    if model.isPageShown || model.isInspectorShown {
                        RuleReviewSideView(model: model, root: root, tableRoot: tableRoot, characterRoot: characterRoot)
                    }
                    RuleReviewEditor(model: model, root: root, tableRoot: tableRoot, characterRoot: characterRoot)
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
        .navigationTitle(Text(verbatim: model.current.map(model.name(of:)) ?? ""))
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
        // The step selected in the editor is marked on the page.
        .onChange(of: editorSelectedEntryId) { _, entryId in
            Task { await model.selectEntry(entryId) }
        }
    }

    /// The entry selected in the editor of the shown item; `nil` when nothing is selected or the row is of another item.
    private var editorSelectedEntryId: UUID? {
        // A Rule is a list of its steps, without a sheet.
        let selected = model.current?.kind == .rule ? root.selectedStep : editorModel?.sheetRootModel?.selectedSource
        guard let viewedId = model.current?.itemId, let selected, selected.itemId == viewedId else { return nil }
        return selected.entryId
    }

    /// The editor of the module of the shown item.
    private var editorModel: ItemEditorModel? {
        switch model.current?.kind {
        case .rule?: root.editController.editorModel
        case .character?: characterRoot.editControllable.editorModel
        case .table?: tableRoot.editControllable.editorModel
        case nil: nil
        }
    }

    /// The editor of the item's header or of an entry is shown, on a compact screen.
    private var hidesPageForEditing: Bool {
        appSizeModel.mode == .compact && (isEditorOverlayShown || isEntryEditorShown)
    }

    private var isEntryEditorShown: Bool {
        guard let editorModel else { return false }
        return editorModel.sheetEditorModel.isEntryEditorPresented && !editorModel.deactivateEntryEditor
    }

    /// The inspector is offered where the library offers it (a regular window).
    private var canShowInspector: Bool {
        appNavigationModel.canShowInspector(appSizeModel: appSizeModel)
    }

    /// The edge the page slides in from on iOS; `nil` where the page is beside the editor.
    private var panelEdge: Edge? {
#if os(iOS)
        PdfSidePanelLayout.edge(
            isCompactWidth: appSizeModel.mode == .compact, isCompactHeight: verticalSizeClass == .compact, size: viewSize
        )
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

/// What the shown item is in its module: the editor the detail of the library shows for it.
private struct RuleReviewEditor: View {
    let model: RulePdfReviewModel
    let root: RuleRootModel
    let tableRoot: TableRootModel
    let characterRoot: CharacterRootModel

    var body: some View {
        if let current = model.current {
            Group {
                switch current.kind {
                case .rule:
                    root.viewController.detailEditorView(root: root, itemId: current.itemId)
                        .environment(root)
                case .character:
                    characterRoot.viewController.detailEditorView(root: characterRoot, itemId: current.itemId)
                        .environment(characterRoot)
                case .table:
                    tableRoot.viewController.detailEditorView(root: tableRoot, itemId: current.itemId)
                        .environment(tableRoot)
                }
            }
            .id(current.id)
        }
    }
}

/// What is beside the editor: the inspector of the shown item while the inspector is on, else the page of the PDF.
private struct RuleReviewSideView: View {
    let model: RulePdfReviewModel
    let root: RuleRootModel
    let tableRoot: TableRootModel
    let characterRoot: CharacterRootModel

    var body: some View {
        if model.isInspectorShown {
            if let current = model.current {
                Group {
                    switch current.kind {
                    case .rule:
                        ModuleInspectorView(rootController: root.rootController, itemId: current.itemId)
                            .environment(root)
                    case .character:
                        ModuleInspectorView(rootController: characterRoot.rootController, itemId: current.itemId)
                            .environment(characterRoot)
                    case .table:
                        ModuleInspectorView(rootController: tableRoot.rootController, itemId: current.itemId)
                            .environment(tableRoot)
                    }
                }
                .id(current.id)
            }
        } else {
            VStack(spacing: 0) {
                PdfZoomView {
                    PdfReviewPageView(snapshot: model.snapshot, areas: model.areasOnPage, highlighted: model.highlightedAreas)
                }
                .id("\(model.current?.id.uuidString ?? "")-\(model.shownPage ?? 0)")
                PdfPagePicker(pages: model.pages, shownPage: model.shownPage) { await model.showPage($0) }
            }
        }
    }
}

#endif
