# MasterRPG Code Audit: PDF Extraction and Generation

Generated 2026-12-23, `develop` at `62bd13824`. No code was changed.

**Scope.** Everything that reads a PDF or generates content, roughly 55–60k lines:

- PDF readers (`GeneratorRPG/BasicAI`, `PdfRPG/Pdf`).
- Adventure, Table, Rule, Map, Character and Creature imports, with review and "Reuse Existing Items".
- The Foundation Models layer.
- Map, Adventure, Solo Game and Character generators.
- The SwiftUI views of all of these.

`.claude/worktrees/` is excluded. The PDF viewer was audited in `CODE_AUDIT_Pdf.md`.

**Method.** Seven review agents, one per subsystem, using the `foundation-models-specialist`, `swift-concurrency` and `swiftui-expert-skill` guidance. The earlier `CODE_AUDIT_Pdf_Extraction.md` (2026-12-15) was taken as the baseline. Its fixed and declined items are not repeated. **"E§" marks a section number of that earlier report**; a plain "§" is a section of this one.

**Evidence marks.** Findings without a mark I confirmed myself by opening the cited lines. `†` means the finding comes from one review agent and I did not re-read the lines: treat those as leads with line numbers. "Lead" means the effect was not proven even by the agent.

**Compiler ground truth.** A clean iOS Simulator Debug build (scheme `MasterRPG`) succeeded with **no concurrency warnings**. It has one warning in scope (§4.7) and six App Intents schema warnings outside it (§11). The concurrency findings below are therefore about behaviour, not diagnostics.

**Severity result.** 1 Critical, 8 High. The rest is Medium and Low.

---

## 0. Fix status (2026-12-24)

The findings below describe the code **before** the fixes. Line numbers are those of `62bd13824`. The fixes are commit `9f92469e5`; the tests and reference images added on 2026-12-24 are commit `f393d78c2`.

**Fixed:** all of §1, §3, §4, §5 (except §5.28), §6, §7 (except part of §7.6), §8 and §9, apart from what is listed here.

**Your decisions:**
- §5.16: a re-imported Rule with the same name and tag is kept as it is.
- §5.28 (Party Level): left until monsters have a level or difficulty. Since `ee643a262` it is used for people built from a creation Rule; monsters and animals still ignore it.
- §6.4: not a real bug, so no cloud switch was built (see §6.4).

**Partly or not done:**
- §4.3: the Rule import now asks for labelled lines, so the permissive mode works there. The rule reader (`CharacterRuleActionWriter`) uses the default guardrails, so a fight step it refuses is still not read.
- §5.24: the prompts now ask for English labels; there is no non-English eval.
- §7.6: E§7.2 (pages read by several readers) is not done, and Table and Character imports still open the file twice.
- §8.10: `PhotoSummaryAnalysisView` keeps its preview frame and corner radius; the PDF side panel keeps its radius and shadow.
- §9.1: five of six import models share `PdfImportRun`. The Adventure model keeps its own run, which already follows the same rules.
- §9.2: picker sheet, failed view, "Nothing to Review" and the extraction layout are shared. The two review detail screens are not, because their models and contents differ.
- §9.5: the two `sharedEdge` functions and the flood fills stay; merging them would change what a seed generates.
- §9.6: test-only entry points stay, since tests use them.
- §9.7: the map generator's texture brush, furnisher and builder are not split.

**Found while fixing, and fixed:** deleting a Map while its links were being validated could bring it back as an empty item (`MapRPG/Controller/EditController.swift`, `resetImageSize`). This was in the app before these changes.

**Tests:** the Critical and all High findings have tests. Added on 2026-12-24: password-protected and text-less PDFs and short text blocks (§5.31), a sheet with a scanned back (§5.20), English labels in the outline and encounter prompts (§5.24), double "Restart", the creature limit per room, folders in a cycle and furniture names in the story's language (§5.32).

**Fixed without a test:** most of §8 (views), the speed findings of §7, §6.3 (log privacy), and the parts of §5.31 and §5.32 that need a screen or a model.

**Verified on 2026-12-24** (iOS Simulator, after `ee643a262`):
- `MasterRPG` plan without the Map target: all pass.
- Map target, run on its own with `MapEntryViewerRiskTests.resetWithThousandsOfCells` disabled for the run (it exceeds its one-minute limit, known before, and the restart hides most Map results): 866 tests, one timeout in `MapContentSendOrderTests`, which passed alone.
- Snapshots (`MasterSnapshot`): 557 of 557 pass. Eight references were replaced, all from this audit's intended changes: standard spacing instead of fixed values, and one hint that is now a whole sentence.
- PDF fixtures (`MasterPdfExtraction`): the same four failures as an unchanged copy of `62bd13824`; one extra issue of the old code ("Schrecken des Sternenmeers") no longer occurs.
- Builds on 2026-12-23: iOS, macOS, visionOS and tvOS simulators (Debug). No Release build.
- Not verified: nothing was tried in the running app, on a device or with a real model request.

**Check by hand:** import a PDF twice and remove items in the review; open an old generated map and edit a room; Generate Room's Cancel; the adventure and character generators; the import screens on iPhone, iPad and Mac.

---

## 1. Executive summary

1. **[Critical] Generated and scanned maps give two wall pieces the same id, and the next edit deletes one** — §5.1 — `Modules/MapRPG/Scan/RoomScanPlan.swift:293-299`. 16 of 20 maps with default settings are affected.
2. **[High] Rotated pages and pages with an offset media box render blank or clipped** — §5.2 — `Modules/GeneratorRPG/BasicAI/Providers/PdfPageOcr.swift:18-36`. OCR, picture crops and review pages all use this.
3. **[High] After a re-import, the review can rewrite the library Adventure that was reused** — §5.3 — `Modules/AdventureRPG/Controller/AdventurePdfReviewController.swift:119-133`.
4. **[High] Two unrelated dice tables with the same title and die count as one** — §5.4 — `Modules/CoreRPG/Import/ImportReuse.swift:101-123`. The second table's rows are dropped or overlap the first's.
5. **[High] "Read the Rule Again" deletes the action lines of every step the model failed on** — §5.5 — `Modules/CharacterRPG/Generator/CharacterGeneratorModel.swift:132-137`.
6. **[High] A cancelled or failed adventure build leaves Characters, a Table and Maps behind** — §5.6 — `Modules/AdventureRPG/Generator/AdventureRootModel+Generator.swift:153-210`.
7. **[High] Values the blueprint has no entry for are never saved on a generated Character** — §5.7 — `Modules/CharacterRPG/Root/CharacterRootModel+RuleGenerator.swift:97-101`.
8. **[High] A table pick stops working after its step is edited** — §5.8 — `Modules/CharacterRPG/Root/CharacterRootModel+RuleGenerator.swift:28-36`.
9. **[High] A locked choice whose condition no longer holds is still saved** — §5.9 — `Modules/CharacterRPG/Generator/CharacterRuleRun.swift:212-214`.
10. **[Medium] Model failures are swallowed, so an adventure without creatures or loot looks finished** — §5.10 — `Modules/GeneratorRPG/BasicAI/Providers/AdventureLootWriter.swift:40-49`.

