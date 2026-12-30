// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import PdfRPG
import SwiftUI

/// Hosts "New Map from PDF" of the Map list: it adds the choice to the list's "+" menu and presents what follows, like
/// `AdventureFromPdfPresentationModifier` does.
///
/// 1. A sheet to choose the PDF item.
/// 2. A progress sheet while the PDF is read. Cancel saves nothing; once the Maps are being saved the save finishes.
/// 3. An alert that offers to go to the new Maps, or tells what went wrong.
struct MapFromPdfPresentationModifier: ViewModifier {
    static let choiceId = "pdf"

    let root: MapRootModel

    @Environment(\.routeActions) private var routeActions

    @State private var model: MapPdfImportModel
    @State private var pdfSelection = ItemSelectionModel(isSingleSelection: true, allowCollections: false)
    /// "New Map from Room Scan…" shares the "+" menu with the PDF choice: a view has one new-item action.
    @State private var scan: MapRoomScanModel
    /// "New Map from Generator…" is a third choice of the same menu.
    @State private var generator: MapGeneratorModel
    /// "New Landscape from Generator…" makes a map with heights.
    @State private var landscape: MapLandscapeModel
    /// "New Village or City from Generator…" draws a settlement with its important places.
    @State private var settlement: MapSettlementModel

    init(root: MapRootModel) {
        self.root = root
        _model = State(initialValue: MapPdfImportModel(steps: root.pdfImportSteps))
        _scan = State(initialValue: MapRoomScanModel { [weak root] outcome, name in
            await root?.saveScannedMap(outcome, name: name)
        })
        _generator = State(initialValue: MapGeneratorModel { [weak root] result, languageCode in
            await root?.saveGeneratedMap(result, languageCode: languageCode)
        })
        _landscape = State(initialValue: MapLandscapeModel { [weak root] made in
            await root?.saveLandscapeMap(
                made.landscape, name: made.name, description: made.description, places: made.places, languageCode: made.languageCode
            )
        })
        _settlement = State(initialValue: MapSettlementModel { [weak root] place, texts, languageCode in
            await root?.saveSettlementMap(place, texts: texts, languageCode: languageCode)
        })
    }

    func body(content: Content) -> some View {
        content
            .modifier(MapRoomScanPresentationModifier(model: scan))
            .modifier(MapGeneratorPresentationModifier(model: generator))
            .modifier(MapLandscapePresentationModifier(model: landscape))
            .modifier(MapSettlementPresentationModifier(model: settlement))
            .environment(\.newItemSourceAction, action)
            .focusedValue(\.newItemSourceAction, action)
            .sizedSheet(isPresented: isChoosing, idealSize: .pickerSheet, onDismiss: model.sheetDidDismiss) {
                PdfImportPickerSheet(
                    name: "MapPdfPicker", title: Text("Choose a PDF", bundle: .module), onCancel: model.cancelChoosing
                ) {
                    root.pdfRoot.viewController.linkListView(type: .selection, itemSelectionModel: pdfSelection)
                }
            }
            .onChange(of: pdfSelection.itemId) {
                guard let itemId = pdfSelection.itemId else { return }
                pdfSelection.resetSelection(itemId: nil, entryId: nil)
                model.choosePdf(itemId)
            }
            .sizedSheet(isPresented: isRunning, idealSize: .panelSheet) {
                PdfImportProgressSheet(
                    title: Text(model.stepTitle), fraction: model.fractionCompleted, detail: model.detail,
                    isFinishing: model.isFinishing, onCancel: model.cancel
                )
            }
            .alert(
                finishedTitle,
                isPresented: isFinished,
                presenting: finished
            ) { finished in
                Button(role: .cancel) {} label: {
                    Text("Cancel", bundle: .module)
                }
                Button {
                    routeActions.routePage(.map, finished.firstMapId, nil)
                } label: {
                    Text(finished.maps.count == 1 ? "Go to Map" : "Go to Maps", bundle: .module)
                }
            } message: { finished in
                Text(verbatim: Self.message(for: finished))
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
    }

    /// What the alert of a finished import says: what was made, and what the library had already.
    private static func message(for finished: MapPdfImportOutcome) -> String {
        let text: String = switch finished.mapCount {
        case 0: String(localized: "No new maps were created.", bundle: .module)
        case 1: String(localized: "The map \(finished.folderName) from the PDF was created. Its rooms are entries without a place on the picture.", bundle: .module)
        default: String(localized: "\(finished.mapCount) maps from the PDF were created in \(finished.folderName). Their rooms are entries without a place on the picture.", bundle: .module)
        }
        let question = finished.maps.count == 1
            ? String(localized: "Go to the map?", bundle: .module)
            : String(localized: "Go to the maps?", bundle: .module)
        return [text, PdfImportReuseText.summary(of: finished.maps.map(\.origin)), question]
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    // MARK: - Action

    private var action: NewItemSourceAction {
        var choices = [
            NewItemSourceAction.Choice(
                id: Self.choiceId,
                title: LocalizedStringResource("New Map from PDF…", bundle: .module),
                systemImage: "doc.text.magnifyingglass"
            )
        ]
        if MapRoomScanModel.isAvailable {
            choices.append(NewItemSourceAction.Choice(
                id: MapRoomScanModel.choiceId,
                title: LocalizedStringResource("New Map from Room Scan…", bundle: .module),
                systemImage: "camera.metering.matrix"
            ))
        }
        choices.append(NewItemSourceAction.Choice(
            id: MapGeneratorModel.choiceId,
            title: LocalizedStringResource("New Map from Generator…", bundle: .module),
            systemImage: "wand.and.stars"
        ))
        choices.append(NewItemSourceAction.Choice(
            id: MapLandscapeModel.choiceId,
            title: LocalizedStringResource("New Landscape from Generator…", bundle: .module),
            systemImage: "mountain.2"
        ))
        choices.append(NewItemSourceAction.Choice(
            id: MapSettlementModel.choiceId,
            title: LocalizedStringResource("New Village or City from Generator…", bundle: .module),
            systemImage: "building.2"
        ))
        return NewItemSourceAction(id: .object(ObjectIdentifier(root)), choices: choices) { [weak model, weak scan, weak generator, weak landscape, weak settlement] choiceId in
            if choiceId == MapRoomScanModel.choiceId {
                scan?.begin()
            } else if choiceId == MapGeneratorModel.choiceId {
                generator?.begin()
            } else if choiceId == MapLandscapeModel.choiceId {
                landscape?.begin()
            } else if choiceId == MapSettlementModel.choiceId {
                settlement?.begin()
            } else {
                model?.begin()
            }
        }
    }

    // MARK: - Bindings

    private var isChoosing: Binding<Bool> {
        Binding(get: { model.isChoosing }, set: { if !$0, model.isChoosing { model.cancelChoosing() } })
    }

    private var isRunning: Binding<Bool> {
        Binding(get: { model.isRunning }, set: { if !$0 { model.cancel() } })
    }

    private var finished: MapPdfImportOutcome? {
        guard case let .finished(outcome) = model.phase else { return nil }
        return outcome
    }

    /// Nothing may have been made: every map of the PDF was in the library already.
    private var finishedTitle: Text {
        finished?.mapCount == 0
            ? Text("Already in Your Library", bundle: .module)
            : Text("Maps Created", bundle: .module)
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

extension View {
    func mapFromPdfPresentation(root: MapRootModel) -> some View {
        modifier(MapFromPdfPresentationModifier(root: root))
    }
}

#endif
