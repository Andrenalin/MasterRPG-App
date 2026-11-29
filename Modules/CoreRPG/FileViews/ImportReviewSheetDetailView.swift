// @copyright André Trettin

import SwiftUI

struct ImportReviewSheetDetailView: View {
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion

    let item: ImportReviewItemModel
    let root: (any ItemRootControllable)?
    let rootManager: RootManager?
    let reviewModel: ImportReviewModel

    @State private var sheetRootModel: SheetRootModel?
    /// The rebuild signature the shown sheet was built for. Building it adds its linked items
    /// to the signature, which must not trigger a second build. See CODE_AUDIT_30 §7.5.
    @State private var builtSignature: Int?
    @State private var showsChoices = false

    var body: some View {
        if let rootManager, let rootController = root?.rootController {
            VStack(spacing: 0) {
                SingleReviewDecisionCardsView(model: item.itemModel)
                    .padding()

                Divider()

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        sheetPreview(rootController: rootController)

                        if rootController.configurable.module.supportsStructuredImportReview {
                            if !item.itemModel.references.isEmpty {
                                SingleItemReviewReferencesSection(model: item.itemModel)
                                    .padding()
                                    .background(Color.secondary.opacity(0.05))
                                    .clipShape(.rect(cornerRadius: 12))
                            }
                        } else {
                            DisclosureGroupTV(isExpanded: $showsChoices) {
                                SingleItemReviewChoicesView(
                                    model: item.itemModel,
                                    root: root,
                                    rootManager: rootManager,
                                    reviewModel: reviewModel
                                )
                                .padding(.top, 8)
                            } label: {
                                Label {
                                    Text("Choices", bundle: .module)
                                } icon: {
                                    Image(systemName: "slider.horizontal.3")
                                }
                                .font(.headline)
                            }
                            .padding()
                            .background(Color.secondary.opacity(0.05))
                            .clipShape(.rect(cornerRadius: 12))
                        }
                    }
                    .padding()
                }
            }
            // Rebuilt on the decisions of the items the sheet shows, not on every choice in the
            // review. See CODE_AUDIT_30 §7.5.
            .onChange(of: rebuildSignature, initial: true) { _, signature in
                guard signature != builtSignature else { return }
                rebuildSheetRootModel(rootController: rootController, rootManager: rootManager)
                builtSignature = rebuildSignature
            }
            .themedSurface()
        } else {
            SingleItemReviewAccordionView(
                model: item.itemModel,
                root: root,
                rootManager: rootManager,
                reviewModel: reviewModel
            )
            .themedSurface()
        }
    }

    @ViewBuilder
    private func sheetPreview(rootController: ItemRootController) -> some View {
        if item.isDeletion && item.itemModel.decision == .imported {
            ContentUnavailableView(
                String(localized: "Will be Deleted", bundle: .module),
                systemImage: "trash"
            )
            .frame(maxWidth: .infinity)
            .padding()
        } else if item.kind == .added && item.itemModel.decision == .existing {
            ContentUnavailableView(
                String(localized: "Will Not Be Added", bundle: .module),
                systemImage: "nosign"
            )
            .frame(maxWidth: .infinity)
            .padding()
        } else if let sheetRootModel {
            LazyVStack(alignment: .leading, spacing: 4) {
                SheetRootView(root: rootController, rootModel: sheetRootModel)
            }
            .animation(accessibilityReduceMotion ? nil : .default, value: item.itemModel.decisionSignature)
        } else {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding()
        }
    }

    private var rebuildSignature: Int {
        reviewModel.sheetRebuildSignature(
            forItemIds: ImportReviewModel.shownItemIds(of: sheetRootModel?.sheetModel, including: item.id)
        )
    }

    private func rebuildSheetRootModel(rootController: ItemRootController, rootManager: RootManager) {
        if (item.isDeletion && item.itemModel.decision == .imported) ||
            (item.kind == .added && item.itemModel.decision == .existing) {
            sheetRootModel = nil
            return
        }

        let module = rootController.configurable.module
        if module.supportsStructuredImportReview {
            sheetRootModel = SheetRootModel(
                rootManager: rootManager,
                linkControllable: rootController.linkControllable,
                sheetControllable: rootController.sheetControllable,
                itemId: item.id,
                module: module,
                isEditor: false,
                reviewModel: reviewModel,
                reviewItem: item
            )
            return
        }

        let reviewRootManager = rootManager.with(reviewSheetMemory: reviewModel.sheetMemory())
        sheetRootModel = SheetRootModel(
            rootManager: reviewRootManager,
            linkControllable: rootController.linkControllable,
            sheetControllable: rootController.sheetControllable,
            itemId: item.id,
            isEditor: false
        )
    }
}

#Preview("Review Detail") {
    ImportReviewSheetDetailView(
        item: ImportReviewModel.preview.modules[0].reviewItems[0],
        root: nil,
        rootManager: nil,
        reviewModel: .preview
    )
    .environment(AppFocusModel())
}
