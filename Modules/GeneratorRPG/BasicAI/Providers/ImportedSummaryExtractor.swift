// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import CoreRPG
import Foundation
import FoundationModels
import os.log

/// "Extract Information" for the items an import from a PDF has just made, without the dialog of the batch: the same
/// analysis (`TextSummaryAnalyzers`, `PhotoSummaryAnalyzer`), in the language of the document.
///
/// What it writes (`ImportedSummaryExtractor.change(for:...)`):
/// - the name is only filled when it is empty (an import names its items after the PDF),
/// - the description is replaced by the generated one, with a line under it that says where the item comes from
///   (`ImportedSourceNote`, in the language of the document) and the lines that tell what to check,
/// - the tags are replaced.
///
/// A best effort: an item the model fails on keeps what the import wrote, and the text analysis does nothing without Apple
/// Intelligence.
@MainActor
public struct ImportedSummaryExtractor {
    /// Loads the picture of a Photo item, `nil` when it is not available.
    public typealias ImageLoader = @MainActor (_ itemId: UUID) async -> CGImage?

    /// One item to describe and where it comes from.
    public struct Item: Sendable, Equatable {
        public var id: UUID
        /// The 1-based page of the PDF the item comes from, `nil` when it does not come from one page.
        public var page: Int?
        /// Lines that stay under the source note (what to check about the item), in the language of the app.
        public var checks: [String]

        public init(id: UUID, page: Int? = nil, checks: [String] = []) {
            self.id = id
            self.page = page
            self.checks = checks
        }
    }

    /// What a run did.
    public struct Report: Sendable, Equatable {
        public var attempted = 0
        public var changed = 0
        public var failed = 0

        public init(attempted: Int = 0, changed: Int = 0, failed: Int = 0) {
            self.attempted = attempted
            self.changed = changed
            self.failed = failed
        }
    }

    /// The items of one module to describe.
    public struct Group {
        public var extractor: ImportedSummaryExtractor
        public var items: [Item]

        public init(extractor: ImportedSummaryExtractor, items: [Item]) {
            self.extractor = extractor
            self.items = items
        }
    }

    let module: NetworkModules
    let itemController: any ItemControllable
    let editController: any EditControllable
    /// The text an item is analyzed from; `compactText(for:)` when `nil` (Character and Map add their photo's text).
    let entriesText: (@MainActor (UUID) async -> String)?
    /// Photo only: the picture to analyze.
    let loadImage: ImageLoader?

    public init(
        module: NetworkModules,
        itemController: any ItemControllable,
        editController: any EditControllable,
        entriesText: (@MainActor (UUID) async -> String)? = nil,
        loadImage: ImageLoader? = nil
    ) {
        self.module = module
        self.itemController = itemController
        self.editController = editController
        self.entriesText = entriesText
        self.loadImage = loadImage
    }

    /// The on-device model can run.
    public static var isModelAvailable: Bool {
        SystemLanguageModel.default.availability == .available
    }

    /// Describes the items of every group, in the order of the groups (Photos first, so a Character's portrait text is
    /// there when the Character is described).
    /// - Parameters:
    ///   - pdfName: the name of the PDF item, for the source note; `nil` for items that come from no PDF (a generated
    ///     Adventure), which get no source note.
    ///   - language: the language of the document.
    ///   - progress: called with the number of items done and the total, before the first and after each item.
    ///   - starting: called with the item, the number of items done and the total, before each item is described, so a screen
    ///     can show where the item comes from while the model works on it.
    @discardableResult
    public static func run(
        _ groups: [Group],
        pdfName: String?,
        language: OutputLanguage,
        progress: (Int, Int) -> Void = { _, _ in },
        starting: (Item, Int, Int) -> Void = { _, _, _ in }
    ) async -> Report {
        let total = groups.reduce(0) { $0 + $1.items.count }
        var report = Report()
        var done = 0
        progress(0, total)
        for group in groups {
            for item in group.items {
                guard !Task.isCancelled else { return report }
                starting(item, done, total)
                switch await group.extractor.describe(item, pdfName: pdfName, language: language) {
                case .skipped: break
                case .failed:
                    report.attempted += 1
                    report.failed += 1
                case .done(let isChanged):
                    report.attempted += 1
                    if isChanged { report.changed += 1 }
                case .cancelled:
                    return report
                }
                done += 1
                progress(done, total)
            }
        }
        return report
    }

    enum Outcome: Equatable {
        /// Nothing to analyze (no text, no picture, no model).
        case skipped
        case failed
        case done(isChanged: Bool)
        case cancelled
    }

    private func describe(_ item: Item, pdfName: String?, language: OutputLanguage) async -> Outcome {
        do {
            guard let analysis = try await analyze(item.id, language: language) else { return .skipped }
            try Task.checkCancellation()
            return .done(isChanged: apply(analysis, to: item, pdfName: pdfName, language: language))
        } catch is CancellationError {
            return .cancelled
        } catch {
            Logger.generatorRPG.notice("Extract information after an import failed: \(error.localizedDescription, privacy: .private)")
            return .failed
        }
    }

    private func analyze(_ itemId: UUID, language: OutputLanguage) async throws -> TableSummaryAnalysis? {
        if module == .photo {
            guard let loadImage, #available(anyAppleOS 27.0, *), let image = await loadImage(itemId) else { return nil }
            let analysis = try await PhotoSummaryAnalyzer().analyze(image: image, outputLanguage: language.englishName)
            return TableSummaryAnalysis(title: analysis.title, description: analysis.summary, tags: analysis.tags)
        }
        guard Self.isModelAvailable else { return nil }
        let text: String
        if let entriesText {
            text = await entriesText(itemId)
        } else {
            text = await itemController.compactText(for: itemId)
        }
        guard !text.isEmpty else { return nil }
        return try await TextSummaryAnalyzers.analyzer(for: module).analyze(
            entriesText: text,
            itemName: itemController.itemSync(for: itemId)?.name ?? "",
            resultModel: TableSummaryAnalyzerResultModel(),
            outputLanguage: language.englishName
        )
    }

    /// Writes the analysis; `true` when the item changed.
    private func apply(_ analysis: TableSummaryAnalysis, to item: Item, pdfName: String?, language: OutputLanguage) -> Bool {
        guard let model = itemController.itemSync(for: item.id) else { return false }
        let change = Self.change(
            for: analysis,
            existingName: model.name,
            existingDescription: model.description,
            existingTags: model.tags,
            note: pdfName.map { ImportedSourceNote.text(page: item.page, pdfName: $0, language: language) } ?? "",
            checks: item.checks
        )
        guard !change.isEmpty else { return false }
        editController.reset(name: change.name, description: change.description, tags: change.tags, itemId: item.id, forceSave: true)
        return true
    }

    /// What is written into an item for `analysis`. Pure, so it is tested.
    static func change(
        for analysis: TableSummaryAnalysis,
        existingName: String,
        existingDescription: String,
        existingTags: [String],
        note: String,
        checks: [String]
    ) -> BatchSummaryMerge.Change {
        var change = BatchSummaryMerge.change(
            existingName: existingName,
            existingDescription: "",
            existingTags: existingTags,
            generatedTitle: analysis.title,
            generatedDescription: analysis.description,
            generatedTags: analysis.tags
        )
        // The description of the import is always replaced; an empty generated one leaves it as it is.
        if let generated = change.description {
            let description = ([generated, note] + checks).filter { !$0.isEmpty }.joined(separator: "\n")
            change.description = description == existingDescription ? nil : description
        }
        return change
    }
}

#endif
