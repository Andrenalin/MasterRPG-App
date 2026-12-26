// @copyright André Trettin

import Foundation
import SnapshotTesting
import SwiftData
import SwiftUI
import Testing
import CoreGraphics
import UniformTypeIdentifiers
@testable import CoreRPG

@MainActor
@Suite(.serialized, .snapshots, .tags(.snapshot))
struct CoreRPGGeneratedPreviewSnapshotTests {
    // snapshot-root: CoreRPG::MeshAnimationView
    @Test("MeshAnimationView")
    func snapshotMeshAnimationView() async throws {
        try await assertPreviewSnapshot("MeshAnimationView") {
            CoreRPG.MeshAnimationView(animates: false)
                .ignoresSafeArea()
        }
    }

    // snapshot-root: CoreRPG::GlassButton
    @Test("GlassButton")
    func snapshotGlassButton() async throws {
        try await assertPreviewSnapshot("GlassButton") {
            CoreRPG.GlassButton(action: {}) {
                Label {
                    Text(verbatim: "Continue")
                } icon: {
                    Image(systemName: "arrow.right")
                }
            }
        }
    }

    // snapshot-root: CoreRPG::ImageOverlayButton
    @Test("ImageOverlayButton")
    func snapshotImageOverlayButton() async throws {
        try await assertPreviewSnapshot("ImageOverlayButton") {
            HStack {
                CoreRPG.ImageOverlayButton(
                    icon: "pencil",
                    accessibilityLabel: LocalizedStringResource("Edit", bundle: .module),
                    action: {}
                )
                ImageOverlayButton(
                    icon: "trash",
                    accessibilityLabel: LocalizedStringResource("Delete", bundle: .module),
                    disabled: true,
                    action: {}
                )
            }
            .contrastSnapshotBackground()
        }
    }

    // snapshot-root: CoreRPG::InlineEditorView
    @Test("InlineEditorView")
    func snapshotInlineEditorView() async throws {
        try await assertPreviewSnapshot("InlineEditorView") {
            CoreRPG.InlineEditorView(
                entryDataEditable: FakeEditController.fake,
                updateHandler: { _ in },
                entry: SheetModel(
                    source: ItemRowModel(itemId: .fixture1, entryId: .fixture2, typeId: .none),
                    editType: .number,
                    name: "Armor Class",
                    description: "A deterministic inline editor.",
                    entries: []
                )
            )
            .padding()
        }
    }

    // snapshot-root: CoreRPG::TextDoubleEditor
    @Test("TextDoubleEditor")
    func snapshotTextDoubleEditor() async throws {
        try await assertPreviewSnapshot("TextDoubleEditor") {
            let title = LocalizedStringKey(String("Scale"))
            CoreRPG.TextDoubleEditor(
                model: EditIdentifierModel(value: 2.5),
                title: title,
                icon: "slider.horizontal.3",
                prompt: title,
                bundle: nil,
                range: 0...5
            )
            .padding()
        }
    }

    // snapshot-root: CoreRPG::TextIntEditor
    @Test("TextIntEditor")
    func snapshotTextIntEditor() async throws {
        try await assertPreviewSnapshot("TextIntEditor") {
            let title = LocalizedStringKey(String("Count"))
            CoreRPG.TextIntEditor(
                model: EditIdentifierModel(value: 12.0),
                title: title,
                icon: "number",
                prompt: title,
                bundle: nil,
                range: 0...20
            )
            .padding()
        }
    }

    // snapshot-root: CoreRPG::ToggleEditor
    @Test("ToggleEditor")
    func snapshotToggleEditor() async throws {
        try await assertPreviewSnapshot("ToggleEditor") {
            let title = LocalizedStringKey(String("Visible"))
            CoreRPG.ToggleEditor(model: EditIdentifierModel(value: true), title: title, bundle: nil, icon: "eye")
                .padding()
        }
    }

    // snapshot-root: CoreRPG::ValuePickerEditor
    @Test("ValuePickerEditor")
    func snapshotValuePickerEditor() async throws {
        try await assertPreviewSnapshot("ValuePickerEditor") {
            let title = LocalizedStringKey(String("Rank"))
            CoreRPG.ValuePickerEditor(
                model: EditIdentifierModel(value: ValuePickerPreviewOption.veteran),
                allCategories: ValuePickerPreviewOption.allCases,
                title: title,
                bundle: nil
            ) { option in
                Text(option.rawValue.capitalized)
            }
            .padding()
        }
    }

    // snapshot-root: CoreRPG::ImportInformationSection
    @Test("ImportInformationSection")
    func snapshotImportInformationSection() async throws {
        try await assertPreviewSnapshot("ImportInformationSection") {
            CoreRPG.ImportInformationSection()
                .padding()
        }
    }

    // snapshot-root: CoreRPG::ImportProgressSection
    @Test("ImportProgressSection")
    func snapshotImportProgressSection() async throws {
        try await assertPreviewSnapshot("ImportProgressSection") {
            let model = {
                let model = ItemDataImportModel()
                model.isImportRunning = true
                model.importedItems = 3
                model.totalImportingItems = 8
                return model
            }()
            CoreRPG.ImportProgressSection(importModel: model)
                .padding()
        }
    }

    // snapshot-root: CoreRPG::ImportReviewCountBadge
    @Test("ImportReviewCountBadge")
    func snapshotImportReviewCountBadge() async throws {
        try await assertPreviewSnapshot("ImportReviewCountBadge") {
            CoreRPG.ImportReviewCountBadge(
                count: 3,
                systemImage: "exclamationmark.triangle.fill",
                tint: .red,
                accessibilityLabel: Text(verbatim: "Blocked references")
            )
            .padding()
        }
    }

    // snapshot-root: CoreRPG::ImportReviewDecisionBadge
    @Test("ImportReviewDecisionBadge")
    func snapshotImportReviewDecisionBadge() async throws {
        try await assertPreviewSnapshot("ImportReviewDecisionBadge") {
            CoreRPG.ImportReviewDecisionBadge(decision: .merge)
                .padding()
        }
    }

    // snapshot-root: CoreRPG::ImportReviewItemRow
    @Test("ImportReviewItemRow")
    func snapshotImportReviewItemRow() async throws {
        try await assertPreviewSnapshot("ImportReviewItemRow") {
            CoreRPG.ImportReviewItemRow(item: ImportReviewModel.preview.modules[0].reviewItems[0])
                .padding()
        }
    }

    // snapshot-root: CoreRPG::ImportReviewModuleListView
    @Test("ImportReviewModuleListView")
    func snapshotImportReviewModuleListView() async throws {
        try await assertPreviewSnapshot("ImportReviewModuleListView") {
            CoreRPG.ImportReviewModuleListView(model: .preview)
        }
    }

    // snapshot-root: CoreRPG::ImportReviewModuleRow
    @Test("ImportReviewModuleRow")
    func snapshotImportReviewModuleRow() async throws {
        try await assertPreviewSnapshot("ImportReviewModuleRow") {
            CoreRPG.ImportReviewModuleRow(module: ImportReviewModel.preview.modules[0])
                .padding()
        }
    }

