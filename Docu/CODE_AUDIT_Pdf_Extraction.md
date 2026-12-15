# MasterRPG PDF Extraction Code Audit

Generated 2026-12-15. Scope: the PDF extraction (import) pipeline, 133 Swift files and about 22,100 lines across `GeneratorRPG` (text, layer, OCR, picture, table and character-sheet readers), `AdventureRPG` (import model, save, review model, controller and views), `TableRPG`, `MapRPG`, `CharacterRPG` (the "from PDF" import models, root-model extensions and presentation modifiers) and `PdfRPG` (`Pdf/*Source`, `PdfEmbeddedImageExtractor`). The list of files is the one in the scratchpad `scope_all.txt`. `.claude/worktrees/` copies, `Tests/` and the PdfRPG viewer UI are excluded: the viewer was audited on 2026-09-17 (`Docu/CODE_AUDIT_Pdf.md`). The root `CLAUDE.md` names no "do not edit" directory.

Findings cite `path/to/file.swift:LINE` so you can jump straight to them in Xcode. Each item has a recommended action; no code was changed. (To force a recompile for the warning capture I `touch`ed the in-scope files; `git status` is still clean.)

**How to read the evidence marks.** Findings without a mark were confirmed by me by opening the cited lines. A `†` means the finding came from one of the three review agents and I did not re-read the cited lines myself; treat those as leads with the agent's line numbers.

**Compiler ground truth.** A full iOS build (`MasterRPG` scheme, iPhone 18 Pro simulator, Debug) succeeded with **0 warnings**. The log shows `SwiftDriver` for GeneratorRPG, AdventureRPG, TableRPG, MapRPG, CharacterRPG and PdfRPG, and `SwiftCompile` for the in-scope files. Strict concurrency is clean, so every concurrency finding below is semantic (isolation by convention, `@unchecked`, approachable-concurrency inheritance), not a compiler diagnostic. macOS, visionOS, tvOS and Release were not built.

**Severity result.** No finding qualified as Critical. I looked for crash, data-loss and security claims and downgraded the ones that depend on crafted PDFs or rare states (see §6.1 and §5.3). There is one High on memory (§7.1) and one High on duplication (§9.1).

---

## 1. Executive summary

Top items to address, in priority order:

1. **[High] The review keeps every page image it ever rendered** — §7.1 — `Modules/AdventureRPG/Model/AdventurePdfReviewModel.swift:58,173-188`. About 10 MB per page at 1800 px and nothing is evicted, so reviewing a bestiary of 88 stat blocks over 88 pages holds about 900 MB (jetsam risk on iPhone and Vision Pro).
2. **[High] Four "from PDF" import models copy one state machine, and only the Adventure one has a run identity** — §9.1 — `Modules/MapRPG/Model/MapPdfImportModel.swift:60-183` (and Table, Creature, Character). A fix to cancellation must be made five times; the divergence already caused §5.2.
3. **[Medium] Closing the import window while it is saving leaves a complete import with no review and no way to discard it** — §5.1 — `Modules/AdventureRPG/Model/AdventurePdfImportModel.swift:320-347,370-414`.
4. **[Medium] Cancel then restart can end or clobber the new run in the Map, Table, Creature and Character import models** — §5.2 — `Modules/MapRPG/Model/MapPdfImportModel.swift:154-183`.
5. **[Medium] Classification, picture refinement, stat-block and map reading run on the main actor, though the comments say they do not** — §3.1 — `Modules/PdfRPG/Pdf/PdfAdventureSource.swift:67-91`, `Modules/GeneratorRPG/BasicAI/AdventurePdfImport/AdventurePictureClassifier.swift:136-185`.
6. **[Medium] Page renders can overlap on one non-thread-safe `PDFDocument`** — §3.2 — `Modules/GeneratorRPG/BasicAI/Providers/PdfPageSnapshot.swift:24-40`, `Modules/AdventureRPG/Model/AdventurePdfReviewModel.swift:173-188`.
7. **[Medium] A Table is saved but not linked or reviewed when no section covers its page** — §5.3 — `Modules/AdventureRPG/Root/AdventureRootModel+PdfImport.swift:108-126`.
8. **[Medium] Each Table of a section removes all the table text of the section, so deleting one duplicates text** — §5.4 — `Modules/AdventureRPG/Root/AdventureRootModel+PdfImport.swift:113-125`.
9. **[Medium] `CharacterSheetDrawingReader` never releases its CGPDF operator table and content streams (a leak per page, twice per import)** — §5.6 — `Modules/GeneratorRPG/BasicAI/Providers/CharacterSheetDrawingReader.swift:39,89,155,161`.
10. **[Medium] File-supplied image sizes and drawing coordinates are converted to `Int` unchecked (a crafted PDF traps the app)** — §6.1 — `Modules/GeneratorRPG/BasicAI/Providers/PdfPageImageFinder.swift:27,127-134`, `Modules/GeneratorRPG/BasicAI/Providers/CharacterSheetDrawingReader.swift:27-28`.

---

## 2. Quick wins (≤30 min each)

- **Close the window-close hole** — `Modules/AdventureRPG/Model/AdventurePdfImportModel.swift:329`. In `windowDidClose`, treat `.running` with `hasStartedSaving` like `cancel()` does (let the run go on to the review). See §5.1.
- **Release the CGPDF objects** — `Modules/GeneratorRPG/BasicAI/Providers/CharacterSheetDrawingReader.swift:39,89,155,161`. Release the table and each stream with `defer`, as `PdfPageImageFinder.swift:54-57,105,145-147` already does. See §5.6.
- **Use overflow-safe arithmetic for `pixelWidth * pixelHeight`** — `PdfPageImageFinder.swift:27`, `AdventureImageSelection.swift:25`, `PdfEmbeddedImageExtractor.swift:174,195`, and check `isFinite` and a range before `Int(rect.minX * 2)` at `CharacterSheetDrawingReader.swift:27-28`. See §6.1.
- **Bound the review snapshot cache** — `AdventurePdfReviewModel.swift:58,186`. A small LRU or `NSCache` keyed by page. See §7.1.
- **Fix the wrong "read off the main actor" comment** — `Modules/PdfRPG/Pdf/PdfAdventureSource.swift:67-69` (see §3.1), or fix the isolation and keep the comment.
- **Break the font-size tie deterministically** — `Modules/GeneratorRPG/BasicAI/AdventurePdfImport/AdventureTextAssembler.swift:137-143` (`max` over a Dictionary picks by hash order on a tie). See §5.12.
- **Delete the dead members** — `AdventurePdfReviewModel.swift:42-43,193-199` (draft fields), `:72-78` (`stepPosition`)†, `AdventureTextValidator.swift:68-69`†, `CharacterSheetGeometryReader.swift:10-22`†. See §9.12.
- **Fix the prompt typo** — `Modules/GeneratorRPG/BasicAI/Providers/PdfContentExtractor.swift:184` ("missplaced"; it is part of the model prompt)†.
- **Swap `localizedStandardContains` for a plain case-insensitive test on font names** — `PdfLayerText.swift:634-635`†. See §4.1.
- **Make the two helpers returning `some View` into structs** — `Modules/GeneratorRPG/View/BatchPdfSummaryExtractionView.swift:140`, `Modules/PdfRPG/View/PdfQuickEntryEditor.swift:54`†. See §8.3.

---

## 3. Concurrency

### 3.1 Post-read CPU work runs on the main actor in the Adventure, Map and Creature read steps
- **Location:** `Modules/PdfRPG/Pdf/PdfAdventureSource.swift:78-91`; `Modules/GeneratorRPG/BasicAI/AdventurePdfImport/AdventurePictureClassifier.swift:136-185` (`refined`, decode at :174); same pattern in `Modules/PdfRPG/Pdf/PdfMapSource.swift:39,55,57`† and `Modules/PdfRPG/Pdf/PdfCreatureSource.swift:62,73,75`†; `text.classified()` again at `Modules/AdventureRPG/Root/AdventureRootModel+PdfImport.swift:75`.
- **What:** `PdfRootModel` is `@MainActor @Observable` (`Modules/PdfRPG/Root/PdfRootModel.swift:7-8`), so `adventureContent` runs on the main actor. `AdventurePdfText.read`, `AdventurePdfPictures.read` and `TablePdfImport.readAll` are `@concurrent` and leave it, but `text.classified()`, `AdventurePdfPictures.refined` (up to `PdfPictureClassifier.maximumPictures` = 60 JPEG decodes through `PhotoAnalysisImage.decode`), `AdventureMapReader.maps` and the `PdfCreatureContent` initializer (stat-block reading) are plain `nonisolated async` or synchronous and run on the caller's actor.
- **Why:** The import screen animates page snapshots, thumbnails and a progress bar while this runs, so a large PDF produces visible hitches, and Cancel is delayed. The doc comment at `PdfAdventureSource.swift:67-68` ("Both are read off the main actor") is true only for the `@concurrent` steps. I did not measure the time; the awaits on the model between decodes make this a hitch, not a freeze.
- **Action:** Mark `refined` and the pure post-processing `@concurrent`, or run `classified()`, `AdventureMapReader.maps` and `PdfCreatureContent.init` through `runOffCallerExecutor`; correct the comment; measure with a 100-page book to confirm.
- **Severity:** Medium

