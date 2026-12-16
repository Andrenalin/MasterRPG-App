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

/// One item of the review, pushed from the list: the page of the PDF with the place of the item marked, and the editor of the
/// item's module. On iOS (compact and regular width) the editor fills the screen and the page is a panel that slides in from
/// the trailing edge, like the side panels of the game screen; elsewhere the page is left, the editor right. The primary action
/// of the toolbar shows or hides the page. On a compact screen (`AppWindowSizeModel`) editing a header or an entry hides it
/// until editing ends.
struct AdventureReviewDetailView: View {
    let model: AdventurePdfReviewModel
    let root: AdventureRootModel
    /// The item that was tapped in the list.
    let itemId: UUID

    @Environment(AppWindowSizeModel.self) private var appSizeModel
    @State private var isEditorOverlayShown = false

    var body: some View {
        Group {
            if usesSidePanel {
                AdventureReviewItemPanel(model: model, root: root)
                    .modifier(AdventureReviewSidePanelModifier(model: model))
            } else {
                HStack {
                    if model.isPageShown {
                        AdventureReviewSourceView(model: model)
                    }
                    AdventureReviewItemPanel(model: model, root: root)
                }
            }
        }
        .animation(.default, value: model.isPageShown)
        .navigationTitle(Text(verbatim: model.shownName))
        .navigationBarTitleDisplayModeAll(.inline)
        .toolbar {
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
                        Image(systemName: usesSidePanel ? "rectangle.trailingthird.inset.filled" : "rectangle.leadingthird.inset.filled")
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

    /// iOS shows the page as the panel at the trailing edge, on every width.
    private var usesSidePanel: Bool {
#if os(iOS)
        true
#else
        false
#endif
    }
}

#if os(iOS)
/// The page of the PDF as a panel at the trailing edge, drawn like the side panels of the game screen: a thin material with
/// rounded leading corners and a shadow, a grabber on its leading edge that resizes it (a double tap sets the width back), and
/// a trailing safe-area inset of its width, so the editor beside it scrolls clear of it.
struct AdventureReviewSidePanelModifier: ViewModifier {
    let model: AdventurePdfReviewModel

    /// The width of the panel as a part of the width of the screen.
    @State private var widthFraction = AdventureReviewSidePanelSizes.defaultFraction
    @State private var containerWidth: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .trailing, spacing: 0) {
                if model.isPageShown {
                    AdventureReviewSidePanel(
                        model: model,
                        width: panelWidth,
                        onResize: { width in
                            guard containerWidth > 0 else { return }
                            widthFraction = AdventureReviewSidePanelSizes.clamped(width / containerWidth)
                        },
                        onReset: { widthFraction = AdventureReviewSidePanelSizes.defaultFraction }
                    )
                    .transition(.move(edge: .trailing))
                }
            }
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { width in
                containerWidth = width
            }
    }

    private var panelWidth: CGFloat {
        containerWidth * widthFraction
    }
}

enum AdventureReviewSidePanelSizes {
    static let defaultFraction: CGFloat = 0.5
    static let minimumFraction: CGFloat = 0.25
    static let maximumFraction: CGFloat = 0.75

    static func clamped(_ fraction: CGFloat) -> CGFloat {
        min(max(fraction, minimumFraction), maximumFraction)
    }
}

struct AdventureReviewSidePanel: View {
    let model: AdventurePdfReviewModel
    let width: CGFloat
    let onResize: (CGFloat) -> Void
    let onReset: () -> Void

    /// Rounded on the leading edge only.
    private static var shape: UnevenRoundedRectangle {
        .rect(topLeadingRadius: 14, bottomLeadingRadius: 14, bottomTrailingRadius: 0, topTrailingRadius: 0)
    }

    var body: some View {
        AdventureReviewSourceView(model: model)
            // Clear of the grabber on the leading edge.
            .padding(.leading, AdventureReviewPanelHandle.edgeReservation)
            .frame(width: width)
            .clipShape(Self.shape)
            // The material goes on under the home indicator and the trailing safe area.
            .background {
                Self.shape
                    .fill(.ultraThinMaterial)
                    .ignoresSafeArea(edges: [.bottom, .trailing])
                    .shadow(radius: 8)
            }
            .overlay(alignment: .leading) {
                AdventureReviewPanelHandle(width: width, onChange: onResize, onReset: onReset)
            }
    }
}