    // snapshot-root: CoreRPG::ImportReviewSheetDetailView
    @Test("ImportReviewSheetDetailView")
    func snapshotImportReviewSheetDetailView() async throws {
        try await assertPreviewSnapshot("ImportReviewSheetDetailView") {
            CoreRPG.ImportReviewSheetDetailView(
                item: ImportReviewModel.preview.modules[0].reviewItems[0],
                root: nil,
                rootManager: nil,
                reviewModel: .preview
            )
        }
    }

    // snapshot-root: CoreRPG::ImportReviewSplitView
    @Test("ImportReviewSplitView")
    func snapshotImportReviewSplitView() async throws {
        try await assertPreviewSnapshot("ImportReviewSplitView") {
            CoreRPG.ImportReviewSplitView(model: .preview, rootManager: nil, onCancel: {}, onApply: {})
        }
    }

    // snapshot-root: CoreRPG::SingleItemReviewChoicesView
    @Test("SingleItemReviewChoicesView")
    func snapshotSingleItemReviewChoicesView() async throws {
        try await assertPreviewSnapshot("SingleItemReviewChoicesView") {
            CoreRPG.SingleItemReviewChoicesView(model: .preview)
        }
    }

    // snapshot-root: CoreRPG::SingleItemReviewEntriesSection
    @Test("SingleItemReviewEntriesSection")
    func snapshotSingleItemReviewEntriesSection() async throws {
        try await assertPreviewSnapshot("SingleItemReviewEntriesSection") {
            CoreRPG.SingleItemReviewEntriesSection(model: .preview).padding()
        }
    }

    // snapshot-root: CoreRPG::SingleItemReviewPropertiesSection
    @Test("SingleItemReviewPropertiesSection")
    func snapshotSingleItemReviewPropertiesSection() async throws {
        try await assertPreviewSnapshot("SingleItemReviewPropertiesSection") {
            CoreRPG.SingleItemReviewPropertiesSection(model: .preview).padding()
        }
    }

    // snapshot-root: CoreRPG::SingleItemReviewReferencesSection
    @Test("SingleItemReviewReferencesSection")
    func snapshotSingleItemReviewReferencesSection() async throws {
        try await assertPreviewSnapshot("SingleItemReviewReferencesSection") {
            CoreRPG.SingleItemReviewReferencesSection(model: .preview).padding()
        }
    }

    // snapshot-root: CoreRPG::SingleReviewDecisionCardsView
    @Test("SingleReviewDecisionCardsView")
    func snapshotSingleReviewDecisionCardsView() async throws {
        try await assertPreviewSnapshot("SingleReviewDecisionCardsView") {
            CoreRPG.SingleReviewDecisionCardsView(model: .preview)
                .padding()
        }
    }

    // snapshot-root: CoreRPG::SingleReviewDecisionHeaderView
    @Test("SingleReviewDecisionHeaderView")
    func snapshotSingleReviewDecisionHeaderView() async throws {
        try await assertPreviewSnapshot("SingleReviewDecisionHeaderView") {
            CoreRPG.SingleReviewDecisionHeaderView(item: .preview)
                .padding()
        }
    }

    // snapshot-root: CoreRPG::SingleReviewEntryPropertyRow
    @Test("SingleReviewEntryPropertyRow")
    func snapshotSingleReviewEntryPropertyRow() async throws {
        try await assertPreviewSnapshot("SingleReviewEntryPropertyRow") {
            let entry = SingleItemImportModel.preview.entries[0]
            CoreRPG.SingleReviewEntryPropertyRow(entry: entry, property: entry.properties[0])
                .padding()
        }
    }

    // snapshot-root: CoreRPG::SingleReviewEntryRow
    @Test("SingleReviewEntryRow")
    func snapshotSingleReviewEntryRow() async throws {
        try await assertPreviewSnapshot("SingleReviewEntryRow") {
            CoreRPG.SingleReviewEntryRow(entry: SingleItemImportModel.preview.entries[0])
                .padding()
        }
    }

    // snapshot-root: CoreRPG::SingleReviewFileAlternativeBlock
    @Test("SingleReviewFileAlternativeBlock")
    func snapshotSingleReviewFileAlternativeBlock() async throws {
        try await assertPreviewSnapshot("SingleReviewFileAlternativeBlock") {
            CoreRPG.SingleReviewFileAlternativeBlock(decision: .imported, value: "mara.png") {
                Image(systemName: "photo")
                    .frame(width: 44, height: 44)
            } onSelect: {}
            .padding()
        }
    }

    // snapshot-root: CoreRPG::SingleReviewFilePropertyRow
    @Test("SingleReviewFilePropertyRow")
    func snapshotSingleReviewFilePropertyRow() async throws {
        try await assertPreviewSnapshot("SingleReviewFilePropertyRow") {
            let model = SingleItemImportModel.preview
            CoreRPG.SingleReviewFilePropertyRow(model: model, property: model.properties[0], root: nil)
                .padding()
        }
    }

    // snapshot-root: CoreRPG::SingleReviewLinkText
    @Test("SingleReviewLinkText")
    func snapshotSingleReviewLinkText() async throws {
        try await assertPreviewSnapshot("SingleReviewLinkText") {
            CoreRPG.SingleReviewLinkText(text: "Visit [the shrine](RPG://ADVENTURE/preview).")
        }
    }

    // snapshot-root: CoreRPG::SingleReviewLinkedPropertyRow
    @Test("SingleReviewLinkedPropertyRow")
    func snapshotSingleReviewLinkedPropertyRow() async throws {
        try await assertPreviewSnapshot("SingleReviewLinkedPropertyRow") {
            let model = SingleItemImportModel.preview
            CoreRPG.SingleReviewLinkedPropertyRow(model: model, property: model.properties[0], rootManager: nil, reviewModel: nil)
                .padding()
        }
    }

    // snapshot-root: CoreRPG::SingleReviewPropertyRow
    @Test("SingleReviewPropertyRow")
    func snapshotSingleReviewPropertyRow() async throws {
        try await assertPreviewSnapshot("SingleReviewPropertyRow") {
            let model = SingleItemImportModel.preview
            CoreRPG.SingleReviewPropertyRow(model: model, property: model.properties[0])
                .padding()
        }
    }

    // snapshot-root: CoreRPG::SingleReviewStaticPropertyRow
    @Test("SingleReviewStaticPropertyRow")
    func snapshotSingleReviewStaticPropertyRow() async throws {
        try await assertPreviewSnapshot("SingleReviewStaticPropertyRow") {
            CoreRPG.SingleReviewStaticPropertyRow(displayName: "Description", value: "A suspicious ranger.")
                .padding()
        }
    }

    // snapshot-root: CoreRPG::SingleReviewReadOnlyPropertyRow
    @Test("SingleReviewReadOnlyPropertyRow")
    func snapshotSingleReviewReadOnlyPropertyRow() async throws {
        try await assertPreviewSnapshot("SingleReviewReadOnlyPropertyRow") {
            let model = SingleItemImportModel.preview
            CoreRPG.SingleReviewReadOnlyPropertyRow(model: model, property: model.properties[0])
                .padding()
        }
    }