### 3.2 `PdfPageSnapshotter` is `@unchecked Sendable` and nothing serializes its renders on one `PDFDocument`
- **Location:** `Modules/GeneratorRPG/BasicAI/Providers/PdfPageSnapshot.swift:22-40`; callers `Modules/AdventureRPG/Model/AdventurePdfReviewModel.swift:129-188`, `Modules/AdventureRPG/View/AdventurePdfReviewView.swift:87,90,282`, `Modules/AdventureRPG/Model/AdventurePdfImportModel.swift:443-466`.
- **What:** `snapshot(pageNumber:)` is `@concurrent` on a class whose comment says "the renders come one after the other". During the import the single `pageLoader` serializes them, but in the review every item or entry selection or page tap starts its own `Task` that calls `loadShownPage` (no serialization, no cancellation of the older render), and each call touches `document.page(at:)` and renders on the global pool. A render of the import can also still be running when the first review render starts, since `close()` cancels `pageLoader` but a running render does not poll cancellation.
- **Why:** PDFKit documents are not documented as thread-safe, so quick navigation could race on the shared `PDFDocument`. I could not reproduce a crash by reading; the compiler cannot help because of `@unchecked`.
- **Action:** Make the snapshotter an actor (or give it a serial queue/lock) and cancel stale render requests in `loadShownPage`.
- **Severity:** Medium

### 3.3 Heavy public `nonisolated async` entry points are safe only because every caller adds `@concurrent` †
- **Location:** `Modules/GeneratorRPG/BasicAI/Providers/CharacterSheetGeometryReader.swift:38,85` (the comment says "Runs on the caller's actor"); `AdventurePdfPictures.refined` (§3.1); `PdfPageImageFinder.images/contentKey/jpegData` (`PdfPageImageFinder.swift:50,171,184`); `AdventureImageText.read` (`AdventureImageText.swift:719`); `TablePdfWordReader.recognizedLines` (`TablePdfWord.swift:136`).
- **What:** Moving the work off the main actor is by convention (a `@concurrent` wrapper or comment) rather than in the signature; `refined` (§3.1) is exactly a miss.
- **Why:** Under approachable concurrency a new `@MainActor` caller silently runs text-layer reading, OCR renders or CGPDF scanning on the main actor.
- **Action:** Mark the public heavy entry points `@concurrent`, or hide them behind one.
- **Severity:** Medium

### 3.4 Language detection reads up to 40 pages of PDFKit text on the main actor †
- **Location:** `Modules/GeneratorRPG/BasicAI/Providers/PdfDocumentLanguage.swift:21-29`; called from `Modules/PdfRPG/Pdf/PdfTableSource.swift:61-66` and `AdventureRootModel+PdfImport.swift:22`.
- **What:** `detect(in:)` is `@MainActor` and loops `page.string` with no cancellation check; only the recognizer step is `@concurrent`.
- **Why:** A short hitch (the language spinner is showing) that Cancel cannot interrupt.
- **Action:** Read the page text through the off-main, cancellable `PdfPageTextReader` and keep only the result handling on main.
- **Severity:** Low

### 3.5 Long synchronous stretches inside cancellable loops never poll cancellation †
- **Location:** `Modules/GeneratorRPG/BasicAI/AdventurePdfImport/AdventurePdfPictures.swift:64-77` (content-key hashing of every large image); `Modules/GeneratorRPG/BasicAI/Providers/CharacterSheetGeometryReader.swift:47-67`; `Modules/GeneratorRPG/BasicAI/Providers/PdfLayerText.swift:560-610` (several `page.selection(for:)` per word); `PdfPageSnapshot.swift:34-40,46-52`.
- **What:** Cancellation is polled between pages or pictures only, not inside these inner passes, and not at all in the render functions.
- **Why:** Cancel can take seconds on image-heavy or dense pages.
- **Action:** Poll `Task.checkCancellation()` in the slot-key loop, the per-word loop and the render functions.
- **Severity:** Medium

### 3.6 `@unchecked Sendable` wrappers around PDFKit and CGPDF types †
- **Location:** `Modules/GeneratorRPG/BasicAI/Providers/PdfPageTextReader.swift:14-16` (`ReadOnlyDocument`), `PdfPageImageFinder.swift:14` (`PdfPlacedImage` holds a raw `CGPDFStreamRef`), `PdfPageSnapshot.swift:24` (§3.2); used in `AdventurePdfText.swift:65-72`, `AdventurePdfPictures.swift:27-35`, `TablePdfImport.swift:45-85`, `PdfContentExtractor.swift:154`.
- **What:** Strict concurrency is bypassed for non-thread-safe objects; the guarantee is a comment. The `PdfPlacedImage` wrapper may be unnecessary, since the agent found it never leaves the `@concurrent` function.
- **Why:** The compiler cannot catch a future second reader, and the CGPDF pointer dangles once the document is gone.
- **Action:** Use `sending PDFDocument` parameters (already used in `PdfRootModel.tableContent` at `PdfAdventureSource.swift:96`) or an actor that owns the document.
- **Severity:** Low

### 3.7 Fire-and-forget `Task {}` blocks without handles or re-entry guards †
- **Location:** `Modules/AdventureRPG/Model/AdventurePdfImportModel.swift:328` (`cleanLinks`), `:471-476` (`addThumbnail`, not cancelled by `close()`), `:237-243`; `Modules/AdventureRPG/View/AdventurePdfImportFlowView.swift:62,95`; `Modules/AdventureRPG/View/AdventurePdfReviewView.swift:90,282,506,599,740`.
- **What:** The destructive ones (`discardImport`, `completeReview`) have no handle and no re-entry guard; thumbnail decodes outlive the flow (guarded only by `runId`).
- **Why:** A double tap or window close can start overlapping runs. The review list is disabled while `model.isWorking` (`AdventurePdfReviewListView.swift:107`), which limits the practical risk.
- **Action:** Keep handles or use `.task(id:)`, guard re-entry, cancel the thumbnail tasks in `close()`.
- **Severity:** Low

### 3.8 `withCheckedContinuation` for a user answer has no cancellation handler †
- **Location:** `Modules/CharacterRPG/Model/CharacterPdfImportModel.swift:88-93,126-131,140-147`.
- **What:** The continuation (`askTable`) is resumed only by `answerTable`; a second `askTable` overwrites an unresumed one and a task cancelled by any path but `cancel()` never resumes it.
- **Why:** A leaked continuation hangs the import task.
- **Action:** Wrap it in `withTaskCancellationHandler` and resume a pending answer before storing a new one.
- **Severity:** Low

### 3.9 The embedded-image search swallows cancellation †
- **Location:** `Modules/PdfRPG/Pdf/PdfEmbeddedImageExtractor.swift:50`, `Modules/PdfRPG/Pdf/PdfCharacterSource.swift:62-65`.
- **What:** A cancelled search `break`s and returns a partial or `nil` portrait instead of throwing.
- **Why:** Not a bug today (the caller checks cancellation later); the contract is implicit.
- **Action:** Throw `CancellationError` explicitly.
- **Severity:** Low

### 3.10 Compiler warnings: none
- **Location:** `/private/tmp/claude-501/s/103351278346/scratchpad/build_ios.log` (`** BUILD SUCCEEDED **`).
- **What:** `grep warning` over the log gives an empty set; the in-scope modules did recompile.
- **Why:** Informational; it also means no future-error warnings are pending in these modules on iOS.
- **Action:** None. Build macOS, visionOS and tvOS separately if you want the same statement for them.
- **Severity:** Low (informational)