---

## 2. Quick wins (≤30 min each)

- **Make wall piece ids collision-free** and add a uniqueness test over many seeds (§5.1). Repairing already saved maps is extra work.
- **Skip failed steps when writing action lines** (§5.5).
- **Apply a `choose`/`pick` result only when its condition holds** (§5.9).
- **Match a rule's tables by id, not by the whole link text** (§5.8).
- **Check cancellation after the room writer returns** (§3.1).
- **Move `.disabled` in the Generate Room sheet** so Cancel stays active (§8.1).
- **Use the overflow-safe pixel area** in the two remaining places (§6.1).
- **Save imported Rules and generated Adventures with `replaceImportedModel`** (§5.18).
- **Leave reused items out of the folder siblings** (§5.12).
- **Stop regenerating the map while the "Idea" field is typed** (§7.3).
- **Remove the redundant cast** at `MapRootModel+Place.swift:161` (§4.7).

---

## 3. Concurrency

### 3.1 Cancel while the rooms are being written can still save the map
- **Location:** `Modules/MapRPG/Generator/MapGeneratorModel.swift:117-134`; `Modules/GeneratorRPG/BasicAI/Providers/MapRoomWriter.swift:127-160`
- **What:** The task never checks cancellation after `write` returns, and `write` returns normally if the cancel lands after its last check.
- **Why:** The questions reopen, then the map is saved anyway and the app navigates to it. A second "Create" can have its task handle cleared by the old run.
- **Action:** Check cancellation, or a run id, before `saveResult`.
- **Severity:** Medium (timing window not reproduced)

### 3.2 Cancel during save or describe keeps the items but shows nothing
- **Location:** `Modules/MapRPG/Model/MapPdfImportModel.swift:167-196`; `Modules/CharacterRPG/Model/CreaturePdfImportModel.swift:166-194`; `Modules/CharacterRPG/Model/CharacterPdfImportModel.swift:132-194`; `Modules/TableRPG/Model/TablePdfImportModel.swift:146-178`
- **What:** `cancel()` renews the run id and goes to idle. The save does not poll cancellation and completes, then the run-id guard returns without `.finished`. The comments say "Nothing was saved yet".
- **Why:** The describe step runs for minutes. Cancel then gives no alert while a full set of items, including merges into existing ones, is in the library. A second import doubles them when reuse is off.
- **Action:** Once saving has begun, finish as `.finished`, or check cancellation before each write. Test cancel during save and describe.
- **Severity:** Medium

### 3.3 A cancelled import run can hand its page renderer to the next run †
- **Location:** `Modules/AdventureRPG/Model/AdventurePdfImportModel.swift:385-387,457-483`; `Modules/RuleRPG/Model/RulePdfImportModel.swift:391,525-543`
- **What:** `pages` is assigned after an `await` without checking the run id, and an old loader clears `pageLoader`.
- **Why:** Cancel while a large or iCloud PDF opens, then start another: the run screen and review can show the wrong PDF.
- **Action:** Assign to a local, check the run id, then store.
- **Severity:** Low (lead)

### 3.4 Generator tasks have no run identity †
- **Location:** `Modules/AdventureRPG/Generator/AdventureGeneratorModel.swift:132-187,219-227`; `Modules/CharacterRPG/Generator/CharacterGeneratorModel.swift:139-140,192-204`; `Modules/CharacterRPG/Model/CharacterPdfImportModel.swift:149-160`
- **What:** An old "Write Again" task clears the new outline task's handle, "Create" survives Cancel, and `askTable` of a cancelled run can take over the next run's question.
- **Why:** Cancel stops working, a cancelled Character still appears, or an unrelated sheet is closed.
- **Action:** Separate task handles and a run id on each path; disable Cancel while creating.
- **Severity:** Low

### 3.5 Heavy `nonisolated async` entry points still rely on callers adding `@concurrent` (still open E§3.3) †
- **Location:** `Modules/GeneratorRPG/BasicAI/Providers/CharacterSheetGeometryReader.swift:38,86`; `PdfPageImageFinder.swift:60,182,198`; `AdventurePdfImport/AdventureImageText.swift:720`; `TablePdfImport/TablePdfWord.swift:137`
- **What:** Under approachable concurrency these run on the caller's actor.
- **Why:** A new `@MainActor` caller would silently run OCR or CGPDF scanning on the main actor.
- **Action:** Mark the public heavy entry points `@concurrent`.
- **Severity:** Medium

---

## 4. API modernity and Foundation Models use

### 4.1 iOS 27 model error types are not mapped †
- **Location:** `Modules/GeneratorRPG/BasicAI/Errors/FoundationModelsError.swift:44-89`; `Modules/GeneratorRPG/Intent/RunGeneratorIntent.swift:71-74`
- **What:** Only `LanguageModelError` and `GenerationError` are handled. `LanguageModelSession.Error`, `SystemLanguageModel.Error` and `PrivateCloudComputeLanguageModel.Error` are not.
- **Why:** On 27, "model not downloaded", "too many requests", quota and network failures read as "Unexpected error", and the intent lets them escape.
- **Action:** Map the three types behind availability checks, and test the mapping.
- **Severity:** Medium (checked against documentation, not on a device)

### 4.2 Output languages are offered without asking the model whether it supports them †
- **Location:** `Modules/GeneratorRPG/BasicAI/Model/OutputLanguage.swift:16-26`; `AdventureWriterModel.swift:16-71`
- **What:** `supportsLocale` is never called anywhere.
- **Why:** On a model without the language every request throws. The writers swallow it (§5.10), giving empty content.
- **Action:** Filter or mark the picker with `supportsLocale(_:)`.
- **Severity:** Medium

### 4.3 Permissive guardrails have no effect with guided generation †
- **Location:** `Modules/GeneratorRPG/BasicAI/RulePdfImport/RulePdfStepWriter.swift:78-82`; `Modules/CharacterRPG/Generator/CharacterRuleActionWriter.swift:61`
- **What:** Both use `.permissiveContentTransformations` and then request a `Generable` type. The mode applies to String output only, as `PhotoSummaryTextFormat.swift:9-12` already notes.
- **Why:** Fight and death chapters hit the default guardrails: the Rule import falls back to book text, and the rule reader loses the step (§5.5).
- **Action:** Ask for labelled String output and parse it, or remove the option and comment.
- **Severity:** Medium