    // snapshot-root: CoreRPG::SingleReviewReferenceRow
    @Test("SingleReviewReferenceRow")
    func snapshotSingleReviewReferenceRow() async throws {
        try await assertPreviewSnapshot("SingleReviewReferenceRow") {
            CoreRPG.SingleReviewReferenceRow(reference: SingleItemImportModel.preview.references[0])
                .padding()
        }
    }

    // snapshot-root: CoreRPG::SingleReviewTagValue
    @Test("SingleReviewTagValue")
    func snapshotSingleReviewTagValue() async throws {
        try await assertPreviewSnapshot("SingleReviewTagValue") {
            CoreRPG.SingleReviewTagValue(tags: ["dungeon", "mystery", "undead"])
        }
    }

    // snapshot-root: CoreRPG::SingleReviewValueView
    @Test("SingleReviewValueView")
    func snapshotSingleReviewValueView() async throws {
        try await assertPreviewSnapshot("SingleReviewValueView") {
            CoreRPG.SingleReviewValueView(kind: .tags, value: "dungeon, mystery, undead")
        }
    }

    // snapshot-root: CoreRPG::SingleReviewAlternativeBlock
    @Test("SingleReviewAlternativeBlock")
    func snapshotSingleReviewAlternativeBlock() async throws {
        try await assertPreviewSnapshot("SingleReviewAlternativeBlock") {
            CoreRPG.SingleReviewAlternativeBlock(
                decision: .imported,
                value: "The new expedition begins at the forgotten shrine.",
                onSelect: {}
            )
            .padding()
        }
    }

    // snapshot-root: CoreRPG::SingleItemReviewAccordionView
    @Test("SingleItemReviewAccordionView")
    func snapshotSingleItemReviewAccordionView() async throws {
        try await assertPreviewSnapshot("SingleItemReviewAccordionView") {
            CoreRPG.SingleItemReviewAccordionView(model: .preview)
        }
    }

    // snapshot-root: CoreRPG::StorageOptionEditor
    @Test("StorageOptionEditor")
    func snapshotStorageOptionEditor() async throws {
        try await assertPreviewSnapshot("StorageOptionEditor") {
            CoreRPG.StorageOptionEditor {
                Text("Sync is working")
            }
            .environment(AppSettingsModel.previewFixture())
            .cloudKitAccountChecksEnabled(false)
        }
    }

    // snapshot-root: CoreRPG::InspectorRowView
    @Test("InspectorRowView")
    func snapshotInspectorRowView() async throws {
        try await assertPreviewSnapshot("InspectorRowView") {
            let item = {
                let item = FolderListItemModel(
                    id: .fixture1,
                    source: ItemRowModel(itemId: .fixture2, typeId: .none),
                    level: 0,
                    isShown: true
                )
                item.model = FakeItemModel(
                    id: .fixture2,
                    name: "Goblin Ambush",
                    description: "A deterministic inspector row.",
                    entries: []
                )
                return item
            }()
            CoreRPG.InspectorRowView(
                root: ItemRootController.fake,
                item: item,
                selectionModel: ItemSelectionModel(),
                type: .inspector,
                showListModeControls: true,
                detailsRequest: .constant(0),
                showDetailsView: .constant(nil)
            )
        }
    }

    // snapshot-root: CoreRPG::LinkItemFilterFieldView
    @Test("LinkItemFilterFieldView")
    func snapshotLinkItemFilterFieldView() async throws {
        try await assertPreviewSnapshot("LinkItemFilterFieldView") {
            CoreRPG.LinkItemFilterFieldView(
                searchModel: FakeSearchController.fake.searchModel,
                prompt: Text(verbatim: "Search links"),
                onSearchChange: {}
            )
        }
    }

    // snapshot-root: CoreRPG::LinkItemListView
    @Test("LinkItemListView")
    func snapshotLinkItemListView() async throws {
        try await assertPreviewSnapshot("LinkItemListView") {
            CoreRPG.LinkItemListView(
                root: ItemRootController.fake,
                type: .inspector,
                selectionModel: ItemSelectionModel(),
                parentModel: nil
            )
        }
    }

    // snapshot-root: CoreRPG::LinkItemPickerView
    @Test("LinkItemPickerView")
    func snapshotLinkItemPickerView() async throws {
        try await assertPreviewSnapshot("LinkItemPickerView") {
            CoreRPG.LinkItemPickerView(listDisplayModel: ListDisplayModel())
        }
    }

    // snapshot-root: CoreRPG::LinkItemRootView
    @Test("LinkItemRootView")
    func snapshotLinkItemRootView() async throws {
        try await assertPreviewSnapshot("LinkItemRootView") {
            CoreRPG.LinkItemRootView(
                root: ItemRootController.fake,
                type: .inspector,
                itemSelectionModel: ItemSelectionModel()
            )
        }
    }

    // snapshot-root: CoreRPG::ModuleInspectorView
    @Test("ModuleInspectorView")
    func snapshotModuleInspectorView() async throws {
        try await assertPreviewSnapshot("ModuleInspectorView") {
            CoreRPG.ModuleInspectorView(rootController: .fake)
        }
    }

    // snapshot-root: CoreRPG::ItemDetailHeaderView
    @Test("ItemDetailHeaderView")
    func snapshotItemDetailHeaderView() async throws {
        try await assertPreviewSnapshot("ItemDetailHeaderView") {
            CoreRPG.ItemDetailHeaderView(
                module: .none,
                model: FakeItemModel.empty,
                cacheItemListModel: CacheItemListModel(),
                listDisplayModel: ListDisplayModel(),
                searchModel: FakeSearchController.fake.searchModel
            )
            .padding()
        }
    }

    // snapshot-root: CoreRPG::ItemDetailRootView
    @Test("ItemDetailRootView")
    func snapshotItemDetailRootView() async throws {
        try await assertPreviewSnapshot("ItemDetailRootView") {
            let fixture = FakeItemRootControllerFixture()
            CoreRPG.ItemDetailRootView(
                root: fixture.root,
                detailListController: fixture.folderListController,
                selectedModel: FakeItemModel(
                    id: .fixture1,
                    name: "Ancient Map",
                    category: .photo,
                    description: "A weathered map showing the road to the lost keep.",
                    tags: ["Map", "Quest"]
                ),
                linkTypes: EmptyLinkTransferable.self,
                editor: {
                    Text(verbatim: "Editor content")
                }
            )
            .environment(AppWindowSizeModel())
        }
    }

    // snapshot-root: CoreRPG::ItemEditorBackgroundView
    @Test("ItemEditorBackgroundView")
    func snapshotItemEditorBackgroundView() async throws {
        try await assertPreviewSnapshot("ItemEditorBackgroundView") {
            let fixture = FakeItemRootControllerFixture()
            CoreRPG.ItemEditorBackgroundView(
                editor: Color.blue.opacity(0.2),
                model: FakeItemModel.empty,
                root: fixture.root,
                folderListController: fixture.folderListController,
                fileTypes: [],
                shouldShowContent: true
            )
        }
    }