---

## 4. API modernity

### 4.1 `localizedStandardContains` used on PDF-internal strings in per-word loops †
- **Location:** `Modules/GeneratorRPG/BasicAI/Providers/PdfLayerText.swift:634-635` (font names, per word), `CharacterSheetGeometryReader.swift:138`, `AdventureStatBlockReader.swift:130`, `AdventureTableRules.swift:77`, `TablePdfValidator.swift:195`.
- **What:** The project rule is for user-entered filter text; here it runs on font names and parsed PDF text for every word of every page.
- **Why:** ICU matching costs more than needed and is locale- and diacritic-dependent in what should be deterministic parsing.
- **Action:** Use a plain case-insensitive `contains` for font names and parser input.
- **Severity:** Low

_Otherwise no findings._ The agent that checked found no `DispatchQueue`, `Task.detached`, `nonisolated(unsafe)`, `ObservableObject`/`@Published`, `String(format:)`, `Formatter` subclass or stale `@available(iOS …)` guard in scope, every `@Observable` class in scope is `@MainActor`, and the two `#available(anyAppleOS 27.0, *)` checks (`AdventurePictureClassifier.swift:56,66`) are valid with an OS 26 deployment target.

---

## 5. Bugs / logic errors

### 5.1 Closing the import window while it is saving leaves a complete import with no review
- **Location:** `Modules/AdventureRPG/Model/AdventurePdfImportModel.swift:268-284` (`cancel`), `:320-332` (`windowDidClose`), `:335-347` (`close`), `:370-414` (`run`); view hook `Modules/AdventureRPG/View/AdventurePdfImportFlowView.swift:233`.
- **What:** `cancel()` handles saving correctly (`.running where hasStartedSaving` only cancels the task so the run goes on to the review), but `windowDidClose()` sends `.running` to `close()`. `close()` sets `runId = UUID()`, so when `steps.save` returns (it does not poll cancellation) the `guard runId == id` at `:395` drops the result.
- **Why:** On macOS and visionOS, closing the window during "Saving what was found" leaves all Photos, Maps, Characters, Tables and the Adventure in the library, with no review session and no Discard. The class comment promises that once saving starts the review comes. Nothing is lost, but an unreviewed bulk import has to be deleted item by item.
- **Action:** In `windowDidClose`, treat `.running` after `hasStartedSaving` like `cancel()`, so the review opens or the import is rolled back.
- **Severity:** Medium

### 5.2 Table, Map, Creature and Character import models have no run identity, so a cancelled run can end the next one
- **Location:** `Modules/MapRPG/Model/MapPdfImportModel.swift:144-183`; `Modules/TableRPG/Model/TablePdfImportModel.swift:127-190`†; `Modules/CharacterRPG/Model/CreaturePdfImportModel.swift:143-182`†; `Modules/CharacterRPG/Model/CharacterPdfImportModel.swift:116-181`†. Contrast `AdventurePdfImportModel.swift:196,375,382`.
- **What:** In the Map model (verified; the others reported the same shape) `cancel()` sets `task = nil` and `phase = .idle`; the cancelled task keeps unwinding. Its progress handler checks only `isRunning` (`:169`); its `catch is CancellationError` does `if isRunning { phase = .idle }` (`:178`); its tail does `task = nil` (`:182`).
- **Why:** Cancel and an immediate restart (the PDF reader work is uninterruptible for stretches) lets the old run's late `CancellationError` set the new run to idle and drop its task handle, so the new run can no longer be cancelled and shows the old run's progress. If the old read finishes without noticing the cancel, it goes on to `steps.save` (`:175`), and both runs can save, giving duplicate Maps. I did not reproduce this in the app.
- **Action:** Give each run an id like the Adventure model and make the handler, the tail and all phase writes conditional on it (best done once, see §9.1).
- **Severity:** Medium

### 5.3 A Table is saved but neither linked nor reviewed when no section covers its page
- **Location:** `Modules/AdventureRPG/Root/AdventureRootModel+PdfImport.swift:108-126`; lookup `Modules/GeneratorRPG/BasicAI/AdventurePdfImport/AdventureTextKind.swift:104-109`.
- **What:** `tableRoot.importPdfTables` has saved the Tables when `guard let sectionIndex = classification.sectionIndex(ofTableOnPage:…) else { continue }` runs. `sectionIndex` returns `nil` only when no section stands on the page at all, and then the Table has no link, no `AdventurePdfPiece` and no `AdventureReviewItem` (it is still in `describedTables`).
- **Why:** The Table stays in the library, the review cannot show it and Discard cannot delete it. The trigger (a table on a page that no text section spans) is rare, so I rate it Medium.
- **Action:** Resolve the section before saving, or register and link every saved Table whatever the lookup returns.
- **Severity:** Medium

### 5.4 Each Table of a section removes every table segment of the section, not its own
- **Location:** `Modules/AdventureRPG/Root/AdventureRootModel+PdfImport.swift:113-125`.
- **What:** For every saved Table, `segments` is all `.table` segments whose `sectionRange` contains the section, and the same set is used as `removedSegments` and as the review item's `sourceText`.
- **Why:** Two Tables in one section remove the same paragraphs twice, a table-labelled paragraph that produced no Table disappears from the Adventure, and deleting one Table in the review restores the text of all segments while the other Table still exists (duplicated text).
- **Action:** Map each Table to its own segment(s) (by page or segment identity).
- **Severity:** Medium

### 5.5 A picture whose Map or Character save failed is dropped without a trace
- **Location:** `Modules/AdventureRPG/Root/AdventureRootModel+PdfImport.swift:78-86,141,189`.
- **What:** Pictures with a map index or a portrait index are skipped as Photos before the Map and Character saves; if `saved[map.mapIndex]` or `saved[creature.segmentIndex]` is `nil` the loop just continues.
- **Why:** The picture then exists nowhere (no Photo, no Map background) and the user is not told.
- **Action:** Decide the Photo skip after the saves, or save a Photo for a failed item.
- **Severity:** Medium

### 5.6 `CharacterSheetDrawingReader` never releases its CGPDF operator table and content streams
- **Location:** `Modules/GeneratorRPG/BasicAI/Providers/CharacterSheetDrawingReader.swift:39` (`CGPDFOperatorTableCreate()!`), `:89` (`CGPDFContentStreamCreateWithPage`), `:155` and `:161` (`CGPDFContentStreamCreateWithStream` per form).
- **What:** There is no `CGPDFOperatorTableRelease` or `CGPDFContentStreamRelease` in this file, while `PdfPageImageFinder.swift:54-57,76,105,145-147` releases the same kinds of objects.
- **Why:** `shapes(of:)` is called per page by the text reader (`PdfLayerText.swift:556`) and the table reader (`TablePdfWord.swift:104`), so a long PDF leaks two operator tables and the page and form streams per page. The leaked streams retain content data, so memory grows with page count. I did not measure the size.
- **Action:** Release the table and every stream with `defer` on every path; replace the `!` with a guard.
- **Severity:** Medium

### 5.7 Discard while the review is working closes the window and keeps the import †
- **Location:** `Modules/AdventureRPG/Model/AdventurePdfImportModel.swift:298-302`; `Modules/AdventureRPG/Model/AdventurePdfReviewModel.swift` (`discardAll` returns early while `isWorking`).
- **What:** `discardImport` awaits `review?.discardAll()`, which returns silently when `isWorking`, then calls `close()` anyway.
- **Why:** The user asked to delete the import and gets a window that closes with everything kept.
- **Action:** Wait for the work to end, or keep the window open and say why.
- **Severity:** Low

### 5.8 Discard deletes every emptied parent folder it noted, and `file` can group earlier import items into a new folder
- **Location:** `Modules/AdventureRPG/Controller/AdventurePdfReviewController.swift:71-95` (discard), `:449-468` (`file`).
- **What:** `discard` remembers the parent of each deleted item and deletes every remembered folder that is empty afterwards, without checking that the import made it. `file` creates a folder named like the PDF and moves the earlier items of the same kind into it when none of them has a folder.
- **Why:** If the user moved an import item into their own empty-to-be folder, discarding deletes that folder once it is empty (only empty folders are deleted, so no content is lost). `file` only moves items of the import (`siblings` come from the review items), so unrelated root items are not touched; this is the corrected, narrower form of an agent claim.
- **Action:** Track the folders the import created and delete only those.
- **Severity:** Low