### 4.4 Content extraction leaves the schema out of a fresh session's prompt †
- **Location:** `Modules/GeneratorRPG/BasicAI/Providers/PdfContentExtractor.swift:101-128`
- **What:** `includeSchemaInPrompt: false` with a new session per page and no format described in the instructions.
- **Why:** The model never sees the property names or guides, so title and content splitting is unguided.
- **Action:** Use the default and count the schema in the overhead budget; compare with an eval.
- **Severity:** Medium (quality effect not measured)

### 4.5 Token budgets are counted in characters against a fixed 4,096 window †
- **Location:** `Modules/GeneratorRPG/Controller/GeneratorController.swift:287-339,458-477`; `Intent/RunGeneratorIntent.swift:98-131`; `BasicAI/Engine/ConversationEngine.swift:346-364`; `Engine/FoundationModelInputLimiter.swift:16-17`; `Providers/PdfContentExtractor.swift:24-33,127`; `Modules/CharacterRPG/Generator/CharacterRuleActionWriter.swift:39,119-138`
- **What:** Several paths use `prefix(n)` instead of the script-adjusted limit. The extractor gives output as many tokens as input although it repeats the input. The rule reader sends every row of every linked table with no limit.
- **Why:** Japanese text overflows, dense pages fail, and a step with a 30-row table is always skipped on device.
- **Action:** Route every budget through the limiter, derive the window from `contextSize`, reserve output headroom and trim table rows.
- **Severity:** Medium (lead for exact sizes)

### 4.6 Model instance and prewarm habits †
- **Location:** `AdventureWriterModel.swift:30-35,66`; `MapRoomWriter.swift:102-107,170`; `CharacterRuleActionWriter.swift:51`; `RulePdfStepWriter.swift:165`; `prewarm()` in the five `*SummaryAnalyzer.swift` files and `PdfContentExtractor.swift:114-115`
- **What:** A new `PrivateCloudComputeLanguageModel` per availability check (also from view bodies); `prewarm()` directly before the request or after the last page.
- **Why:** Extra readiness checks, and the prewarm gains nothing.
- **Action:** One shared instance; prewarm when the sheet opens, or not at all.
- **Severity:** Low

### 4.7 The one compiler warning in scope
- **Location:** `Modules/MapRPG/Root/MapRootModel+Place.swift:161`
- **What:** "conditional downcast from `MapModel?` to `MapModel` does nothing".
- **Why:** Noise in an otherwise clean build.
- **Action:** Unwrap without the cast.
- **Severity:** Low

---

## 5. Bugs / logic errors

### 5.1 Two wall pieces can get the same id, so a wall segment is deleted on the first edit
- **Location:** `Modules/MapRPG/Scan/RoomScanPlan.swift:293-299` (used at `:263`); `Modules/MapRPG/Scan/RoomScanLayout+Map.swift:22-28,168-172`; `Modules/MapRPG/Root/MapRootModel+Generator.swift:48,112`; `Modules/CoreRPG/Persistence/CoreDataRelationship.swift:40-78`
- **What:** A piece's id is the wall's id with `(centimetres along the wall mod 256) + 1` added to the last byte. A piece starting at 2.55 m gets the wall's own id, and pieces 2.56 m apart collide.
- **Why:** The piece ids become map entry ids (except caves, which join their walls). The first save stores two rows with one uuid. On the next entry change `syncEntries` maps both onto the first row and deletes the other. Until then, select, edit and delete by id hit the wrong or both pieces. Room-scan imports use the same function.
- **Evidence:** I compiled the repo's generator and ran the default settings: 16 of seeds 1–20 have 1–5 duplicate ids. The agent measured 80–99 % across building purposes. The deletion follows from reading `syncEntries`; it was not run against a Core Data store.
- **Action:** Derive the piece id from the wall id plus a value that cannot collide. Add a seed-sweep uniqueness test. Decide whether to repair maps already saved.
- **Severity:** Critical

### 5.2 Page rendering is wrong for rotated pages and offset media boxes
- **Location:** `Modules/GeneratorRPG/BasicAI/Providers/PdfPageOcr.swift:18-36`; same assumption in `PdfPageSnapshot.swift:30-31` and `Modules/PdfRPG/View/PdfReviewViews.swift:173-182`
- **What:** `PDFPage.draw(with:to:)` already applies the box origin and rotation. `render` translates by the origin again and sizes the canvas from the unrotated box.
- **Why:** Print files with bleed or negative origins and pages stored rotated give shifted, clipped or blank pictures to OCR, picture crops, portraits and the review. I ran the same logic on generated test pages: both the offset-box page and the 90° page came out with **no dark pixel at all**; without the extra translate the offset page draws correctly. No fixture PDF in the repo has such a page.
- **Action:** One geometry helper based on the page's own box transform, with width and height swapped for 90/270, also used by the overlay. Add offset and rotated fixtures. This proves E§5.13.
- **Severity:** High

### 5.3 Removing or retyping an item in the review rewrites a reused library Adventure
- **Location:** `Modules/AdventureRPG/Controller/AdventurePdfReviewController.swift:107-133,551-578`; `Modules/AdventureRPG/Root/AdventureRootModel+PdfImport.swift:271-278`; `Modules/AdventureRPG/View/AdventurePdfReviewListView.swift:173-174`
- **What:** `remove` protects a reused item, but `delete` then always calls `takeOut` on the review's Adventure, which is the reused library one. "Keep" and the type picker are offered on reused rows.
- **Why:** Import a PDF twice, turn "Keep" off on a Map marked "Already in your library", tap Done. The Map stays, but its link in the original Adventure is replaced by raw PDF text. A link-only entry can be deleted. The existing test covers Discard only.
- **Action:** Leave a reused Adventure untouched for items this import did not add to it. Record review-made changes so Discard can undo them.
- **Severity:** High

### 5.4 Dice tables are matched by their roll keys, so a different table counts as the same one
- **Location:** `Modules/CoreRPG/Import/ImportReuse.swift:101-123`; `Modules/TableRPG/Root/TableRootModel+PdfImport.swift:162-182`; `Modules/AdventureRPG/Root/AdventureRootModel+PdfImport.swift:112-145`
- **What:** A dice table's entry names are roll keys ("1", "1-5"), so "must share an entry name" is true for any two tables with the same title and die.
- **Why:** Import two books that each have a d20 "Rumours" table. Same keys give "reused" and the new rows are lost. Different ranges are appended and overlap the existing ones. The Adventure import still removes the table text and links the unrelated table. The standalone Table import has no undo.
- **Action:** For dice tables require matching row texts before reuse or merge, and never append an overlapping range. "Same name = merge" stays your decision; this is the case where it breaks the table.
- **Severity:** High

