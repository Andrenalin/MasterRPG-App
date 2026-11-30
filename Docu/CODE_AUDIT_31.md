# MasterRPG Code Audit 31

Generated 2026-11-30. Snapshot of `develop` at `e67b15c07` (clean tree). Read-only audit of every module under `Modules/` (15 modules, about 230k Swift lines in 2,058 files). `Tests/`, `Snapshots/`, `Sources/` and SPM packages are excluded.

**Method.** There were 23 folder-scoped agents on one shared brief, at most four running at a time. The scopes were cut smaller than in audit 30 (about 8–12k lines each), so every agent read every file in its scope and no gap pass was needed. Two agent waves were cut off by a usage limit and resumed from where they stopped.

| Agent | Scope |
|---|---|
| A1 | CoreRPG Controllable |
| A2 | CoreRPG Persistence, CRDT (own code), Cache, Concurrency, Stores, Files |
| B1 | CoreRPG Foundry |
| B2 | CoreRPG Import, Links, LinkRenderer, Text, Parser, Intent, Widget, Instrumentation, Menu, ScenesManager |
| C1 | CoreRPG LGViews, LGViewModifiers, Theme, Views, ViewModifiers, Buttons |
| C2 | CoreRPG FileViews, ItemList, ItemDetail, Inspector, Editors |
| C3 | CoreRPG Sheet, EntryEditor, Simple, Tips |
| D | CoreRPG Model, App, AppModels, Extensions, Settings, Route, small folders, Fake (skim); vendored Navigator only for its CODE_AUDIT patches |
| E1 | GameRPG Table3D, ExternalScreen, GameCenter |
| E2 | GameRPG Statistics, BattleRound, Intent |
| F | GameRPG Controller, Model, Master, Player, Root |
| G | GameRPG SharePlay, Network |
| H | GameRPG GameViews, SetupViews, Browser, Search, Preview |
| I1 | MapRPG Map |
| I2 | MapRPG everything else |
| J1 | RolePlayGameKit |
| J2 | GeneratorRPG |
| K1 | DiceRPG |
| K2 | CharacterRPG, RuleRPG |
| L1 | AudioRPG, AdventureRPG |
| L2 | PdfRPG, PhotoRPG |
| M1 | SpaceRPG |
| M2 | TableRPG, WeatherRPG |

**Compiler.** A clean iOS build (`MasterRPG` scheme, iPhone 18 Pro simulator) succeeded with **zero Swift compiler warnings**. The only output was two AppIntents "metadata extraction skipped" notices. No finding comes from compiler output. Every `@Observable` class the agents read is `@MainActor`; no GCD, `String(format:)`, `Formatter` subclass or `ObservableObject` was found.

**Baseline tests.** The unit test plan (`-testPlan MasterRPG`, iOS) passed before this audit: 4,247 tests in 15 targets, 0 failures.