### 5.9 Dice items created by the import survive Discard
- **Location:** `Modules/TableRPG/Root/TableRootModel+PdfImport.swift:152-171` (`diceId(for:)`), `Modules/CharacterRPG/Controller/EditController+PdfImport.swift:108-119`†.
- **What:** Table and Character imports insert Dice items (reusing one with the same notation) that are not review items.
- **Why:** A discarded import leaves the new Dice (small and reusable) in the library.
- **Action:** Return the created Dice ids to the review session, or accept it and document it.
- **Severity:** Low

### 5.10 Retyping a Map to a Photo deletes edited rooms and appends the source text at the end
- **Location:** `Modules/AdventureRPG/Controller/AdventurePdfReviewController.swift:252-266`.
- **What:** The Map and its rooms are deleted and only the original `sourceText` is restored as a new last entry of the Adventure.
- **Why:** Rooms the user edited are lost and the key text moves away from its chapter.
- **Action:** Warn before deleting an edited Map and restore the text where the link stood.
- **Severity:** Low

### 5.11 Deleting or retyping an item after renaming it in the editor restores its text at the end of the Adventure
- **Location:** `Modules/AdventureRPG/Controller/AdventurePdfReviewController.swift:523-548` (`takeOut`), `:568-577` (`removing`); cleaner `AdventurePdfReviewController+Cleaner.swift:24-65`.
- **What:** `takeOut` searches the entries for `item.link`, fixed at import time, so after a rename in the module editor the link is not found and the text is appended as a new entry.
- **Why:** The dangling link is removed when Done runs the cleaner (so no broken link remains), but the restored text sits at the end instead of in place. A first agent reading rated this Medium; with the cleaner it is Low.
- **Action:** Find the link by item id, not by its original markdown.
- **Severity:** Low

### 5.12 Text reading has two non-deterministic spots
- **Location:** `Modules/GeneratorRPG/BasicAI/AdventurePdfImport/AdventureTextAssembler.swift:137-143` (`bodyFontSize`, verified); `Modules/GeneratorRPG/BasicAI/AdventurePdfImport/AdventureReadingOrder.swift:184-193` (`sortedTopDown`)†.
- **What:** `bodyFontSize` takes `max` over a Dictionary, so an exact tie of character counts is decided by hash order, which Swift randomizes per process. The reported comparator mixes `spans`, `maxY` and `minX`, which may not be a strict weak order.
- **Why:** The same PDF can read differently between runs (which lines count as headings), and the evaluation fixtures then flake. Ties are unlikely, hence Low.
- **Action:** Break ties explicitly (the larger size) and use a total order in the sort.
- **Severity:** Low

### 5.13 Page geometry uses only the media-box size (rotation, crop box and origin offset) †
- **Location:** `Modules/GeneratorRPG/BasicAI/Providers/PdfLayerText.swift:551`, `PdfPageImageFinder.swift:58-60`, `Modules/AdventureRPG/View/AdventurePdfReviewView.swift:454-464`, `PdfPageSnapshot.swift:37`.
- **What:** The flip `pageSize.height - rect.maxY` and the `rect.intersects(bounds)` filter assume an unrotated page at origin (0, 0). Whether PDFKit bounds and the CGPDF CTM agree on a page with `/Rotate 90/270` or a non-zero media-box origin was not established.
- **Why:** On such pages the highlights or the picture filter could be wrong. No fixture with a rotated page is known.
- **Action:** Add a rotated-page fixture and normalize rects in one helper that knows rotation and origin.
- **Severity:** Low

### 5.14 Repeated edge text is dropped as a running header †
- **Location:** `Modules/GeneratorRPG/BasicAI/AdventurePdfImport/AdventureTextAssembler.swift` (running-line removal: 7% edge band, digit-normalized text repeating on half the pages).
- **What:** A short body line that repeats at a page edge (a "Fortsetzung" box, a table footer) is removed whatever it says.
- **Why:** Text can be lost while the validator still counts it as expected.
- **Action:** Keep a line whose font or position differs from the headers, or report the removal in the review.
- **Severity:** Low

### 5.15 The original JPEG is used as is, ignoring masks and Decode †
- **Location:** `Modules/GeneratorRPG/BasicAI/Providers/PdfPageImageFinder.swift:193-202` (`originalJpeg`).
- **What:** `SMask`, `Mask` and `Decode` of the image dictionary are ignored when the raw DCT stream is saved.
- **Why:** A masked or inverted-decode picture looks wrong as a Photo.
- **Action:** Use the raw JPEG only for images with no mask and a default Decode.
- **Severity:** Low

### 5.16 Language is detected twice with different thresholds †
- **Location:** `Modules/GeneratorRPG/BasicAI/Providers/PdfDocumentLanguage.swift:17,31-44` (≥0.5, 20k characters) and `Modules/GeneratorRPG/BasicAI/AdventurePdfImport/AdventureTextValidator.swift:123,144-158` (≥0.6, ≥300 characters).
- **What:** One recognizer decides the output language, another produces `.languageUnclear`.
- **Why:** A document can be "unclear" for the validator and clear for the importer.
- **Action:** Share one recognizer and one named threshold.
- **Severity:** Low

---

## 6. Security