    // snapshot-root: CoreRPG::ItemEditorForegroundView
    @Test("ItemEditorForegroundView")
    func snapshotItemEditorForegroundView() async throws {
        try await assertPreviewSnapshot("ItemEditorForegroundView") {
            let fixture = FakeItemRootControllerFixture()
            CoreRPG.ItemEditorForegroundView(
                editor: Text(verbatim: "Editor content"),
                model: FakeItemModel.empty,
                root: fixture.root,
                folderListController: fixture.folderListController,
                shouldShowContent: true,
                isSubFolder: false
            )
        }
    }

    // snapshot-root: CoreRPG::CategoryItemRow
    @Test("CategoryItemRow")
    func snapshotCategoryItemRow() async throws {
        try await assertPreviewSnapshot("CategoryItemRow") {
            CoreRPG.CategoryItemRow(category: ItemListCategory.adventure)
        }
    }

    // snapshot-root: CoreRPG::TagItemRow
    @Test("TagItemRow")
    func snapshotTagItemRow() async throws {
        try await assertPreviewSnapshot("TagItemRow") {
            List {
                CoreRPG.TagItemRow(tags: ["Dungeon", "Encounter", "Important"])
            }
        }
    }

    // snapshot-root: CoreRPG::CachePhotoView
    @Test("CachePhotoView")
    func snapshotCachePhotoView() async throws {
        try await assertPreviewSnapshot("CachePhotoView") {
            let fixture = PreviewAssetFixture.cachePhotoViewFixture(.adventure)
            CoreRPG.CachePhotoView(
                cacheController: fixture.cacheController,
                model: fixture.model
            )
            .moduleTint(.space)
        }
    }

    // snapshot-root: CoreRPG::DescriptionItemNewRow
    @Test("DescriptionItemNewRow")
    func snapshotDescriptionItemNewRow() async throws {
        try await assertPreviewSnapshot("DescriptionItemNewRow") {
            CoreRPG.DescriptionItemNewRow(itemId: UUID(), description: "Very long desciption view text for fun", cacheItemListModel: CacheItemListModel(), searchModel: SearchModel.preview())
        }
    }

    // snapshot-root: CoreRPG::EditorLinkView
    @Test("EditorLinkView")
    func snapshotEditorLinkView() async throws {
        try await assertPreviewSnapshot("EditorLinkView") {
            let fixture = FakeItemRootControllerFixture()
            CoreRPG.EditorLinkView(
                root: fixture.root,
                model: FakeItemModel.empty,
                editorLinkModel: EditorLinkModel(
                    folderListController: fixture.folderListController,
                    firstRow: [.none],
                    selection: .none
                )
            )
        }
    }

    // snapshot-root: CoreRPG::AffectedLinkActionPanelView
    @Test("AffectedLinkActionPanelView")
    func snapshotAffectedLinkActionPanelView() async throws {
        try await assertPreviewSnapshot("AffectedLinkActionPanelView") {
            CoreRPG.AffectedLinkActionPanelView(root: ItemRootController.fake)
        }
    }

    // snapshot-root: CoreRPG::EntryEditRow
    @Test("EntryEditRow")
    func snapshotEntryEditRow() async throws {
        try await assertPreviewSnapshot("EntryEditRow") {
            let fixture = FakeItemRootControllerFixture()
            CoreRPG.EntryEditRow(
                root: fixture.root,
                editController: fixture.editController,
                itemId: .fixture1,
                entry: FakeEntryModel(
                    id: .fixture2, name: "Background", content: "A wandering ranger from the northern forests."
                ),
                cacheItemListModel: CacheItemListModel(),
                listDisplayModel: ListDisplayModel(),
                searchModel: fixture.searchController.searchModel
            )
            .padding()
            .contrastSnapshotBackground()
        }
    }

    // snapshot-root: CoreRPG::FileImporterView
    @Test("FileImporterView")
    func snapshotFileImporterView() async throws {
        try await assertPreviewSnapshot("FileImporterView") {
            CoreRPG.FileImporterView(
                editControllable: FakeEditController.fake,
                fileTypes: [.data],
                itemId: UUID(),
                module: .pdf
            )
            .padding()
            .contrastSnapshotBackground()
        }
    }

    // snapshot-root: CoreRPG::GameShareView
    @Test("GameShareView")
    func snapshotGameShareView() async throws {
        try await assertPreviewSnapshot("GameShareView") {
            CoreRPG.GameShareView(root: ItemRootController.previewFixture(), itemId: .fixture1) {
                Label {
                    Text(verbatim: "Share item")
                } icon: {
                    Image(systemName: "square.and.arrow.up")
                }
            }
            .environment(AppGameStateModel())
        }
    }

    // snapshot-root: CoreRPG::GridLabelView
    @Test("GridLabelView")
    func snapshotGridLabelView() async throws {
        try await assertPreviewSnapshot("GridLabelView") {
            CoreRPG.GridLabelView(value: NetworkModules.adventure, color: .orange)
                .padding()
        }
    }

    // snapshot-root: CoreRPG::GroupEditorView
    @Test("GroupEditorView")
    func snapshotGroupEditorView() async throws {
        try await assertPreviewSnapshot("GroupEditorView") {
            CoreRPG.GroupEditorView(
                groupEditorController: GroupEditorController(
                    itemController: FakeItemController.fake,
                    editController: FakeEditController.fake,
                    ids: [UUID()]
                )
            )
        }
    }

    // snapshot-root: CoreRPG::ItemDetailOverlayView
    @Test("ItemDetailOverlayView")
    func snapshotItemDetailOverlayView() async throws {
        try await assertPreviewSnapshot("ItemDetailOverlayView") {
            CoreRPG.ItemDetailOverlayView(
                model: FakeItemController.fake.itemOrEmpty(for: UUID()),
                cacheItemListModel: CacheItemListModel(),
                listDisplayModel: ListDisplayModel(),
                searchModel: FakeSearchController.fake.searchModel,
                fullHeader: true
            )
            .padding()
        }
    }

    // snapshot-root: CoreRPG::ItemRootListView
    @Test("ItemRootListView")
    func snapshotItemRootListView() async throws {
        try await assertPreviewSnapshot("ItemRootListView") {
            CoreRPG.ItemRootListView(root: ItemRootController.fake)
                .environment(AppFocusModel())
        }
    }

    // snapshot-root: CoreRPG::ItemRootView
    @Test("ItemRootView")
    func snapshotItemRootView() async throws {
        try await assertPreviewSnapshot("ItemRootView") {
            CoreRPG.ItemRootView(root: ItemRootController.fake)
                .environment(AppFocusModel())
        }
    }

    // snapshot-root: CoreRPG::ItemRowView
    @Test("ItemRowView")
    func snapshotItemRowView() async throws {
        try await assertPreviewSnapshot("ItemRowView") {
            CoreRPG.ItemRowView(
                root: ItemRootController.fake,
                model: FakeItemModel(id: .fixture1, name: "Goblin Ambush", description: "A narrow bridge guarded by goblins.", tags: ["Encounter", "Dungeon"]),
                cacheItemListModel: CacheItemListModel(),
                listDisplayModel: ListDisplayModel(),
                searchModel: .preview()
            )
            .padding()
            .environment(AppGameStateModel())
            .environment(\.locale, .init(identifier: "de"))
        }
    }

