// @copyright André Trettin

import SwiftUI
import TipKit

public struct EditorLinkView: View {
    /// - Parameter entryEditor: The entry editor the picker is opened from. Its entry gets the
    ///   links, which may belong to a group or a linked item of `model`, not to `model` itself.
    public init(root: ItemRootController, model: any ItemDataAccessible, editorLinkModel: EditorLinkModel, selectedModule: NetworkModules? = nil, selectedEntryId: UUID? = nil, destinationModule: NetworkModules? = nil, entryEditor: SheetEditorModel? = nil) {
        self.root = root
        self.model = model
        self.editorLinkModel = editorLinkModel
        self.entryEditor = entryEditor
        self.destinationItemId = entryEditor?.itemId ?? model.id
        self.selectedEntryId = entryEditor?.entryId ?? selectedEntryId
        self.destinationModule = entryEditor?.module ?? destinationModule
        self.selectedModule = selectedModule
    }

    let root: ItemRootController
    let model: any ItemDataAccessible
    let editorLinkModel: EditorLinkModel
    let entryEditor: SheetEditorModel?
    let destinationItemId: UUID
    let selectedEntryId: UUID?
    let destinationModule: NetworkModules?
    /// Applied in `onAppear`: `init` runs on every parent pass and must not write the model.
    /// See CODE_AUDIT_26 §8.10.
    let selectedModule: NetworkModules?
    
    public var body: some View {
        let _ = Self.printViewChangesOnlyInDebug()
        
        VStack {
#if os(tvOS)
            if selectionMode {
                TipView(MasterRPGTips.linkContent)
            }
#endif
            PickerAllView(editorLinkModel: editorLinkModel, accepted: acceptedModules)

            ManagedNavigationStack(name: "EditorLink") {
                EditorLinkListView(editorLinkModel: editorLinkModel, selectionMode: selectionMode)
            }
            .id(editorLinkModel.selection)
            .frame(maxWidth: .infinity, alignment: .top)
            .transition(.opacity)
        }
#if !os(tvOS)
        .popoverTip(selectionMode ? MasterRPGTips.linkContent : nil)
#endif
        .applyIf(selectionMode) {
            $0
                .toolbarItemListModifier(root: root, listControllable: editorLinkModel.folderListController, parentModel: nil, modal: true) {
                    guard let editControllable = destinationEditController else { return }
                    editorLinkModel.commitSelection(editController: editControllable, destinationItemId: destinationItemId, destinationEntryId: selectedEntryId, entryEditor: entryEditor)
                }
                .searchItemList(listControllable: editorLinkModel.folderListController)
        }
        .environment(editorLinkModel.folderListController.cacheListItemModel)
        .onChange(of: editorLinkModel.selectionFirstRow) {
            guard let selectionFirstRow = editorLinkModel.selectionFirstRow else { return }
            withAnimation {
                editorLinkModel.update(selection: selectionFirstRow)
            }
        }
        .onChange(of: editorLinkModel.selectionSecondRow) {
            guard let selectionSecondRow = editorLinkModel.selectionSecondRow else { return }
            withAnimation {
                editorLinkModel.update(selection: selectionSecondRow)
            }
        }
        .onChange(of: editorLinkModel.selection, initial: true) { oldValue, newValue in
            if oldValue != newValue {
                editorLinkModel.updateListController()
            }
        }
        .onChange(of: editorLinkModel.folderListController.listDisplayModel.displayMode) { _, _ in
            editorLinkModel.update()
        }
        .onChange(of: editorLinkModel.folderListController.listDisplayModel.listMode) { oldValue, newValue in
            guard oldValue != newValue else { return }
            editorLinkModel.update()
        }
        .onChange(of: editorLinkModel.folderListController.searchModel.searchText) { _, _ in
            editorLinkModel.update()
        }
        .onAppear {
            withAnimation { editorLinkModel.showInitialSelection(preselected: selectedModule, accepted: acceptedModules) }
        }
        .navigationTitle(editorLinkModel.selection.title)
        .navigationBarTitleDisplayModeAll(.inline)
    }
}

private extension EditorLinkView {
    var selectionMode: Bool {
        selectedEntryId != nil
    }

    /// The edit controller of the entry the picked links go into.
    var destinationEditController: (any EntryDataEditable)? {
        let resolvedRoot = destinationModule.flatMap { editorLinkModel.rootManager?.itemRootController(for: $0) } ?? root
        return resolvedRoot.editControllable as? (any EntryDataEditable)
    }

    /// The modules that entry can link to: a Character entry takes no Photo, for example. The
    /// inspector, which is only a drag source, offers all.
    var acceptedModules: [NetworkModules]? {
        selectionMode ? destinationEditController?.linkModules : nil
    }
}

/// The list of the selected module, as its own view so the picker above does not re-evaluate
/// it. See CODE_AUDIT_26 §8.9.
private struct EditorLinkListView: View {
    let editorLinkModel: EditorLinkModel
    let selectionMode: Bool

    var body: some View {
        let module = editorLinkModel.selection
        if let itemRootController = editorLinkModel.rootManager?.itemRootController(for: module) {
            itemRootController.viewControllable.linkListView(rootController: itemRootController, type: selectionMode ? .selectionInline : .inspector, itemSelectionModel: editorLinkModel.selectionModel(for: module))
        }
    }
}

private struct PickerAllView: View {
    let editorLinkModel: EditorLinkModel
    let accepted: [NetworkModules]?

    var body: some View {
        @Bindable var editorLinkModel = editorLinkModel

        ModulePickerRow(selection: $editorLinkModel.selectionFirstRow, modules: editorLinkModel.modules(of: editorLinkModel.firstRow, accepted: accepted))
        let secondRow = editorLinkModel.modules(of: editorLinkModel.secondRow, accepted: accepted)
        if !secondRow.isEmpty {
            ModulePickerRow(selection: $editorLinkModel.selectionSecondRow, modules: secondRow)
        }
    }
}

private struct ModulePickerRow: View {
    @Binding var selection: NetworkModules?
    let modules: [NetworkModules]

    var body: some View {
        Picker(selection: $selection) {
            ForEach(modules, id: \.self) { module in
                ModulePickerSegment(module: module)
            }
        } label: {
            Text("Module selection", bundle: .module)
        }
        .labelsHidden()
        .pickerStyle(.segmented)
        .padding(.horizontal)
    }
}

private struct ModulePickerSegment: View {
    let module: NetworkModules

    var body: some View {
        // Icon-only segment: VoiceOver needs the module name. See CODE_AUDIT_17 §8.3.
        Image(systemName: module.icon)
            .accessibilityLabel(module.title)
            .tag(module)
    }
}

#Preview {
    let fixture = FakeItemRootControllerFixture()
    EditorLinkView(
        root: fixture.root,
        model: FakeItemModel.empty,
        editorLinkModel: EditorLinkModel(
            folderListController: fixture.folderListController,
            firstRow: [.none],
            selection: .none
        )
    )
}
