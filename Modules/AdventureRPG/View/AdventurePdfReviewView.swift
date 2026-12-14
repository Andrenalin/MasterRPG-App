// @copyright André Trettin

#if !os(tvOS)

import CharacterRPG
import CoreRPG
import GeneratorRPG
import MapRPG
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

/// The page of the PDF with the place of the item marked, and next to it (regular width) or below it (compact width) what was
/// extracted: name, description, keep or delete. It is the last part of the import flow, whose toolbar has its Done.
struct AdventurePdfReviewView: View {
    let model: AdventurePdfReviewModel
    let root: AdventureRootModel
    /// The text checks found something that may make the text incomplete or out of order.
    var hasWarnings = false
    /// The last item was kept: the flow ends.
    let onFinish: () -> Void

#if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
#endif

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
                layout {
                    AdventureReviewSourceView(model: model)
                    AdventureReviewItemPanel(model: model, root: root, onFinish: onFinish)
                }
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
        .task { await model.show() }
    }

    /// Compact width: the page above, the data below. Otherwise: page left, data right. One layout type for both, so the
    /// fields keep what is typed when the width changes.
    private var layout: AnyLayout {
#if os(iOS)
        horizontalSizeClass == .compact ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
#else
        AnyLayout(HStackLayout())
#endif
    }
}

/// What the item was made from, to compare it with the data: the page of the PDF with the place of the item marked, for every
/// kind of item (a Photo too; the Photo itself is in the form). It zooms with a pinch.
struct AdventureReviewSourceView: View {
    let model: AdventurePdfReviewModel

    var body: some View {
        VStack(spacing: 0) {
            AdventureReviewZoomView {
                AdventureReviewPageView(snapshot: model.snapshot, areas: model.areasOnPage)
            }
            .id("\(model.current?.id.uuidString ?? "")-\(model.shownPage ?? 0)")
            AdventureReviewPagePicker(model: model)
        }
    }
}

/// The pages of an item that is on more than one: the user chooses which one is shown, each with the places of the item on it.
struct AdventureReviewPagePicker: View {
    @Bindable var model: AdventurePdfReviewModel

    private var selection: Binding<Int> {
        Binding {
            model.shownPage ?? model.pages.first ?? 1
        } set: { page in
            Task { await model.showPage(page) }
        }
    }

    var body: some View {
        if model.pages.count > 1 {
            Picker(selection: selection) {
                ForEach(model.pages, id: \.self) { page in
                    Text("Page \(page)", bundle: .module).tag(page)
                }
            } label: {
                Text("PDF page", bundle: .module)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding()
        }
    }
}

/// The Photo in the viewer of the Photos module: pinch to zoom, drag to move, double tap to zoom in and out.
struct AdventureReviewPhotoView: View {
    let root: AdventureRootModel
    let photoId: UUID

    var body: some View {
        GeometryReader { proxy in
            root.photoRoot.viewController.photoDetailView(root: root.photoRoot, for: photoId, size: proxy.size)
                .environment(root.photoRoot)
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .aspectRatio(Self.aspectRatio, contentMode: .fit)
    }

    /// The shape of the space the Photo is shown in, in a list of fields.
    private static var aspectRatio: Double { 4.0 / 3.0 }
}

/// What the shown item is in its module, opened in a sheet: the viewer of the module with its editing, as a window or the game
/// shows it. The sheet has its own navigation, so what the viewer opens (the map editor) does not land in the import flow.
struct AdventureReviewItemSheet: View {
    let root: AdventureRootModel
    let kind: AdventureReviewItem.Kind
    let itemId: UUID

    @Environment(\.dismiss) private var dismiss

    private static var configuration: ViewerConfiguration {
        ViewerConfiguration(closeButton: false, addToolbar: true)
    }

