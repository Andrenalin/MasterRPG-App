// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import FoundationModels
import os.log

/// "Extract Information" for the items an import has just made (the tables of "New Table from PDF"): the same analysis and
/// the same apply rules as the batch (`BatchSummaryMerge`), without the dialog.
///
/// It is a best effort: without Apple Intelligence it does nothing, an item the model fails on keeps what the import wrote,
/// and a cancellation stops after the item in hand.
public enum ImportedItemSummaryExtraction {
    /// The on-device model can run.
    public static var isAvailable: Bool {
        SystemLanguageModel.default.availability == .available
    }

    /// Generates a description and tags for each item of `ids` and writes them.
    ///
    /// The generated description replaces the item's; `keepingDescription` appends the old one under it (the import's source
    /// line and what to check must not get lost). The name is only filled when empty.
    /// - Parameter progress: called with the number of items done and the total, before the first and after each item.
    /// - Returns: the number of items that were changed.
    @MainActor
    @discardableResult
    public static func run(
        module: NetworkModules,
        ids: [UUID],
        itemController: any ItemControllable,
        editController: any EditControllable,
        keepingDescription: Bool = true,
        progress: (Int, Int) -> Void = { _, _ in }
    ) async -> Int {
        guard isAvailable, !ids.isEmpty else { return 0 }
        let analyzer = TextSummaryAnalyzers.analyzer(for: module)
        let language = OutputLanguage.forCurrentLocale().englishName
        let resultModel = TableSummaryAnalyzerResultModel()
        var changed = 0
        progress(0, ids.count)
        for (index, id) in ids.enumerated() {
            guard !Task.isCancelled else { break }
            let text = await itemController.compactText(for: id)
            if !text.isEmpty {
                do {
                    let result = try await analyzer.analyze(
                        entriesText: text,
                        itemName: itemController.itemSync(for: id)?.name ?? "",
                        resultModel: resultModel,
                        outputLanguage: language
                    )
                    try Task.checkCancellation()
                    if apply(result, to: id, itemController: itemController, editController: editController, keepingDescription: keepingDescription) {
                        changed += 1
                    }
                } catch is CancellationError {
                    break
                } catch {
                    Logger.generatorRPG.notice("Extract information after import failed: \(error.localizedDescription, privacy: .public)")
                }
            }
            progress(index + 1, ids.count)
        }
        return changed
    }

    /// Writes the result like the batch does; `true` when the item changed.
    @MainActor
    private static func apply(
        _ result: TableSummaryAnalysis,
        to itemId: UUID,
        itemController: any ItemControllable,
        editController: any EditControllable,
        keepingDescription: Bool
    ) -> Bool {
        guard let item = itemController.itemSync(for: itemId) else { return false }
        let change = BatchSummaryMerge.change(
            existingName: item.name,
            existingDescription: item.description,
            existingTags: item.tags,
            generatedTitle: result.title,
            generatedDescription: result.description,
            generatedTags: result.tags
        )
        guard !change.isEmpty else { return false }
        editController.reset(
            name: change.name,
            description: change.description.map { description in
                keepingDescription ? mergedDescription(generated: description, existing: item.description) : description
            },
            tags: change.tags,
            itemId: itemId,
            forceSave: true
        )
        return true
    }

    /// The generated description with the existing one under it. Pure, so it is tested.
    static func mergedDescription(generated: String, existing: String) -> String {
        let old = existing.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !old.isEmpty, !generated.contains(old) else { return generated }
        return generated + "\n" + old
    }
}

#endif