    // snapshot-root: CoreRPG::ItemSplitDetailRouteRootView
    @Test("ItemSplitDetailRouteRootView")
    func snapshotItemSplitDetailRouteRootView() async throws {
        try await assertPreviewSnapshot("ItemSplitDetailRouteRootView") {
            CoreRPG.ItemSplitDetailRouteRootView(root: ItemRootController.fake, route: InternalRoute.removeAlert)
        }
    }

    // snapshot-root: CoreRPG::ListRootContextMenu
    @Test("ListRootContextMenu")
    func snapshotListRootContextMenu() async throws {
        try await assertPreviewSnapshot("ListRootContextMenu") {
            let fixture = FakeItemRootControllerFixture()
            CoreRPG.ListRootContextMenu(
                root: fixture.root,
                controller: ContextMenuMultiController(
                    editController: fixture.editController,
                    itemController: fixture.itemController,
                    listModel: fixture.folderListController.listModel
                ),
                parentItem: nil,
                listController: fixture.folderListController
            )
            .padding()
        }
    }

    // snapshot-root: CoreRPG::ListRootView
    @Test("ListRootView")
    func snapshotListRootView() async throws {
        try await assertPreviewSnapshot("ListRootView") {
            let fixture = FakeItemRootControllerFixture()
            CoreRPG.ListRootView(root: fixture.root, listController: fixture.folderListController, parentModel: nil, isSubFolder: false)
                .environment(AppFocusModel())
        }
    }

    // snapshot-root: CoreRPG::ListRowItemView
    @Test("ListRowItemView")
    func snapshotListRowItemView() async throws {
        try await assertPreviewSnapshot("ListRowItemView") {
            let fixture = FakeItemRootControllerFixture()
            let item = {
                let item = FolderListItemModel(
                    id: .fixture1,
                    source: ItemRowModel(itemId: .fixture2, typeId: .none),
                    level: 0,
                    isShown: false
                )
                item.model = FakeItemModel(
                    id: .fixture2,
                    name: "Goblin Ambush",
                    description: "A deterministic list row.",
                    entries: []
                )
                return item
            }()
            OptionalFocusStateHarness { focusedRowId in
                CoreRPG.ListRowItemView(
                    root: fixture.root,
                    item: item,
                    level: item.level,
                    isSelectionMode: false,
                    listController: fixture.folderListController,
                    parentModel: nil,
                    listModel: fixture.folderListController.listModel,
                    menuController: ContextMenuMultiController(
                        editController: fixture.editController,
                        itemController: fixture.itemController,
                        listModel: fixture.folderListController.listModel
                    ),
                    leadingPadding: 8,
                    focusedRowId: focusedRowId
                )
            }
            .environment(AppGameStateModel())
            .environment(\.locale, .init(identifier: "de"))
        }
    }

    // snapshot-root: CoreRPG::MenuSelectionButtonView
    @Test("MenuSelectionButtonView")
    func snapshotMenuSelectionButtonView() async throws {
        try await assertPreviewSnapshot("MenuSelectionButtonView") {
            CoreRPG.MenuSelectionButtonView(listDisplayModel: ListDisplayModel())
        }
    }

    // snapshot-root: CoreRPG::SpecialCategoryFolderIndicator
    @Test("SpecialCategoryFolderIndicator")
    func snapshotSpecialCategoryFolderIndicator() async throws {
        try await assertPreviewSnapshot("SpecialCategoryFolderIndicator") {
            let item = {
                let item = FolderListItemModel(
                    id: .fixture1,
                    source: ItemRowModel(itemId: .fixture2, typeId: .none),
                    level: 0,
                    isShown: false
                )
                item.canOpen = true
                return item
            }()
            CoreRPG.SpecialCategoryFolderIndicator(
                item: item,
                listController: FakeFolderListController.fake
            )
            .padding()
        }
    }

    // snapshot-root: CoreRPG::SplitContentUnavailableView
    @Test("SplitContentUnavailableView")
    func snapshotSplitContentUnavailableView() async throws {
        try await assertPreviewSnapshot("SplitContentUnavailableView") {
            CoreRPG.SplitContentUnavailableView(module: .adventure)
        }
    }

    // snapshot-root: CoreRPG::TagDisplayView
    @Test("TagDisplayView")
    func snapshotTagDisplayView() async throws {
        try await assertPreviewSnapshot("TagDisplayView") {
            CoreRPG.TagDisplayView(tags: ["Dungeon", "Encounter", "Important"])
                .padding()
        }
    }

    // snapshot-root: CoreRPG::ThumbnailRowPhotoView
    @Test("ThumbnailRowPhotoView")
    func snapshotThumbnailRowPhotoView() async throws {
        try await assertPreviewSnapshot("ThumbnailRowPhotoView") {
            CoreRPG.ThumbnailRowPhotoView(
                cacheController: FakeImageCacheController(),
                model: FakeItemModel(name: "Ancient map"),
                listDisplayModel: ListDisplayModel()
            )
            .padding()
        }
    }

    // snapshot-root: CoreRPG::TwoLineTagView
    @Test("TwoLineTagView")
    func snapshotTwoLineTagView() async throws {
        try await assertPreviewSnapshot("TwoLineTagView") {
            CoreRPG.TwoLineTagView(tags: ["Dungeon", "Encounter", "Important", "Combat", "Boss"])
                .padding()
        }
    }

    // snapshot-root: CoreRPG::AddCollectionButton
    @Test("AddCollectionButton")
    func snapshotAddCollectionButton() async throws {
        try await assertPreviewSnapshot("AddCollectionButton") {
            CoreRPG.AddCollectionButton(root: ItemRootController.fake, routeActions: RouteActions { _, _, _ in })
        }
    }

    // snapshot-root: CoreRPG::AddFolderButton
    @Test("AddFolderButton")
    func snapshotAddFolderButton() async throws {
        try await assertPreviewSnapshot("AddFolderButton") {
            CoreRPG.AddFolderButton(root: ItemRootController.fake, routeActions: RouteActions { _, _, _ in })
        }
    }

    // snapshot-root: CoreRPG::AddItemButton
    @Test("AddItemButton")
    func snapshotAddItemButton() async throws {
        try await assertPreviewSnapshot("AddItemButton") {
            CoreRPG.AddItemButton(root: ItemRootController.fake, routeActions: RouteActions { _, _, _ in })
        }
    }

    // snapshot-root: CoreRPG::AddItemIntoButton
    @Test("AddItemIntoButton")
    func snapshotAddItemIntoButton() async throws {
        try await assertPreviewSnapshot("AddItemIntoButton") {
            CoreRPG.AddItemIntoButton(root: ItemRootController.fake)
        }
    }

    // snapshot-root: CoreRPG::BatchExtractionButton
    @Test("BatchExtractionButton")
    func snapshotBatchExtractionButton() async throws {
        try await assertPreviewSnapshot("BatchExtractionButton") {
            CoreRPG.BatchExtractionButton(root: ItemRootController.fake)
        }
    }