    var body: some View {
        ManagedNavigationStack(name: "AdventurePdfReviewItem") {
            content
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button {
                            dismiss()
                        } label: {
                            Text("Done", bundle: .module)
                        }
                    }
                }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch kind {
        case .map:
            root.mapRoot.viewController.viewer(root: root.mapRoot, itemId: itemId, configuration: Self.configuration)
                .environment(root.mapRoot)
        case .character:
            root.characterRoot.viewController.viewer(root: root.characterRoot, itemId: itemId, configuration: Self.configuration)
                .environment(root.characterRoot)
        case .table:
            root.tableRoot.viewController.viewer(root: root.tableRoot, itemId: itemId, configuration: Self.configuration)
                .environment(root.tableRoot)
        case .entry:
            root.viewController.viewer(root: root, itemId: itemId, configuration: Self.configuration)
                .environment(root)
        case .photo:
            AdventureReviewPhotoView(root: root, photoId: itemId)
        }
    }
}

/// Shows `content` so it can be zoomed with a pinch (a trackpad pinch on the Mac), moved with a drag while it is zoomed, and
/// zoomed in and out with a double tap. The content keeps what it draws over itself (the marked places of a page) in place.
struct AdventureReviewZoomView<Content: View>: View {
    @ViewBuilder let content: Content

    @State private var zoom = 1.0
    @State private var offset = CGSize.zero
    @GestureState private var pinch = 1.0
    @GestureState private var drag = CGSize.zero

    private static var maximumZoom: Double { 6 }
    private static var doubleTapZoom: Double { 2.5 }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let currentZoom = Self.clamped(zoom * pinch)
            let currentOffset = Self.clamped(
                CGSize(width: offset.width + drag.width, height: offset.height + drag.height), zoom: currentZoom, in: size
            )
            content
                .frame(width: size.width, height: size.height)
                .scaleEffect(currentZoom)
                .offset(currentOffset)
                .frame(width: size.width, height: size.height)
                .clipped()
                .contentShape(.rect)
                .gesture(
                    MagnifyGesture()
                        .updating($pinch) { value, state, _ in state = value.magnification }
                        .onEnded { value in
                            zoom = Self.clamped(zoom * value.magnification)
                            offset = Self.clamped(offset, zoom: zoom, in: size)
                        }
                        .simultaneously(
                            with: DragGesture()
                                .updating($drag) { value, state, _ in state = zoom > 1 ? value.translation : .zero }
                                .onEnded { value in
                                    guard zoom > 1 else { return }
                                    offset = Self.clamped(
                                        CGSize(width: offset.width + value.translation.width, height: offset.height + value.translation.height),
                                        zoom: zoom, in: size
                                    )
                                }
                        )
                )
                .onTapGesture(count: 2) {
                    withAnimation(.smooth) {
                        zoom = zoom > 1 ? 1 : Self.doubleTapZoom
                        offset = .zero
                    }
                }
                .accessibilityAction(named: Text("Zoom in", bundle: .module)) {
                    zoom = Self.clamped(zoom * 1.5)
                }
                .accessibilityAction(named: Text("Zoom out", bundle: .module)) {
                    zoom = Self.clamped(zoom / 1.5)
                    offset = Self.clamped(offset, zoom: zoom, in: size)
                }
        }
    }

    /// 1...maximum: the content is never smaller than the view.
    static func clamped(_ zoom: Double) -> Double {
        min(max(zoom, 1), maximumZoom)
    }

    /// The offset that keeps the zoomed content over the whole view.
    static func clamped(_ offset: CGSize, zoom: Double, in size: CGSize) -> CGSize {
        let limitX = size.width * (zoom - 1) / 2
        let limitY = size.height * (zoom - 1) / 2
        return CGSize(width: min(max(offset.width, -limitX), limitX), height: min(max(offset.height, -limitY), limitY))
    }
}

/// A page as a picture, with the places that were found on it.
struct AdventureReviewPageView: View {
    let snapshot: PdfPageSnapshot?
    let areas: [PdfPageArea]