/// The grabber of the panel: a short, slim capsule just inside its leading edge, in the quiet tint of the grabbers of the game
/// screen, firmer while it is dragged. Dragging it toward the leading edge makes the panel wider.
struct AdventureReviewPanelHandle: View {
    let width: CGFloat
    let onChange: (CGFloat) -> Void
    let onReset: () -> Void

    @State private var startWidth: CGFloat?

    /// How far one step of the accessibility adjustment moves.
    private static let accessibilityStep: CGFloat = 40
    private static let gripThickness: CGFloat = 5
    private static let gripLength: CGFloat = 36
    private static let gripInset: CGFloat = 6
    /// The strip along the edge that the grabber needs: the inset, the grabber and a gap.
    static let edgeReservation: CGFloat = 16
    private static let touchThickness: CGFloat = 24
    private static let touchLength: CGFloat = 64

    @Environment(\.layoutDirection) private var layoutDirection

    var body: some View {
        Capsule()
            // A fixed color, so the grabber matches the ones of the game screen wherever it sits.
            .fill(Color.primary.opacity(startWidth == nil ? 0.25 : 0.45))
            .frame(width: Self.gripThickness, height: Self.gripLength)
            .padding(.leading, Self.gripInset)
            .frame(width: Self.touchThickness, height: Self.touchLength, alignment: .leading)
            .contentShape(.rect)
            .gesture(drag)
            .onTapGesture(count: 2, perform: onReset)
            .accessibilityElement()
            .accessibilityLabel(Text("Resize Panel", bundle: .module))
            .accessibilityAdjustableAction { adjustment in
                switch adjustment {
                case .increment: onChange(width + Self.accessibilityStep)
                case .decrement: onChange(width - Self.accessibilityStep)
                @unknown default: break
                }
            }
    }

    private var drag: some Gesture {
        // The global space: the handle moves with the panel it resizes, so its own space would feed back.
        DragGesture(minimumDistance: 1, coordinateSpace: .global)
            .onChanged { gesture in
                let start = startWidth ?? width
                startWidth = start
                // Dragging toward the leading edge (left, or right when the layout is right to left) makes the panel wider.
                let travel = layoutDirection == .rightToLeft ? gesture.translation.width : -gesture.translation.width
                onChange(start + travel)
            }
            .onEnded { _ in
                startWidth = nil
            }
    }
}
#else
struct AdventureReviewSidePanelModifier: ViewModifier {
    let model: AdventurePdfReviewModel

    func body(content: Content) -> some View {
        content
    }
}
#endif

/// What the item was made from, to compare it with the data: the page of the PDF with the place of the item marked, for every
/// kind of item (a Photo too; the Photo itself is in the form). It zooms with a pinch.
struct AdventureReviewSourceView: View {
    let model: AdventurePdfReviewModel

    var body: some View {
        VStack(spacing: 0) {
            AdventureReviewZoomView {
                AdventureReviewPageView(snapshot: model.snapshot, areas: model.areasOnPage, highlighted: model.highlightedAreas)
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
    /// The place of the entry selected in the editor: marked on top of the places of the item.
    var highlighted: [PdfPageArea] = []

    var body: some View {
        if let snapshot {
            Image(decorative: snapshot.image, scale: 1)
                .resizable()
                .scaledToFit()
                .overlay {
                    AdventureReviewAreasOverlay(areas: areas, pageSize: snapshot.size)
                }
                .overlay {
                    AdventureReviewAreasOverlay(areas: highlighted, pageSize: snapshot.size, isHighlight: true)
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
    /// The place of the selected entry: a firmer mark in another color than the places of the item.
    var isHighlight = false

    var body: some View {
        GeometryReader { proxy in
            // Two equal places draw one mark: the area is its own identity.
            ForEach(Self.unique(areas), id: \.self) { area in
                let frame = Self.frame(of: area.rect, pageSize: pageSize, in: proxy.size)
                Rectangle()
                    .fill(isHighlight ? AnyShapeStyle(Color.orange.opacity(0.4)) : AnyShapeStyle(.tint.opacity(0.25)))
                    .overlay { Rectangle().stroke(isHighlight ? AnyShapeStyle(Color.orange) : AnyShapeStyle(.tint), lineWidth: isHighlight ? 3 : 1) }
                    .frame(width: frame.width, height: frame.height)
                    .position(x: frame.midX, y: frame.midY)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// `areas` without a place that comes twice, in their order.
    static func unique(_ areas: [PdfPageArea]) -> [PdfPageArea] {
        var seen = Set<PdfPageArea>()
        return areas.filter { seen.insert($0).inserted }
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
