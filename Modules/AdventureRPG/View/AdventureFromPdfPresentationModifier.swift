// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import PdfRPG
import SwiftUI

/// Hosts "New Adventure from PDF" of the Adventure list: it adds the choice to the list's "+"
/// menu and presents what follows, like `CharacterFromPdfPresentationModifier` does.
///
/// 1. A sheet to choose the PDF item. There is no reference Adventure.
/// 2. A progress sheet while the PDF is read; Cancel saves nothing.
/// 3. An alert that offers to go to the new Adventure, or tells what went wrong.
struct AdventureFromPdfPresentationModifier: ViewModifier {
    static let choiceId = "pdf"

    let root: AdventureRootModel

    @Environment(\.routeActions) private var routeActions
    @Environment(ScenesManager.self) private var scenesManager

    /// The Adventure whose review is shown in a full screen cover (iOS); macOS and visionOS open a window instead.
    @State private var reviewedAdventureId: UUID?
    @State private var model: AdventurePdfImportModel
    @State private var pdfSelection = ItemSelectionModel(isSingleSelection: true, allowCollections: false)

    init(root: AdventureRootModel) {
        self.root = root
        _model = State(initialValue: AdventurePdfImportModel(steps: root.pdfImportSteps))
    }

    func body(content: Content) -> some View {
        content
            .environment(\.newItemSourceAction, action)
            .focusedValue(\.newItemSourceAction, action)
            .sizedSheet(isPresented: isChoosing, idealSize: .pickerSheet, onDismiss: model.sheetDidDismiss) {
                AdventurePdfPickerView(onCancel: model.cancelChoosing) {
                    root.pdfRoot.viewController.linkListView(type: .selection, itemSelectionModel: pdfSelection)
                }
            }
            .onChange(of: pdfSelection.itemId) {
                guard let itemId = pdfSelection.itemId else { return }
                pdfSelection.resetSelection(itemId: nil, entryId: nil)
                model.choosePdf(itemId)
            }
            .sizedSheet(isPresented: isRunning, idealSize: .panelSheet) {
                AdventurePdfImportProgressView(model: model)
            }
            .alert(
                Text("Adventure Created", bundle: .module),
                isPresented: isFinished,
                presenting: finished
            ) { finished in
                Button(role: .cancel) {} label: {
                    Text("Cancel", bundle: .module)
                }
                Button {
                    routeActions.routePage(.adventure, finished.adventureId, nil)
                } label: {
                    Text("Go to Adventure", bundle: .module)
                }
                Button {
                    review(adventureId: finished.adventureId)
                } label: {
                    Text("Review", bundle: .module)
                }
            } message: { finished in
                if finished.hasWarnings {
                    Text("The adventure \(finished.name) was created from the PDF. Its text may be incomplete or in the wrong order. Go to the adventure?", bundle: .module)
                } else {
                    Text("The adventure \(finished.name) was created from the PDF. Go to the adventure?", bundle: .module)
                }
            }
            .alert(
                Text("The PDF could not be read", bundle: .module),
                isPresented: isFailed,
                presenting: failureMessage
            ) { _ in
                Button {} label: {
                    Text("OK", bundle: .module)
                }
            } message: { message in
                Text(message)
            }
#if os(iOS)
            .fullScreenCover(isPresented: isReviewing) {
                if let adventureId = reviewedAdventureId, let review = root.pdfReviews[adventureId] {
                    AdventurePdfReviewView(model: review) { closeReview() }
                }
            }
#endif
    }

    // MARK: - Review

    /// Opens the review of the import that made `adventureId`: a full screen cover on iOS, a window on macOS and visionOS.
    private func review(adventureId: UUID) {
        guard let session = model.result, session.adventureId == adventureId else { return }
        root.beginPdfReview(session)
#if os(iOS)
        reviewedAdventureId = adventureId
#else
        scenesManager.openWindow(.adventurePdfReview, selection: WindowItemSelection(itemId: adventureId))
#endif
    }

    private func closeReview() {
        if let adventureId = reviewedAdventureId { root.pdfReviews[adventureId] = nil }
        reviewedAdventureId = nil
    }

    private var isReviewing: Binding<Bool> {
        Binding(get: { reviewedAdventureId != nil }, set: { if !$0 { closeReview() } })
    }

    // MARK: - Action

    private var action: NewItemSourceAction {
        NewItemSourceAction(
            id: .object(ObjectIdentifier(root)),
            choices: [
                NewItemSourceAction.Choice(
                    id: Self.choiceId,
                    title: LocalizedStringResource("New Adventure from PDF…", bundle: .module),
                    systemImage: "doc.text.magnifyingglass"
                )
            ]
        ) { [weak model] _ in
            model?.begin()
        }
    }

    // MARK: - Bindings

    private var isChoosing: Binding<Bool> {
        Binding(get: { model.isChoosing }, set: { if !$0, model.isChoosing { model.cancelChoosing() } })
    }

    private var isRunning: Binding<Bool> {
        Binding(get: { model.isRunning }, set: { if !$0 { model.cancel() } })
    }

    private var finished: (adventureId: UUID, name: String, hasWarnings: Bool)? {
        guard case let .finished(adventureId, name, hasWarnings) = model.phase else { return nil }
        return (adventureId, name, hasWarnings)
    }

    private var isFinished: Binding<Bool> {
        Binding(get: { finished != nil }, set: { if !$0 { model.dismissResult() } })
    }

    private var failureMessage: String? {
        guard case let .failed(message) = model.phase else { return nil }
        return message
    }

    private var isFailed: Binding<Bool> {
        Binding(get: { failureMessage != nil }, set: { if !$0 { model.dismissResult() } })
    }
}

/// The list a PDF is chosen from, like the picker of "New Character from PDF".
private struct AdventurePdfPickerView<List: View>: View {
    let onCancel: () -> Void
    @ViewBuilder let list: () -> List

    var body: some View {
        ManagedNavigationStack(name: "AdventurePdfPicker") {
            list()
                .navigationTitle(Text("Choose a PDF", bundle: .module))
                .navigationBarTitleDisplayModeAll(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .cancel) {
                            onCancel()
                        } label: {
                            Image(systemName: "xmark.circle")
                        }
                        .accessibilityLabel(Text("Cancel", bundle: .module))
                    }
                }
        }
    }
}

/// The sheet shown while the PDF is read: what is being done, and Cancel.
private struct AdventurePdfImportProgressView: View {
    let model: AdventurePdfImportModel

    var body: some View {
        VStack {
            Spacer()
            ProgressView(value: model.fractionCompleted) {
                Text(model.stepTitle)
            } currentValueLabel: {
                if let detail = model.detail {
                    Text(detail)
                }
            }
            Spacer()
            Button(role: .cancel) {
                model.cancel()
            } label: {
                Text("Cancel", bundle: .module)
            }
            .buttonStyle(.bordered)
        }
        .interactiveDismissDisabled()
        .accessibilityElement(children: .contain)
    }
}

extension View {
    func adventureFromPdfPresentation(root: AdventureRootModel) -> some View {
        modifier(AdventureFromPdfPresentationModifier(root: root))
    }
}

#endif