### 5.5 "Read the Rule Again" deletes the action lines of failed steps
- **Location:** `Modules/CharacterRPG/Generator/CharacterRuleActionWriter.swift:56-77`; `Modules/CharacterRPG/Generator/CharacterGeneratorModel.swift:132-137`; `Modules/RuleRPG/Controller/RuleCharacterRuleProvider.swift:37-47`
- **What:** On device a failed step request is only logged. `readRule` then writes a line list for every step, and saving strips all existing ⚙ lines first.
- **Why:** One guardrail or context failure silently destroys hand-corrected lines, with `forceSave`. The error appears only when every step fails.
- **Action:** Return the failed steps, leave their lines alone and tell the user.
- **Severity:** High

### 5.6 A cancelled or failed adventure build leaves items behind
- **Location:** `Modules/AdventureRPG/Generator/AdventureRootModel+Generator.swift:80-86,153-210`; `Modules/AdventureRPG/Generator/AdventureGeneratorModel.swift:192-214`
- **What:** Characters are saved at `:167` before the loot request, the loot Table at `:178` before the choice request, and Maps inside a loop that still checks cancellation. Nothing is rolled back.
- **Why:** Cancel during "Writing the loot…" leaves a folder of Characters, and "Create" again makes a second set. The doc comment says a cancelled run leaves nothing. The only cancel test cancels before the start.
- **Action:** Run every model request before the first write, or record what was saved and delete it on cancel or failure.
- **Severity:** High

### 5.7 Values the blueprint has no entry for are never saved
- **Location:** `Modules/CharacterRPG/Generator/CharacterGeneratorModel.swift:115-116,189`; `Modules/CharacterRPG/Generator/CharacterRuleSheet.swift:115-129`; `Modules/CharacterRPG/Root/CharacterRootModel+RuleGenerator.swift:87-101`
- **What:** With an existing blueprint, `sheet` holds only its entries, and `values(from:)` iterates only those. The "not lost" block at `:97-101` can never append anything.
- **Why:** Add `⚙ choose Talent from …` after the first Character: the preview shows the choice, the created Character has no Talent.
- **Action:** Merge the action fields the blueprint lacks into the sheet, and test it.
- **Severity:** High

### 5.8 A table pick breaks after its step is edited
- **Location:** `Modules/CharacterRPG/Root/CharacterRootModel+RuleGenerator.swift:28-36`; `Modules/CharacterRPG/Generator/CharacterRuleRun.swift:165-176`; numbering `Modules/CoreRPG/Links/LinkReplaceController.swift:35-48`; write-back `Modules/CoreRPG/EntryEditor/TextEditModel.swift:217-270`
- **What:** The run finds a table by the whole link text of its first occurrence. The editor numbers a second link to the same table in one step `/1/`.
- **Why:** The screen asks the user to correct the lines. After an edit the pick shows "Nothing to choose from" and the value is missing.
- **Action:** Match by the table id parsed from the link, here and in `CharacterRuleCleanup.swift:61`.
- **Severity:** High (confirmed by reading, not run in the app)

### 5.9 A locked choice whose condition no longer holds is still saved
- **Location:** `Modules/CharacterRPG/Generator/CharacterRuleRun.swift:126-137,205-215`
- **What:** `settle` keeps a locked inactive slot's result, and `values(upTo:)` applies `choose`/`pick` without testing the condition. A user change locks automatically.
- **Why:** Pick the class Wizard, choose a spell, switch to Warrior: the Warrior is saved with the spell, and the slot is hidden. The agent reproduced this.
- **Action:** Apply the result only when one of its lines holds; keep the lock.
- **Severity:** High

### 5.10 Failed model requests are swallowed and the result looks finished
- **Location:** `Modules/GeneratorRPG/BasicAI/Providers/AdventureLootWriter.swift:40-49`; `AdventureEncounterWriter.swift:128-143`; `AdventureRoomStoryWriter.swift:116-132`; `AdventureChoiceWriter.swift:66-75`; `MapRoomWriter.swift:115-155`
- **What:** Rate limit, quota, network, context and language errors are logged and the part is skipped.
- **Why:** When the cloud quota runs out after the outline, the Adventure is saved without creatures, loot or room texts and no hint why.
- **Action:** Return what failed, show it in the result, stop on non-transient errors and check the quota first.
- **Severity:** Medium

### 5.11 A reused Adventure keeps dead links after a re-import †
- **Location:** `Modules/AdventureRPG/Root/AdventureRootModel+PdfImport.swift:271-279,318-345`; `Modules/CoreRPG/Import/ImportReuse.swift:130-135`
- **What:** Matching strips link targets, so an Adventure that links deleted or other ids still compares as equal.
- **Why:** Delete an imported Map and import again to get it back: the new Map is made, the Adventure still links the old id.
- **Action:** Repoint links whose target is gone to the newly made item.
- **Severity:** Medium

### 5.12 Review actions move reused items into a new folder †
- **Location:** `Modules/AdventureRPG/Controller/AdventurePdfReviewController.swift:477-496`
- **What:** The folder siblings include reused items.
- **Why:** The user's existing Characters are moved, and Discard leaves them there.
- **Action:** Filter out reused siblings.
- **Severity:** Medium

### 5.13 What the review adds to a reused item is not recorded †
- **Location:** `Modules/AdventureRPG/Controller/AdventurePdfReviewController.swift:119-133,225-244,375-388`
- **What:** An appended entry or a set portrait on a reused item does not reach `controller.reuse`.
- **Why:** Discard leaves the entry in the user's item, or deletes the Photo a reused Character still points at.
- **Action:** Record review-made additions with the previous value, or do not offer reused items as targets.
- **Severity:** Medium

### 5.14 A portrait is lost when the stat block matches an existing Character †
- **Location:** `Modules/AdventureRPG/Root/AdventureRootModel+PdfImport.swift:223-236,250-253`; `Modules/CharacterRPG/Controller/EditController+PdfImport.swift:54-58,156-173`
- **What:** Reuse returns before the portrait import, but the picture is still removed from the unused list.
- **Why:** The picture is neither attached nor saved as a Photo.
- **Action:** Drop it from the list only when a photo id came back.
- **Severity:** Medium

### 5.15 A second character sheet with the same PDF name counts as the first †
- **Location:** `Modules/CharacterRPG/Controller/EditController+PdfImport.swift:145-161`
- **What:** The item name is the PDF name and the entry names come from the sheet template, so nothing is "missing".
- **Why:** The second character is never created and its portrait is discarded.
- **Action:** For sheets, require a share of equal values before reusing.
- **Severity:** Medium

### 5.16 Re-importing a Rule duplicates steps (known open item) †
- **Location:** `Modules/RuleRPG/Root/RuleRootModel+PdfImport.swift:123-152,217-249`
- **What:** Steps are matched by title, which the model words differently each run.
- **Why:** The steps and their numbering double, and reused steps are not marked in the review.
- **Action:** Keep a reused Rule as it is, or match by source paragraphs.
- **Severity:** Medium

