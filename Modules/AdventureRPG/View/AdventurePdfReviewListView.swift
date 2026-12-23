// @copyright André Trettin

#if !os(tvOS)

import CharacterRPG
import CoreRPG
import MapRPG
import PdfRPG
import PhotoRPG
import SwiftUI
import TableRPG

/// Where one item of the review is shown: pushed from the list. The review model and the root come from the environment of
/// the flow, since a pushed screen takes its environment from outside the stack.
enum AdventureReviewRoute: Hashable {
    case detail(UUID)
}

extension AdventureReviewRoute: NavigationDestination {
    var body: some View {
        switch self {
        case .detail(let itemId):
            AdventureReviewRouteView(itemId: itemId)
        }
    }
}

struct AdventureReviewRouteView: View {
    let itemId: UUID

    @Environment(AdventurePdfReviewModel.self) private var model: AdventurePdfReviewModel?
    @Environment(AdventureRootModel.self) private var root: AdventureRootModel?

    var body: some View {
        if let model, let root {
            AdventureReviewDetailView(model: model, root: root, itemId: itemId)
        }
    }
}

/// What the import made, in groups by type like the results of the search: Photos, Tables, Characters, Maps and the
/// Adventure. A row shows whether the item is kept or removed and changes its type; a tap on it opens the item
/// (`AdventureReviewDetailView`). It is the last part of the import flow, whose toolbar has Cancel and Done.
struct AdventurePdfReviewView: View {
    @Bindable var model: AdventurePdfReviewModel
    let root: AdventureRootModel
    /// The text checks found something that may make the text incomplete or out of order.
    var hasWarnings = false

    var body: some View {
        Group {
            if model.isEmpty {
                ContentUnavailableView {
                    Label {
                        Text("Nothing to Review", bundle: .module)
                    } icon: {
                        Image(systemName: "checklist")
                    }
                } description: {
                    Text("The import found nothing to check.", bundle: .module)
                }
            } else {
                AdventureReviewList(model: model, root: root)
            }
        }
        .safeAreaInset(edge: .top) {
            if hasWarnings {
                Label {
                    Text("The text may be incomplete or in the wrong order. Check the entries.", bundle: .module)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.yellow)
                }
                .font(.callout)
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.bar)
            }
        }
        .alert(
            Text("This could not be changed", bundle: .module),
            isPresented: Binding(get: { model.failure != nil }, set: { if !$0 { model.failure = nil } }),
            presenting: model.failure
        ) { _ in
            Button {} label: {
                Text("OK", bundle: .module)
            }
        } message: { message in
            Text(message)
        }
        .sheet(isPresented: Binding(get: { model.assignmentTarget != nil }, set: { if !$0 { model.assignmentTarget = nil } })) {
            if let target = model.assignmentTarget {
                // A Photo asks who gets it; the text of an entry asks where it goes.
                if model.current?.kind == .entry {
                    AdventureReviewTextTargetSheet(model: model, target: target)
                } else {
                    AdventureReviewOwnerSheet(model: model, target: target)
                }
            }
        }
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

/// The items by type, each group under a header with its icon, name and count.
struct AdventureReviewList: View {
    let model: AdventurePdfReviewModel
    let root: AdventureRootModel

    /// The rows show tags and description like the item list does at its largest size.
    @State private var listDisplayModel = ListDisplayModel(displayMode: .regular)