    // snapshot-root: CoreRPG::CloseFolderButton
    @Test("CloseFolderButton")
    func snapshotCloseFolderButton() async throws {
        try await assertPreviewSnapshot("CloseFolderButton") {
            CoreRPG.CloseFolderButton(root: ItemRootController.fake)
        }
    }

    // snapshot-root: CoreRPG::CompactDisplayModeToggle
    @Test("CompactDisplayModeToggle")
    func snapshotCompactDisplayModeToggle() async throws {
        try await assertPreviewSnapshot("CompactDisplayModeToggle") {
            CoreRPG.CompactDisplayModeToggle(listDisplayModel: ListDisplayModel())
        }
    }

    // snapshot-root: CoreRPG::DeleteItemButton
    @Test("DeleteItemButton")
    func snapshotDeleteItemButton() async throws {
        try await assertPreviewSnapshot("DeleteItemButton") {
            CoreRPG.DeleteItemButton(root: ItemRootController.fake)
        }
    }

    // snapshot-root: CoreRPG::DuplicateItemButton
    @Test("DuplicateItemButton")
    func snapshotDuplicateItemButton() async throws {
        try await assertPreviewSnapshot("DuplicateItemButton") {
            CoreRPG.DuplicateItemButton(root: ItemRootController.fake)
        }
    }

    // snapshot-root: CoreRPG::EditItemButton
    @Test("EditItemButton")
    func snapshotEditItemButton() async throws {
        try await assertPreviewSnapshot("EditItemButton") {
            CoreRPG.EditItemButton(root: ItemRootController.fake)
        }
    }

    // snapshot-root: CoreRPG::ExportItemButton
    @Test("ExportItemButton")
    func snapshotExportItemButton() async throws {
        try await assertPreviewSnapshot("ExportItemButton") {
            CoreRPG.ExportItemButton(root: ItemRootController.fake)
        }
    }

    // snapshot-root: CoreRPG::FolderModeToggle
    @Test("FolderModeToggle")
    func snapshotFolderModeToggle() async throws {
        try await assertPreviewSnapshot("FolderModeToggle") {
            CoreRPG.FolderModeToggle(listDisplayModel: ListDisplayModel())
        }
    }

    // snapshot-root: CoreRPG::GroupEditorButton
    @Test("GroupEditorButton")
    func snapshotGroupEditorButton() async throws {
        try await assertPreviewSnapshot("GroupEditorButton") {
            CoreRPG.GroupEditorButton(root: ItemRootController.fake)
        }
    }

    // snapshot-root: CoreRPG::LinkWindowCommandView
    @Test("LinkWindowCommandView")
    func snapshotLinkWindowCommandView() async throws {
        try await assertPreviewSnapshot("LinkWindowCommandView") {
            CoreRPG.LinkWindowCommandView(networkModule: .adventure, scenesManager: ScenesManager(), key: "l")
        }
    }

    // snapshot-root: CoreRPG::ListModeToggle
    @Test("ListModeToggle")
    func snapshotListModeToggle() async throws {
        try await assertPreviewSnapshot("ListModeToggle") {
            CoreRPG.ListModeToggle(listDisplayModel: ListDisplayModel())
        }
    }

    // snapshot-root: CoreRPG::MediumDisplayModeToggle
    @Test("MediumDisplayModeToggle")
    func snapshotMediumDisplayModeToggle() async throws {
        try await assertPreviewSnapshot("MediumDisplayModeToggle") {
            CoreRPG.MediumDisplayModeToggle(listDisplayModel: ListDisplayModel())
        }
    }

    // snapshot-root: CoreRPG::MenuDisplayModeToggle
    @Test("MenuDisplayModeToggle")
    func snapshotMenuDisplayModeToggle() async throws {
        try await assertPreviewSnapshot("MenuDisplayModeToggle") {
            CoreRPG.MenuDisplayModeToggle(listDisplayModel: ListDisplayModel())
        }
    }

    // snapshot-root: CoreRPG::MenuUndoRedoButton
    @Test("MenuUndoRedoButton")
    func snapshotMenuUndoRedoButton() async throws {
        try await assertPreviewSnapshot("MenuUndoRedoButton") {
            CoreRPG.MenuUndoRedoButton(root: ItemRootController.fake)
        }
    }

    // snapshot-root: CoreRPG::MenuWindowButtonView
    @Test("MenuWindowButtonView")
    func snapshotMenuWindowButtonView() async throws {
        try await assertPreviewSnapshot("MenuWindowButtonView") {
            CoreRPG.MenuWindowButtonView(valueType: .adventure)
                .environment(ScenesManager())
        }
    }

    // snapshot-root: CoreRPG::MoveItemIntoButton
    @Test("MoveItemIntoButton")
    func snapshotMoveItemIntoButton() async throws {
        try await assertPreviewSnapshot("MoveItemIntoButton") {
            CoreRPG.MoveItemIntoButton(root: ItemRootController.fake)
        }
    }

    // snapshot-root: CoreRPG::NavigateButton
    @Test("NavigateButton")
    func snapshotNavigateButton() async throws {
        try await assertPreviewSnapshot("NavigateButton") {
            CoreRPG.NavigateButton(root: ItemRootController.fake, routeActions: RouteActions { _, _, _ in }, key: "n")
        }
    }

    // snapshot-root: CoreRPG::OpenFolderButton
    @Test("OpenFolderButton")
    func snapshotOpenFolderButton() async throws {
        try await assertPreviewSnapshot("OpenFolderButton") {
            CoreRPG.OpenFolderButton(root: ItemRootController.fake)
        }
    }

    // snapshot-root: CoreRPG::RedoButton
    @Test("RedoButton")
    func snapshotRedoButton() async throws {
        try await assertPreviewSnapshot("RedoButton") {
            CoreRPG.RedoButton(root: ItemRootController.fake)
        }
    }

    // snapshot-root: CoreRPG::RegularDisplayModeToggle
    @Test("RegularDisplayModeToggle")
    func snapshotRegularDisplayModeToggle() async throws {
        try await assertPreviewSnapshot("RegularDisplayModeToggle") {
            CoreRPG.RegularDisplayModeToggle(listDisplayModel: ListDisplayModel())
        }
    }

    // snapshot-root: CoreRPG::SpaceActionButton
    @Test("SpaceActionButton")
    func snapshotSpaceActionButton() async throws {
        try await assertPreviewSnapshot("SpaceActionButton") {
            CoreRPG.SpaceActionButton(root: ItemRootController.fake, scenesManager: ScenesManager())
        }
    }

    // snapshot-root: CoreRPG::UndoButton
    @Test("UndoButton")
    func snapshotUndoButton() async throws {
        try await assertPreviewSnapshot("UndoButton") {
            CoreRPG.UndoButton(root: ItemRootController.fake)
        }
    }

    // snapshot-root: CoreRPG::OpenFileWindowView
    @Test("OpenFileWindowView")
    func snapshotOpenFileWindowView() async throws {
        try await assertPreviewSnapshot("OpenFileWindowView") {
            CoreRPG.OpenFileWindowView(
                model: OpenFileWindowModel(windowId: "preview-window", canShow: true, route: { _ in InternalRoute.removeAlert }),
                module: .adventure
            )
            .environment(ScenesManager())
        }
    }