### 5.17 Giving a Photo to an existing item overwrites its edited description †
- **Location:** `Modules/AdventureRPG/Controller/AdventurePdfReviewController.swift:396-410`
- **What:** Assigning to an existing item runs "Extract Information" again.
- **Why:** The description the user just edited in the review is replaced.
- **Action:** Describe new items only, or keep a changed description.
- **Severity:** Medium

### 5.18 Imported Rules and generated items do not register their links
- **Location:** `Modules/RuleRPG/Root/RuleRootModel+PdfImport.swift:173-177`; `Modules/AdventureRPG/Generator/AdventureRootModel+Generator.swift:243`†; `Modules/TableRPG/Root/TableRootModel+Generator.swift:19`†; `Modules/AdventureRPG/Root/AdventureRootModel+PdfImport.swift:278`†
- **What:** Plain `replace` skips the link register.
- **Why:** Renaming or deleting a linked item leaves a stale link until a manual Validate.
- **Action:** Use `replaceImportedModel`.
- **Severity:** Medium

### 5.19 "Extract PDF Text" drops text without saying so †
- **Location:** `Modules/GeneratorRPG/BasicAI/Providers/PdfContentExtractor.swift:40-63,153-167`
- **What:** Only 20 pages are read and long pages are cut with "[Content truncated...]" inside the text to be copied. `wasTruncated` is never read.
- **Why:** The user believes they have the whole text.
- **Action:** Report skipped and cut pages, or split long pages.
- **Severity:** Medium

### 5.20 A scanned page inside a text character sheet is skipped †
- **Location:** `Modules/GeneratorRPG/BasicAI/Providers/CharacterSheetGeometryReader.swift:40-84`
- **What:** Text layer or OCR is decided once for the whole document, and pages past 8 are dropped.
- **Why:** The back side of a sheet is lost with no notice.
- **Action:** Decide per page and report skipped pages.
- **Severity:** Medium

### 5.21 Saving the blueprint line deletes ⚙ lines it does not understand †
- **Location:** `Modules/CharacterRPG/Root/CharacterRootModel+RuleGenerator.swift:112-117`; `Modules/RuleRPG/Controller/RuleCharacterRuleProvider.swift:41-44`
- **What:** The first "Create" rewrites step 1 from parsed actions only.
- **Why:** A hand-written line with a typo vanishes.
- **Action:** Insert only the blueprint line.
- **Severity:** Medium

### 5.22 Rule cleanup gets dice tables and bonuses wrong †
- **Location:** `Modules/CharacterRPG/Generator/CharacterRuleCleanup.swift:61,74-75,104-119`
- **What:** Bonus tables never match a dice table's rows (it compares "1-3" with row contents), and any unconditional `add` on the spread values is removed.
- **Why:** Race and class bonuses silently never apply, and a general "+1" rule is deleted.
- **Action:** Use the same row mapping as the run; drop unconditional adds only when they repeat a written bonus.
- **Severity:** Medium

### 5.23 Conditions and counts in a rule run †
- **Location:** `Modules/CharacterRPG/Generator/CharacterRuleRun.swift:90-94,126-137,162-165`
- **What:** The option count takes the maximum over inactive lines, and a condition on a later choice never applies.
- **Why:** A Healer gets two spells (reproduced by the agent); a slot shows "Nothing to choose from".
- **Action:** Count active lines only and settle to a fixed point.
- **Severity:** Medium

### 5.24 Translated answers may not parse †
- **Location:** `Modules/GeneratorRPG/BasicAI/Providers/AdventureOutlineWriter.swift:152,225-240`; `AdventureEncounterWriter.swift:157,214-236`
- **What:** The prompts ask for another language without asking to keep the labels in English.
- **Why:** "Raum 2" or "Kreaturen:" parses to nothing.
- **Action:** Ask for English labels, or use guided generation, and add a non-English eval.
- **Severity:** Medium (lead)

### 5.25 A second page reference in one sentence is lost †
- **Location:** `Modules/AdventureRPG/CoMaster/AdventureGamebook.swift:66-72`
- **What:** Only the first match per sentence is used, and the sentence is removed.
- **Why:** "Turn to 12, otherwise turn to 40" loses section 40 (reproduced by the agent).
- **Action:** One choice per match.
- **Severity:** Medium

### 5.26 A line break in an edited place name breaks the story tree †
- **Location:** `Modules/AdventureRPG/Generator/AdventureGeneratorView.swift:219,266`; `AdventureGeneratorTree.swift:64-69`; `Modules/CoreRPG/Links/LinkBuilder.swift:45-50`
- **What:** Vertical text fields allow Return, and names go into link labels unchanged.
- **Why:** The previous step becomes an ending that shows link source.
- **Action:** Collapse whitespace in names and in `escapedLabel`.
- **Severity:** Medium

### 5.27 A Solo Game is stuck when a step's Map is gone †
- **Location:** `Modules/GameRPG/CoMaster/CoMasterController.swift:172-179`; `CoMasterDirector.swift:108-109`
- **What:** The only offer is "Enter the Map", which returns silently.
- **Why:** The story cannot go on.
- **Action:** Show a notice and offer the step's choices.
- **Severity:** Medium

### 5.28 "Party Level" is asked and has no effect †
- **Location:** `Modules/AdventureRPG/Generator/AdventureGeneratorView.swift:143-145`; `Modules/AdventureRPG/CoMaster/CoMasterPlan.swift:13-65`
- **What:** `party.level` is never read.
- **Why:** The user sets a value that changes nothing.
- **Action:** Use it or remove the question.
- **Severity:** Medium

### 5.29 PDF analysis has an unbounded sections list and no overflow retry †
- **Location:** `Modules/GeneratorRPG/BasicAI/Model/PdfSummaryAnalysis.swift:62-63`; `Providers/PdfSummaryAnalyzer.swift:13,62-70`
- **What:** 7,000 characters, long guides and an open list share one window.
- **Why:** A detailed table of contents fails the whole analysis, again on retry.
- **Action:** Bound the list and retry with less input.
- **Severity:** Medium (lead)

### 5.30 A failed generator save leaves floor pictures behind †
- **Location:** `Modules/MapRPG/Root/MapRootModel+Generator.swift:61-62`
- **What:** A failure on floor N keeps the Photos of earlier floors.
- **Why:** Orphan Photos, although the alert says nothing was added.
- **Action:** Delete them on failure.
- **Severity:** Medium