    var body: some View {
        List {
            ForEach(model.groups, id: \.kind) { group in
                Section {
                    ForEach(group.items) { item in
                        AdventureReviewRow(model: model, root: root, listDisplayModel: listDisplayModel, item: item)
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
    }
}

/// One item, looking like a row of the item list: thumbnail, name, tags and description. Under it the switch that keeps or
/// removes the item and, on its own line, the segmented control that changes its type. A tap on the item opens it.
struct AdventureReviewRow: View {
    let model: AdventurePdfReviewModel
    let root: AdventureRootModel
    let listDisplayModel: ListDisplayModel
    let item: AdventureReviewItem

    var body: some View {
        let isRemoved = model.isRemoved(item)
        VStack(alignment: .leading) {
            NavigationLink(to: AdventureReviewRoute.detail(item.id)) {
                AdventureReviewItemSummary(model: model, root: root, listDisplayModel: listDisplayModel, item: item)
            }
            .opacity(isRemoved ? 0.5 : 1)
            if let itemId = item.itemId, let badge = PdfImportReuseText.badge(for: model.reuse.origin(of: itemId)) {
                Label {
                    Text(badge)
                } icon: {
                    Image(systemName: "books.vertical")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Divider()
                .padding(4)
            AdventureReviewKeepSwitch(model: model, item: item)
            AdventureReviewTypePicker(model: model, item: item)
        }
    }
}

/// The item as the item list of its module shows it. The text of an entry of the Adventure is no item of a module, so it shows
/// its name and the start of its text.
struct AdventureReviewItemSummary: View {
    let model: AdventurePdfReviewModel
    let root: AdventureRootModel
    let listDisplayModel: ListDisplayModel
    let item: AdventureReviewItem

    var body: some View {
        if let itemRoot = itemRoot, let itemId = item.itemId {
            let resolved = itemRoot.itemControllable.itemOrEmpty(for: itemId)
            ItemRowView(
                root: itemRoot,
                model: resolved,
                cacheItemListModel: itemRoot.folderLinkControllable.cacheListItemModel,
                listDisplayModel: listDisplayModel,
                searchModel: itemRoot.folderLinkControllable.searchModel
            ) {
                if itemRoot.viewControllable.thumbnailRowViewType == .custom {
                    itemRoot.viewControllable.thumbnailRowView(for: itemId)
                } else if itemRoot.viewControllable.thumbnailRowViewType == .photo, let cacheController = itemRoot.cacheControllable {
                    ThumbnailRowPhotoView(cacheController: cacheController, model: resolved, listDisplayModel: listDisplayModel)
                }
            }
        } else {
            VStack(alignment: .leading) {
                Text(verbatim: model.name(of: item))
                    .font(.headline)
                Text(verbatim: model.description(of: item))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var itemRoot: (any ItemRootControllable)? {
        switch item.kind {
        case .photo: root.photoRoot
        case .map: root.mapRoot
        case .character: root.characterRoot
        case .table: root.tableRoot
        case .entry: nil
        }
    }
}

/// Keeps the item or marks it to be removed: the switch is on while the item is kept. The item is deleted when the review is done.
struct AdventureReviewKeepSwitch: View {
    let model: AdventurePdfReviewModel
    let item: AdventureReviewItem

    var body: some View {
        Toggle(isOn: Binding(get: { !model.isRemoved(item) }, set: { model.setRemoved(!$0, for: item) })) {
            Text("Keep", bundle: .module)
        }
    }
}

#Preview("Review of one item", traits: .mockData) {
    @Previewable @Environment(AdventureRootModel.self) var root
    let item = AdventureReviewItem(kind: .map, itemId: root.mapRoot.itemControllable.itemDataModel.items[0], name: "Map", page: 1)
    let session = AdventurePdfReviewSession(adventureId: root.itemController.itemDataModel.items[0], pdfId: UUID(), name: "PDF", items: [item])
    let review = AdventurePdfReviewModel(session: session, controller: AdventurePdfReviewController(root: root), loadPage: { _ in nil })
    ManagedNavigationStack {
        AdventureReviewDetailView(model: review, root: root, itemId: item.id)
    }
    .preferredColorScheme(.dark)
    .environment(AppWindowSizeModel())
    .environment(AppGameStateModel())
    .environment(AppFocusModel())
    .environment(ScenesManager())
    .environment(SearchBarVisibleModel())
}

#Preview("Map for a Photo", traits: .mockData) {
    @Previewable @Environment(AdventureRootModel.self) var root
    let items = [
        AdventureReviewItem(kind: .photo, itemId: root.photoRoot.itemControllable.itemDataModel.items[0], name: "Photo", page: 2),
        AdventureReviewItem(kind: .entry, entryId: UUID(), name: "The Hall", page: 2),
        AdventureReviewItem(kind: .entry, entryId: UUID(), name: "The Cellar", page: 6)
    ]
    let session = AdventurePdfReviewSession(adventureId: root.itemController.itemDataModel.items[0], pdfId: UUID(), name: "PDF", items: items)
    let review = AdventurePdfReviewModel(session: session, controller: AdventurePdfReviewController(root: root), loadPage: { _ in nil })
    AdventureReviewOwnerSheet(model: review, target: .map)
        .preferredColorScheme(.dark)
        .environment(AppGameStateModel())
}

#Preview("Where the text goes", traits: .mockData) {
    @Previewable @Environment(AdventureRootModel.self) var root
    let items = [
        AdventureReviewItem(kind: .entry, entryId: UUID(), name: "The Hall", page: 5),
        AdventureReviewItem(kind: .table, itemId: root.tableRoot.itemControllable.itemDataModel.items[0], name: "Table", page: 3)
    ]
    let session = AdventurePdfReviewSession(adventureId: root.itemController.itemDataModel.items[0], pdfId: UUID(), name: "PDF", items: items)
    let review = AdventurePdfReviewModel(session: session, controller: AdventurePdfReviewController(root: root), loadPage: { _ in nil })
    AdventureReviewTextTargetSheet(model: review, target: .table)
        .preferredColorScheme(.dark)
        .environment(AppGameStateModel())
}

#Preview("Review list of text", traits: .mockData) {
    @Previewable @Environment(AdventureRootModel.self) var root
    let items = [
        AdventureReviewItem(kind: .entry, entryId: UUID(), name: "The Hall", page: 5),
        AdventureReviewItem(kind: .entry, entryId: UUID(), name: "The Cellar", page: 6)
    ]
    let session = AdventurePdfReviewSession(adventureId: root.itemController.itemDataModel.items[0], pdfId: UUID(), name: "PDF", items: items)
    let review = AdventurePdfReviewModel(session: session, controller: AdventurePdfReviewController(root: root), loadPage: { _ in nil })
    ManagedNavigationStack {
        AdventurePdfReviewView(model: review, root: root)
            .navigationTitle(Text(verbatim: "PDF"))
    }
    .preferredColorScheme(.dark)
    .environment(review)
    .environment(root)
    .environment(AppWindowSizeModel())
    .environment(AppGameStateModel())
    .environment(AppFocusModel())
    .environment(ScenesManager())
    .environment(SearchBarVisibleModel())
}

#Preview("Review list", traits: .mockData) {
    @Previewable @Environment(AdventureRootModel.self) var root
    let items = [
        AdventureReviewItem(kind: .photo, itemId: root.photoRoot.itemControllable.itemDataModel.items[0], name: "Photo", page: 2),
        AdventureReviewItem(kind: .map, itemId: root.mapRoot.itemControllable.itemDataModel.items[0], name: "Map", page: 1),
        AdventureReviewItem(kind: .table, itemId: root.tableRoot.itemControllable.itemDataModel.items[0], name: "Table", page: 3),
        AdventureReviewItem(kind: .character, itemId: root.characterRoot.itemControllable.itemDataModel.items[0], name: "Character", page: 4),
        AdventureReviewItem(kind: .entry, entryId: UUID(), name: "The Hall", page: 5)
    ]
    let session = AdventurePdfReviewSession(adventureId: root.itemController.itemDataModel.items[0], pdfId: UUID(), name: "PDF", items: items)
    let review = AdventurePdfReviewModel(session: session, controller: AdventurePdfReviewController(root: root), loadPage: { _ in nil })
    ManagedNavigationStack {
        AdventurePdfReviewView(model: review, root: root)
            .navigationTitle(Text(verbatim: "PDF"))
    }
    .preferredColorScheme(.dark)
    .environment(review)
    .environment(root)
    .environment(AppWindowSizeModel())
    .environment(AppGameStateModel())
    .environment(AppFocusModel())
    .environment(ScenesManager())
    .environment(SearchBarVisibleModel())
}

#endif
