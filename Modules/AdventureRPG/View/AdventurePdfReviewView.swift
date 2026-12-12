// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import GeneratorRPG
import SwiftUI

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

/// The review of an Adventure made from a PDF, as the content of the review window (macOS, visionOS). It looks the review up by
/// the id of the Adventure that the window was opened for.
public struct AdventurePdfReviewWindowContent: View {
    public init(root: AdventureRootModel, adventureId: UUID?) {
        self.root = root
        self.adventureId = adventureId
    }

    let root: AdventureRootModel
    let adventureId: UUID?

    @Environment(\.dismiss) private var dismiss

    public var body: some View {
        if let adventureId, let model = root.pdfReviews[adventureId] {
            AdventurePdfReviewView(model: model) {
                root.pdfReviews[adventureId] = nil
                dismiss()
            }
        } else {
            ContentUnavailableView {
                Label {
                    Text("Nothing to Review", bundle: .module)
                } icon: {
                    Image(systemName: "checklist")
                }
            }
        }
    }
}

/// The page of the PDF with the place of the item marked, and next to it (regular width) or below it (compact width) what was
/// extracted: name, description, keep or delete.
struct AdventurePdfReviewView: View {
    let model: AdventurePdfReviewModel
    let onClose: () -> Void

#if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
#endif

    var body: some View {
        NavigationStack {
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
                        AdventureReviewPageView(snapshot: model.snapshot, areas: model.areasOnPage)
                        AdventureReviewItemPanel(model: model)
                    }
                }
            }
            .navigationTitle(Text(model.name))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        model.finish()
                        onClose()
                    } label: {
                        Text("Done", bundle: .module)
                    }
                }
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

/// The item that is shown: its step and place in it, name, description, and the choices to keep it, delete it or go on.
struct AdventureReviewItemPanel: View {
    @Bindable var model: AdventurePdfReviewModel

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
                        Text(current.kind.title)
                    }
                    Text("Page \(current.page)", bundle: .module)
                        .foregroundStyle(.secondary)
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
                Section {
                    Menu {
                        ForEach(model.retypes, id: \.title) { target in
                            Button {
                                Task { await model.retypeCurrent(to: target) }
                            } label: {
                                Text(target.title)
                            }
                        }
                    } label: {
                        Text("Change Type", bundle: .module)
                    }
                    Button(role: .destructive) {
                        confirmsDelete = true
                    } label: {
                        Text("Delete \(current.kind.singularTitle)", bundle: .module)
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
            .safeAreaInset(edge: .bottom) {
                AdventureReviewNavigationBar(model: model)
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

/// Back and next, over all the steps in order.
struct AdventureReviewNavigationBar: View {
    let model: AdventurePdfReviewModel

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
            Button {
                Task { await model.goForward() }
            } label: {
                Label {
                    Text("Next", bundle: .module)
                } icon: {
                    Image(systemName: "chevron.forward")
                }
                .labelStyle(.titleAndIcon)
            }
            .disabled(!model.canGoForward)
        }
        .buttonStyle(.bordered)
        .padding()
        .background(.bar)
    }
}

#endif