    // snapshot-root: CoreRPG::ManagedNavigationStack
    @Test("ManagedNavigationStack")
    func snapshotManagedNavigationStack() async throws {
        try await assertPreviewSnapshot("ManagedNavigationStack") {
            CoreRPG.ManagedNavigationStack(name: "Preview") {
                Text(verbatim: "Managed navigation")
            }
        }
    }

    // snapshot-root: CoreRPG::ManagedPresentationView
    @Test("ManagedPresentationView")
    func snapshotManagedPresentationView() async throws {
        try await assertPreviewSnapshot("ManagedPresentationView") {
            CoreRPG.ManagedPresentationView(name: "Preview") {
                Text(verbatim: "Managed presentation")
            }
        }
    }

    // snapshot-root: CoreRPG::CloudKitSyncStatusView
    @Test("CloudKitSyncStatusView")
    func snapshotCloudKitSyncStatusView() async throws {
        try await assertPreviewSnapshot("CloudKitSyncStatusView") {
            CoreRPG.CloudKitSyncStatusView(syncState: .inProgress, lastSync: nil)
                .padding()
        }
    }

    // snapshot-root: CoreRPG::InternalRouteDestinationView
    @Test("InternalRouteDestinationView")
    func snapshotInternalRouteDestinationView() async throws {
        try await assertPreviewSnapshot("InternalRouteDestinationView") {
            CoreRPG.InternalRouteDestinationView(route: .removeAlert)
                .environment(ItemRootController.fake)
        }
    }

    // snapshot-root: CoreRPG::ColorSchemeView
    @Test("ColorSchemeView")
    func snapshotColorSchemeView() async throws {
        try await assertPreviewSnapshot("ColorSchemeView") {
            CoreRPG.ColorSchemeView(colorScheme: .system)
                .padding()
        }
    }

    // snapshot-root: CoreRPG::ThemePickerView
    @Test("ThemePickerView")
    func snapshotThemePickerView() async throws {
        try await assertPreviewSnapshot("ThemePickerView") {
            CoreRPG.ThemePickerView()
                .environment(AppSettingsModel.previewFixture(appThemeId: .midnight))
        }
    }

    // snapshot-root: CoreRPG::ThemePreviewCard
    @Test("ThemePreviewCard")
    func snapshotThemePreviewCard() async throws {
        try await assertPreviewSnapshot("ThemePreviewCard") {
            CoreRPG.ThemePreviewCard(themeId: .neonRealm, showsName: true, isSelected: true)
                .frame(width: 180)
                .padding()
        }
    }

    // snapshot-root: CoreRPG::ThemeSettingsView
    @Test("ThemeSettingsView")
    func snapshotThemeSettingsView() async throws {
        try await assertPreviewSnapshot("ThemeSettingsView") {
            List {
                CoreRPG.ThemeSettingsView()
            }
            .environment(AppSettingsModel.previewFixture(appThemeId: .arcane))
        }
    }

    // snapshot-root: CoreRPG::SheetContextMenuView
    @Test("SheetContextMenuView")
    func snapshotSheetContextMenuView() async throws {
        try await assertPreviewSnapshot("SheetContextMenuView") {
            CoreRPG.SheetContextMenuView(rootModel: .fake, parentModel: SheetModel.empty, entryModel: SheetModel.empty, isEditor: true)
                .padding()
        }
    }

    // snapshot-root: CoreRPG::SheetEntryAddButton
    @Test("SheetEntryAddButton")
    func snapshotSheetEntryAddButton() async throws {
        try await assertPreviewSnapshot("SheetEntryAddButton") {
            // The parent names its module: without one there is nothing to add an entry with, and no button.
            CoreRPG.SheetEntryAddButton(
                rootModel: .fake,
                parentModel: SheetModel(
                    source: ItemRowModel(itemId: .fixture1, typeId: .adventure),
                    name: "Character",
                    description: "",
                    entries: []
                ),
                onlyIcon: false
            )
                .padding()
                .contrastSnapshotBackground()
        }
    }

    // snapshot-root: CoreRPG::SheetEntryAddGroupButton
    @Test("SheetEntryAddGroupButton")
    func snapshotSheetEntryAddGroupButton() async throws {
        try await assertPreviewSnapshot("SheetEntryAddGroupButton") {
            CoreRPG.SheetEntryAddGroupButton(rootModel: .fake, parentModel: SheetModel.empty, onlyIcon: false)
                .padding()
        }
    }

    // snapshot-root: CoreRPG::SheetEntryEditButton
    @Test("SheetEntryEditButton")
    func snapshotSheetEntryEditButton() async throws {
        try await assertPreviewSnapshot("SheetEntryEditButton") {
            CoreRPG.SheetEntryEditButton(
                rootModel: .fake,
                entryModel: SheetButtonPreviewData.entry,
                parentModel: SheetButtonPreviewData.parent,
                isEditor: true,
                onlyIcon: false
            )
            .padding()
        }
    }

    // snapshot-root: CoreRPG::SheetEntryDeleteButton
    @Test("SheetEntryDeleteButton")
    func snapshotSheetEntryDeleteButton() async throws {
        try await assertPreviewSnapshot("SheetEntryDeleteButton") {
            CoreRPG.SheetEntryDeleteButton(
                rootModel: .fake,
                parentModel: SheetButtonPreviewData.parent,
                entryModel: SheetButtonPreviewData.entry,
                onlyIcon: false
            )
            .padding()
        }
    }

    // snapshot-root: CoreRPG::SheetEntryQuickEditButton
    @Test("SheetEntryQuickEditButton")
    func snapshotSheetEntryQuickEditButton() async throws {
        try await assertPreviewSnapshot("SheetEntryQuickEditButton") {
            CoreRPG.SheetEntryQuickEditButton(
                rootModel: .fake,
                entryModel: SheetButtonPreviewData.entry,
                parentModel: SheetButtonPreviewData.parent,
                onlyIcon: false
            )
            .padding()
        }
    }

    // snapshot-root: CoreRPG::SheetEntryReviewAlternativesView
    @Test("SheetEntryReviewAlternativesView")
    func snapshotSheetEntryReviewAlternativesView() async throws {
        try await assertPreviewSnapshot("SheetEntryReviewAlternativesView") {
            let fixture = SheetEntryReviewPreviewFixture()
            CoreRPG.SheetEntryReviewAlternativesView(reviewModel: fixture.reviewModel)
                .padding()
        }
    }

    // snapshot-root: CoreRPG::SheetEntryReviewInlineSnapshotView
    @Test("SheetEntryReviewInlineSnapshotView")
    func snapshotSheetEntryReviewInlineSnapshotView() async throws {
        try await assertPreviewSnapshot("SheetEntryReviewInlineSnapshotView") {
            let fixture = SheetEntryReviewPreviewFixture()
            CoreRPG.SheetEntryReviewInlineSnapshotView(sheetModel: fixture.inlineSheetModel)
                .padding()
        }
    }