**Prior audits.** Decisions from earlier audits (CODE_AUDIT_30 §0, the audit-decision memories, the WON'T FIX list) were given to every agent and are not re-reported.

**Overall verdict:** 0 Critical, 2 High, 52 Medium, 25 Low groups (79 numbered findings; the Low groups hold about 155 single findings).

The code base held up well: the two High findings are both in the Foundry decoder, and no agent found a crash, a data race or a security hole with a concrete attack. The risk sits in four places:

1. **Edits that are lost or undone.** Dice option edits lose every sync merge (§5.30). A synced Weather gets a stamp no other device has (§5.42). The map editor's Cancel undoes edits made in another window (§5.22). A link dropped into the entry editor is removed by Save (§5.12). Rule metadata saves on every key press (§7.3). A Character intent never flushes its save (§5.33).
2. **Imports that lose or invent content.** LevelDB worlds lose embedded assets (§5.1). Folders become empty documents (§5.2). One missing pack, a missing log file or a Finder ZIP aborts the whole import (§5.5–§5.7). Imports during a game merge against the game copy (§5.3).
3. **Game state that drifts.** A late SharePlay attachment is never removed (§5.18). An older state retry overwrites a newer one (§3.2). The 2D hex toggle never reaches players (§5.20). An intent's new room is gone after the game (§5.24).
4. **Twin drift, again.** A fix landed in one sibling and not the others: §5.43 of audit 30 (one-step drop undo) in the map editor and 3D table; §5.33 (own selection model) for the dice selection (§5.35); §5.45 (readiness waits) in two more intents; §6.1 (inert names) in three Foundry paths (§6.1).

**Confidence note:** nothing was run on a device. Each finding gives its confidence (Verified / Likely / Unverified). The lead re-opened the cited lines of both High findings (see §12).

---

## 0. Fix status

**User decisions:** none yet.

**Resume note (2026-11-30):** every §5 item is done. The four platforms build without warnings from this audit. The user's full run showed failures caused by §5 changes, and these are fixed. Older tests that locked in the bugs were updated: routing §5.27, pin display §5.21, photo-less drop §5.15, and portrait-first §5.50 (the Character eval should be re-run). The script-tag stripping for Foundry names (CODE_AUDIT_29 §6.1) was restored alongside §5.47. Four snapshot baselines were re-recorded: Dice DetailEditorView and DiceOptionEditor (§5.32 ranges), Weather WeatherViewer and InlineRowViewer (§5.55 sRGB). §6–§8 are done too: all four platforms build without warnings. Decisions are open in §7.4 (archive preflight, `unequalSet`) and §8.7 (`.tint(.blue)`). §8.1 needs Accessibility Inspector. Next: §9.

| § | Status | Note |
|---|---|---|
| 3.1 | FIXED | A map change cancels the running fog recomposite, and the photo load commits only while its map is still current (checked after the fetch and after the render). Test: `CodeAudit31ConcurrencyTests.mapChangeCancelsRunningFogRender` (GameRPG). |
| 3.2 | FIXED | `promoteDeferredDeliveries` drops a deferred entry that a newer update of the same entity superseded during its back-off. Test: `CodeAudit31ConcurrencyTests.supersededDeferredRetryIsDropped` (GameRPG). |
| 3.3 | FIXED | Conversation and extraction tasks capture the item id and write into the reused `SheetRootModel` only while it still shows that item (`GeneratorController.owns(_:itemId:in:)`). Test: `CodeAudit31GeneratorConcurrencyTests.previousItemGenerationDoesNotWriteIntoNewItem` (GeneratorRPG). |
| 3.4 | FIXED | The send decision moved into `SpaceRemoteEaseGate`: `apply(remote:)` notes the ease, and `sendTransformIfChanged` skips poses sampled during it unless a local gesture runs. Test: `CodeAudit31SpaceConcurrencyTests.remoteEaseSuppressesSends` (SpaceRPG) covers the gate; the wiring in the visionOS-only `SpaceViewer` is checked by the visionOS build, not by a test. |
| 3.5 | FIXED | Delete All bumps the summary and session-list generations (`deleteAllSupersedesRunningReload`, GameRPG). The removal panel publishes a scan only for the current items (`RemoveEntryListModel.updateLinkTree`, `staleLinkScanIsDropped`, CoreRPG). Removals are kept and recorded while the register's fetch failed (`removalAfterFailedHydrationIsKept`, CoreRPG). A new request cancels the superseded extraction and clears `isExtracting` (`supersededExtractionDoesNotLeaveFlagSet`, GeneratorRPG). No unit test: `hasItem` now checks `resetGeneration` after its await and doesn't replace a copy cached meanwhile (`item(for:version:)` has no suspension hook); the audio play reports "could not be played" only when no second playlist replacement happened during its load (`AudioTrackLoader` has no hook). Both were checked by the build. |
| 3.6 | FIXED | `SimpleSheetEditingSession` breaks the root ↔ `rootManager` cycle in an `isolated deinit`, so every path that drops the session frees it. Test: `CodeAudit31CoreConcurrencyTests.discardedSessionReleasesItsRoot` (CoreRPG). The PDF find now clears `isSearching` in a `defer`, also when its `PDFView` is gone. No test for that part (view code; checked by the build). The find is still not cancelled in `dismantle`, because the rebuilt view can share the same `PDFDocument`. |
| 4.1 | DECISION | The rename reaches public API that every module and the widget extension call (`FileManager.groupURL`, the `fileURL:`/`toURL:` labels of `FileManager+Coordination`, `ContentWidgetSnapshot.rootURL`). Question: rename the existing names now, or apply `Id`/`Url` only to new code? |
| 4.2 | FIXED | Removed the unused CryptoKit imports (nine Foundry files), the unused Synchronization imports (three files; `FoundryJSONValue` keeps it for `Mutex`) and PdfRootModel's UIKit/AppKit import. No test (imports only); checked by building all four platforms. |
| 5.1 | FIXED | The decoder collects asset paths from the whole document tree (top-level documents and every embedded one). Test: `CodeAudit31FoundryTests.levelDBEmbeddedDocumentAssetsAreCollected` (CoreRPG). |
| 5.2 | FIXED | `FoundryDocumentType.inferred(from:fallback:)` uses a known declared collection type before the raw `type`. `documentName`, `documentType` and `_stats.documentName` still come first. Test: `CodeAudit31FoundryTests.bridgeFolderStaysFolder` (CoreRPG); the CoreRPG and RolePlayGameKit targets pass. |
| 5.3 | FIXED | External-import preflight and commit, and the manual-review branch of the backup import, merge with `mergeSync(…, noGame: true)` against the library. Test: `CodeAudit31ImportTests.manualReviewDuringGameUsesLibrary` (AdventureRPG). |
| 5.4 | FIXED | `ReferenceScanner.namePattern` excludes an unescaped `[`, like `markdownLinkPattern`. Test: `CodeAudit31LinkTests.strayBracketStaysOutsideLabel` (CoreRPG). |
| 5.5 | FIXED | A live log that the MANIFEST names but the pack lacks is read as empty; missing tables still fail. No diagnostic is added: `liveLevelDBRecords` has no diagnostics channel. Test: `CodeAudit31FoundryLevelDBTests.missingLiveLogReadsTables` (CoreRPG). |
| 5.6 | FIXED | `FoundryZIPArchive` still validates `__MACOSX` entries and hidden files, but leaves them out of its listing, as the directory reader does. Test: `CodeAudit31FoundryArchiveTests.finderAppleDoubleEntriesAreIgnored` (CoreRPG). |
| 5.7 | FIXED | The system reader skips a missing pack with a `missing-pack` warning instead of failing the rule package. Not done: reading NeDB `.db` packs in the system reader, since its compendium decoder takes LevelDB records; such a pack is now skipped with the warning. Test: `CodeAudit31FoundryArchiveTests.systemWithMissingPackKeepsRulePackage` (CoreRPG). |
| 5.8 | FIXED | Only the main app's position holds the history cleanup back (`PersistentHistoryTimestamps.cleanupActors`); the extension and widget fall back to the 7-day floor. Test: `CodeAudit31PersistenceTests.extensionPositionDoesNotPinCleanup` (CoreRPG). The test uses the new `safeCleanupTimestamp(positions:now:)`; with all actors counted, as before, the result was 30 days old. |
| 5.9 | FIXED | The macOS Delete key and the Edit menu's Delete share `ModuleMenuPolicy.deleteOffsets`, so selection mode deletes the checked rows. Test: `CodeAudit31ListTests.deleteOffsetsInSelectionMode` (CoreRPG) covers the helper; the key handler is view code, checked by the macOS build. |
| 5.10 | FIXED | `convertToGroup` returns early for an entry that has a `groupItemId`, and the context menu hides Convert for `.group` rows. Test: `CodeAudit31CharacterBugTests.convertingGroupEntryKeepsGroup` (CharacterRPG). |
| 5.11 | FIXED | Typed text is committed on focus loss and on Return via `EditIdentifierModel.commit(text:range:wholeNumbers:)` (Double and Int editors). Test: `CodeAudit31EditorTests.commitTakesTypedValue` (CoreRPG). |
| 5.12 | FIXED | `TextEditModel.markSaved()` after the drop's own update, so the following `sync` takes the stored entry with the links. Test: `CodeAudit31EditorTests.droppedLinkReplacesSavedTyping` (CoreRPG); it uses the new API, so before the fix it does not compile. |
| 5.13 | FIXED | `setScrollEntryId` writes the sheet's own `editorModel` (the module editor's root shares the module's model). Test: `CodeAudit31EditorTests.viewerScrollsItself` (CoreRPG), failed before. |
| 5.14 | DECISION | Product choice: begin a statistics session when collection is turned on during a game, or disable the toggle while a game runs. |
| 5.15 | FIXED | New `MapTableProjection.make(mapModel:mapImage:degrees:)`, used by `syncPins`/`syncRooms`, pin drag, pin drop, the map-photo anchor and the weather footprint; none requires a photo now. Test: `CodeAudit31GameBugTests.photoLessMapPinCanBeDragged` (GameRPG), failed before. |
| 5.16 | FIXED | One `CharacterRejectionPolicy` per Character id; companions are gated in `sendCompanionReferences`. Test: `CodeAudit31GameBugTests.alternatingRejectionsReachTheCap` (GameRPG); the audit 21 tests now pass the Character id. |
| 5.17 | FIXED | `GameRootSetupView` uses the game view's guard (`newState == .started && !root.isStopping`). No unit test: a view `onChange` only; checked by the build and by matching `GameRootView`. |
| 5.18 | FIXED | `SharePlayJournalPublicationQueue.adopt(_:for:remove:)` makes a kept late attachment the slot's current one and removes the one it replaced; the next publication removes the late one. Test: `CodeAudit31GameBugTests.adoptedLateAttachmentIsRetired` (GameRPG). |
| 5.19 | FIXED | `topMenuTrailingReservation` uses `sideBarWidth` when only the module list is open and no panel reported a width. Test: `CodeAudit31GameBugTests.topMenuClearsUnmeasuredModuleList` (GameRPG), failed before. |
| 5.20 | FIXED | New `MapEditorActionRouter.shareStructureEdit(of:root:session:)` marks the map in `mapsWithUnsharedStructure` and broadcasts (sent now unless sharing is paused); used by the 2D hex toggle and the hex-scale commit. Test: `CodeAudit31MapBugTests.hexToggleMarksStructureUnshared` (MapRPG), failed before. |
| 5.21 | FIXED | The session init, `changeImage`, `prepareWorkingCopy`, `restore` and the pin-photo refresh seed pins through `MapPinPlacement.displayPins`; new `MapPinPlacement.storedPins` keeps an unmoved unplaced pin at `.zero` on commit. Tests: `CodeAudit31MapBugTests.newCanvasPlacesUnplacedPin` (failed before) and `commitKeepsUnplacedPinUnplaced` (MapRPG). |
| 5.22 | FIXED | Cancel writes back the editor-owned fields of `mapAtOpen` (the same fields `commitChanges` writes, via `applyEditorFields`) instead of undoing by stack depth; `undoDepthAtOpen` is gone. Test: `CodeAudit31MapBugTests.cancelKeepsUnrelatedEdit` (MapRPG), failed before. |
| 5.23 | FIXED | `MapEditController.flush(_:into:)` writes only the active room's outline and visibility; the external merge now also merges the active room, so its name and text come from the store. Used by `synchronizeWorkingCopy` and `changeMap`. Test: `CodeAudit31MapBugTests.externalTextOfActiveRoomSurvivesCommit` (MapRPG), failed before. |
| 5.24 | DECISION | Two earlier user decisions conflict: map content stays in game memory during a game (CODE_AUDIT_Edit_Save §5.13), and intents write to the library during a game. Write the room to the library on the intent path, or refuse map entry intents during a game with `ItemInGameError`? |
| 5.25 | FIXED | `DataController` derives the display config id (when no row exists) and the border id from the map id with `DeterministicUUID`. Test: `CodeAudit31MapBugTests.repeatedReadsGiveSameDisplayConfig` (MapRPG), failed before; `PersistentTestStore` in `DataControllerTests.swift` is internal now. |
| 5.26 | FIXED | `routeToModuleWhenReady` parks the route in `pendingExternalRoute` while `DataMutationCoordinator.shared.isActive`; `replayPendingExternalRouteWhenIdle()` routes it after `waitUntilIdle()`. The on-ready replay waits the same way. Test: `CodeAudit31RoutingTests.externalRouteWaitsForImport` (RolePlayGameKit), failed before. |
| 5.27 | FIXED | In the split layout `.settings` sends `RootRoute.settings`, and generator routes send nothing (no receiver there). Test: `CodeAudit31RoutingTests.settingsRouteInSplitLayout` (RolePlayGameKit), failed before. |
| 5.28 | FIXED | `ExtendedTabBar` follows `appModel.selectedExtendedModule` into the published `tabSelectedModule` (`onChange`, initial). No unit test: a focused scene value; checked by the platform builds. |
| 5.29 | FIXED | `SheetModel.aiDraftSlots` holds the extraction's drafts by position; `mergeAIGenerated` keeps shown instances and skips retired positions; Take Over and delete call `retireAIDraft`. The extraction calls `beginAIDrafts` and merges. Test: `CodeAudit31EditorTests.deletedDraftStaysDeleted` (CoreRPG); it uses the new API, so before the fix it does not compile. |
| 5.30 | DECISION | The fix needs a new persisted LWW marker for the dice option fields: a Core Data attribute, a CloudKit schema deploy and a network/Codable change. Add the marker (and deploy the schema), or accept option edits following the `dice_` marker? |
| 5.31 | FIXED | A percent set's result coup/fumble compares the rolled percentage (`percentRoll(of:)`, 00 = 100, without the modifier); the editor's result range is 1…100 for percent sets (`DiceModel.specialValueRange`). Test: `CodeAudit31DiceBugTests.percentCoupAndFumbleUseThePercentage` (DiceRPG), failed before. |
| 5.32 | FIXED | New `DiceModel.compareRange` (1…100 for percent sets, else up to the highest sum, at least 100) and `DiceModel.modifierRange` (±100) in `DiceOptionEditor`. Test: `CodeAudit31DiceBugTests.editorRangesFitTheSet` (DiceRPG); it uses the new API. |
| 5.33 | FIXED | `ChangeCharacterValueIntent` calls `try await root.itemController.saveForIntent()` after the update, like every other writing intent. No unit test: `perform()` needs the App Intents runtime; checked by the build and by matching the other intents. |
| 5.34 | FIXED | `generateQuickCharacter` (CharacterRPG) and `generateQuickMap` (MapRPG) use `replaceImportedModel(model:isInsert:forceSave: true)`. Test: `CodeAudit31GenerateTests.generatedCharacterReachesLibrary` (CharacterRPG), failed before. |
| 5.35 | FIXED | `DiceDropSelectionEditor` holds its own `@State` selection; `selectionDice` is gone from the Adventure, Character and Table edit models. No unit test: needs two mounted editors; checked by the builds. |
| 5.36 | FIXED | Remote `.play` goes through `toggle()` when not playing, which restarts a finished playlist. Test: `CodeAudit31AudioBugTests.remotePlayAfterEndRestarts` (AudioRPG), failed before. |
| 5.37 | FIXED | The single extraction uses `PdfBookmarkMerge.newEntries` (trimmed, capped, no blank or existing bookmark), like the batch. Test: `CodeAudit31PdfBugTests.repeatedExtractionAddsSectionsOnce` (PdfRPG), failed before. |
| 5.38 | FIXED | `PhotoGamePresentationModel.presentationCount` (exposed as `photoPresentationCount`) changes on every show-photo event; the visionOS table host follows it and bumps `ImagePresentationModel.loadGeneration`; the view's load is keyed on id plus generation, and a load removes the old component first. Test: `CodeAudit31PhotoBugTests.samePhotoPresentedAgainIsObservable` (PhotoRPG). The window reopen and the reload are visionOS-only: checked by the visionOS build. |
| 5.39 | FIXED | The game-mode reveal in `SpaceQuickLook` and the window→immersive handoff use the idempotent `showSpaceViewer`; the handoff is skipped when the space already shows the item. No unit test: visionOS view code (`showSpaceViewer` itself is unchanged); checked by the visionOS build. |
| 5.40 | FIXED | New `subscribeToManipulation(of:in:)` split out of `configureInteraction`; `adopt(_:into:)` calls it too. No unit test: RealityKit on visionOS; checked by the visionOS build. |
| 5.41 | FIXED | `reset()` clears both flip flags, `currentFeedback` and the message list (new `TimedMessageList.removeAll()`). No unit test: device-only capture code; checked by the build. |
| 5.42 | FIXED | When the weather values differ, `replace(with:)` adopts the incoming stamp if it differs and mints one only for a local edit (same stamp). A rename keeps the stamp as before. Test: `CodeAudit31WeatherBugTests.syncedChangeAdoptsStamp` (WeatherRPG), failed before; all 63 WeatherRPG tests pass. |
| 5.43 | FIXED | `EditIdentifierModel` remembers the stored value (last reset or save); the new `saveUserChange()` skips a value equal to it. `WeatherSlider` saves non-drag changes through it, so the editors' own resets are no longer saved. Test: `CodeAudit31EditorTests.resetIsNotAUserChange` (CoreRPG); it uses the new API. |
| 5.44 | FIXED | (1) `toggleParentFolder` sets `wasExplicitlyClosed`. (2) The scoped inspector keeps a collection's entry order (folders still sort by name). (3) The context-menu delete no longer clears editor/undo state; `confirmRemoval` clears it for the confirmed items before its undo step. (4) The group editor treats a whitespace-only name/description as empty. (5) Toggle Folder, → and `canOpenFolder`/`openFolder` look the row up by row id first (nested rows), and the toolbar button is disabled without a toggleable row. (6) Focus returning to the list keeps a multi-selection that holds the row. (7) Row frames are reported when selection mode turns on (the mode is part of the observed geometry value). (8) Copy, move into a group and move out of a group ignore a missing entry. (9) macOS Open Details pushes a folder's detail. Tests: `CodeAudit31FolderListTests.parentToggleMarksExplicitClose`, `.nestedFolderRowIsFoundByRowId` (CoreRPG); `GroupEditorSaveTests.whitespaceNameSavesNothing`, `.copyingMissingEntryAddsNothing` (TableRPG); `CodeAudit31PhotoFolderTests.albumMembersKeepEntryOrder` (PhotoRPG); `CodeAudit31FolderTests.contextDeleteKeepsEditorUntilConfirmed` (CharacterRPG). All fail before the fix. (6), (7), (9) and the toolbar disable are view wiring, checked by the builds. |
| 5.45 | FIXED | (1) The item header editor asks before a backdrop tap or Escape discards changes, like the entry editor (audit 30 user decision); new key "Discard your changes to this item?" (de added). (2) Tag duplicate check ignores case (`AddTagsEditor.addingTag`). (3) The header editor opens once per selected item on its first file, not on every url nil→set. (4) Shift+E / Shift+R only on the menu buttons, not every row's icon button. (5) The title's context menu no longer offers Duplicate, and `parentGroup(for:)` is nil without an entry id (no Move out). (6) Apply, Quick Link and Remove Line Breaks call the new `TextEditModel.flushPendingText()` first. (7) Convert to Group ignores a second tap while converting. (8) The entry editor is keyed by item and entry. (9) `SingleReviewKind` uses synthesized `Equatable`. Tests (CoreRPG `CodeAudit31EditorTests`): `flushTakesTypedText`, `tagDuplicateIgnoresCase`, `reviewKindTagsEqual`, `headerEditorChanges`. The first, second and fourth use new API. The stash run for the third failed to link, so its fail-before rests on the code (the old `==` had no `.tags` case). (1), (3), (4), (5), (7), (8) are view wiring, checked by the builds. |
| 5.46 | FIXED / DECISION | (1) A failed delete restores the game copy and its `gameItems` place. (2) Reconciliation inserts kept local ids by name instead of appending them. (3) An empty history pass stores the store's current history token taken before the fetch, so the cleanup cannot expire the stored token. (4) `fileDownloaded(for:)` resolves `.newCloud` through `cloudDocumentController.fullUrl` like `deviceUrl(for:)`; that wrong path also caused the missing thumbnail. (5) `FileDropDelegate` skips dropped files of other types and returns whether any item could be loaded. (6) `FolderEntryMerge.merged` keeps the member entry `deduplicated` keeps (smallest id). (7) The sheet add button refreshes the tip counts only where edits persist. (8) Accepting an AI entry donates `AskAITip.generatedContentAccepted`. (9) The party level look-ahead stops at a preposition or the end of a phrase. Tests: `FailedDeleteQueuedDeletionTests.failedDeleteRestoresGameCopy`, `CodeAudit31FileTests.mergeAndDedupeAgree`, `.dropFiltersByType`, `.emptyDropIsRejected`, the new cases in `LevelSearchQueryTests` (CoreRPG); `ItemReconciliationRaceTests.itemAddedDuringReconciliationIsSorted` (PhotoRPG). All but `dropFiltersByType` (new API) fail before the fix. (3), (4), (7), (8) have no unit test (Core Data history, iCloud resource values, TipKit), checked by the builds. **DECISION:** (10) `moduleFolderRepairSteps` leaves out Generator, so Validate & Repair and the launch cleanup never repair Generator folders. Whether that is intended is unknown. |
| 5.47 | FIXED / DECISION / UNTESTED | (2) Highlight locations get an id per occurrence (`markdown#index`). (3) Quick Link skips only names that are a roll range alone (`QuickLinkScanner.isRollRangeOnly`), so "2 Wolves" links. (4) Intent markdown percent-encodes `(`/`)` in link URLs. (5) The entity decoder keeps only the `&` literal on a failed entity. (6) `componentSort` orders numbers first (numeric), then text: a strict order. (7) `inertText` (names, ids, paths, labels; never an HTML field) decodes entities without stripping tags, so "Potion <Greater>" stays whole. Tests: `CodeAudit31LinkImportTests` (CoreRPG: `quickLinkKeepsNumberedNames`, `entityAfterBareAmpersand`, `mixedKeysSortStrictly`, `intentLinkWithParentheses`; all four fail before the fix); `CodeAudit31FoundryNameTests.nameKeepsAngleBrackets` (RolePlayGameKit; new static helper `FoundryMappingState.inertScalarText`). (2) is view identity, no test. **DECISION** (1): the rollback restores `previousModel` without checking for a newer write. A real guard needs the imported item's state after the import repair, because the repair changes imported items too. Options: (a) snapshot the imported items after each module's repair and skip a rollback when the library differs (recommended); (b) leave it (the commit already stops on a write it detects before each replace). **UNTESTED** (8): every kind `predictedDestination` names has a projection; which documents end up unprojected (and so get dangling links/pins) could not be shown without the audit's example. |
| 5.48 | FIXED / UNTESTED | (1) A roll from a Character several combatants share goes to the selected roll target (master) or the sender's own combatant (player). (2) A successful flush clears the error message a failed flush set. (3) The All Games pull-to-refresh loads an empty list (`repair(includingAllSessions:)`). (4) The export names the date range. (5) A refused pin photo leaves the requested set, so the next map presentation asks again. (7) The SharePlay title falls back to the localized "Adventure" for an empty name (`activityTitle(for:)`). (8) The debug attachment list starts over with every journal snapshot. (9) The external display hides the GM's Close / Show on Map buttons. (10) A changed stored player character wins over the old picker selection. (11) `GameTableModel.photoDiffers` ignores degrees for a photo-less map, so the audit 30 §7.9 no-reload path works. (12) `handleMapChange` resets the reshare baseline on a map change (both platforms). (13) No toss sound for an unrolled (laid-out) die. Tests: `BattleRoundDiceAttributionTests.sharedCharacterRollGoesToSelectedTarget`, `CodeAudit31GameLowTests.refusedPinPhotoCanBeAskedAgain` (both fail before the fix), `.sharePlayTitleFallsBack`, `.photoLessMapIsUnchanged`, `.exportNamesDateRange` (new API) (GameRPG). (2), (3), (8), (9), (10), (12), (13) have no unit test (Core Data failure injection, views, TabletopKit); checked by the builds. **UNTESTED** (6): live dialed connections counted as inbound once their advertisement disappears (Unverified). `browserConnections` is pruned to advertised endpoints by design, and telling a live dialed connection apart needs Network framework state. Not changed. |
| 5.49 | FIXED / UNTESTED | (1) The tile editor auto-commits and commits on disappear like the room editor. (2) An editor drop of characters and photos records one undo step (`records:` flag on `addMonsters`/`addPhotoPins`), and a 3D table drop saves once (`appendPhotoPins`). (3) Pins dropped together are laid side by side around the drop point (`MapPinPlacement.spread`). (4) A hex scale set while the grid is off is stored, like the 3D table. (5) The game toolbar's reshare clears the unshared-structure mark. (6) A cancelled needle drag clears the loupe state. (8) `resetBattleRound` scrubs the library maps before it clears the clone sources. Tests: `CodeAudit31MapLowTests.droppedPinsSpread`, `.tableDropIsOneSave` (renamed: both pins, side by side), `SessionPinsNotInLibraryTests.resettingTheBattleScrubsWithTheCloneSources` (MapRPG). The last two fail before the fix. The game-mode fixture records no undo steps, so the single save rests on the code. (1), (4), (5), (6) are view wiring, checked by the builds. **UNTESTED** (7): a scale change without a slider release (keyboard or VoiceOver adjustment) records no undo step. The release callback is SwiftUI `Slider` behaviour; this needs a device check with VoiceOver before changing how the sliders record. |
| 5.50 | FIXED | (1) The Generation Type picker saves through `editController.save` on a copy. (2) A cancelled table, PDF summary or PDF extraction run sets no error. (3) The photo parser reads Portuguese, Dutch, Polish and Japanese labels, the full-width colon and the `、`/`，` separators. (4) The character sheet puts the portrait first, like the map. (5) Run Generator sends the folder members' names (`memberNames:`), not a "Photo" line each. (6) The map, adventure, character and table analyzers build their session inside `AnalyzerRunner.run(retriesGuardrailOnce: true)`, like the PDF analyzer. (7) The Ask AI task key includes the model's availability (`SystemLanguageModel` is `Observable`), so it re-asks when the model becomes available. Tests (GeneratorRPG): `CodeAudit31GeneratorLowTests` (`cancelledExtractionIsNoError`, `japaneseAnswerIsParsed`, `portugueseAndDutchAreParsed`, `portraitComesFirst`), all fail before the fix. `GeneratorIntentPromptTests.membersAreNamed` uses the new signature, so it can't run against the old code. (1), (6) and (7) have no unit test: (1) and (7) are view wiring and (6) needs the on-device model. They are checked by the builds. |
| 5.51 | FIXED / DECISION | (1) A player hidden without a sender id stays hidden: the mark moves to the replacing dice. (2) The inline dice menu says "Roll & Share" in a game and "Roll" outside it; this is view-only and checked by the build. (3) `boundedDiceEvery` caps at `Int16.max`, which the store keeps, and the editor save goes through it. (4) `validateParentId` repairs a group item that lost its owner into `groupId`, and no longer touches a visible link target (the old test `validateParentIdHidesAndRepairsGroupWithNoRelationships` locked in the hiding; it is now `validateParentIdLeavesVisibleLinkTargetAlone`). (6) Export validates an entry's dice link. (7) `GameController.addItem(sheet:characterId:)` returns the new value's id and creates nothing for a missing Character. Tests: `CodeAudit31DiceLowTests.hiddenPlayerStaysHidden`, `.addDiceEveryFitsTheStore` (DiceRPG); `CodeAudit31CharacterLowTests.addItemReturnsValueId`, `.exportSkipsDanglingEntryDice`, `LinkControllerTests.validateParentIdLeavesVisibleLinkTargetAlone`, `.validateParentIdRepairsDetachedGroupIntoGroupId` (CharacterRPG). All fail before the fix. **DECISION** (5): an entry's `displayState` is never persisted, because `RPGValueEntry` has no attribute for it. The options are a new optional Core Data attribute (a CloudKit schema deploy) or dropping the field from entries. |
| 5.52 | FIXED | `FindByLevelIntent` and `DiceRollSnippetIntent` call `requireReadyDatabase()` first, like their twins. `CreateRuleIntent` keeps formatting through `intentMarkdown(from:)`, like the Character intent. No new test: the intents resolve `@Dependency` roots and wait on `DatabaseReadiness`, and no module test target runs intents. These are one-line copies of twins whose helpers are tested (`intentMarkdown` in CoreRPG). Checked by the builds. |
| 5.53 | FIXED | (1) When an entry's text changes, the Audio, Map and Table sheet updates rebuild the entry's linked sheets through the new `SheetModel.adoptLinkedSheets(of:)` (CoreRPG). The helper replaces them only when the set of links changed. (2) A text-only adventure share adds no empty "Photos" entry. (3) The PDF viewer starts a new document with an empty search (`PdfSearchModel.switchDocument(to:)`). Tests: `CodeAudit31TableSheetTests.addedLinkShowsItsSheet`, `CodeAudit31LinkedSheetTests.adoptsOnlyChangedLinks` (TableRPG); `DataControllerTests.textOnlyShareHasNoPhotosEntry` (AdventureRPG); `CodeAudit31PdfSearchTests.switchingDocumentClearsSearch` (PdfRPG). The Table and Adventure tests fail before the fix; the other two use new API. Audio and Map share the Table wiring, checked by the builds. |
| 5.54 | FIXED / DECISION / UNTESTED | (1) `TutorialPageView` loads its image with `bundle: .module`, which fixes all three help pages; the images are in SpaceRPG's asset catalog. (3) The accessibility rotate turns the object by the delta on visionOS too, so it no longer sets an absolute rotation from the made-up 90° yaw. No unit test: (1) is a view, and a bundle lookup test would pass before the fix as well; (3) needs a RealityKit entity in a scene. Both are checked by the builds. **UNTESTED** (3) also needs a check on the visionOS simulator: open a 3D object, turn it with a pinch, then use the VoiceOver rotate action. It should turn from where it is. **DECISION** (2): Open Capture Files points at an unreachable Caches folder. The options are to move the captures to Documents, to drop the button, or to delete an unattached scan. **DECISION** (4): `SpaceModel.degrees` is stored and synced but never set or applied. The options are to apply it in the viewer or to drop the field. |
| 5.55 | FIXED / NO CHANGE / DECISION | (1) `discardOutcomeSession` clears `editedOutcome`, so a selection change no longer shows the old edited text. (3) Snow that drifts out at the top wraps back. (4) The interpolated color is rebuilt in sRGB, the space its components are read in. (6) A full table delivery persists through `persistFromGame(authoritative: false)`, a copy that keeps the library folder. (7) Table, Pdf, Dice and Map `setUp` drop the old sync task and controller before they make a new one, like Weather. Tests: `CodeAudit31WeatherLowTests.upwardSnowWraps`, `.interpolationKeepsTheColorSpace` (WeatherRPG), both fail before the fix. (1), (6) and (7) have no new test because the session limit was near. They follow existing tested twins (`persistCurrentTable`, Weather `setUp`) and are checked by the builds still to run. **NO CHANGE** (2): the only dice-table roll already uses the entries' span (`span.lowerBound + roll(span.count) - 1`), and a linked Dice rolls its own formula by design. The file is unchanged since the audit commit. **DECISION** (5): with Max Bolts 0, the 2D view still strikes and the 3D table shows none. Which meaning should 0 have? |
| 6.1 | FIXED | Value field names, group names and link-entry names go through `inertText`, array and object values through `presentedFoundryValue`, and the chat speaker alias through `inertText`. Test: `CodeAudit31FoundryInertValueTests.valuesAreInert` (RolePlayGameKit), fails before the fix. The chat name uses the same helper and has no separate test. |
| 6.2 | FIXED | The sanitizer keeps only the resources a kept document still references, so an image used only by an excluded chat message or user leaves (`retainedResources`). `createPackagedAssets` reads the privacy-filtered package. Test: `CodeAudit31FoundryResourceTests.chatOnlyResourceIsRemoved` (CoreRPG), fails before the fix. |
| 6.3 | FIXED | "Refine and expand" now sends a fixed request sentence followed by the entry's name and text in the fenced material block (`GeneratorController.refineMessage`). The text is bounded so the end marker survives the request limit. Test: `CodeAudit31RefineRequestTests.entryTextIsFenced` (GeneratorRPG). It uses the new function, so it can't run against the old code. |
| 7.1 | FIXED | `FoundryMappingState.init` no longer sanitizes. `build()` first computes `privacyFilteredPackage` through the `@concurrent` static `sanitized(...)`, like `FoundryTextPrepass`. No test, because this is threading only. The full RolePlayGameKitTests target passes (80 tests). |
| 7.2 | FIXED | `MapModel.focused(_:)`, `resetEntries()` and `toggle(_:)` change a local copy and write the CRDT array once. The new static `MapModel.toggle(_:in:)` lets `setRoomsShown` apply a batch with one write. Test: `CodeAudit31MapPerformanceTests.focusOnLargeMapIsFast` (MapRPG). On a 20,000-cell map it took 362 s before the fix and under 0.2 s after. The MapRPG target passes (460 tests). |
| 7.3 | FIXED | The Rule metadata fields edit a `RuleMetadataDraftModel`. It is committed once on submit, on focus loss, on a Rule switch and on disappear, and it ignores a sync while text is typed. Tests: `CodeAudit31RuleMetadataTests.typingIsOneSave` and `.syncDoesNotOverwriteTyping` (RuleRPG). They use the new model, so they can't run against the old code. The focus and disappear wiring is checked by the builds. |
| 7.4 | FIXED (part) / DECISION | **Pin history:** FIXED. `MapEditController.restore` no longer copies the map that `undo()`/`redo()` already copied in the new snapshot's init. **Thumbnail row:** FIXED. Equality compares the photo id, not the whole map. Both are covered by the MapRPG target; there is no timing test because these are small Lows. **Per-action game dice:** NO CHANGE. `ItemGameModel.reset` clears game memory at game end, so the copies are bounded by one game, and removing them earlier would break a Character's `gameDiceId` or a result view that still points at the copy. **Archive preflight:** DECISION. Each import preflight decodes every stored archive (`sourceRegistryEntries`); fixing it needs a small per-archive summary file or a scan only when the registry misses. **`unequalSet(…apply:)`:** DECISION. It has run `apply` in both branches since CoreRPG went live, and the Pdf data controllers rely on it as a heal; removing it maps only on an update-id change. |
| 8.1 | UNTESTED | The structure of the VoiceOver tree can only be checked with Accessibility Inspector on a device or in the simulator. Changing the row container without that check risks breaking selection, so nothing was changed. See "Not testable" in the final report. |
| 8.2 | FIXED | The scrubber's setter seeks when no drag is in progress, so VoiceOver adjust and the keyboard arrows seek too. There is no unit test because this is slider accessibility; the change is checked by the builds. |
| 8.3 | FIXED | Inspector parent-folder toggle, link filter field, storage editor (the alert no longer animates), Character photo change, map editor canvas: through `.reduced(if:)`. `MapEditorSession.reduceMotion` and `motion(_:)` serve the session and edit-controller sites; `GeneratorSessionModel.reduceMotion` serves the generator's preview and merge animations. Both are set from the views. The SharePlay ring repeats only while SharePlay can start. There is no unit test because these are animations; the builds check them. |
| 8.4 | FIXED (part) | Search tokens show the whole tag. The d6 label says "D6 die" like the other dice (catalog keys renamed in place). Remove buttons have a hint and the x icon is hidden from VoiceOver. The export sheet uses `.medium`. Dice result spacing and row heights scale with Dynamic Type (`height(for:scale:)`). The fan toggle uses `@ScaledMetric`. `FlowLayout` narrows a chip wider than the container. Test: `CodeAudit31FlowLayoutTests.longChipFitsContainer` (CoreRPG), fails before the fix. The table popovers are left as they are: they shrink with the table on purpose and the finding is Unverified. |
| 8.5 | FIXED | "Play/Roll <name>" are whole localized phrases. Both import errors use `String(localized:bundle:)`. The `ItemRowsView` key typo and the German typos are fixed in place. "caputure" is fixed. `MapPinView` uses the module bundle. The pin scale value is a localized phrase. The heat map rows follow the calendar's first weekday (`GameStatisticsFormat.weekdayOrder`). Test: `CodeAudit31HeatMapWeekdayTests.weekdaysFollowFirstWeekday` (GameRPG); it uses the new function, so it can't run against the old code. New catalog keys were inserted in place with German. |
| 8.6 | NO CHANGE | Same stance as audit 30 §8.6. The listed values are layout values of bars, panels and announcements (toolbar insets, split-view gutters, database-progress spacing) that were tuned per screen. Changing them blind would shift layouts without a screen-by-screen check. Change on request. |
| 8.7 | FIXED (part) / DECISION | The tvOS group editor no longer draws its placeholder twice. The database-switch alert has a cancel role and a destructive quit. `controlsRow` is now `AudioPlayerControlsRowView`. `CarouselPhotoView` owns its selection in `@State`. A pending PDF summary shows a clock. The extraction preview keys by position. The activity chart opens on the latest 90 days. The category bars key by id and are labelled with the title. **`.tint(.blue)`** in `AppGameTypeDestinationView` is a DECISION: removing it changes the app-wide accent to the theme's or the asset catalog's, which is a visible design change. There are no unit tests because these are views; the builds check them. |
| 9.1 | OPEN | |
| 9.2 | OPEN | |

---

## 1. Executive summary

1. **[High] LevelDB worlds and modules lose every asset of an embedded document (journal page images, playlist audio, token art)** — §5.1 — `Modules/CoreRPG/Foundry/FoundryVTTDecoder.swift:70`
2. **[High] Foundry folders become empty Actor/Item documents; the folder tree is lost** — §5.2 — `Modules/CoreRPG/Foundry/FoundryDocumentType+Inference.swift:35-47`
3. **[Medium] Dice option edits (sum up, modifier, compare value, coup/fumble, rerolls) lose every sync merge** — §5.30 — `Modules/DiceRPG/Model/DiceModel+Merge.swift:10-33`
4. **[Medium] A stray `[` before a link makes the editor grow the text on every settle** — §5.4 — `Modules/CoreRPG/Links/ReferenceScanner.swift:29`
5. **[Medium] Imports during a game merge against the game copy and write session state into the library** — §5.3 — `Modules/CoreRPG/Import/ExternalImportReviewSession.swift:140,162-165`, `Modules/CoreRPG/Controllable/ImportControllable+Apply.swift:91`
6. **[Medium] An adopted late Journal attachment stays in the SharePlay Journal for the rest of the session** — §5.18 — `Modules/GameRPG/SharePlay/RPGSharePlayController+JournalPublication.swift:84-89`
7. **[Medium] The map editor's Cancel undoes edits made in another window** — §5.22 — `Modules/MapRPG/Map/MapEditController.swift:71-79`
8. **[Medium] `ChangeCharacterValueIntent` never flushes its save** — §5.33 — `Modules/CharacterRPG/Intent/ChangeCharacterValueIntent.swift:93-155`
9. **[Medium] A room added by an intent during a game is gone when the game ends** — §5.24 — `Modules/MapRPG/Intent/MapManagementIntents.swift:88-108`
10. **[Medium] Percent-dice coup/fumble compares the d10 face sum, not the percentage** — §5.31 — `Modules/DiceRPG/Controller/GameController+DiceResult.swift:148-163`

Counts: Critical 0 · High 2 · Medium 52 · Low 25 groups (79 numbered findings).

---

## 2. Quick wins (≤30 min each)

- **§5.2** Let a known declared collection type win over the raw `type` in `FoundryDocumentType.inferred(from:fallback:)`.
- **§5.3** Use `mergeSync(with:forceMerge:true, noGame: true)` in the external import and in the `.manual` branch.
- **§5.4** Exclude an unescaped `[` from `ReferenceScanner.namePattern`.
- **§5.33** Call `saveForIntent()` in `ChangeCharacterValueIntent`.
- **§5.34** Insert generated Characters with `replaceImportedModel(forceSave: true)` (Character and Map).
- **§5.37** Build single-PDF section bookmarks with `PdfBookmarkMerge.newEntries`.
- **§3.6, §5.48** Clear `isExtracting`, `errorMessage`, `requestedPinPhotoIds` where the finding says.
- **§5.52** Add `requireReadyDatabase()` to `FindByLevelIntent` and `DiceRollSnippetIntent`.
- **§9.1** Delete the dead code listed there.

---

## 3. Concurrency

### 3.1 A stale fog/photo render for the previous map wins over a map change on the 3D table
- **Location:** `Modules/GameRPG/Table3D/GameTableModel+MapSync.swift:50-55, 126-147, 173-195, 211-220`
- **What:** `replaceMapChangeTask` cancels `mapChangeTask` but not `fogOfWarTask`. `updateFogOfWar` reads `currentMapId` once and `loadMapPhoto` commits after its awaits checking only `Task.isCancelled`. A slow photo fetch for map A that finishes after the switch to map B takes the newer render generation, so B's render is dropped and A's photo and fog are shown under B's pins.
- **Action:** Cancel `fogOfWarTask` on a map change and check `currentMapId == mapModel.id` after every await before rendering or committing.
- **Severity:** Medium · **Confidence:** Likely · **Test:** gated photo fetch for A, switch to B, release A last, expect `currentPhotoId == B.photoId`.

### 3.2 A deferred SharePlay retry of a state update is not rechecked, so an older pin/space/round state overwrites a newer one
- **Location:** `Modules/GameRPG/SharePlay/RPGSharePlayController+ChunkedTransport.swift:125-152`; `Modules/GameRPG/SharePlay/RPGSharePlayController+SendQueue.swift:82-99`
- **What:** The only `isSuperseded` check runs when the retry is scheduled. A newer `update/mapPin` sent during the 1/2/4 s back-off goes out first; the promoted retry then succeeds and every receiver applies the older position last. Same for `.spaceTransform`, `.battleRound`, `.tableWeather`.
- **Action:** Skip and drop a promoted entry when `stateSupersession.isSuperseded(entry.model, participantId:)` is true.
- **Severity:** Medium · **Confidence:** Likely · **Test:** failing-once fake sender: fail counter 10, send 11, promote, expect 10 not sent.

### 3.3 After switching items, the previous item's Ask AI generation writes into the new item's sheet
- **Location:** `Modules/GeneratorRPG/View/SheetAIAssistantContext.swift:63-85`; `Modules/GeneratorRPG/View/SheetAIAssistantOverlayView.swift:69-81, 115-119`; `Modules/GeneratorRPG/Controller/GeneratorController.swift:190-251, 290-371`; `Modules/CoreRPG/Sheet/SheetRootModel.swift:238-265`
- **What:** The editor's `SheetRootModel` is reused across items, the overlay's `onDisappear` (and `tearDown()`) never runs, and item A's tasks still pass their own generation check. A's preview and drafts appear in B, and Take Over inserts them into B.
- **Action:** Tear down the previous controller when the placement swaps controllers, or have each task capture the item id and drop writes when it no longer matches.
- **Severity:** Medium · **Confidence:** Likely · **Test:** drive `request` through `ModelHooks.streamedContent`, `reset(itemId:)`, emit a partial, expect `aiPreviewEntry == nil`.

### 3.4 Space viewers re-broadcast intermediate poses while easing into a remote transform
- **Location:** `Modules/SpaceRPG/Space/SpaceViewer+SharedPlacement.swift:148-160, 184-222`
- **What:** `apply(remote:)` eases over 0.1 s; the 300 ms send loop on every device sees a pose that differs from both the remote and the last sent one and broadcasts it with a newer timestamp. Other participants jitter, and after a release the object jumps back part of the way.
- **Action:** Send only poses from local input (suppress sends for the ease duration after `apply(remote:)`, or compare against the tween target).
- **Severity:** Medium · **Confidence:** Likely · **Test:** none until the decision moves into a model with injected time (visionOS view).

### 3.5 Superseded async results overwrite newer state (grouped)
- **Location:**
  - `Modules/GameRPG/Statistics/Model/GameStatisticsModel.swift:420-435, 352, 510-513` — `deleteAll` does not bump `summaryGeneration`; a running reload republishes deleted numbers (`loadAllSessions` too)
  - `Modules/CoreRPG/LGViews/AffectedLinkActionPanelView.swift:89-106`; `Modules/CoreRPG/Model/RemoveEntryListModel.swift:12-25` — a cancelled removal-panel scan writes its link tree into the shared model; the next deletion can skip its "linked by" warning
  - `Modules/GeneratorRPG/Controller/GeneratorController.swift:170-174, 244-250, 297-299` — `isExtracting` stays true after a superseded extraction when the next request fails (blocks LRU eviction)
  - `Modules/AudioRPG/Controller/GameController+Playback.swift:72-77` — a superseded play is reported as "audio could not be played"
  - `Modules/CoreRPG/Links/LinkRegisterController.swift:31-36, 78-81, 202-205, 338-346` — a failed hydration clears `removedDuringHydration`, and the retry brings removed links back
  - `Modules/CoreRPG/Controllable/GameControllable.swift:71-77` — `hasItem` appends to game memory after an await without a reset-generation check
- **Action:** Stamp each load with a generation or recheck the request after the await, as the finding lines say.
- **Severity:** Low · **Confidence:** Likely / Verified · **Test:** each is unit-testable (hooks named per line).

### 3.6 Objects and work that outlive their owner (grouped)
- **Location:**
  - `Modules/CoreRPG/Simple/SimpleSheetEditingSession.swift:104-105` with `Modules/CoreRPG/Controllable/RootManager.swift:5,80` — the session's root holds a `RootManager` that holds the root: every edited table outcome leaks its controller, models and sheet
  - `Modules/PdfRPG/Pdf/PdfWrapperView.swift:45-55, 183-217` — a find whose `PDFView` is rebuilt leaves the spinner on and is never cancelled
- **Action:** Break the cycle on discard (`tearDown()` sets `rootManager = nil`); cancel the find and clear `isSearching` before the `pdfView` guard.
- **Severity:** Low · **Confidence:** Verified / Likely · **Test:** weak reference to the session's controller is nil after discard; the PDF part has no unit test.

---

## 4. API modernity

### 4.1 `ID`/`URL` casing in our own names
- **Location:** `Modules/CoreRPG/Widget/ContentWidgetSnapshot.swift:90-96` (`rootURL`, `itemURL(for:)`, callers in `Sources/DiceRollerWidget/ContentWidgets.swift:82,84,146`); `Modules/CoreRPG/Cache/ObjectCache.swift:99,103,108`; `Modules/CoreRPG/Files/FileUrlDataController+Manage.swift:47,65,88,107,145,160`; `FileUrlDataController.swift:449,466`; `FileUrlDataController+Create.swift:62,326`; `FileManager+Coordination.swift` (parameters `fileURL`, `dirURL`, …); `Modules/CoreRPG/Persistence/CoreDataPersistenceController.swift:137,142-143`; `CloudKitCoreDataPersistenceController.swift:26,31-32`; `CoreDataController.swift:79` (`operationsByID`)
- **What:** Project names missed by the audit 30 §4.2 rename.
- **Action:** Rename in one targeted pass; keep Core Data attributes, wire keys and system names.
- **Severity:** Low · **Confidence:** Verified · **Test:** none (rename).

### 4.2 Unused imports
- **Location:** `Modules/CoreRPG/Foundry/FoundryRuleModels.swift:3,5`; `FoundryPackageModels.swift:3,5`; `FoundryImportDiagnostics.swift:3,5`; `FoundryJSONValue.swift:3`; `FoundryDocumentType+Inference.swift:3`; `FoundrySystemPackageDecoders.swift:3`; `FoundryVTTDecoder.swift:3`; `FoundryVTTDocumentDecoder.swift:3`; `FoundryVTTImportReader.swift:3` (CryptoKit/Synchronization); `Modules/PdfRPG/Root/PdfRootModel.swift:7-11` (UIKit/AppKit)
- **Action:** Remove them; build all platforms (MemberImportVisibility is on).
- **Severity:** Low · **Confidence:** Verified · **Test:** none.

---

## 5. Bugs / logic errors

### 5.1 Asset paths of LevelDB embedded documents are never collected
- **Location:** `Modules/CoreRPG/Foundry/FoundryVTTDecoder.swift:70`; children built at `Modules/CoreRPG/Foundry/FoundryVTTDocumentDecoder.swift:171-186`; system twin `FoundrySystemPackageReader.swift:186, 283-294`; consumer `Modules/RolePlayGameKit/Import/Foundry/FoundryVTTDomainMapper+Assets.swift:22-28`
- **What:** The collector walks only the top-level documents' `rawData`. In LevelDB packs and worlds (Foundry v11+), embedded documents are separate records (`!journal.pages!…`, `!playlists.sounds!…`, `!scenes.tiles!…`, `!actors.items!…`); their raw data lives in `embeddedDocuments`, which the collector never visits.
- **Why:** A v12 world loses its journal page images, playlist audio, token/tile art and item icons; links to them stay unresolved. NeDB, JSON and bridge sources are not affected.
- **Action:** Collect from the whole document tree (flatten `embeddedDocuments` recursively, as `allDocuments` does).
- **Severity:** High · **Confidence:** Verified · **Test:** LevelDB world ZIP with `!journal!j` and `!journal.pages!j.p` pointing at a packaged `img/a.webp` yields a `.packaged` resource.

### 5.2 Folders in NeDB, JSON and bridge collections become Actor/Item documents
- **Location:** `Modules/CoreRPG/Foundry/FoundryDocumentType+Inference.swift:35-47`; `Modules/CoreRPG/Foundry/FoundryVTTDocumentDecoder.swift:84-104`; `Modules/CoreRPG/Foundry/FoundryVTTBridgeDecoding.swift:62-90`
- **What:** `inferred(from:fallback:)` checks the raw `type` before the declared fallback. A Folder's `type` is the kind of document it holds (`"Actor"`), so every folder in a bridge export or a v9/v10 `folders.db` is decoded as a document. Documents whose system subtype is a Foundry document name (`"note"`, `"card"`, `"token"`, `"message"`, `"level"`) are re-typed the same way.
- **Why:** An empty Character/Rule/Journal item per folder, `collection.folders` empty, the folder hierarchy lost.
- **Action:** When the declared type is known, use it before the raw `type`.
- **Severity:** High · **Confidence:** Verified · **Test:** bridge line `collection:"folders", documentType:"Folder", data:{"type":"Actor"}` yields one folder and no Actor.

### 5.3 Imports during a game merge against the game copy and write it into the library (grouped)
- **Location:** `Modules/CoreRPG/Import/ExternalImportReviewSession.swift:64-72, 140, 162-165`; `Modules/CoreRPG/Controllable/ImportControllable+Apply.swift:91` (compare `:65`); merge helper `Modules/CoreRPG/Controllable/ItemControllable+Sync.swift:17-31`
- **What:** The external (Foundry) import reads `existing` from the library but merges with `merge(with:forceMerge:true)`, which calls `mergeSync(noGame: false)` and so merges the game copy. The manual-review branch of the backup import has the same drift; the CODE_AUDIT_Edit_Save §5.21 fix reached only the `.merge` branch.
- **Why:** Re-importing a world during a game persists revealed rooms and game edits into the library; preflight shows items equal to the library as changed.
- **Action:** Use `mergeSync(with:forceMerge:true, noGame: true)` in preflight, commit and the manual branch.
- **Severity:** Medium · **Confidence:** Likely · **Test:** game-mode root with a differing game copy; commit `.merge`; the library must not hold the game fields.

### 5.4 A stray `[` before a link becomes part of the link label, and the editor grows the text on every settle
- **Location:** `Modules/CoreRPG/Links/ReferenceScanner.swift:29, 38-55, 84-99`; `Modules/CoreRPG/Links/LinkReplaceController.swift:67-82`; `Modules/CoreRPG/EntryEditor/TextEditModel.swift:186-191, 202-224, 246`
- **What:** `namePattern` allows an unescaped `[`; `LinkBuilder.markdownLinkPattern` does not. `see [note [Goblin](RPG://…)` scans as the name `note [Goblin`. The editor writes `[note \[Goblin](…)` back, which differs, so `settleLinks` resets the text and the next pass adds `note [` again.
- **Why:** The text grows on every debounced settle or save; the read view shows "see [note note [Goblin".
- **Action:** `(?:\\.|[^\[\]\\])*`, matching `markdownLinkPattern`.
- **Severity:** Medium · **Confidence:** Likely (regex verified) · **Test:** `links(for:)` names the link `Goblin`; `settleLinks()` leaves the text unchanged.

### 5.5 A missing live write-ahead log fails the whole Foundry import
- **Location:** `Modules/CoreRPG/Foundry/FoundryVTTDecoder+CollectionDecoding.swift:152-173`; `FoundryVTTDecoder.swift:43-63`; `FoundrySystemPackageReader.swift:136-141`
- **What:** Committed or zipped packs often lack `*.log` (common `.gitignore`). The MANIFEST names it, the importer throws `corruptLevelDB`, nothing catches it.
- **Action:** Treat a missing log as empty (with a diagnostic); keep the error for missing tables.
- **Severity:** Medium · **Confidence:** Likely · **Test:** CURRENT + MANIFEST with log 3 + one table, no `000003.log`: expect the records.

### 5.6 ZIPs made with Finder's Compress fail on `__MACOSX/…/._*.ldb` entries
- **Location:** `Modules/CoreRPG/Foundry/FoundryVTTDataSource.swift:72-77` (the directory walker skips hidden files at `:147`); `FoundryVTTDecoder.swift:312-352`; `FoundryVTTDecoder+CollectionDecoding.swift:51-59, 113-127`
- **What:** AppleDouble entries are taken as a LevelDB folder with one table; its footer check throws and aborts the decode. `._*.db` become bogus NeDB collections.
- **Action:** Drop `__MACOSX/` entries and `._*` basenames from the archive path list.
- **Severity:** Medium · **Confidence:** Likely · **Test:** add an AppleDouble entry to a valid fixture; same result expected.

### 5.7 The system reader fails the whole rule package for one missing, empty or NeDB pack
- **Location:** `Modules/CoreRPG/Foundry/FoundrySystemPackageReader.swift:130-159`; world twin `FoundryVTTDecoder.swift:55-62`, `FoundryVTTDecoder+CollectionDecoding.swift:190-256`; fallback `FoundryVTTImportReader.swift:64-72`
- **What:** `missingPack` is not caught per pack. `rulePackage` becomes nil and the mapper falls back to collection ids; a later import that derives the package creates duplicate rules. The world decoder skips such packs and reads `.db` packs.
- **Action:** Catch `missingPack` per pack with a diagnostic; read `.db` packs with the NeDB reader.
- **Severity:** Medium · **Confidence:** Verified / Likely · **Test:** system ZIP that declares two packs and ships one yields one compendium plus a warning.

### 5.8 The share extension's history position pins the persistent-history cleanup forever
- **Location:** `Modules/CoreRPG/Persistence/PersistentHistoryTrackerManager.swift:25, 59-61, 96-99, 139-163, 241-287, 376-381`; `Modules/RolePlayGameKit/Model/ShareExtensionDatabaseService.swift:56-72`
- **What:** `clean()` deletes only before the oldest actor position (or now − 7 days). The extension's position moves only while it runs, so after one share all later history is kept. Its next run fetches and merges every main-app transaction since then into an empty context inside its memory budget.
- **Action:** Leave `.sharingExtension` and `.rpgWidget` out of `PersistentHistoryCleaner.appActors`, or clear their positions.
- **Severity:** Medium · **Confidence:** Likely · **Test:** extension position 30 days old, main now → `safeCleanupTimestamp` is now − 7 days.

### 5.9 macOS Delete key in selection mode deletes the previously opened row, not the checked rows
- **Location:** `Modules/CoreRPG/LGViews/ListRootView.swift:51-57` (compare `:153-165`); `Modules/CoreRPG/Model/FolderListModel.swift:340-357`
- **What:** `onDeleteCommand` deletes `listModel.selected`, which still holds the row open before selection mode. In a folder's detail list that row is taken out of the folder with no panel. ⌘⌫ uses `ModuleMenuPolicy.deleteRowIds` and is right.
- **Action:** Build the offsets from `ModuleMenuPolicy.deleteRowIds(isSelectionMode:selection:selected:)` in one shared helper.
- **Severity:** Medium · **Confidence:** Likely · **Test:** extract the offsets function; selection mode on, `selected` X, `selection` [A,B] → A, B.

### 5.10 "Convert to group" on an existing group entry orphans its old group item
- **Location:** `Modules/CoreRPG/ItemList/GroupableEntryEditing.swift:67-108`; `Modules/CoreRPG/Sheet/SheetContextMenuView.swift:60`; `Modules/CoreRPG/Sheet/SheetEntryConvertToGroupView.swift:55-58`
- **What:** The menu offers Convert for group entries too, and `convertToGroup` overwrites `groupItemId`. The old group item stays hidden with no entry pointing to it and is no longer deleted with its host. Audit 30 §8.4 removed the "already a group" step.
- **Action:** Return early when `groupItemId != nil`; hide the button for `.group` rows.
- **Severity:** Medium · **Confidence:** Verified · **Test:** Adventure test root, convert an entry with `groupItemId`, expect the id unchanged and no new item.

### 5.11 Number editors drop a typed value when the field loses focus without Return
- **Location:** `Modules/CoreRPG/Editors/TextDoubleEditor.swift:97-100, 149-158`; `Modules/CoreRPG/Editors/TextIntEditor.swift:48-51, 88-94`
- **What:** The text is parsed only in `onSubmit`; focus loss saves the old value while the field still shows the typed one. Affects Dice modifier/compare, Map border thickness, Reroll/Replace/Special values.
- **Action:** Move parse-and-clamp into a model `commit(text:range:)` called on focus loss and on submit.
- **Severity:** Medium · **Confidence:** Likely · **Test:** commit "7" in 0…10 → value 7, one save.

### 5.12 A link dropped onto the entry editor after typing is removed again by Save
- **Location:** `Modules/CoreRPG/EntryEditor/EntryEditorHeaderView.swift:83-115`; `Modules/CoreRPG/EntryEditor/TextEditModel.swift:107-124`; `Modules/CoreRPG/EntryEditor/EntryEditorContent.swift:37-42`
- **What:** The drop saves the typed text and adds the link, but `storedText` is still the old text, so `sync` keeps the editor dirty and showing the text without the link. Save then writes that text and deletes the link.
- **Action:** Mark the editor saved after the drop's own update (`markSaved(name:text:)`), or `reset(entry:)` after the links are added.
- **Severity:** Medium · **Confidence:** Likely · **Test:** TextEditModel: reset "Old", text "Old more", mark saved, sync "Old more [link]" → contains the link, not dirty.

### 5.13 Viewer sheets send scroll requests to the module editor; their own scroll never fires
- **Location:** `Modules/CoreRPG/Sheet/SheetRootModel+Editor.swift:135-138`; `Modules/CoreRPG/Sheet/TableSheetView.swift:58-68`; `Modules/CoreRPG/Sheet/TableRootSheet.swift:74-80`
- **What:** `setScrollEntryId` always writes the module editor's `sheetEditorModel`. Game and viewer sheets never scroll to an off-screen row; a visible editor jumps to the entry selected in the viewer.
- **Action:** Write `self.editorModel.scrollEntryId` (the editor root already shares the module's instance).
- **Severity:** Medium · **Confidence:** Likely · **Test:** viewer root model, focus activation → its own `scrollEntryId` set, module's unchanged.

### 5.14 Turning statistics collection off and on during a game loses the rest of that game
- **Location:** `Modules/GameRPG/Statistics/Model/GameStatisticsModel.swift:119-124, 366-373`; `Modules/GameRPG/Statistics/View/GameStatisticsCustomizationView.swift:107-122`; `Modules/GameRPG/Root/GameRoot+Master.swift:77`; `GameRoot+Player.swift:139`
- **What:** Off finishes (and may prune) the session; on only flips the flag, so `activeSessionId` stays nil and every later event is dropped. Turning it on mid-game records nothing either.
- **Action:** Begin a session when collection is turned on while a game runs (callback from `GameRoot`), or disable the toggle during a game. Product choice between the two.
- **Severity:** Medium · **Confidence:** Verified · **Test:** begin, off, on, record → stored.

### 5.15 Pins on a map without a photo cannot be dragged or dropped on the 3D table
- **Location:** `Modules/GameRPG/Table3D/GameTableModel+PinSelection.swift:76-83, 124-131`; `GameTableModel+MapPhoto.swift:37-44`; `GameTableModel+Weather.swift:51-57`; compare `GameTableProjection.swift:51-55, 227-239`
- **What:** `syncPins` places pins with an optional image, but drag and drop require `currentMapImage`. A drag snaps back; dropping a Character does nothing.
- **Action:** Build the projection through the same optional-image helper as `syncPins`.
- **Severity:** Medium · **Confidence:** Likely · **Test:** photo-less map with a size, GM, `pinDragEnded` → location changes.

### 5.16 Own Character and companion rejections share one policy, so the retry cap never applies
- **Location:** `Modules/GameRPG/Controller/CharacterRejectionPolicy.swift:32-57`; `PlayerControllerModel.swift:240-248`; `PlayerController+Value.swift:21-47`; `PlayerController+Character.swift:76-92, 112-120`
- **What:** The count resets on every version change, so alternating rejections never reach the cap; companions are never gated and re-upload every 60 s for the whole session.
- **Action:** One policy per Character id; check `mayAnnounce` per companion.
- **Severity:** Medium · **Confidence:** Verified · **Test:** alternate record(A)/record(B) → `mayAnnounce` eventually false.

### 5.17 The game setup view turns the game back on while a quit is still tearing down
- **Location:** `Modules/GameRPG/Root/GameRootSetupView.swift:66-68` (compare `GameRootView.swift:17-21`, `GameRoot+Stop.swift:63-71`)
- **What:** On macOS/tvOS the setup view mounts while `gameConfig.state` is still `.started` and calls `update(isRunning: true)`; the route ping-pongs between setup and game until the stop finishes.
- **Action:** Use the game view's guard `newState == .started && !root.isStopping`.
- **Severity:** Medium · **Confidence:** Likely · **Test:** none (view lifecycle); the condition can move into a shared helper.

### 5.18 An adopted late Journal attachment is never retired
- **Location:** `Modules/GameRPG/SharePlay/RPGSharePlayController+JournalPublication.swift:84-89, 117-122, 178-194`; `Modules/GameRPG/SharePlay/SharePlayJournalPublicationQueue.swift:281-327`
- **What:** A timed-out large add that returns later is recorded only in the ledger. The queue keeps the previous attachment as current, so the late one is never removed. Every later joiner downloads it (up to 100 MB) before the current presentation. Noted as a gap in CODE_AUDIT_Game_Shareplay §5.11, never fixed or decided.
- **Action:** A queue method `adopt(_:for:)` makes it the slot's current attachment and schedules cleanup of the previous one.
- **Severity:** Medium · **Confidence:** Verified · **Test:** queue with fake attachments: publish nil, adopt, publish B → A0 and A1 removed.

### 5.19 Observer on iPad: the top menu lies over the open module list
- **Location:** `Modules/GameRPG/GameViews/GameScreenModel.swift:208-211`; `GameScreenModel+SidebarLayout.swift:150-153`; `TabSecondGameView.swift:17-22`; `TabPlayerGameView.swift:14`
- **What:** Only primary panels report their width; an observer has none, so `topMenuTrailingReservation` is 0 and the menu buttons cover the list's first rows.
- **Action:** Let `TabSecondGameView` report its width, or fall back to `sideBarWidth` when the Other View is visible and nothing was measured.
- **Severity:** Medium · **Confidence:** Likely · **Test:** `setSidebarOtherView(true)` without a width → reservation > 0.

### 5.20 The 2D game toolbar's hex toggle and hex rescale never reach the players
- **Location:** `Modules/MapRPG/Map/MapEditorActionRouter.swift:120-126`; `Modules/MapRPG/Map/MapEditor.swift:153-159`; 3D twin `Modules/GameRPG/Table3D/GameTableModel+ToolBar.swift:49-62, 84-96`
- **What:** No content update is sent and the map is not put into `mapsWithUnsharedStructure`. Later `mapState`s name cells players lack, and "Refresh Shared Map" is not offered after a view switch, so the grid never arrives.
- **Action:** Share the 3D table's `broadcastMapContentEdit` path.
- **Severity:** Medium · **Confidence:** Verified · **Test:** route `.toggleHexGrid` on a GM session, streaming off → map id in `mapsWithUnsharedStructure`.

### 5.21 Unplaced pins are first drawn at the map's top-left corner on a new 2D canvas
- **Location:** `Modules/MapRPG/Map/MapEditorSession.swift:216`; `MapEditorSession+Content.swift:11-22, 121-126`; `MapEditController.swift:35, 148`; `MapPinPlacement.swift:25-32`
- **What:** Only `resetPlayerAndPins` (run on change, not initially) applies `MapPinPlacement.displayPins`. A canvas created later (player joins, 3D→2D, editor opens, undo) draws `.zero` pins at (0,0).
- **Action:** Seed pins through `displayPins` in the session init, `changeImage`, `prepareWorkingCopy` and `restore`.
- **Severity:** Medium · **Confidence:** Verified · **Test:** session for a map with one room and one `.zero` pin → pin at the display location.

### 5.22 Cancel in the map editor unwinds by undo-stack depth
- **Location:** `Modules/MapRPG/Map/MapEditController.swift:30, 71-79`; `Modules/MapRPG/Map/EditMapToolBar.swift:180-187`; `Modules/CoreRPG/App/UndoManaged.swift:23-32`
- **What:** Cancel undoes `undoDepth − undoDepthAtOpen` steps of the shared item stack. On macOS/visionOS edits of the same map in the main window land on that stack and are undone too; once the stack hits 100 steps, auto-commits drop old steps and some editor changes stay after Cancel.
- **Action:** Snapshot the editor-owned fields at open and write the snapshot back on Cancel.
- **Severity:** Medium · **Confidence:** Likely · **Test:** prepare, save an unrelated edit of the same item, discard → the unrelated edit stays.

### 5.23 Text edits to the active room made outside the map editor are overwritten on the next commit
- **Location:** `Modules/MapRPG/Map/MapEditController+Sync.swift:21-26`; `MapEditorSession+Content.swift:46-49`; `MapEditController.swift:57-62, 119-129`
- **What:** The external merge skips the active entry, and `commitChanges` assigns the editor's stale copy. On macOS/visionOS the room selected in the editor is the one open in the main window's entry editor; a description typed there is lost within 30 s.
- **Action:** Take only the active room's coordinates from the editor (or merge the external entry except coordinates).
- **Severity:** Medium · **Confidence:** Likely · **Test:** change the active entry's content in the store, commit → new content kept.

### 5.24 A room added by an intent during a game is lost when the game ends
- **Location:** `Modules/MapRPG/Intent/MapManagementIntents.swift:88-108`; `Modules/CoreRPG/Controllable/EditControllable+Persistence.swift:108-123`; `Modules/CoreRPG/Controllable/ItemDataAccessible+ApplyEdit.swift:27`
- **What:** With no game copy, `requireOutsideGame` lets the intent through. Maps have session-only entries, so the forced save writes only metadata to the library; the room lives in game memory. The intent says "Added".
- **Action:** Refuse map entry intents with `ItemInGameError` during a game, or write the entries to the library on this path.
- **Severity:** Medium · **Confidence:** Verified · **Test:** game mode, `add(entry:itemId:forceSave:true)` on a library map → library entries hold the room.

### 5.25 The map display config gets random ids on every Core Data read
- **Location:** `Modules/MapRPG/Controller/DataController.swift:143-161`; `Modules/MapRPG/Model/MapModel+Sync.swift:148`; `Modules/MapRPG/Model/MapUpdatePayload.swift:73, 94`
- **What:** `DisplayBorderViewModel(id: UUID())` (and the config id when no row exists) feed `isSame` and the content digest. The same map gets a new content version every launch (content resent after a master restart), every CloudKit sync replaces and reindexes it, and import review reports unchanged maps as changed.
- **Action:** Derive both ids from the map id (`DeterministicUUID`).
- **Severity:** Medium · **Confidence:** Verified / Likely · **Test:** fetch the same row twice → equal models and content version.

### 5.26 External routes during an import close the import cover and roll the import back
- **Location:** `Modules/RolePlayGameKit/Model/AppModel+Routing.swift:70-82, 116-133, 227-235`; `Modules/RolePlayGameKit/Route/WindowRouter.swift:116, 138-151, 249`; `Modules/RolePlayGameKit/Import/Foundry/FoundryImportView.swift:88-91`; `Modules/CoreRPG/FileViews/ImportProgressPanelView.swift:246-247`
- **What:** Widget, Spotlight, Siri and file-open routes contain `.reset`, which dismisses the cover; its `onDisappear` cancels the commit.
- **Action:** Park external routes in `pendingExternalRoute` while `DataMutationCoordinator.shared.isActive` and replay them on release.
- **Severity:** Medium · **Confidence:** Likely · **Test:** token held → `routeToModuleWhenReady` does not perform and leaves a pending route.

### 5.27 On iPad (regular width) the Settings and Generator routes select a tab that does not exist
- **Location:** `Modules/RolePlayGameKit/Route/WindowRouter.swift:97-102, 115-116, 135-142`; `Modules/RolePlayGameKit/View/SplitNavigation.swift:32, 93-161`; `Modules/RolePlayGameKit/Model/AppModel+Routing.swift:202-209`
- **What:** `.settings` always sends `RootRoute.editors` and ignores `isCompactLayout`; the split `TabView` has no `.editors` or `.generator` tab. The selection is lost and "editor" is restored on the next launch.
- **Action:** Route `.settings` through the compact/split choice; send generator routes only where a receiver exists.
- **Severity:** Medium · **Confidence:** Likely · **Test:** `WindowRouter(...).actions(for: .settings)` with a non-compact window = `[.send(RootRoute.settings)]`.

### 5.28 The Editors tab publishes a stale `selectedModule` to the menu commands
- **Location:** `Modules/RolePlayGameKit/View/ExtendedTabBar.swift:16, 56, 67-92`; consumers `Modules/CoreRPG/Menu/ModuleCommands.swift:19-60`, `PasteboardCommands.swift:27-47`
- **What:** `tabSelectedModule` is set once on appear and never follows the grid. In a narrow iPad window with a keyboard, Cmd+N or Delete act on the previously restored module.
- **Action:** Publish a value derived from `appModel.selectedExtendedModule`.
- **Severity:** Medium · **Confidence:** Likely · **Test:** none (focused scene values).

### 5.29 Streaming extraction brings back AI drafts the user already took over or deleted
- **Location:** `Modules/GeneratorRPG/Controller/GeneratorController.swift:300-356`; `Modules/CoreRPG/Sheet/SheetRootModel+AIGeneration.swift:16-22, 34-44`
- **What:** The extraction writes its own local array back on every new entry and replaces everything with new instances at the end. A Take Over during the stream is re-added as a draft; a second Take Over saves the entry twice.
- **Action:** Merge snapshots by index into the current drafts, skipping committed or deleted ones; keep instances in the final pass.
- **Severity:** Medium · **Confidence:** Verified · **Test:** pure merge function with a commit between snapshots → no re-add.

### 5.30 Dice option edits lose every merge because they never move the merge marker
- **Location:** `Modules/DiceRPG/Model/DiceModel+Merge.swift:10-33`; `Modules/DiceRPG/Controller/EditController.swift:37-129`; `Modules/CoreRPG/Controllable/ItemControllable.swift:418`
- **What:** All plain option fields follow `isLeftDice` (whose `dice_` marker won). Sum up, modifier, compare option, coup/fumble, rerolls and reorder never move `dice_`. A remote change arriving before the queued save reverts the local toggle; after another device added a die, its old options win every merge.
- **Action:** Give the option fields their own persisted LWW marker, moved in `saveField`/`addSpecialValue`/`add(reroll:)`.
- **Severity:** Medium · **Confidence:** Verified (merge) / Likely (end to end) · **Test:** copy, `sumUp = false` on the copy, `original.merge(copy).sumUp` is `true` today.

### 5.31 Percent-dice coup/fumble compares the sum of raw d10 faces, not the percentage
- **Location:** `Modules/DiceRPG/Controller/GameController+DiceResult.swift:114-118, 148-163`; `Modules/DiceRPG/Model/PreviewData.swift:197-204`; `Modules/DiceRPG/Dice/SpecialValueEditor.swift:127`
- **What:** In the shipped Call of Cthulhu set, 100 never fumbles, 01 never coups, and 14/23/32/41 count as coups. The editor cannot enter 100.
- **Action:** Match `.result(n)` against the percentage for percent sets; widen the editor range to 1…100.
- **Severity:** Medium · **Confidence:** Verified · **Test:** CoC model, [[1],[4]] → no coup; [[10],[10]] → fumble.

### 5.32 The dice editor clamps the modifier to ±10 and the compare value to 1…41
- **Location:** `Modules/DiceRPG/Dice/DiceOptionEditor.swift:19, 31`; `Modules/CoreRPG/Editors/TextDoubleEditor.swift:150-156`
- **What:** A percent set's compare value 65 is saved as 41; a +11 modifier as +10. The game quick editor has no such limit.
- **Action:** Derive the ranges from the set (`DiceModel.compareRange`, wider modifier bound).
- **Severity:** Medium · **Confidence:** Verified · **Test:** a percent set's compare range contains 65.

### 5.33 `ChangeCharacterValueIntent` never flushes its save
- **Location:** `Modules/CharacterRPG/Intent/ChangeCharacterValueIntent.swift:93-155`
- **What:** The only writing intent without `saveForIntent()`. A background intent can be suspended before the store write, and a failed save is reported as success.
- **Action:** `try await root.itemController.saveForIntent()` after the update.
- **Severity:** Medium · **Confidence:** Verified / Likely · **Test:** failing save → `IntentSaveError`.

### 5.34 "Generate New Character" from a photo uses a plain replace
- **Location:** `Modules/CharacterRPG/Controller/EditController+Duplication.swift:94-99`; twin `Modules/MapRPG/Controller/EditController.swift:274-284`; branch `Modules/CoreRPG/Controllable/ItemControllable.swift:255-266`
- **What:** During a game the Character lands only in game memory (gone after the game); outside a game its photo link is not registered. `cloneCharacter` uses `replaceImportedModel(forceSave: true)`.
- **Action:** Use `replaceImportedModel(model:isInsert:forceSave: true)` in both modules.
- **Severity:** Medium · **Confidence:** Likely · **Test:** game mode, generate → library copy and link register hold the Character.

### 5.35 The dice selection is still shared on the root, so two open editors overwrite each other's dice
- **Location:** `Modules/AdventureRPG/View/DiceDropSection.swift:15`; `Modules/AdventureRPG/Controller/EditController.swift:26`; `Modules/CharacterRPG/View/DiceDropSection.swift:15`; `Modules/TableRPG/View/DetailSelectionEditorView.swift:15`; `Modules/DiceRPG/View/DiceDropSelectionEditor.swift:27-35`
- **What:** Audit 30 §5.33 gave the photo editor its own selection; the dice editors still share one. Opening B's editor resets the shared selection, and A's editor saves B's dice into A with `forceSave: true`.
- **Action:** Hold the dice selection as `@State` per section; remove `selectionDice` from the edit models.
- **Severity:** Medium · **Confidence:** Likely · **Test:** none (two mounted views).

### 5.36 Lock-screen / Control Center "Play" does nothing after the playlist ended
- **Location:** `Modules/AudioRPG/Controller/AudioController.swift:445-446` (compare `toggle()` at `:69-81`, `:349-355`)
- **What:** `.play` calls bare `play()` on an item at its end; the in-app button and intents restart through `toggle()`.
- **Action:** Route `.play` through `toggle()` when not playing (or restart when `isPlaybackComplete`).
- **Severity:** Medium · **Confidence:** Likely · **Test:** `isPlaybackComplete = true`, `performRemoteCommand(.play)` → item prepared again.

### 5.37 The single "Extract Information" on a PDF adds section bookmarks with no bounds and no dedupe
- **Location:** `Modules/PdfRPG/Controller/EditController.swift:84-121` (compare `:128-139, 186-202`)
- **What:** The batch path trims, caps and skips existing bookmarks (user decision "add only new"); the single path appends every section again, blank headings included.
- **Action:** Use `PdfBookmarkMerge.newEntries(for:existing:pageLabel:pageCount:)` in the single path.
- **Severity:** Medium · **Confidence:** Verified · **Test:** apply the same analysis twice → entry count stays.

### 5.38 The visionOS spatial photo viewer follows only the photo id
- **Location:** `Modules/PhotoRPG/Model/PhotoGamePresentationModel.swift:16-20`; `Modules/PhotoRPG/Space/ImagePresentationView.swift:108-110`; `Modules/PhotoRPG/Space/Spatial3DImageState.swift:49-88`; `Modules/GameRPG/Table3D/GameTableGameHost.swift:65-69`
- **What:** Showing the same photo again neither reopens a closed viewer window nor loads a replaced file; a failed load leaves the previous photo's component on screen.
- **Action:** A presentation counter the host observes; key the load on id plus file version; remove the old component on failure.
- **Severity:** Medium · **Confidence:** Likely · **Test:** two `present(itemId:)` with one id change an observable counter.

### 5.39 Space viewer paths close the immersive space when it already shows the same object (grouped)
- **Location:** `Modules/SpaceRPG/View/SpaceQuickLook.swift:26-44`; `Modules/SpaceRPG/Space/SpaceViewer+Handoff.swift:36-54, 62-85`; `Modules/CoreRPG/ScenesManager/ScenesManager.swift:409-418, 441-445`; twin `Modules/GameRPG/Table3D/GameTableGameHost.swift:105`
- **What:** The game-mode reveal and the window→immersive handoff (also triggered by a drag over 0.15 m) call `openSpaceViewer`, which toggles: a repeat for the shown item dismisses the space and marks it as user-dismissed, so a GM resync no longer reopens it.
- **Action:** Use the idempotent `showSpaceViewer(selection:)`, as the 3D table does; skip the handoff when the space already shows the item.
- **Severity:** Medium · **Confidence:** Likely · **Test:** ScenesManager opened on X, game-mode load → stays open.

### 5.40 A handed-off entity in the immersive space never reports manipulation
- **Location:** `Modules/SpaceRPG/Space/SpaceViewer+Handoff.swift:91-110`; `SpaceViewer+Loading.swift:34-38, 162-205`; `SpaceViewer+SharedPlacement.swift:77, 122-126, 184-191`
- **What:** `adopt(_:into:)` never subscribes to `ManipulationEvents`. `isManipulating` stays false: peers see 300 ms jumps, there is no flush on release, and the self-echo pulls the object back.
- **Action:** Split the subscription out of `configureInteraction` and call it from `adopt` too.
- **Severity:** Medium · **Confidence:** Verified (path) / Likely (effect) · **Test:** none (RealityKit on visionOS).

### 5.41 The scanner singleton keeps the previous capture's flip choices and feedback
- **Location:** `Modules/SpaceRPG/Record/AppDataModel.swift:65-74, 242, 363-405`; `Modules/SpaceRPG/Record/OnboardingButtonView.swift:94-100`
- **What:** `reset()` does not clear `hasIndicatedObjectCannotBeFlipped`, `hasIndicatedFlipObjectAnyway`, `currentFeedback` or `messageList`. After one "Can't flip" every later scan skips the flip passes until relaunch; an old feedback message stays on screen.
- **Action:** Reset those four in `reset()`.
- **Severity:** Medium · **Confidence:** Verified · **Test:** none (device-only code).

### 5.42 A synced Weather gets a fresh local stamp instead of the incoming one
- **Location:** `Modules/WeatherRPG/Model/WeatherModel.swift:303-327`; `Modules/CoreRPG/Controllable/ItemControllable.swift:446`; `Modules/WeatherRPG/Model/WeatherModel+Sync.swift:8-10`
- **What:** `replace(with:)` serves local edits and sync. On a synced change it mints a new stamp on this device's clock instead of adopting the incoming one, so stamps never converge and a later real edit can lose to the phantom stamp.
- **Action:** Adopt `model.weatherUpdate_` when its stamp differs; mint only when stamps are equal and values differ.
- **Severity:** Medium · **Confidence:** Likely · **Test:** replace with different values and stamp → stamp adopted.

### 5.43 Weather sliders save on programmatic resets and can write a game copy's value into the library
- **Location:** `Modules/WeatherRPG/View/WeatherSlider.swift:26-28`; `WeatherConditionEditor.swift:26-43`; `WeatherStormEditor.swift:35-74`; `WeatherThunderEditor.swift:28-67`; `Modules/CoreRPG/Controllable/EditControllable.swift:143-146, 163`
- **What:** The audit 30 §5.32 fix saves every non-drag change, and the editors' own resets are such changes. When the library differs from the game copy, selecting the weather writes the stale game value over another device's edit.
- **Action:** Save only user changes (a "resetting" flag or last-reset value in `EditIdentifierModel`).
- **Severity:** Medium · **Confidence:** Unverified · **Test:** the guard is testable once added.

### 5.44 Folder list and selection Lows (grouped)
- `Modules/CoreRPG/Controllable/FolderListControllable+FolderLogic.swift:29-34` — `toggleParentFolder` never sets `wasExplicitlyClosed`; a search reopens the folder just closed.
- `Modules/CoreRPG/Controllable/SearchControllable+Inspector.swift:170` — the scoped inspector search lists collection members alphabetically, not in entry order.
- `Modules/CoreRPG/Controllable/ContextMenuMultiController.swift:45-51` — the context-menu delete clears editor/undo state before the delete is confirmed.
- `Modules/CoreRPG/LGViews/GroupEditorController.swift:117-134` — a whitespace-only name or description blanks every selected item.
- `Modules/CoreRPG/LGViewModifiers/ToolbarItemListViewModifier.swift:80-93`; `Modules/CoreRPG/LGViews/ListRootView.swift:100-102` — Toggle Folder and → do nothing on a nested folder row (row id used as item id); iOS toolbar enabled with no selection.
- `Modules/CoreRPG/LGViews/ListRootView.swift:440-443, 469-485` — moving focus back into the list collapses a multi-selection.
- `Modules/CoreRPG/LGViews/ListRowItemView.swift:126-132` — drag range selection may find no row frames (Unverified).
- `Modules/CoreRPG/ItemList/EntryDataEditable.swift:218-225, 388-398, 409-419` — moves and copies of a missing entry add an empty entry.
- `Modules/CoreRPG/Inspector/InspectorRowView.swift:132-147` — macOS "Open Details" does nothing for folders.
- **Severity:** Low · **Confidence:** Verified / Likely · **Test:** all but the last two are unit-testable.

### 5.45 Editor Lows (grouped)
- `Modules/CoreRPG/LGViews/ItemHeaderEditorView.swift:87-92, 152-201, 232-249` — a backdrop tap or Escape discards typed header changes without asking (twin of audit 30 §5.46).
- `Modules/CoreRPG/Editors/AddTagsEditor.swift:163-171` — the duplicate check is case-sensitive, so an AI tag "Lebensmittel" gets a twin "LEBENSMITTEL".
- `Modules/CoreRPG/ItemDetail/ItemDetailRootView.swift:122-124, 209-221` — the header editor opens on any url nil→set (sync, undo).
- `Modules/CoreRPG/Sheet/SheetEntryButtons.swift:46`; `SheetEntryDeleteButton.swift:32` — Shift+E/Shift+R are registered on every row's inline button (Unverified).
- `Modules/CoreRPG/Sheet/SheetView.swift:139-143`; `SheetContextMenuView.swift:20-25, 67-86, 142-165` — the title's context menu offers Duplicate and Move out that do nothing.
- `Modules/CoreRPG/EntryEditor/QuickEntryEditorView.swift:161-191, 228-241, 359-364` — Apply, Quick Link and Remove Line Breaks use text not yet flushed (100 ms debounce).
- `Modules/CoreRPG/Sheet/SheetEntryConvertToGroupView.swift:62-70, 100-125` — Convert to Group can run twice on a double tap.
- `Modules/CoreRPG/EntryEditor/EntryEditorView.swift:29-36` — the entry editor is keyed by item only; Duplicate writes A's typed text into B.
- `Modules/CoreRPG/FileViews/SingleReviewModels.swift:5-22` — `SingleReviewKind ==` is false for `.tags == .tags`.
- **Severity:** Low · **Confidence:** Verified / Likely · **Test:** the model-side parts are testable.

### 5.46 Item, persistence and file Lows (grouped)
- `Modules/CoreRPG/Controllable/ItemControllable.swift:188, 224` — a failed delete restores the library entry but loses the game copy.
- `Modules/CoreRPG/Controllable/ItemControllable+Sync.swift:166-169` — `updates()` appends unsorted ids, breaking the binary-search insert.
- `Modules/CoreRPG/Persistence/PersistentHistoryTrackerManager.swift:250, 266-278, 300-305` — an empty history pass keeps an old token that the cleanup then expires.
- `Modules/CoreRPG/Files/FileUrlDataController.swift:161-200`; `LocationFileManager.swift:74-75, 109-120` — `fileDownloaded(for:)` resolves absolute `.newCloud` paths wrongly; no thumbnail on the no-download path.
- `Modules/CoreRPG/Files/FileDropDelegate.swift:17-19, 27-47` — a multi-file drop imports files of the wrong type and returns true when nothing loaded.
- `Modules/CoreRPG/CRDT/FolderEntryMerge.swift:35-45, 88-103` — merge and dedupe keep different survivors for one member (Unverified).
- `Modules/CoreRPG/Sheet/SheetEntryAddButton.swift:23-25` — adding an entry in a sheet editing session overwrites the persisted TipKit counts.
- `Modules/CoreRPG/Tips/MasterRPGTips+FeatureDiscovery.swift:9, 37-41` — `generatedContentAccepted` is never donated.
- `Modules/CoreRPG/Model/AdventurePartyFacts.swift:126, 146-148, 161-163, 225-230` — "the 2nd level of the tower … the party" reads as character level 2.
- `Modules/RolePlayGameKit/Model/ModuleFolderRepairable.swift:26-40` — Generator items are skipped by Validate & Repair and the launch cleanup (intent unknown).
- **Severity:** Low · **Confidence:** Verified / Likely · **Test:** all but the history token are testable.

### 5.47 Link and import Lows (grouped)
- `Modules/CoreRPG/Import/ExternalImportReviewSession+Internals.swift:339-346` — rollback restores the old model without checking for a newer edit (Unverified).
- `Modules/CoreRPG/LinkRenderer/LinkHighLightLocations.swift:13, 28` — identical command links share a `ForEach` id.
- `Modules/CoreRPG/Links/QuickLinkScanner.swift:33-35`; `Modules/CoreRPG/Text/TableRollRange.swift:14-32` — Quick Link skips every name starting with a number ("2 Wolves").
- `Modules/CoreRPG/Intent/IntentEntityHelpers.swift:57-59` — an intent link whose URL contains `)` breaks the markdown.
- `Modules/CoreRPG/Foundry/FoundryTextDecoder.swift:408-421` — a real entity after a bare `&` within 35 characters is not decoded.
- `Modules/CoreRPG/Foundry/FoundryValueHierarchy.swift:158-163` — mixed numeric/text keys sort nondeterministically.
- `Modules/RolePlayGameKit/Import/Foundry/FoundryVTTDomainMapper+SharedHelpers.swift:68-70, 278-300` — names are HTML-stripped: "Potion <Greater>" becomes "Potion " (regression from audit 30 §6.1).
- `Modules/RolePlayGameKit/Import/Foundry/FoundryVTTDomainMapper+Indexes.swift:77-104` — links and token pins point at documents that are never projected.
- **Severity:** Low · **Confidence:** Verified / Likely · **Test:** all testable.

### 5.48 Game Lows (grouped)
- `Modules/GameRPG/BattleRound/BattleRoundController.swift:305-337` — a roll from a shared source Character goes to the first matching combatant, not the selected roll target.
- `Modules/GameRPG/Statistics/Model/GameStatisticsModel.swift:242-244` — a failed flush keeps "Statistics Unavailable" after the retry succeeds.
- `GameStatisticsModel.swift:439-444` — pull-to-refresh on an empty All Games list never loads.
- `Modules/GameRPG/Statistics/Controller/GameStatisticsExportController.swift:6-20` — the export leaves out the filter range.
- `Modules/GameRPG/Controller/PlayerController+MapPresentation.swift:76-89` — a pin photo request is never retried after `.failed`.
- `Modules/GameRPG/Master/MasterNetworkController+Browser.swift:50-53` — live dialed connections count as inbound once their advertisement disappears (Unverified).
- `Modules/GameRPG/SharePlay/RPGSharePlayController+SessionLifecycle.swift:49, 56` — an empty Adventure name gives an empty SharePlay title; the nil fallback is unlocalized.
- `Modules/GameRPG/SharePlay/RPGSharePlayController+JournalAttachments.swift:172` — the debug attachment list is never cleared.
- `Modules/GameRPG/GameViews/GameRootViewer.swift:177-204` — the external display shows the GM's Close / Show on Map buttons.
- `Modules/GameRPG/SetupViews/SelectedPlayerView.swift:78-83` — the old picker selection is written over a changed stored character (twin of the adventure fix; Unverified).
- `Modules/GameRPG/Table3D/GameTableModel+MapSync.swift:83-86, 102, 184-189` — the audit 30 §7.9 photo-less no-reload fix never takes effect (`nil != 0`).
- `Modules/GameRPG/Table3D/GameTableModel+ToolBar.swift:68-78` — the "Refresh Shared Map" baseline is never set on visionOS and goes stale after a map change.
- `Modules/GameRPG/Table3D/GameObserver.swift:29-38` — the toss sound plays for dice only laid out.
- **Severity:** Low · **Confidence:** Verified / Likely · **Test:** most are testable.

### 5.49 Map Lows (grouped)
- `Modules/MapRPG/Map/EditMapToolBar.swift:38-75` — the tile editor discards edits when its window closes.
- `Modules/MapRPG/Map/MapEditController+Pins.swift:43-62`; `Modules/MapRPG/Root/MapRootModel.swift:321-329` — an editor drop and a 3D table drop of characters and photos take two undo steps (audit 30 §5.43 fixed only the 2D game path).
- `Modules/MapRPG/Map/MapPinPlacement.swift:52-95` — several items dropped at once stack on one point.
- `Modules/MapRPG/Map/MapEditor.swift:153-159` — a hex scale set while the grid is off is thrown away (3D stores it).
- `Modules/MapRPG/Map/GameToolBar.swift:414-424` — the game toolbar's reshare leaves the map marked unshared, so the content is sent again.
- `Modules/MapRPG/Map/NeedleMapPin.swift:101-123` — a cancelled needle drag leaves the loupe on screen.
- `Modules/MapRPG/Map/EditMapToolBar.swift:95-125` — scale changes without a release record no undo step.
- `Modules/MapRPG/Controller/GameController+BattleSync.swift:213-218` — battle clone sources are cleared before the game-end scrub that needs them.
- **Severity:** Low · **Confidence:** Verified / Likely · **Test:** most are testable.

### 5.50 Generator Lows (grouped)
- `Modules/GeneratorRPG/Root/DetailListView.swift:70-81` — the Generation Type picker mutates the stored model and is never saved.
- `Modules/GeneratorRPG/BasicAI/Model/TableSummaryAnalysisModel.swift:30-35`, `PdfSummaryAnalysisModel.swift:35-40`, `PdfContentExtractionModel.swift:59-62` — a cancelled analysis shows as an error.
- `Modules/GeneratorRPG/BasicAI/Providers/PhotoSummaryTextFormat.swift:26-31, 74-90` — the photo answer parser misses pt/nl/pl/ja labels and full-width separators.
- `Modules/GeneratorRPG/View/TextSummaryExtractionFormatter.swift:37-52, 105-107` — a long character sheet loses the portrait lines to truncation.
- `Modules/GeneratorRPG/Intent/RunGeneratorIntent.swift:116-124` — Run Generator sends a "Photo" line per folder member.
- `Modules/GeneratorRPG/BasicAI/Providers/MapSummaryAnalyzer.swift:33-46` (and Adventure, Character, Table analyzers) — only the PDF analyzer retries a flaky guardrail rejection.
- `Modules/GeneratorRPG/View/SheetAIAssistantContext.swift:77-84` — Ask AI never appears when the model becomes available while a sheet is open.
- **Severity:** Low · **Confidence:** Verified / Likely · **Test:** the first five model-side parts are testable.

### 5.51 Dice, Character and Rule Lows (grouped)
- `Modules/DiceRPG/Controller/GameController.swift:149-177` — hiding a player's dice is undone on the next roll without a sender id.
- `Modules/DiceRPG/View/DiceInline.swift:113-115` — "Roll" and "Roll & Share" labels are inverted.
- `Modules/DiceRPG/Model/DiceModel+Codable.swift:34-36` — `addDiceEvery` accepts up to 1e9 but is stored as Int16.
- `Modules/CharacterRPG/Controller/LinkController.swift:134-155` — `validateParentId` repairs into the legacy `parentId` and can hide a visible Character.
- `Modules/CharacterRPG/Controller/DataController.swift:92-113` — entry `displayState` is sent and filtered on but never persisted.
- `Modules/CharacterRPG/Controller/ExportController.swift:73-75` — imported entry dice links are not validated.
- `Modules/CharacterRPG/Controller/GameController.swift:133-143` — `addItem` documents the value id but returns the entry id.
- **Severity:** Low · **Confidence:** Verified / Likely · **Test:** all but the labels are testable.

### 5.52 Intent twin drift (grouped)
- `Modules/RolePlayGameKit/Intent/FindByLevelIntent.swift:50-56` — no `requireReadyDatabase()` (audit 30 §5.45 twin).
- `Modules/DiceRPG/Intent/RollSpecificDiceIntent.swift:66-72` — `DiceRollSnippetIntent` reads the dice before the library is loaded.
- `Modules/RuleRPG/Intent/RuleManagementIntents.swift:42-46` — `CreateRuleIntent` drops description formatting (Character uses `intentMarkdown`).
- **Severity:** Low · **Confidence:** Verified / Likely · **Test:** FindByLevel and CreateRule are testable.

### 5.53 Audio, Adventure and Pdf Lows (grouped)
- `Modules/AudioRPG/Controller/SheetController.swift:100-118` — the audio sheet update never adds or removes a track's linked sheets (Map and Table drift the same way).
- `Modules/AdventureRPG/Controller/AdventureDataController.swift:24-25` — a text-only share adds an empty "Photos" section.
- `Modules/PdfRPG/Root/ViewerRootView.swift:22, 95-120` — the viewer keeps search state across documents.
- **Severity:** Low · **Confidence:** Verified / Likely · **Test:** all testable.

### 5.54 Space Lows (grouped)
- `Modules/SpaceRPG/Record/TutorialPageView.swift:28`, `ObjectHelpPageView.swift:14`, `EnvironmentHelpPageView.swift:14` — help images load from the app bundle, so none shows.
- `Modules/SpaceRPG/Record/CaptureFilesButton.swift:17-42` — "Open Capture Files" points the picker at an unreachable Caches folder; an unattached scan is kept where nobody can reach it (product choice).
- `Modules/SpaceRPG/Space/SpaceViewer+Loading.swift:384-397` — the accessibility rotate is absolute on visionOS and starts from a fake 90° yaw.
- `Modules/SpaceRPG/Model/SpaceModel.swift:82-86, 153-159` — `degrees` is stored and synced but never set or applied (decision: apply or drop).
- **Severity:** Low · **Confidence:** Verified / Likely · **Test:** the bundle lookup is testable.

### 5.55 Table and Weather Lows (grouped)
- `Modules/TableRPG/Controller/TableGenerationController+OutcomeEditing.swift:54-68` — the outcome preview keeps a stale edited text after the selection changes.
- `Modules/TableRPG/Controller/TableGenerationController.swift:197-201` — a shared dice-table roll uses 1…upper instead of the master's span.
- `Modules/WeatherRPG/Weather/Storm.swift:44, 57-73` — snow at a steep wind angle drifts upward and never wraps.
- `Modules/WeatherRPG/Weather/Color-Interpolation.swift:17-49` — colors are read in sRGB and rebuilt as Display P3.
- `Modules/WeatherRPG/View/WeatherEffectLayers.swift:41-49`; `Weather3D/WeatherSceneConfiguration.swift:113-114` — 2D lightning strikes with Max Bolts 0, the 3D table shows none (decision: which meaning).
- `Modules/TableRPG/Controller/GameController.swift:240-252` — a full table delivery persists through `replaceForGame(.persist)`, bypassing `persistFromGame` (folder match, aliasing).
- `Modules/TableRPG/Root/TableRootModel.swift:137-142` — `setUp` keeps the old sync controller (Weather fixed; Pdf, Dice, Map drift too).
- **Severity:** Low · **Confidence:** Verified / Likely · **Test:** all but the lightning choice are testable.

---

## 6. Security

### 6.1 Link-neutralisation gaps after audit 30 §6.1: chat speaker names, value field names, array/object values
- **Location:** `Modules/RolePlayGameKit/Import/Foundry/FoundryVTTDomainMapper+JournalAndChat.swift:137-147`; `FoundryVTTDomainMapper+DiceAndValues.swift:131-136, 144-149, 174-180, 192`; `FoundryValuePrepass.swift:61`
- **What:** A chat alias `[Open](https://evil.example)` or an array value `["[x](RPG://…)"]` produces live links. §6.1 decided every imported name is inert.
- **Action:** `inertText` for the chat name and `node.name`; `presentedFoundryValue` for arrays and objects.
- **Severity:** Medium · **Confidence:** Verified · **Test:** extend `CodeAudit30FoundryNameTests.namesAreInert`.

### 6.2 Assets referenced only by excluded chat messages or users are still imported and archived
- **Location:** `Modules/CoreRPG/Foundry/FoundryVTTArchiveSanitizer.swift:46`; `FoundryVTTDecoder.swift:70-85`; `Modules/RolePlayGameKit/Import/Foundry/FoundryVTTDomainMapper+Assets.swift:22-28`
- **What:** The sanitizer passes `resources` through unchanged. A whispered chat image or a user avatar is imported as a Photo with Chat/Users off, and its descriptor stays in the saved archive.
- **Action:** Re-collect resources over the sanitized tree; `createPackagedAssets` uses the privacy-filtered package.
- **Severity:** Medium · **Confidence:** Likely · **Test:** sanitize with `includingChat: false` → chat-only resource removed.

### 6.3 The focused entry's text goes into the generator prompt unfenced
- **Location:** `Modules/GeneratorRPG/View/SheetAIAssistantOverlayView.swift:121-130`; `Modules/GeneratorRPG/Controller/GeneratorController.swift:425-438`
- **What:** "Refine and expand" puts the entry's name and up to 2,800 characters of imported text into the request as plain text; audit 26 §6.15 fenced only the sheet index.
- **Action:** Put the entry text into `UntrustedPromptText.fenced(...)` after a fixed request sentence.
- **Severity:** Low · **Confidence:** Verified · **Test:** the message builder puts the entry text inside the fence.

---

## 7. Performance

### 7.1 The Foundry archive sanitizer rebuilds the whole package synchronously on the main actor
- **Location:** `Modules/RolePlayGameKit/Import/Foundry/FoundryVTTDomainMapper.swift:213-217`; `Modules/CoreRPG/Foundry/FoundryVTTArchiveSanitizer.swift:25-51, 84-109`
- **What:** Runs in `FoundryMappingState.init` before the first cooperative checkpoint; on a large world "Preparing import review" freezes. Input and output are `Sendable` values.
- **Action:** Compute it in `build()` through a `@concurrent` static helper, as `FoundryTextPrepass` does.
- **Severity:** Medium · **Confidence:** Likely · **Test:** none (threading only).

### 7.2 Map `focused(_:)` and `resetEntries` update the CRDT entries array one element at a time
- **Location:** `Modules/MapRPG/Model/MapModel+Geometry.swift:305-313, 319-327`; `Modules/MapRPG/Controller/GameController+Pins.swift:93-101`
- **What:** Each write copies and compares the whole array and bumps the update id: quadratic on hex maps of up to 20,000 cells, on the main actor.
- **Action:** Change a local copy and assign it once.
- **Severity:** Medium · **Confidence:** Likely · **Test:** count update-id changes on a large map → one.

### 7.3 The Rule metadata editor saves the whole Rule on every keystroke
- **Location:** `Modules/RuleRPG/View/RuleMetadataEditor.swift:78-88`; `Modules/RuleRPG/Controller/EditController.swift:185-189`
- **What:** Each binding setter runs a forced save: 30 writes, 30 undo steps and 30 CloudKit exports for a 30-character title, with large Foundry payloads.
- **Action:** Buffer in local state and commit once, as the header editor does.
- **Severity:** Medium · **Confidence:** Verified · **Test:** the model's single commit, once moved.

### 7.4 Small performance Lows (grouped)
- `Modules/CoreRPG/Foundry/FoundryImportArchive.swift:187-231, 265-297` — every preflight decodes (and downloads) every stored archive.
- `Modules/MapRPG/Map/MapEditorPinHistory.swift:83, 94` — undo/redo copy the whole map twice.
- `Modules/MapRPG/View/ThumbnailPhotoRow.swift:23-25` — row equality deep-compares the whole map.
- `Modules/DiceRPG/Controller/GameController+PlayerDice.swift:73-80`; `GameController.swift:220-252, 271-279` — per-action game dice are never removed from game memory.
- `Modules/CoreRPG/CRDT/UnequalAssignment.swift:13-20` — `unequalSet(…apply:)` runs `apply` in both branches, so every flush remaps every entry (may be a deliberate heal since 2.6).
- **Severity:** Low · **Confidence:** Verified / Likely · **Test:** the dice and `unequalSet` parts are testable.

---

## 8. SwiftUI / UI

### 8.1 Sheet rows are Buttons around nested controls with an overriding accessibility label
- **Location:** `Modules/CoreRPG/Sheet/SheetEntryView.swift:55-86`; `Modules/CoreRPG/Sheet/SheetView.swift:102-131`; `Modules/CoreRPG/Sheet/SheetEntryRowViews.swift:24-55`
- **What:** VoiceOver hears "Select Strength, button" without value or description; nested link, edit, delete and stepper controls are not separate elements.
- **Action:** Check with Accessibility Inspector, then keep the row a container with a selection action, or expose the controls as accessibility actions.
- **Severity:** Medium · **Confidence:** Unverified · **Test:** none (VoiceOver tree).

### 8.2 The audio scrubber seeks only when a drag ends
- **Location:** `Modules/AudioRPG/Audio/AudioPlayerScrubberView.swift:32-46`
- **What:** VoiceOver adjust and keyboard arrows change the value without a drag; the thumb snaps back and nothing seeks (the audit 30 §5.32 pattern).
- **Action:** Seek in the setter when not editing.
- **Severity:** Medium · **Confidence:** Likely · **Test:** none (slider accessibility).

### 8.3 Reduce Motion gaps
- `Modules/CoreRPG/Inspector/InspectorRowView.swift:180`; `Modules/CoreRPG/Inspector/LinkItemFilterFieldView.swift:32-36`; `Modules/CoreRPG/FileViews/StorageOptionEditor.swift:48, 62`; `Modules/MapRPG/Map/MapEditorSession+Viewport.swift:100` and the map sites listed by agent I1 (`MapEditorSession+Content.swift:18, 93, 180`, `MapEditController+Pins.swift:56`, `MapEditController+Rooms.swift:182`, `MapEditor.swift:321`, `RootEditCanvasMap.swift:95`); `Modules/GeneratorRPG/Controller/GeneratorController.swift:242, 246, 321, 334, 355-356, 362, 367`; `Modules/CharacterRPG/View/DetailListView.swift:44-46`; `Modules/GameRPG/SetupViews/MasterStartView.swift:49-55` (the ring keeps pulsing after SharePlay ends).
- **Severity:** Low · **Confidence:** Verified · **Test:** none (animation).

### 8.4 Accessibility labels and Dynamic Type
- `Modules/CoreRPG/LGViewModifiers/SearchItemListViewModifier.swift:20-22` — search tokens show three letters of a tag.
- `Modules/GameRPG/Table3D/GameDie6.swift:167-171` — the d6 VoiceOver label leaves out its kind.
- `Modules/DiceRPG/Game/Detail/DieViewerView.swift:15, 47-51`; `Modules/DiceRPG/Controller/ViewController.swift:143-153` — result badges and row heights ignore Dynamic Type.
- `Modules/DiceRPG/Dice/SpecialValueEditor.swift:70-84`; `Modules/DiceRPG/Dice/RerollEditor.swift:66-84` — remove buttons have no label.
- `Modules/CoreRPG/Route/InternalRoute.swift:28-31` — the export sheet is fixed at 160 pt.
- `Modules/CoreRPG/Layout/FlowLayout.swift:20-60` — long chips overflow the container.
- `Modules/CoreRPG/FileViews/ImporterFanView.swift:102` — the fan toggle ignores Dynamic Type.
- `Modules/GameRPG/Table3D/TablePopoverAnchor.swift:9-12, 66-69` — table popovers shrink with the table scale (Unverified, may be intended).
- **Severity:** Low · **Confidence:** Verified / Likely · **Test:** `FlowLayout.FlowResult` is testable.

### 8.5 Localization gaps
- `Modules/CoreRPG/Menu/SpaceActionButton.swift:31-35` — "Play <name>" / "Roll <name>" keep the English verb.
- `Modules/CoreRPG/Import/ExternalImportSourceTypes.swift:136-141`; `ExternalImportReviewSession.swift:323` — two import errors are English only.
- `Modules/CoreRPG/LGViews/ItemRowsView.swift:71` with `Modules/CoreRPG/Resources/Localizable.xcstrings:2759-2766` — typos in the English key and the German text.
- `Modules/SpaceRPG/Record/OnboardingTutorialView+LocalizedString.swift:56` — "caputure".
- `Modules/MapRPG/Map/MapPinView.swift:260, 263` (no module bundle); `Modules/MapRPG/Map/PinScaleView.swift:31-33` (`+ "×"`).
- `Modules/GameRPG/Statistics/View/GameStatisticsScheduleChart.swift:17-24` — the heat map ignores the locale's first weekday.
- **Severity:** Low · **Confidence:** Verified · **Test:** the weekday order is testable once in the controller.

### 8.6 Hard-coded padding and spacing
- `Modules/MapRPG/Map/MaxSizeScaleView.swift:25`; `MapDisplayModeAnnouncement.swift:75, 88`; `EditMapToolBar.swift:82, 84, 128, 301-306`; `GameToolBar.swift:44, 46, 50, 119`; `Modules/RolePlayGameKit/View/DatabaseInitializationView.swift:20, 79`; `ExtendedTabBar.swift:25`; `SplitVisionNavigation.swift:51, 55, 73`; `SplitEditorNavigation.swift:77, 81, 99`; GeneratorRPG views listed by agent J2 (`TableSummaryAnalysisView.swift`, `PdfContentExtractionView.swift`, `TextSummaryUpdateView.swift`, `SheetAIAssistantStandardControl.swift`, `SheetAIAssistantContext.swift`, `BatchExtractionRows.swift`).
- **Action:** Same stance as audit 30 §8.6: change only where it is not a deliberate layout value, checked screen by screen.
- **Severity:** Low · **Confidence:** Verified · **Test:** none.

### 8.7 View Lows (grouped)
- `Modules/CoreRPG/LGViews/GroupEditorView.swift:140-154` — tvOS draws the description placeholder twice.
- `Modules/CoreRPG/FileViews/StorageOptionEditor.swift:50-65` — the database-switch alert has no cancel role and the quit action is the default.
- `Modules/AudioRPG/Audio/AudioPlayerBarView.swift:90-117` — `controlsRow` is a computed view property.
- `Modules/RolePlayGameKit/Route/AppGameTypeDestinationView.swift:29` — `.tint(.blue)` overrides the theme accent.
- `Modules/PhotoRPG/Controller/ViewController.swift:81-83`; `Modules/PhotoRPG/View/CarouselPhotoItemView.swift:23-65` — the carousel selection is rebuilt each render and read by nothing.
- `Modules/GeneratorRPG/View/PdfSummaryAnalysisView.swift:115`; `PdfContentExtractionView.swift:104` — a pending summary shows a check mark; duplicate `ForEach` ids.
- `Modules/GameRPG/Statistics/View/GameStatisticsActivityChart.swift:74-76` — the activity chart opens on the oldest 90 days.
- `Modules/GameRPG/Statistics/View/GameStatisticsCategoryBarChart.swift:16-21` — same-name Characters merge into one bar.
- **Severity:** Low · **Confidence:** Verified / Likely · **Test:** none (views).

---

## 9. Dead code / duplication / refactor

### 9.1 Dead code
- CoreRPG: `ScenesManager/Modifiers/SceneTrackerModifier.swift:42-46, 84-92, 116-118` (`onOpen`/`onDismiss`); `Foundry/FoundryVTTImportReader.swift:79-172`, `FoundrySystemPackageReader.swift:43-104` (`readResources`, tests only), `FoundryVTTDecoder.swift:241-252` (unreachable branch); `Files/FileUrlDataController.swift:11, 126-150` + `FileUrlViewModel.swift` (folder bookmark list); `Files/FileDataController.swift:25-27, 103-106, 130-141`, `Persistence/FilePersistenceController.swift:35-38, 105-139, 148-153`; `Files/LocationFileManager.swift:33-63`; `Persistence/RpgSpotlightIndexerDelegate.swift:15-26, 97-115`; `CRDT/CRDT.swift:87-94`; `Persistence/CoreDataController.swift:33-36`; `LGViews/ItemHeaderEditorView.swift:20, 48, 104` (`category`); `Buttons/BorderLessTVButtonStyleViewModifier.swift:6-21` (`notMac`); `Model/OpenFileWindowModel.swift:17` (`entryId`); `ItemList/EntryDataEditable.swift:210-216, 227-233, 358-369`; `ItemList/ItemRowTreeModel.swift:12, 14, 20`; `FileViews/ExportProgressPanelView.swift:208, 214, 231`; `Sheet/SheetRootModel+Editor.swift:175-179`; `Tips/MasterRPGTips.swift:304-319`; `Sheet/TableRootSheet.swift:20-33` (`module`); `Sheet/SheetEntryQuickEditButton.swift:37`; `Model/TagFilterList.swift:6-53` with the four `filter(_:selectedTags:)` implementations; `ItemViews/CategoryItemRow.swift:5-17`; `Settings/ThemeSettingsView.swift:6-8`; `Extensions/LocalizedStringKey+String.swift:5-15`; `FileViews/SingleReviewModels.swift` (`.picker`, `.sublist`).
- GameRPG: `Table3D/TableSeatPanelAnchor.swift:143-145`; `Table3D/TableDieColors.swift:128-131` with its filters; `Controller/MasterController+TableMessages.swift:11, 24-25`; `GameViews/GameScreenModel.swift:124-136`, `GameScreenModel+SidebarViews.swift:13-51`, `MasterGameScreen.swift:132`; `Browser/BrowserManager.swift:9, 177-178`; `GameViews/OverlayPlayerTabBar.swift:17-20`.
- MapRPG: `Map/MapEntryViewer.swift:227-229`; `Map/RootCanvasMap.swift:11` (`isTarget`); `Extensions/UIImage+Crop.swift:8-33, 86-99, 110-121`; `Controller/EditController.swift:403-409`; `Root/MapRootView.swift:8`.
- GeneratorRPG: `Resources/Localization+Extensions.swift:5-15`; `BasicAI/Engine/FoundationModelInputLimiter.swift:124-143`; `BasicAI/Errors/FoundationModelCoreError.swift:7-9, 15-20`; `BasicAI/Configuration/ConversationConfiguration.swift:33` (default window 6,000 > 4,096).
- AudioRPG/AdventureRPG: `AudioRPG/Controller/AudioController.swift:206-226` + `Model/AudioPlayerModel.swift:16-18, 123-124`; `Model/AudioPlayerBarViewModel.swift:77-79`; `Controller/SoundEffectController.swift:51-54` (`stopAll`, never called: effects are not stopped at game end); `AdventureRPG/Resources/Localization+Extensions.swift:5-15`.
- `collectLinks(of:from:)` in Adventure, Table, Weather (`LinkControllable.swift:84, 407`) has no production caller; ask before removing the requirement.
- PdfRPG: `Pdf/SearchBar.swift:13`; `Pdf/PdfSearchModel.swift:10-12`.
- SpaceRPG: `Resources/Localization+Extensions.swift:5-15`; `Record/CaptureOverlayView+LocalizedString.swift:44-48`; `Root/SpaceRootModel.swift:205`; `Record/Scanner3DRootView.swift:20`; `Root/ViewerRootView.swift:13`; `Space/SpaceViewerSubviews.swift:272-275`; `Controller/GameController.swift:238-243`.
- TableRPG/WeatherRPG: both `Resources/Localization+Extensions.swift`; `TableRPG/Model/TableGenerationModel.swift:195-209` (`summary`).
- RuleRPG: `Intent/RuleEntity.swift:58-64` (`root`).
- **Action:** Delete after a grep over `Tests/`; build all platforms. Ask first for `collectLinks` and `SoundEffectController.stopAll` (call it at game end, or remove).
- **Severity:** Low · **Confidence:** Verified · **Test:** none (deletions).

### 9.2 Twin code that already drifted or will
- `Modules/GameRPG/Statistics/Controller/GameRoot+Statistics.swift:25-51, 88-106` vs `GameStatisticsController.swift:94-104` — participant drafts built three times; start and stop rosters already differ.
- `Modules/GameRPG/GameViews/IOSGameSidebarMenu.swift:141-211` vs `IOSGameSidebarViewButtons.swift:46-91`; connection status chosen three ways (`GameToolbarContent.swift:65-71`, `IOSGameOverlayControlField.swift:18-29, 47`, `OverlayGameMenu.swift:135-141`).
- `Modules/MapRPG/Map/MapEditorSession.swift:116-136` vs `GameToolBarSession.swift:46-61`; "Master/Reader" vs "Game Master/Viewer" (`GameToolBar.swift:154-163`, `EditMapToolBar.swift:408-417`, `MapDisplayModeAnnouncement.swift:15-21`); `MapEditController+Pins.swift:89-94` passes unfiltered `occupied`.
- `Modules/CoreRPG/Foundry/FoundrySystemCompendiumDecoding.swift:22-41` vs `FoundryVTTDecoder+CollectionDecoding.swift:307-337` — duplicate LevelDB merge without the sequence-conflict check.
- `Modules/CoreRPG/Sheet/SheetRootModel+Editor.swift:127-133` vs `:163-173` — two entry finders, one without a cycle guard.
- `Modules/CoreRPG/LGViews/NameItemNewRow.swift:29-40` — repeats `CacheItemListModel.itemLink`.
- **Severity:** Low · **Confidence:** Verified · **Test:** the statistics roster and the LevelDB merge are testable.

---

## 10. Cross-cutting recommendations

- **One sync rule per model.** §5.30 (Dice options) and §5.42 (Weather stamp) are both "the merge marker does not cover what changed". Each module with its own merge needs a test that edits every field on one copy and merges it back.
- **"Forced" must mean "in the library".** §5.24 (session-only map entries), §5.34 (generated Character), §5.3 (imports) all write somewhere other than the caller expects during a game. A helper `persistToLibrary(_:)` that never touches game memory would end this class.
- **Programmatic changes are not user edits.** §5.43 (Weather sliders), §5.11 (number editors), §5.35 (shared selection) all save on state the code itself changed.
- **Sibling sweeps when fixing.** Audit 30 §5.33, §5.43, §5.45 and §6.1 each left a twin behind (§5.35, §5.49, §5.52, §6.1). When fixing one, grep the siblings.
- **Idempotent opens.** §5.38 and §5.39 use toggles or equal values where a request counter or an idempotent API exists.

---

## 11. What was NOT audited

- `Tests/`, `Snapshots/`, `Sources/` (the app targets), SPM packages, the vendored Navigator internals and the vendored CRDT.
- Runtime behaviour: nothing was run on a device; SharePlay, Vision Pro, Apple TV and object capture claims are traced from code.
- Localization wording beyond typos, build settings, Instruments profiling.

---

## 12. Verification

The lead opened the cited lines for both High findings:

- **§5.1** — `FoundryVTTDecoder.swift:70` collects from `collections.flatMap(\.documents).map(\.rawData)` only; `FoundryVTTDocumentDecoder.swift:171-186` decodes LevelDB children from separate records into `embeddedDocuments`, which the collector never visits.
- **§5.2** — `FoundryDocumentType+Inference.swift:46-47` returns the raw `type` before `if fallback != .unknown { return fallback }`; `FoundryVTTDocumentDecoder.swift:89` passes `spec.declaredType` as that fallback, so a Folder with `"type": "Actor"` is decoded as an Actor.

Medium and Low findings carry the agents' confidence; each is re-checked by a failing test before it is fixed (phase 2).