### 5.31 Smaller import and reader bugs †
- **Location and what:**
  - `Modules/PdfRPG/Model/PdfReviewState.swift:35-66`: the review page can stay hidden after editing plus the inspector.
  - `Modules/PdfRPG/Pdf/*Source.swift`: locked PDFs are not detected and are OCRed as blank pages.
  - `PdfAdventureSource.swift:144-146`, `PdfRuleSource.swift:99-118`: table and portrait failures are swallowed with no log.
  - `Modules/PdfRPG/Model/PdfTextAreas.swift:30-35`: short blocks such as "1" mark unrelated text.
  - `ContentExtractionView.swift:63-76`, `SummaryAnalysisView.swift:56-71`: every reappearance restarts the load.
  - `AdventurePictureClassifier.swift:28-72`: substring matching turns "Plant" into a Map.
  - `AdventurePdfImportModel.swift:393-397,518-523`: a scan is refused only after the whole pipeline ran.
  - `RulePdfStepWriter.swift:281-295`: a real value such as "bonus (2)" is stripped as a paragraph number.
  - `RulePdfStepWriter.swift:103-108,174-178`: an empty piece vanishes unmarked; rate limits spend a second cloud request.
  - `RuleRootModel+PdfImport.swift:179-210`: the kind tag is added only after all descriptions.
- **Action:** Fix each locally.
- **Severity:** Low

### 5.32 Smaller generator and Solo Game bugs †
- **Location and what:**
  - `CoMasterTree.swift:164-167`, `CoMasterRoomActions.swift:85-88`: "↩️" typed with the emoji keyboard is not recognised.
  - `AdventureRootModel+Generator.swift:207`: the creature limit is per kind, the screen says per room.
  - `AdventureRootModel+Generator.swift:154-167`: a "new" creature is not matched against the whole library.
  - `GameRPG/Root/GameRoot+Master.swift:27-62`: a double "Restart" can leave a plain game-master game.
  - `CharacterRootModel+Generator.swift:40-66`: folder recursion has no cycle guard.
  - `MapRPG/Scan/RoomScanPlan.swift:225-233`: a few upper-floor walls land on the ground-floor map (5 in 600 places).
  - `MapRoomGenerator.swift:59-67`: "Garden" is read as a monster den.
  - `RoomScanLayout+Map.swift:124`, `MapGeneratorFloorPlanView.swift:714`: furniture names and "Up"/"Down" use the app language, not the story language.
  - `MapEditController+GenerateRoom.swift:77`: the writer language drops the script (Traditional Chinese).
- **Action:** Fix each locally.
- **Severity:** Low

---

## 6. Security

No untrusted text reaches model `Instructions`; imported text is fenced in the prompts that were read.

### 6.1 Two unchecked pixel products remain, so a crafted PDF can crash the app
- **Location:** `Modules/GeneratorRPG/BasicAI/AdventurePdfImport/AdventurePictures.swift:295`; `AdventureMapReader.swift:116-117`
- **What:** `pixelWidth * pixelHeight` uses the file's claimed sizes. The fix for E§6.1 missed these.
- **Why:** An image claiming 4,000,000,000 × 4,000,000,000 traps on every import of that file.
- **Action:** Use the overflow-safe area or clamp where the image is found.
- **Severity:** Medium (no crafted file built)

### 6.2 Extreme numbers in a shared Rule can trap or freeze the Character generator †
- **Location:** `Modules/CharacterRPG/Generator/CharacterRuleRun.swift:171-185`; `CharacterGeneratorModel.swift:218`
- **What:** Products and ranges are unchecked, and a spread loops once per point on the main actor.
- **Why:** Rules can be shared and imported.
- **Action:** Clamp totals, limits and weights when parsing.
- **Severity:** Low

### 6.3 Model error text is logged as public †
- **Location:** `CharacterRuleActionWriter.swift:70-86`; `RulePdfStepWriter.swift:116,192`; `MapRoomWriter.swift:134,153`; `AdventureOutlineWriter.swift:117,139` and the other writers
- **What:** Error descriptions, which can carry book or generated text, use `privacy: .public`.
- **Why:** Same class as the fixed E§6.4.
- **Action:** Use `.private`.
- **Severity:** Low

### 6.4 _REMOVED: not a real bug_
It said imports analyse pictures with the stored Photo cloud consent (E§6.3). That was carried over from the earlier report without checking: commit `c0ea2f545` (2026-12-17) removed Private Cloud Compute from photo analysis, and both picture paths use only the on-device model. No import sends a picture to the cloud.

---

## 7. Performance

### 7.1 The map preview rasterizes at full size and scales down afterwards †
- **Location:** `Modules/MapRPG/Generator/MapGeneratorView.swift:210-222`; `MapGeneratorFloorPlanView.swift:51-66`
- **What:** A `Canvas` up to 8192 pt is shown with `scaleEffect` in a small form row.
- **Why:** At 3× this may exceed texture limits: large memory use or a blank preview.
- **Action:** Scale inside the drawing context.
- **Severity:** Medium (lead, not tried on a device)

### 7.2 Map generation, drawing and saving run on the main actor †
- **Location:** `Modules/MapRPG/Root/MapRootModel+Generator.swift:35-67`; `MapRootModel+Place.swift:109-124`; `Modules/MapRPG/Map/MapEditController+GenerateRoom.swift:61-64`
- **What:** Layout, furnishing, PNG encoding and surroundings run synchronously.
- **Why:** Measured in release on a Mac: PNG 0.13–0.9 s per floor; furnishing a 38 × 38 m room 2.0 s. Spinners and Cancel freeze.
- **Action:** Move everything but the `ImageRenderer` call into `@concurrent` functions and yield between floors.
- **Severity:** Medium

### 7.3 Every letter in "Idea" rebuilds the whole place †
- **Location:** `Modules/MapRPG/Generator/MapGeneratorView.swift:48-50,167-180`; `MapGeneratorModel.swift:73-97`
- **What:** `idea` is part of `settings`, whose change regenerates the layout; `shuffle()` regenerates twice.
- **Why:** 24 ms for the default tavern, up to 460–650 ms for large places.
- **Action:** Skip layout-neutral changes, debounce and generate off the main actor.
- **Severity:** Medium

### 7.4 A whole map is generated on every init of the Map list modifier †
- **Location:** `Modules/MapRPG/View/MapFromPdfPresentationModifier.swift:29-38`; `MapGeneratorModel.swift:38-43`
- **What:** `State(initialValue:)` evaluates the model, whose init generates a place.
- **Why:** Main-thread work thrown away even if the sheet is never opened.
- **Action:** Generate in `begin()`.
- **Severity:** Medium

### 7.5 Box merging is quadratic and cannot be cancelled †
- **Location:** `Modules/GeneratorRPG/BasicAI/Providers/PdfLayerText.swift:45-60,553`; `CharacterSheetDrawingReader.swift:144-150`; `CharacterSheetPairing.swift:304-315`
- **What:** Every group is rescanned for every shape, with no cap.
- **Why:** 20,000 shapes take 1.0 s and 60,000 take 9.3 s per page on a Mac.
- **Action:** Cap or bucket shapes and poll cancellation.
- **Severity:** Medium