    var body: some View {
        if let snapshot {
            Image(decorative: snapshot.image, scale: 1)
                .resizable()
                .scaledToFit()
                .overlay {
                    AdventureReviewAreasOverlay(areas: areas, pageSize: snapshot.size)
                }
                .accessibilityLabel(Text("PDF page", bundle: .module))
        } else {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// Marks places of a page. The rectangles are in PDF points, the origin at the bottom left.
struct AdventureReviewAreasOverlay: View {
    let areas: [PdfPageArea]
    let pageSize: CGSize

    var body: some View {
        GeometryReader { proxy in
            ForEach(Array(areas.enumerated()), id: \.offset) { _, area in
                let frame = Self.frame(of: area.rect, pageSize: pageSize, in: proxy.size)
                Rectangle()
                    .fill(.tint.opacity(0.25))
                    .overlay { Rectangle().stroke(.tint) }
                    .frame(width: frame.width, height: frame.height)
                    .position(x: frame.midX, y: frame.midY)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// `rect` of a page of `pageSize` points, as drawn in a view of `size`.
    static func frame(of rect: CGRect, pageSize: CGSize, in size: CGSize) -> CGRect {
        guard pageSize.width > 0, pageSize.height > 0 else { return .zero }
        let scaleX = size.width / pageSize.width
        let scaleY = size.height / pageSize.height
        return CGRect(
            x: rect.minX * scaleX,
            y: (pageSize.height - rect.maxY) * scaleY,
            width: rect.width * scaleX,
            height: rect.height * scaleY
        )
    }
}

/// The item that is shown: its step and place in it, name and description; the bottom bar keeps it, deletes it or goes back.
struct AdventureReviewItemPanel: View {
    @Bindable var model: AdventurePdfReviewModel
    let root: AdventureRootModel
    /// The last item was kept: the review is done.
    let onFinish: () -> Void

    @State private var confirmsDelete = false

    var body: some View {
        if let current = model.current {
            Form {
                Section {
                    LabeledContent {
                        if let position = model.stepPosition {
                            Text("\(position.number) of \(position.count)", bundle: .module)
                        }
                    } label: {
                        Label {
                            Text(current.kind.title)
                        } icon: {
                            Image(systemName: current.kind.systemImage)
                                .foregroundStyle(current.kind.color)
                        }
                    }
                    Text("Page \(current.page)", bundle: .module)
                        .foregroundStyle(.secondary)
                    if !model.retypes.isEmpty {
                        AdventureReviewTypeMenu(model: model)
                    }
                    if model.openableItemId != nil {
                        Button {
                            model.openItem()
                        } label: {
                            Text("Open \(current.kind == .entry ? current.kind.title : current.kind.singularTitle)", bundle: .module)
                        }
                    }
                }
                Section {
                    TextField(text: $model.draftName) {
                        Text("Name", bundle: .module)
                    }
                    TextField(text: $model.draftDescription, axis: .vertical) {
                        Text("Description", bundle: .module)
                    }
                    .lineLimit(3...12)
                }
                // The Photo itself: the source above is always the page of the PDF.
                if current.kind == .photo, let photoId = current.itemId {
                    Section {
                        AdventureReviewPhotoView(root: root, photoId: photoId)
                            .id(current.id)
                    } header: {
                        Text("Photo", bundle: .module)
                    }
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
            .formStyle(.grouped)
            .sheet(isPresented: Binding(get: { model.assignmentTarget != nil }, set: { if !$0 { model.assignmentTarget = nil } })) {
                if let target = model.assignmentTarget {
                    AdventureReviewOwnerSheet(model: model, target: target)
                }
            }
            .sheet(isPresented: $model.isShowingItem, onDismiss: { model.itemClosed() }) {
                if let itemId = model.openableItemId {
                    AdventureReviewItemSheet(root: root, kind: current.kind, itemId: itemId)
                }
            }
            .safeAreaInset(edge: .bottom) {
                AdventureReviewNavigationBar(model: model, confirmsDelete: $confirmsDelete, onFinish: onFinish)
            }
            .confirmationDialog(
                Text("Delete \(current.name)?", bundle: .module), isPresented: $confirmsDelete, titleVisibility: .visible
            ) {
                Button(role: .destructive) {
                    Task { await model.deleteCurrent() }
                } label: {
                    Text("Delete", bundle: .module)
                }
            } message: {
                Text("It is removed, with its link in the adventure. The text of the PDF it was made from goes back into the adventure.", bundle: .module)
            }
        }
    }
}

/// The types of the shown item. A picture is an Adventure picture (a Photo), a Character or a Map: toggles, the checkmark is
/// on the one it is now. A Photo made a Character or Map asks who gets it first (`AdventureReviewOwnerSheet`). What else the
/// item can be made into follows as buttons.
struct AdventureReviewTypeMenu: View {
    @Bindable var model: AdventurePdfReviewModel

    private var isPicture: Bool {
        model.current.map { $0.kind == .photo || $0.kind == .map } ?? false
    }

    /// The type the shown item has now, as the menu names it.
    private var currentTitle: Text {
        switch model.current?.kind {
        case .photo?: Text("Adventure", bundle: .module)
        case let kind?: Text(kind.singularTitle)
        case nil: Text(verbatim: "")
        }
    }

    var body: some View {
        LabeledContent {
            Menu {
                if isPicture {
                    Toggle(isOn: pictureBinding(.photo)) {
                        Text("Adventure", bundle: .module)
                    }
                    if model.current?.kind == .photo {
                        Toggle(isOn: pictureBinding(.character)) {
                            Text("Character", bundle: .module)
                        }
                    }
                    Toggle(isOn: pictureBinding(.map)) {
                        Text("Map", bundle: .module)
                    }
                    let others = model.retypes.filter { $0 != .map && $0 != .photo }
                    if !others.isEmpty {
                        Divider()
                        ForEach(others, id: \.title) { target in
                            button(for: target)
                        }
                    }
                } else {
                    ForEach(model.retypes, id: \.title) { target in
                        button(for: target)
                    }
                }
            } label: {
                currentTitle
            }
        } label: {
            Text("Change Type", bundle: .module)
        }
    }

    private func button(for target: AdventurePdfReviewController.Retype) -> some View {
        Button {
            Task { await model.retypeCurrent(to: target) }
        } label: {
            Text(target.title)
        }
    }

    /// On when the shown item is `target`; turning it on changes the item into it (a Photo to a Character or Map asks who
    /// gets it), turning off the one that is on does nothing.
    private func pictureBinding(_ target: AdventurePdfReviewController.Retype) -> Binding<Bool> {
        Binding {
            switch (model.current?.kind, target) {
            case (.map?, .map), (.photo?, .photo): true
            default: false
            }
        } set: { isOn in
            guard isOn else { return }
            if model.current?.kind == .photo, target == .character || target == .map {
                model.assignmentTarget = target
            } else {
                Task { await model.retypeCurrent(to: target) }
            }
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
                        Task { await model.assignCurrentPhoto(as: target, to: choice ?? defaultChoice) }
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

/// Back, delete and keep, over all the steps in order. Keep goes on to the next item; on the last one it ends the review.
struct AdventureReviewNavigationBar: View {
    let model: AdventurePdfReviewModel
    @Binding var confirmsDelete: Bool
    let onFinish: () -> Void

    var body: some View {
        HStack {
            Button {
                Task { await model.goBack() }
            } label: {
                Label {
                    Text("Back", bundle: .module)
                } icon: {
                    Image(systemName: "chevron.backward")
                }
            }
            .disabled(!model.canGoBack)
            Spacer()
            Button(role: .destructive) {
                confirmsDelete = true
            } label: {
                Label {
                    Text("Delete", bundle: .module)
                } icon: {
                    Image(systemName: "trash")
                }
            }
            Spacer()
            Button {
                if model.canGoForward {
                    Task { await model.goForward() }
                } else {
                    onFinish()
                }
            } label: {
                Label {
                    Text("Keep", bundle: .module)
                } icon: {
                    Image(systemName: "checkmark")
                }
            }
            .buttonStyle(.borderedProminent)
        }
        .labelStyle(.titleAndIcon)
        .buttonStyle(.bordered)
        .padding()
        .background(.bar)
    }
}

#endif