### 6.1 File-supplied numbers are converted to `Int` unchecked, so a crafted PDF traps the app
- **Location:** `Modules/GeneratorRPG/BasicAI/Providers/PdfPageImageFinder.swift:27,123-134` (`pixelWidth * pixelHeight`, `Int(width)`); `Modules/GeneratorRPG/BasicAI/AdventurePdfImport/AdventureImageSelection.swift:25`; `Modules/PdfRPG/Pdf/PdfEmbeddedImageExtractor.swift:174,195` (`* pixelHeight`, `* components`); `Modules/GeneratorRPG/BasicAI/Providers/CharacterSheetDrawingReader.swift:27-28` (`Int(rect.minX * 2)`).
- **What:** `Width` and `Height` come from the image dictionary as `CGPDFInteger` (64-bit); their product is unchecked, and Swift traps on overflow. At `CharacterSheetDrawingReader.swift:27` the guard bounds only width and height, so a rect with a small size and a huge or non-finite origin reaches `Int(rect.minX * 2)`, which traps outside the `Int` range.
- **Why:** A crafted or corrupt PDF crashes the import (and the viewer's extractor). Real PDFs do not carry such values, so this is a robustness and denial-of-service issue for untrusted files, not a normal-use crash.
- **Action:** Use overflow-reporting arithmetic or clamp to a sane range when reading, and check `isFinite` and a range before converting a `Double`.
- **Severity:** Medium

### 6.2 Form recursion is bounded by depth only †
- **Location:** `Modules/GeneratorRPG/BasicAI/Providers/PdfPageImageFinder.swift:136-150` (depth 6), `CharacterSheetDrawingReader.swift:135-163` (depth 8).
- **What:** Forms are re-entered on every `Do` with no visited set or total-work budget.
- **Why:** A form that invokes forms many times, nested to the depth limit, grows exponentially; a small crafted PDF can stall the import.
- **Action:** Track visited form objects or budget the operator count.
- **Severity:** Low

### 6.3 Imported pictures are analysed with the stored Photo cloud consent †
- **Location:** `Modules/GeneratorRPG/BasicAI/Providers/ImportedSummaryExtractor.swift:159` (`PhotoSummaryAnalyzer().analyze(… cloudConsent: .stored())`); `Modules/GeneratorRPG/BasicAI/Model/PhotoCloudConsent.swift:14-26`.
- **What:** The "Extract Information" step after an import describes each saved Photo with the same consent the user gave for their own photos. I read the consent type: only an explicit `.allowed` lets a photo go to Apple Private Cloud Compute, and PCC itself stays off without its entitlement.
- **Why:** A user who allowed the cloud for photos may not expect pages of a purchased PDF to be sent. No third party is involved.
- **Action:** Ask once more for imported PDF pictures or force on-device, and say so in the consent text.
- **Severity:** Low

### 6.4 Error text is logged with `.public` privacy †
- **Location:** `Modules/GeneratorRPG/BasicAI/AdventurePdfImport/AdventurePictureClassifier.swift:81` and `Modules/GeneratorRPG/BasicAI/Providers/ImportedSummaryExtractor.swift:151` (I read both lines).
- **What:** `error.localizedDescription` is logged `privacy: .public`.
- **Why:** Framework error text does not normally contain PDF content, so the exposure is small.
- **Action:** Log it private.
- **Severity:** Low

### 6.5 Security-scoped access may end before the lazily read `PDFDocument` is used †
- **Location:** `Modules/PdfRPG/Controller/ItemController.swift:43-70`.
- **What:** The document is created inside the `fileUrlDataController.url(for:)` closure and keeps reading pages after the closure returns. Whether it loads its data eagerly was not established.
- **Why:** For an externally bookmarked PDF the read could fail late and show up as "no text layer".
- **Action:** Keep the scope open for the import or load the data into memory.
- **Severity:** Low

---

## 7. Performance

### 7.1 The review keeps every rendered page image in an unbounded dictionary
- **Location:** `Modules/AdventureRPG/Model/AdventurePdfReviewModel.swift:58,173-188` (`snapshots: [Int: PdfPageSnapshot]`); render size `Modules/AdventureRPG/Root/AdventureRootModel+PdfImport.swift:262` (long side 1800).
- **What:** Each visited page adds a decoded `CGImage` of about 1800 x 1400 x 4 bytes (roughly 10 MB) to `snapshots`; it is never evicted and is only freed with the model.
- **Why:** Stepping through the items of a book whose items sit on many pages reaches hundreds of MB to over 1 GB (the 88-stat-block rule book already measured in the notes is about 900 MB), which risks a jetsam kill on iOS and visionOS. The saved items survive, but the review is lost and the import is left unreviewed. I computed the size from the code, I did not profile it.
- **Action:** Keep an LRU of a few pages around the current one (or `NSCache` with a cost limit) and re-render on demand.
- **Severity:** High

### 7.2 Every page is read repeatedly by several readers †
- **Location:** `Modules/GeneratorRPG/BasicAI/Providers/PdfLayerText.swift:563-613` (2-3 PDFKit selections per word); `Modules/GeneratorRPG/BasicAI/TablePdfImport/TablePdfWord.swift:91-106`; `AdventurePdfLayout.swift:53` and `AdventurePdfPictures.swift:51` (the CGPDF scan of each page twice); `CharacterSheetDrawingReader.shapes` per page by both the text and the table reader.
- **What:** The text reader, the table reader and the image finder each walk every page again.
- **Why:** Avoidable import time on a 300-page book.
- **Action:** Share one per-page read between the readers, or cache the first scan's rects and streams.
- **Severity:** Medium

### 7.3 OCR regions and re-reads are not capped per page †
- **Location:** `Modules/GeneratorRPG/BasicAI/AdventurePdfImport/AdventureImageText.swift:443-470,649-710,720-737`.
- **What:** `regions(of:)` has no cap (each region is a Vision call at up to 3000 px) and `rereadStatValues` allows up to 8 renders plus Vision per dangling label; `maximumRereadLines = 12` only caps displayed lines.
- **Why:** A page with many small picture regions or a bestiary page can take minutes with no bound.
- **Action:** Cap regions and re-reads per page and report when the cap is hit.
- **Severity:** Medium

### 7.4 Full decoded image streams are copied to key identities †
- **Location:** `Modules/GeneratorRPG/BasicAI/Providers/PdfPageImageFinder.swift:171-179` (`contentKey`), `Modules/PdfRPG/Pdf/PdfEmbeddedImageExtractor.swift:100`, `AdventurePdfPictures.swift:64-77`.
- **What:** `contentKey` calls `CGPDFStreamCopyData` (decoded) per distinct large image only to build an identity; the picture JPEGs of the whole import are held in memory.
- **Why:** A PDF with many large images or a compression bomb uses hundreds of MB during one import.
- **Action:** Key images by object reference or a bounded prefix and spill picture data to disk.
- **Severity:** Medium

### 7.5 The PDF file is loaded several times per import †
- **Location:** `Modules/PdfRPG/Pdf/PdfAdventureSource.swift:50-53,57-59,71`, `PdfTableSource.swift:58-62`.
- **What:** `documentLanguage`, `pageSnapshotter` and `adventureContent` each open their own `PDFDocument`; the snapshotter fallback loads the file for every page shown.
- **Why:** Higher peak memory and slower page switches.
- **Action:** Share one read-only document per purpose and reuse the snapshotter.
- **Severity:** Low

---

## 8. SwiftUI / UI

I read `AdventurePdfReviewView.swift`, `AdventurePdfExtractionView.swift`, `AdventurePdfReviewListView.swift`, `AdventurePdfImportFlowView.swift`, `AdventureFromPdfPresentationModifier.swift`, `CharacterFromPdfPresentationModifier.swift` and `BatchPdfSummaryExtractionView.swift` against the `swiftui-expert-skill` checklist. State ownership is correct (`@State` private, `@Bindable` for injected observables, `@Observable` models are `@MainActor`), `ForEach` over items uses stable ids, `.animation` always has a `value`, numbers use `FormatStyle`, and previews use mock data.

### 8.1 `ForEach` over overlay areas is keyed by array offset
- **Location:** `Modules/AdventureRPG/View/AdventurePdfReviewView.swift:440`.
- **What:** `ForEach(Array(areas.enumerated()), id: \.offset)`.
- **Why:** Positional identity; harmless for static rectangles but against the checklist.
- **Action:** Give `PdfPageArea` a stable id or key by page and rect.
- **Severity:** Low

### 8.2 Hard-coded corner radii, shadows, padding and scales
- **Location:** `AdventurePdfReviewView.swift:173,187` (radius 14, shadow 8), `:205-212` (grabber metrics), `AdventurePdfReviewListView.swift:162` (`Divider().padding(4)`), `AdventurePdfExtractionView.swift:25` (`/ 3`), `BatchPdfSummaryExtractionView.swift:115,135` (`scaleEffect(0.8)`, fixed macOS frame).
- **What:** The project rule is no hard-coded padding or spacing unless requested; several are copied from the game screen panel.
- **Why:** Does not scale with Dynamic Type.
- **Action:** Use `@ScaledMetric` or the shared panel metrics, and drop the fixed padding.
- **Severity:** Low

### 8.3 Helpers that return `some View` instead of `View` structs †
- **Location:** `Modules/GeneratorRPG/View/BatchPdfSummaryExtractionView.swift:140` (`itemRow(for:)`), `Modules/PdfRPG/View/PdfQuickEntryEditor.swift:54`.
- **What:** The project rule says to make new `View` structs.
- **Why:** Convention, and a smaller invalidation boundary.
- **Action:** Turn each into a struct.
- **Severity:** Low

### 8.4 Accessibility gaps in the page view and the type picker
- **Location:** `AdventurePdfReviewView.swift:414,423,450` (page `Image(decorative:)` with a generic "PDF page" label, marked areas hidden), `:482-519` (segmented control of four segments with `.font(.caption)`), `AdventurePdfExtractionView.swift:136-139,167` (transitions and a `PhaseAnimator`; only the scan light honours Reduce Motion).
- **What:** VoiceOver learns nothing of the marked places; four segments can truncate at accessibility text sizes; page and item transitions ignore Reduce Motion.
- **Why:** Reviewing is hard without sight, and large type breaks the type picker. I did not try VoiceOver on a device.
- **Action:** Describe the marked areas in the label, switch the type picker to a menu at large sizes, and gate the transitions on Reduce Motion.
- **Severity:** Low

### 8.5 The type picker sets its choice through an unstructured `Task`
- **Location:** `Modules/AdventureRPG/View/AdventurePdfReviewView.swift:502-508`; similar `:278-284`.
- **What:** The segmented `Picker`'s binding setter starts a `Task { await model.choose… }`; the control shows the old type until the model changes.
- **Why:** A flicker, and no cancellation; the whole review is disabled while working, which limits it.
- **Action:** Apply the optimistic selection first or make the setter synchronous with a pending state.
- **Severity:** Low

### 8.6 `GeometryReader` used only to take a third of the height
- **Location:** `Modules/AdventureRPG/View/AdventurePdfExtractionView.swift:19-28`.
- **What:** `proxy.size.height / 3` for the page height in compact width.
- **Why:** Extra layout pass; `containerRelativeFrame` fits.
- **Action:** Use `containerRelativeFrame(.vertical)`.
- **Severity:** Low

### 8.7 The review route view renders nothing when its environment is missing
- **Location:** `Modules/AdventureRPG/View/AdventurePdfReviewListView.swift:27-38`.
- **What:** `if let model, let root` has no else branch.
- **Why:** A pushed screen without its environment is an empty page with no message.
- **Action:** Show a `ContentUnavailableView` or assert in debug.
- **Severity:** Low

---

## 9. Dead code / duplication / refactor

### 9.1 Four "from PDF" import models repeat one state machine, and they have already diverged †
- **Location:** `Modules/TableRPG/Model/TablePdfImportModel.swift:53-189`, `Modules/MapRPG/Model/MapPdfImportModel.swift:60-183`, `Modules/CharacterRPG/Model/CreaturePdfImportModel.swift:59-183`, `Modules/CharacterRPG/Model/CharacterPdfImportModel.swift:34-182`, `Modules/AdventureRPG/Model/AdventurePdfImportModel.swift:90-270`. I read the Map and Adventure models.
- **What:** Each declares the same `Phase`, `isChoosing`, `chosenPdfId`, `begin`/`choosePdf`/`sheetDidDismiss`/`cancelChoosing`/`start`/`cancel`/`dismissResult`, the `run` try/catch and an own `ImportError`. The Adventure model has a run id and the "cancel after saving goes to the review" rule; the others have neither (§5.2), and Table special-cases "cancel after save".
- **Why:** Every fix to cancellation or the choose-then-dismiss race has to be made five times, and one was not.
- **Action:** Extract one generic `@MainActor @Observable` import runner parameterised by outcome type and a read/save step pair; keep each module's steps and outcome.
- **Severity:** High

### 9.2 Step-title and progress-detail switches are copied across the import models †
- **Location:** `Modules/MapRPG/Model/MapPdfImportModel.swift:77-103`, `Modules/CharacterRPG/Model/CreaturePdfImportModel.swift:76-107`, `Modules/AdventureRPG/Model/AdventurePdfImportModel.swift:158-195`, `CharacterPdfImportModel.swift:57,119,161-171`, `TablePdfImportModel.swift:82-89`.
- **What:** The same `switch progress?.step` strings ("Reading the text", "Recognizing text in pictures", "N of M pages") appear in three string catalogs.
- **Why:** A new `AdventurePdfProgress.Step` case needs several edits.
- **Action:** Put the step-to-text mapping next to `AdventurePdfProgress`; let each module give only the noun for the save and describe steps.
- **Severity:** Medium

### 9.3 Presentation modifiers, picker sheets and progress views duplicated per module †
- **Location:** `Modules/TableRPG/View/TableFromPdfPresentationModifier.swift:20-187`, `Modules/MapRPG/View/MapFromPdfPresentationModifier.swift:20-183`, `Modules/CharacterRPG/View/CreaturesFromPdfPresentationModifier.swift:25-159`, `CharacterFromPdfPresentationModifier.swift:34-200` (I read the last one).
- **What:** Four private picker views, the progress sheets and the `isRunning`/`isFinished`/`isFailed` bindings are the same code with different titles.
- **Why:** UI fixes are applied four times.
- **Action:** One shared picker sheet, one shared progress sheet and one modifier skeleton that takes the alert texts.
- **Severity:** Medium

### 9.4 The "save into a folder when more than one was made" block exists three times †
- **Location:** `Modules/MapRPG/Root/MapRootModel+PdfImport.swift:84-110`, `Modules/TableRPG/Root/TableRootModel+PdfImport.swift:96-112`, `Modules/CharacterRPG/Root/CharacterRootModel.swift:397-427`.
- **What:** Trim the PDF name, create a folder only for more than one item, insert, add to the folder, build an outcome; the Map and Table versions use different insert calls without a stated reason.
- **Why:** The "a lone item is not filed" rule lives in three copies.
- **Action:** One controller-level helper in CoreRPG.
- **Severity:** Medium

### 9.5 The read pipeline preamble is repeated across the PdfRPG sources †
- **Location:** `Modules/PdfRPG/Pdf/PdfMapSource.swift:34-67`, `PdfCreatureSource.swift:55-81`, `PdfAdventureSource.swift:66-91`, `PdfTableSource.swift:35-58`, `PdfCharacterSource.swift:41-52`.
- **What:** Each starts with the same document guard, name and language; the three adventure-based sources then run the same text, classify, pictures, refine, name chain. `documentLanguage(for:)` lives in the Table file.
- **Why:** A new stage (the table read exists only in the Adventure) must be remembered in each.
- **Action:** One shared "open document, name, language" helper and one read-and-classify step with an inclusion filter.
- **Severity:** Medium

### 9.6 Two JPEG and color-space helpers with diverging rules †
- **Location:** `Modules/GeneratorRPG/BasicAI/Providers/PdfPageImageFinder.swift:47,185-238` and `Modules/PdfRPG/Pdf/PdfEmbeddedImageExtractor.swift:179-251` (quality 0.85 against a literal 0.9; Finder accepts CalGray, CalRGB and any ICC `N`, the extractor the "G"/"RGB" abbreviations and N of 1 or 3).
- **What:** Both encode JPEGs, check decodability and compute the component count of a color space.
- **Why:** The same PDF image can be accepted by one reader and rejected by the other.
- **Action:** One provider type for the shared CGPDF image helpers with one named quality.
- **Severity:** Medium

### 9.7 Text-row grouping is reimplemented in five readers †
- **Location:** `PdfLayerText.swift:268-295`, `TablePdfLine.swift:18-32`, `CharacterSheetGeometryReader.swift:144-153`, `CharacterSheetPairing.swift:225-232`, `TablePdfGridFinder.swift:312-320,368`.
- **What:** Each sorts by `midY` and starts a new row with different tolerances (0.25, 0.4, 0.5 of the min or max height); words are modelled three times (`PdfLayerWord`, `TablePdfWord`, `TextToken`).
- **Why:** The same page is grouped differently per feature, and a row fix reaches one reader.
- **Action:** One line-grouping helper over a common word protocol with a named tolerance.
- **Severity:** Medium

### 9.8 Median, overlap and rect-gap helpers copied †
- **Location:** `median` in `AdventureImageText.swift:63-67`, `AdventureTextAssembler.swift:269-272`, `PdfLayerText.swift:303-306`, `TablePdfGridFinder.swift:331-334` and more than a dozen inline `[count / 2]`; "overlap as a share of one rect" in eight places with thresholds 0.2/0.3/0.35/0.5; three rect-distance functions (`AdventurePdfReviewController.swift:325-330`, `AdventurePictures.swift:183-187`, `CharacterSheetPairing.swift:455-457`).
- **What:** Small helpers differ in undocumented ways (upper median, `isNull`, zero-area guard).
- **Why:** Inconsistent fixes.
- **Action:** A small `CGRect`/`Array` geometry extension in GeneratorRPG.
- **Severity:** Medium

### 9.9 Two text cleaners join hyphens and strip invisibles separately †
- **Location:** `Modules/GeneratorRPG/BasicAI/AdventurePdfImport/AdventureTextCleaner.swift:24-117` and `Modules/GeneratorRPG/BasicAI/Providers/PdfAnalysisTextCleaner.swift:20-114`; also `AdventureTextAssembler.swift:425`.
- **What:** Both strip U+FFFC/U+00AD/U+200B/U+FEFF, collapse leaders and join "Werk-"+"bänken" with a conjunction list; the Adventure list already has "bis" the other lacks. Three diacritic-folding helpers exist.
- **Why:** The same PDF text is cleaned differently for analysis and import.
- **Action:** One text-normalisation helper with a shared conjunction set.
- **Severity:** Medium

### 9.10 `importAdventure` is a 199-line function that interleaves four saves
- **Location:** `Modules/AdventureRPG/Root/AdventureRootModel+PdfImport.swift:55-253`.
- **What:** Photos, then Tables, Maps and Characters (each "import, record piece, record review item"), then entries, the Adventure and the describe step, with six accumulators and a nested `record` closure; the Map block alone is about 55 lines.
- **Why:** The bugs of §5.3 to §5.5 sit in this shape, and it is hard to test one kind alone.
- **Action:** Split into one step per kind returning pieces and review items, with a small coordinator.
- **Severity:** Medium

### 9.11 Oversized files and long functions
- **Location:** `AdventurePdfReviewView.swift` (761), `AdventureImageText.swift` (740), `PdfLayerText.swift` (648; `PdfLayerLines` :77-477 is 400 lines), `AdventurePdfReviewController.swift` (618), `CharacterSheetPairing.swift` (561; `tables(...)` :268-443 is 176 lines), `AdventurePdfReviewModel.swift` (520), `AdventurePdfImportModel.swift` (518); long functions `AdventureRootModel+PdfEntries.swift:49-155` (107 lines†) and `PdfContentExtractor.swift:49-149` (101 lines†). I confirmed the line counts with `wc`.
- **What:** Natural seams exist (the `// MARK:` sections of `AdventureImageText`, the bottom panel and sheets of the review view, the owner and text-target logic of the controller).
- **Why:** Navigation and review cost; the 176-line `tables(...)` is hard to reason about.
- **Action:** Split along the existing MARKs, one file per MARK, and break `tables(...)` into column finding, row building and merging.
- **Severity:** Medium

### 9.12 Dead and write-only members
- **Location:** `Modules/AdventureRPG/Model/AdventurePdfReviewModel.swift:42-43,193-199` (`draftName`/`draftDescription` are only written by `loadDraft` and one test; no view edits them, so `commit()` has no effect in the app; verified by grep), `:72-78` (`stepPosition`)†, `AdventureTextValidator.swift:68-69,201-202` (`droppedShare`, `parts`)†, `CharacterSheetGeometryReader.swift:10-22,43-90` (`CharacterSheetSource`, `source`, `pieceCount`)†.
- **What:** Members that are set but never read.
- **Why:** They suggest an in-review name and description edit that does not exist.
- **Action:** Delete them, or wire the draft fields to the view if inline editing is planned.
- **Severity:** Low

### 9.13 Issue cases that are produced but never consumed †
- **Location:** `Modules/GeneratorRPG/BasicAI/AdventurePdfImport/AdventureTextValidator.swift:47,53,57` (`fragmentedWords`, `languageUnclear`, `orderDiffersFromPdf`; inserted at :140,:155,:195).
- **What:** `blockingIssues` lists four other cases; nothing reads these.
- **Why:** Dead diagnostics that look meaningful.
- **Action:** Show them in the review or drop the cases and their computations.
- **Severity:** Low

### 9.14 Test-only entry points compiled into production †
- **Location:** `AdventureRootModel+PdfImport.swift:47-50` (`saveImportedAdventure`), `CharacterSheetGeometryReader.swift:85-91` (`pairs(ofImageAt:)`), `AdventurePdfReviewModel.swift:202,228` (`deleteCurrent`, `toggleRemoved`), `AdventureTitleCase.swift:67`, `AdventureTextValidator.swift:102`.
- **What:** Members whose only callers are tests.
- **Why:** Test-support code in Release; `deleteCurrent` also has the position-after-await shape of the Low risk the agent saw in §3.7.
- **Action:** Move to test targets, gate with `#if DEBUG`, or delete.
- **Severity:** Low

### 9.15 Render sizes and snapshot code duplicated †
- **Location:** `PdfPageSnapshot.swift:35-40,46-52` (identical bodies, defaults 1000 and 1800), `PdfAdventureSource.swift:50`, `AdventureRootModel+PdfImport.swift:262` (literal 1800), `AdventurePdfImportModel.swift:206`, `AdventureImageText.swift:337,713`, `TablePdfWord.swift:154`, `PdfPageOcr.swift:18`.
- **What:** The same sizes are repeated as literals and defaults.
- **Why:** Changing review image quality needs edits in unrelated files.
- **Action:** One snapshot implementation and named sizes in one place.
- **Severity:** Low

### 9.16 Same-meaning tuning constants declared separately †
- **Location:** `AdventureImageText.swift:35` and `TablePdfWord.swift:133` (`coveredShare` 0.35), `PdfLayerText.swift:65` and `CharacterSheetDrawingReader.swift:27` (0.7), `AdventureImageSelection.swift:41` and `PdfEmbeddedImageExtractor.swift:34` (0.8), JPEG quality 0.85 against 0.9.
- **What:** Thresholds that mean the same thing are named twice or inlined.
- **Why:** They can drift apart.
- **Action:** Name each once next to the shared helper.
- **Severity:** Low

### 9.17 File and type naming
- **Location:** `AdventurePdfReviewListView.swift:43` (holds `AdventurePdfReviewView`) against `AdventurePdfReviewView.swift:63` (holds `AdventureReviewDetailView`); `AdventureTextValidator.swift:8-35,262` (core section models; `AdventureTextSections` next to `AdventureTextSection`); `PdfPageOcr.swift` (three types); `CharacterSheetDrawingReader.swift` (a generic drawing reader used by the Adventure and Table readers); `AdventurePdfPictures.swift` against `AdventurePictures.swift`; `TablePdfValidator.swift:16-19` ("Undied"); `PdfContentExtractor.swift:184` ("missplaced" in the model prompt); "Phase 1" doc comments in `AdventurePdfText.swift:14-20`.
- **What:** File names do not predict contents, and a CharacterSheet-prefixed type is a shared dependency.
- **Why:** Hard to navigate and search.
- **Action:** One primary type per file name, rename the drawing reader, fix the prompt typo.
- **Severity:** Low

### 9.18 The shared reader layer depends on Adventure types †
- **Location:** `PdfLayerText.swift:82,555` (`AdventureLayoutLine`, `AdventurePdfPageReader.mergedPictures`); `PdfLayerPage` (:27-43) duplicates `AdventurePageLayout` (`AdventurePdfLayout.swift:21-42`).
- **What:** The layer every reader takes words from calls back into the Adventure folder, and two page models carry the same fields.
- **Why:** A circular folder dependency.
- **Action:** Move the line type and the merge to the shared layer or make `AdventurePageLayout` wrap `PdfLayerPage`.
- **Severity:** Low

### 9.19 Image decoding inside an `@Observable` model †
- **Location:** `Modules/AdventureRPG/Model/AdventurePdfImportModel.swift:480-489` (ImageIO thumbnail, 400 px); similar `PdfEmbeddedImageExtractor.swift:143-150`.
- **What:** The model contains the decode (it is `@concurrent`, so it is off the main actor).
- **Why:** The project puts logic in controllers and providers.
- **Action:** Move it to a provider type.
- **Severity:** Low

### 9.20 Markers and debug output: none
- **Location:** all in-scope files.
- **What:** No `TODO`, `FIXME`, `HACK`, `#warning`, `#if false`, commented-out code, `print`, `debugPrint` or `NSLog` was found by the agent that searched, and no `ID`/`URL`-cased new names.
- **Why:** Informational.
- **Action:** None.
- **Severity:** Low (informational)

---

## 10. Cross-cutting recommendations

1. **One import runner, with a run identity.** §9.1, §5.2, §5.1 and §3.7 all come from five hand-written copies of the same cancel and phase logic. A single generic runner would give every "from PDF" flow the Adventure model's `runId` and its "cancel after saving goes to the review" rule once.
2. **Put the isolation in the signature of heavy PDF work.** §3.1 and §3.3: the reader steps that are `@concurrent` are fine; the ones after them (`classified`, `refined`, the map and stat-block readers, language detection) rely on a comment. Mark every public PDF-heavy function `@concurrent`, so a new `@MainActor` caller cannot run it on main by accident, and correct the "read off the main actor" comments.
3. **Make the PDF document a thing with an owner.** §3.2, §3.6 and §7.5: `PDFDocument` is opened several times, shared through `@unchecked` wrappers, and rendered from several tasks. One actor (or one serial renderer) per opened PDF would fix the races, the memory duplicates and the cancellation gaps together.
4. **Share the low-level PDF helpers.** §9.6 to §9.9 and §9.15 to §9.16: row grouping, median, overlap, rect gap, image JPEG encoding, text cleaning, render sizes. Each reader now has its own tolerances; one small set of named helpers makes a fix reach every reader and makes the evaluation fixtures comparable.
5. **Treat PDF numbers as untrusted.** §6.1 and §6.2: every `Int(...)` of a file-supplied `Double` or `CGPDFInteger`, and every product of two of them, needs a range check or overflow-reporting arithmetic; recursion needs a work budget, not only a depth.
6. **Register everything an import makes.** §5.3, §5.5 and §5.9: the save step creates items (Tables without a section, Dice, pictures of failed Maps) that never reach the review item list, so Discard cannot find them. The review session should be the single list of what the import made.

---

## 11. What was NOT audited

- `.claude/worktrees/` (copies of the repo made by earlier agents) and `Tests/` beyond a quick look: no deep coverage review, and none of the PDF fixture tests (`PdfExtractionTests`, plan `MasterPdfExtraction`) were run, so no claim here depends on their results.
- The PdfRPG viewer module (`Modules/PdfRPG` Controller, Intent, Route, Root, Menu and viewer views), audited in `Docu/CODE_AUDIT_Pdf.md` on 2026-09-17.
- Algorithmic correctness of the readers (XY-cut reading order, stat-block, map and table rules, the Vision OCR merging, the Foundation Models picture classifier): only obvious defects were looked for. The agent for bugs and security read `CharacterSheetPairing.swift` only to line 280 and did not read `CharacterSheetLinks`, `CharacterSheetGeometryReader`, `TablePdfEntryFinder` or the Table and Map presentation modifiers closely; the duplication agent covered the modifiers for duplication only.
- The German-only vocabulary of the stat-block and map rules ("Erfahrungspunkte", "Bewaffnung", …) was not assessed against the languages the UI offers.
- Builds beyond iOS Debug: macOS, visionOS, tvOS and Release were not built; no simulator run of the import UI was done, so the view findings in §8 come from reading.
- Build settings, entitlements (including the Private Cloud Compute entitlement mentioned in §6.3), the Xcode project structure and the `.gmz` and PDF fixtures in `Tests/PdfExtractionTests`.
- Localization and string catalogs: not assessed (the duplicated strings of §9.2 are noted only as duplication).
- Third-party dependencies: none in scope; Apple frameworks (PDFKit, CoreGraphics CGPDF, Vision, FoundationModels, ImageIO) are treated as black boxes.
- The agent that listed the scope also pulled in `Modules/GameRPG/BattleRound/BattleCharacterSheetFactory.swift` and `BattleCharacterSheetPresentation.swift` (battle "character sheets", not PDF) and the whole of `Modules/CharacterRPG/Root/CharacterRootModel.swift` (only lines 374-427 are PDF code); they were treated as out of scope.
- Findings marked `†` were not re-read by me line by line.

---

## 12. Verification

Spot-check pattern: open Xcode, command-click the `path:line` reference in this report; it should land on the cited line. No finding is Critical, so these are the High and the Medium items I opened myself.

- **§7.1** — open `Modules/AdventureRPG/Model/AdventurePdfReviewModel.swift`, lines `58` and `173-188`. `snapshots[page] = loaded` at `:186` is the only write and there is no removal; the page is rendered at long side 1800 by `AdventureRootModel+PdfImport.swift:262`.
- **§9.1** — open `Modules/MapRPG/Model/MapPdfImportModel.swift`, lines `144-183`, and `Modules/AdventureRPG/Model/AdventurePdfImportModel.swift`, lines `196,259-263,375,382`. The Map model has no run id; the Adventure model has `runId`.
- **§5.1** — open `Modules/AdventureRPG/Model/AdventurePdfImportModel.swift`, lines `268-284` (`cancel` keeps the run when saving) and `320-347` (`windowDidClose` calls `close()` for `.running`, which assigns a new `runId` at `:340`), then `:395` (`guard runId == id else { return }` after `steps.save`).
- **§5.2** — open `Modules/MapRPG/Model/MapPdfImportModel.swift`, lines `154-158` (`cancel`), `169` (handler checks only `isRunning`), `175-176` (save and phase), `178` and `182` (catch and `task = nil`).
- **§5.3** — open `Modules/AdventureRPG/Root/AdventureRootModel+PdfImport.swift`, lines `108-126` (`continue` at `:112` after `importPdfTables` at `:109`), and `Modules/GeneratorRPG/BasicAI/AdventurePdfImport/AdventureTextKind.swift`, lines `104-109` (returns `nil` when no section stands on the page).
- **§5.4** — open `Modules/AdventureRPG/Root/AdventureRootModel+PdfImport.swift`, lines `113-125`: `segments` is built from every `.table` segment of the section for each Table.
- **§5.6** — open `Modules/GeneratorRPG/BasicAI/Providers/CharacterSheetDrawingReader.swift`, lines `39`, `89`, `155`, `161` (creates, no release anywhere in the file), and compare `Modules/GeneratorRPG/BasicAI/Providers/PdfPageImageFinder.swift`, lines `54-57`, `76`, `105`, `145-147` (releases).
- **§6.1** — open `Modules/GeneratorRPG/BasicAI/Providers/PdfPageImageFinder.swift`, lines `27` and `123-134`; `Modules/PdfRPG/Pdf/PdfEmbeddedImageExtractor.swift`, lines `174` and `195`; `Modules/GeneratorRPG/BasicAI/Providers/CharacterSheetDrawingReader.swift`, lines `27-28`.
- **§3.1** — open `Modules/PdfRPG/Root/PdfRootModel.swift`, lines `7-8` (`@MainActor`), `Modules/PdfRPG/Pdf/PdfAdventureSource.swift`, lines `67-69` (comment) and `78-91`, and `Modules/GeneratorRPG/BasicAI/AdventurePdfImport/AdventurePictureClassifier.swift`, lines `136-185` (no `@concurrent`, decode at `:174`).
- **§3.2** — open `Modules/GeneratorRPG/BasicAI/Providers/PdfPageSnapshot.swift`, lines `22-40`, and `Modules/AdventureRPG/Model/AdventurePdfReviewModel.swift`, lines `173-188` (no serialization of `loadPage`).
- **§5.12** — open `Modules/GeneratorRPG/BasicAI/AdventurePdfImport/AdventureTextAssembler.swift`, lines `137-143`.
- **§9.10** — open `Modules/AdventureRPG/Root/AdventureRootModel+PdfImport.swift`, lines `55-253`.
- **§9.12** — grep `draftName` in `Modules`: only `AdventurePdfReviewModel.swift` sets it (`:507-514`); the only other use is `Tests/AdventureRPGTests/AdventurePdfReviewTests.swift:594`.
- **§3.10** — open `/private/tmp/claude-501/s/103351278346/scratchpad/build_ios.log`; it ends with `** BUILD SUCCEEDED **` and has no `warning` line.

If any finding does not reproduce when you visit the line, tell me the specific reference and I will re-investigate.

---

## Fix status (added after the fix pass)

Built on iOS, macOS, visionOS and tvOS (Debug). Unit targets AdventureRPG, GeneratorRPG, TableRPG, MapRPG, CharacterRPG and PdfRPG pass. No Release build was made. Nothing is committed.

**Fixed:** §3.1, §3.2, §3.4, §3.5 (page text words, sheet geometry, picture keys), §3.7 (thumbnail tasks), §3.8, §4.1, §5.2, §5.3, §5.4, §5.5, §5.6, §5.7, §5.8 (Discard deletes only folders named like the PDF), §5.10 (text goes back behind the link), §5.11, §5.12, §5.16 (one confidence limit), §6.1, §6.2, §6.4, §7.1, §8.1, §8.3, §9.15 (named render sizes, one snapshot implementation).

**Decided not to change:**
- §5.1: a window closed while saving keeps what was made and shows no review (the flow is idle again); opening a review with no window would leave the model stuck.
- §5.9: the Dice the import reuses or creates are small and reusable; Discard leaves them.
- §5.15: reverted. The picture bytes are read with OCR (stat blocks set as pictures), so they must stay the file's own bytes.
- §6.5, §3.9, §3.6: not established as bugs; the contract of §3.9 is documented at the function.
- §8.6, §8.7: layout rewrites that cannot be checked without running the screens.

**Not done:** §3.3, §3.7 (cleanLinks task and re-entry guards), §5.13, §5.14, §6.3, §7.2 to §7.5, §8.2, §8.4, §8.5, and the refactors §9.1 to §9.14 and §9.16 to §9.19.

**Open test failure, not caused by these changes:** `AdventureClassificationTests` "Halle von Barcamar" (`MasterPdfExtraction`) finds 38 stat block names and misses "konsortium" (on macOS also "sandkraken"). It fails the same on the iOS simulator with my reader edits reverted (form budgets, mask guard, key rounding, font-size tie-break, string matching, cancel guard). The other 70 tests of the plan pass.