### 7.6 Reading cost items still open from the last audit †
- **Location:** E§7.2 pages read several times (`AdventurePdfLayout.swift:53`, `AdventurePdfPictures.swift:51`, `TablePdfWord.swift:92`); E§7.3 no cap on OCR regions (`AdventureImageText.swift:343-357,649-676`); E§7.4 decoded streams copied to key them (`PdfPageImageFinder.swift:182-193`); E§7.5 PDF opened several times (`PdfAdventureSource.swift:85-113`, `PdfRuleSource.swift:50-55`)
- **Why:** Import time and memory on large books.
- **Action:** As in the earlier report.
- **Severity:** Medium

### 7.7 Smaller costs †
- **Location:** `PhotoRootModel+Import.swift:32` and `MapRootModel+PdfImport.swift:206` (hashing up to 150 pictures on the main actor although `computeContentHash` exists); `CoMasterStartView.swift:21-53`, `CoMasterStoryView.swift:20-134` (story parsed in view bodies); `TablePdfGridFinder.swift:158-181` (quadratic, not cancellable within a page)
- **Action:** Hash off the actor, cache the parsed story, cap the grid search.
- **Severity:** Low

---

## 8. SwiftUI / UI

### 8.1 Generate Room disables its own Cancel button while working
- **Location:** `Modules/MapRPG/Map/MapRoomGenerationViews.swift:137-150`
- **What:** `.disabled(model.isWorking)` wraps the toolbar too.
- **Why:** A slow model call cannot be cancelled with the button; macOS has no swipe to dismiss.
- **Action:** Disable the form content only.
- **Severity:** Medium (not tried at runtime)

### 8.2 A hand-corrected adventure outline is easily lost †
- **Location:** `Modules/AdventureRPG/Generator/AdventureGeneratorView.swift:32,232-239`; `AdventureGeneratorModel.swift:132-159`
- **What:** Back then "Write Outline", or dismissing the sheet, replaces or drops the outline without asking.
- **Why:** Edits to up to six places are discarded.
- **Action:** Offer "return to outline" or confirm.
- **Severity:** Medium

### 8.3 The adventure failure alert competes with the sheet closing †
- **Location:** `Modules/AdventureRPG/Generator/AdventureGeneratorPresentationModifier.swift:19-46`; `AdventureGeneratorModel.swift:76-92,223-228`
- **What:** `isActive` is false for `.failed`, so the sheet dismisses as the alert appears.
- **Why:** The alert may vanish and the outline be lost.
- **Action:** Keep the sheet up and alert from inside it.
- **Severity:** Medium (lead)

### 8.4 PDF progress sheets have no padding and no Escape †
- **Location:** `TableFromPdfPresentationModifier.swift:169-193`; `MapFromPdfPresentationModifier.swift:198-218`; `CreaturesFromPdfPresentationModifier.swift:147-167`; `CharacterPdfImportProgressView.swift:12-32`
- **Action:** One shared progress sheet with scene padding and the cancel shortcut.
- **Severity:** Low (lead, not rendered)

### 8.5 "… Created" alerts appear when nothing was created †
- **Location:** `TableFromPdfPresentationModifier.swift:47-84`; `MapFromPdfPresentationModifier.swift:59-74`; `CreaturesFromPdfPresentationModifier.swift:40-55`
- **Action:** Choose the title from the made count.
- **Severity:** Low

### 8.6 Pending analysis steps show red crosses †
- **Location:** `Modules/GeneratorRPG/View/TableSummaryAnalysisView.swift:117-151`; `PdfSummaryAnalysisView.swift:113-160`
- **Action:** Use `BatchProgressRow`.
- **Severity:** Low

### 8.7 Localization gaps †
- **Location:** `CharacterPdfImportModel.swift:209` (no German or Thai); `TextSummaryUpdateView.swift:16` (`.lowercased()` on a German noun); Thai missing for about 340 MapRPG and 127 AdventureRPG keys, mostly the generators; `SummaryPdfUpdateView.swift:81` "bookmark(s)"
- **Action:** Add translations and whole localized sentences.
- **Severity:** Low

### 8.8 Accessibility gaps †
- **Location:** `BatchExtractionRows.swift:81-105` (unlabelled status symbols); `CharacterGeneratorView.swift:163-182` (every row reads "Lock" / "Roll Again")
- **Action:** Label the symbols and name the choice in the button.
- **Severity:** Low

### 8.9 "Save" of a table result can be tapped twice †
- **Location:** `Modules/TableRPG/View/TableGenerationRootView.swift:107-135`
- **Why:** May create two Characters.
- **Action:** Guard with an in-flight flag.
- **Severity:** Low (lead)

### 8.10 Earlier UI items still open (E§8.2–E§8.5) †
- **Location:** fixed sizes and padding (`PdfReviewViews.swift:340-435`, `AdventurePdfReviewView.swift:421,564`, `SummaryPdfUpdateView.swift:30-141`); views from functions (`PdfReviewViews.swift:294`, `AdventureGeneratorView.swift:341`, the batch extraction views); VoiceOver and Reduce Motion (`PdfReviewViews.swift:120-163`, `AdventurePdfReviewView.swift:326-336`); `Task` in binding setters (`AdventurePdfReviewView.swift:150-152,340-346`)
- **Action:** As in the earlier report.
- **Severity:** Low

---

## 9. Dead code / duplication / refactor

### 9.1 The import state machine now exists six times (was E§9.1) †
- **Location:** `TablePdfImportModel.swift`, `MapPdfImportModel.swift`, `CreaturePdfImportModel.swift`, `CharacterPdfImportModel.swift`, `RulePdfImportModel.swift`, `AdventurePdfImportModel.swift`
- **What:** Cancel after saving is handled three different ways.
- **Why:** It caused §3.2 and §3.3.
- **Action:** One generic runner with a read step, a save step and one "saving started" rule.
- **Severity:** Medium

### 9.2 The Rule import copied the Adventure screens (was E§9.3, grown) †
- **Location:** `RulePdfReviewView.swift:156-361` ≈ `AdventurePdfReviewView.swift:66-227`; `RulePdfImportFlowView.swift:76-295` ≈ `AdventurePdfImportFlowView.swift:77-242`; the two extraction screens; four picker sheets; three progress sheets
- **What:** Fixes already drift: Adventure has a "Nothing to Review" state, Rule has none.
- **Action:** Move the shared screens into PdfRPG, generic over a small model protocol.
- **Severity:** Medium