    // snapshot-root: CoreRPG::SheetEntryReviewPlaceholderView
    @Test("SheetEntryReviewPlaceholderView")
    func snapshotSheetEntryReviewPlaceholderView() async throws {
        try await assertPreviewSnapshot("SheetEntryReviewPlaceholderView") {
            let fixture = SheetEntryReviewPreviewFixture()
            CoreRPG.SheetEntryReviewPlaceholderView(
                entryModel: fixture.sheetModel,
                reviewModel: fixture.reviewModel
            )
            .padding()
        }
    }

    // snapshot-root: CoreRPG::SheetEntryReviewSnapshotView
    @Test("SheetEntryReviewSnapshotView")
    func snapshotSheetEntryReviewSnapshotView() async throws {
        try await assertPreviewSnapshot("SheetEntryReviewSnapshotView") {
            let fixture = SheetEntryReviewPreviewFixture()
            CoreRPG.SheetEntryReviewSnapshotView(sheetModel: fixture.sheetModel)
                .padding()
        }
    }

    // snapshot-root: CoreRPG::SheetEntryReviewVersionButton
    @Test("SheetEntryReviewVersionButton")
    func snapshotSheetEntryReviewVersionButton() async throws {
        try await assertPreviewSnapshot("SheetEntryReviewVersionButton") {
            let fixture = SheetEntryReviewPreviewFixture()
            CoreRPG.SheetEntryReviewVersionButton(
                version: fixture.version,
                isSelected: true,
                selectAction: {}
            )
            .padding()
        }
    }

    // snapshot-root: CoreRPG::SheetEntryReviewButton
    @Test("SheetEntryReviewButton")
    func snapshotSheetEntryReviewButton() async throws {
        try await assertPreviewSnapshot("SheetEntryReviewButton") {
            let fixture = SheetEntryReviewPreviewFixture(isExpanded: false)
            CoreRPG.SheetEntryReviewButton(model: fixture.reviewModel)
        }
    }

    // snapshot-root: CoreRPG::SheetRootEditorView
    @Test("SheetRootEditorView")
    func snapshotSheetRootEditorView() async throws {
        try await assertPreviewSnapshot("SheetRootEditorView") {
            let fixture = FakeItemRootControllerFixture()
            CoreRPG.SheetRootEditorView(root: fixture.root, sheetRootModel: fixture.sheetRootModel, headerTitle: "Entries", linkTypes: EmptyLinkTransferable.self)
        }
    }

    // snapshot-root: CoreRPG::SheetRootView
    @Test("SheetRootView")
    func snapshotSheetRootView() async throws {
        try await assertPreviewSnapshot("SheetRootView") {
            let fixture = FakeItemRootControllerFixture()
            CoreRPG.SheetRootView(root: fixture.root, rootModel: fixture.sheetRootModel, linkTypes: EmptyLinkTransferable.self)
        }
    }

    // snapshot-root: CoreRPG::TableRootSheet
    @Test("TableRootSheet")
    func snapshotTableRootSheet() async throws {
        try await assertPreviewSnapshot("TableRootSheet") {
            CoreRPG.TableRootSheet(root: ItemRootController.fake, itemId: UUID(), module: .none, configuration: .init())
        }
    }

    // snapshot-root: CoreRPG::TableSheetView
    @Test("TableSheetView")
    func snapshotTableSheetView() async throws {
        try await assertPreviewSnapshot("TableSheetView") {
            CoreRPG.TableSheetView(
                root: ItemRootController.fake,
                model: .fake
            )
        }
    }

    // snapshot-root: CoreRPG::GlassEffectContainerView
    @Test("GlassEffectContainerView")
    func snapshotGlassEffectContainerView() async throws {
        try await assertPreviewSnapshot("GlassEffectContainerView") {
            CoreRPG.GlassEffectContainerView {
                Text(verbatim: "Glass content")
                    .padding()
            }
        }
    }

    // snapshot-root: CoreRPG::DropItemModuleArea
    @Test("DropItemModuleArea")
    func snapshotDropItemModuleArea() async throws {
        try await assertPreviewSnapshot("DropItemModuleArea") {
            CoreRPG.DropItemModuleArea(module: .adventure) {
                Label {
                    Text(verbatim: "Drop an adventure here")
                } icon: {
                    Image(systemName: "tray.and.arrow.down")
                }
            } dropAction: { _, _, _ in }
            .padding()
        }
    }

    // snapshot-root: CoreRPG::GroupBoxTV
    @Test("GroupBoxTV")
    func snapshotGroupBoxTV() async throws {
        try await assertPreviewSnapshot("GroupBoxTV") {
            CoreRPG.GroupBoxTV {
                Text(verbatim: "Inside")
            } label: {
                Text(verbatim: "Header")
            }
        }
    }

    // snapshot-root: CoreRPG::MenuTV
    @Test("MenuTV")
    func snapshotMenuTV() async throws {
        try await assertPreviewSnapshot("MenuTV") {
            CoreRPG.MenuTV {
                Button(action: {}) {
                    Text(verbatim: "Edit")
                }
                Button(action: {}) {
                    Text(verbatim: "Duplicate")
                }
            } label: {
                Label {
                    Text(verbatim: "Actions")
                } icon: {
                    Image(systemName: "ellipsis.circle")
                }
            }
            .padding()
        }
    }

    // snapshot-root: CoreRPG::SectionGroupEditorView
    @Test("SectionGroupEditorView")
    func snapshotSectionGroupEditorView() async throws {
        try await assertPreviewSnapshot("SectionGroupEditorView") {
            List {
                CoreRPG.SectionGroupEditorView {
                    Toggle(isOn: .constant(true)) {
                        Text(verbatim: "Visible to players")
                    }
                } header: {
                    Text(verbatim: "Sharing")
                } footer: {
                    Text(verbatim: "This setting is synced to joined players.")
                }
            }
        }
    }

    // snapshot-root: CoreRPG::SendFeedbackButton
    @Test("SendFeedbackButton")
    func snapshotSendFeedbackButton() async throws {
        try await assertPreviewSnapshot("SendFeedbackButton") {
            CoreRPG.SendFeedbackButton(allReported: false, module: .map, secondActionIcon: "gear") {} secondAction: {}
                .contrastSnapshotBackground()
        }
    }

private func assertPreviewSnapshot<Content: View>(
    _ name: String,
    @ViewBuilder content: () -> Content
) async throws {
    let appGameStateModel = AppGameStateModel()
    assertRepositorySnapshot(
        of: content()
            .environment(appGameStateModel)
            .environment(AppNavigationModel(appGameStateModel: appGameStateModel))
            .environment(AppSettingsModel.previewFixture())
            .environment(AppWindowSizeModel())
            .environment(AppFocusModel())
            .environment(SearchBarVisibleModel())
            .environment(ScenesManager())
            .environment(GroupItemSelectionModel())
            .environment(ItemRootController.previewFixture())
            .cloudKitAccountChecksEnabled(false)
            .itemStateRestorationEnabled(false)
            .meshAnimationEnabled(false)
            .deterministicSnapshotEnvironment()
            .transaction { transaction in
                transaction.animation = nil
                transaction.disablesAnimations = true
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.background),
        as: .screen(),
        named: name
    )
}
}