### 9.3 Reader duplication (was E§9.5–E§9.7) †
- **Location:** `PdfRuleSource.swift:48-119` repeats `PdfAdventureSource.swift:133-147` and `PdfCreatureSource.swift:63-74`; two JPEG helpers (`PdfPageImageFinder.swift:222-257`, `PdfEmbeddedImageExtractor.swift:215-262`); row grouping in three or more readers
- **Action:** Shared helpers.
- **Severity:** Medium

### 9.4 `importAdventure` grew to 257 lines (was E§9.10) †
- **Location:** `Modules/AdventureRPG/Root/AdventureRootModel+PdfImport.swift:55-311`
- **What:** Map and Character photo-and-reuse blocks are identical.
- **Why:** §5.3, §5.11 and §5.14 live in this shape.
- **Action:** One step per kind returning pieces, review items and reuse.
- **Severity:** Medium

### 9.5 Generator duplication †
- **Location:** `AdventureWriterModel.title` three times; the language-bundle lookup twice; four summary analyzers with one streaming loop; `MapRoomWriter.swift:259-283` repeats `AdventureAnswerText`; flood fill, shared edge and UUID helpers in the map generator
- **Action:** One shared helper each.
- **Severity:** Low

### 9.6 Dead and write-only members †
- **Location:** `AdventurePdfReviewModel.swift:48-49,92-97,216-222,528-540`; `AdventureTextValidator.swift:68-69`; `ConversationSessionModel.swift:9-132`; `GeneratorController.swift:79-81`; `ConversationEngine.swift:77-83`; `FoundationModelInputLimiter.swift:124-143`; `MapGeneratorFloor.swift:99-104`; `MapGeneratorProgram.swift:71-84`; `MapGeneratorFurnisher.swift:149`; `MapGeneratorCaveFloor.swift:34-36`; `MapGeneratorStairs.swift:50-60`; `MapGeneratorBuildingComposer.swift:203` (`high ? true : true`); test-only import entry points (E§9.14)
- **Action:** Delete, or finish the tower-stair case.
- **Severity:** Low

### 9.7 Oversized files †
- **Location:** `TableOutcomeWriter.swift` (1009), `MapGeneratorFloorPlanView.swift` (824), `AdventureImageText.swift` (740), `MapGeneratorFurnisher.swift` (738), `AdventurePdfReviewController.swift` (683)
- **Action:** Split model calls from grounding rules, and renderer from view.
- **Severity:** Low

### 9.8 The risky logic behind the findings above has no tests †
- **Location:** `Tests/`
- **What:** None for: offset or rotated pages; piece id uniqueness over seeds; review remove or retype after reuse; dice tables with equal keys; cancel after the first write; a re-read with a failing step; a line added after the blueprint; a pick after renumbering; a locked slot turning inactive; `MapGeneratorModel`; `FoundationModelsError`.
- **Action:** Add each with its fix.
- **Severity:** Medium

### 9.9 Other items still open †
- **Location:** E§3.7 fire-and-forget tasks (`AdventurePdfImportModel.swift:342`, `AdventurePdfReviewView.swift:151,344`); E§5.14 repeated edge text dropped as a running header (`AdventureTextAssembler.swift:164-192`); E§9.13 unused issue cases (`AdventureTextValidator.swift:47-57`); E§9.17 "missplaced" in a model prompt (`PdfContentExtractor.swift:184`); E§9.18 shared reader depends on Adventure types (`AdventurePdfLayout.swift:8-39`)
- **Severity:** Low

---

## 10. Cross-cutting recommendations

1. **Identify things by id, never by text or arithmetic on an id.** Roll keys (§5.4), link markdown (§5.8), step titles (§5.16) and the last byte of a UUID (§5.1) all failed as identity.
2. **"What was reused is not yours" needs one owner.** §5.3 and §5.11–§5.14 each forget it in a different place. Let the reuse record answer every question about changing, filing or deleting, and have review actions go through it.
3. **Generate everything, then save.** §5.6, §5.30, §3.1 and §3.2 come from writes mixed with long awaits. Where that is not possible, keep a record of what was written and undo it.
4. **A writer should return what it could not do.** §5.5 and §5.10 turn model failures into deleted or missing content.
5. **One import runner** (§9.1) with run identity and one cancel rule.
6. **Route every model input through one budget** (§4.5) and every model error through one mapping (§4.1).

---

## 11. What was NOT audited

- **Nothing was run in the app.** No simulator or device runs, no real PDF imports, no model requests.
- **Builds:** iOS Simulator Debug only. macOS, visionOS, tvOS and Release were not built. No tests were run.
- **App Intents** beyond `RunGeneratorIntent`. The build reports six warnings that several search intents conform to the same Assistant schema (`ShowInAppSearchResultsIntent`), of which only one per app is allowed. That is outside this scope but worth a look.
- **PDF viewer UI** (see `CODE_AUDIT_Pdf.md`).
- **Not read or only searched:** the character sheet word lists and glossaries; `MapWallGeometry`, `MapRoomStructures`, `MapPinPlacement`; `TableOutcomeSimplifier`; room-scan and wall-suggestion views; most routes, roots, commands and preview data; most test bodies.
- **Read by heuristics only:** the table grid and entry finders were not run on real PDFs.

---

## 12. Verification

The line numbers are for `62bd13824`.

- **§5.1:** `RoomScanPlan.swift` lines `293-299`, then `RoomScanLayout+Map.swift` lines `22-28` and `CoreDataRelationship.swift` lines `55-77`. A piece starting at 2.55 m gets tag 255, and 255 + 1 adds nothing to the byte.
- **§5.2:** `PdfPageOcr.swift` lines `19-34`: `translateBy` at `:32` followed by `page.draw` at `:34`.
- **§5.3:** `AdventurePdfReviewController.swift` lines `107-133`: `remove` checks `reuse.keeps`, `takeOut` at `:131` does not.
- **§5.4:** `ImportReuse.swift` lines `101-113` and `TableRootModel+PdfImport.swift` lines `170-181`: no missing entry names leads to `.reused`.
- **§5.5:** `CharacterRuleActionWriter.swift` lines `68-72`, `CharacterGeneratorModel.swift` lines `132-136`, `RuleCharacterRuleProvider.swift` lines `40-46`.
- **§5.6:** `AdventureRootModel+Generator.swift`: saves at `:167` and `:178`, cancellation checks at `:186` and `:197`.
- **§5.7:** `CharacterRuleSheet.swift` line `129` (loops over `fields` only) and `CharacterRootModel+RuleGenerator.swift` lines `97-101`.
- **§5.8:** `CharacterRootModel+RuleGenerator.swift` lines `28-36` and `LinkReplaceController.swift` lines `37-46`.
- **§5.9:** `CharacterRuleRun.swift`: `settle` keeps the locked result; the `.choose, .pick` case of `values(upTo:)` has no condition test.
