# MasterRPG Code Audit 30

Generated 2026-11-29. Snapshot of `develop` at `f5b22c87f` (clean tree). Read-only audit of every module under `Modules/` (15 modules, about 229k Swift lines in 2,056 files). `Tests/`, `Snapshots/`, `Sources/` and SPM packages are excluded.

**Method.** There were 13 folder-scoped agents on one shared brief, then three gap passes for files the first pass could not finish. The skill's three-agent split (by concern) would only have skimmed a codebase this size, so the folder split from audits 26 and 29 was used again.

| Agent | Scope |
|---|---|
| A | CoreRPG Controllable, Persistence, CRDT, Cache, Concurrency, Stores |
| B | CoreRPG Foundry, Import, Files (Links/LinkRenderer/Text in gap pass N) |
| C | CoreRPG LGViews, FileViews, Sheet, EntryEditor, ItemList, ItemDetail |
| D | CoreRPG remaining folders (Model, Navigator, Menu, Intent, ScenesManager, …) |
| E | GameRPG Table3D, Statistics, GameCenter, ExternalScreen |
| F | GameRPG Controller, Model, Master, Player, Root |
| G | GameRPG SharePlay, Network, BattleRound |
| H | GameRPG GameViews, SetupViews, Browser, Search, Preview, Intent |
| I | MapRPG |
| J | RolePlayGameKit, GeneratorRPG |
| K | AdventureRPG, CharacterRPG, DiceRPG, RuleRPG (Character/Rule rest in gap pass O) |
| L | AudioRPG, PdfRPG, PhotoRPG (Audio views in gap pass N) |
| M | SpaceRPG, TableRPG, WeatherRPG (Weather and Table rest in gap pass P) |

**Compiler.** A clean iOS build (`MasterRPG` scheme, iPhone 18 Pro simulator) succeeded with **zero Swift compiler warnings**. The only output was two AppIntents "metadata extraction skipped" notices. No finding comes from compiler output. A mechanical sweep found no GCD, `try!`, `as!`, `fatalError`, `ObservableObject`/`@Published`, `print`, `String(format:)` or TODO/FIXME in `Modules/`. Every `nonisolated(unsafe)` and `@unchecked Sendable` site has a comment saying why.

**Baseline tests.** The unit test plan (`-testPlan MasterRPG`, iOS) passed before this audit: 3,917 tests, 0 failures.

**Prior audits.** Decisions from earlier audits (CODE_AUDIT_29 §0, the WON'T FIX list in the project memory) were given to every agent and are not re-reported.

**Overall verdict:** 0 Critical, 14 High, 45 Medium, 24 Low (83 numbered findings; many Low ones are grouped).

The transport, message pipeline, SharePlay core, ZIP reader and prompt fencing held up under a full read. The risk sits in four places:

1. **Data that comes back or goes missing.** A rollback resurrects a deleted row (§5.1). A bookmark write drops changes made during it (§3.1). A dice roll aliases the library model into the game (§5.4). Rule entries with shared ids lose one entry on the second save (§5.25).
2. **Actions that hit the wrong target.** Context-menu Play/Roll/Edit/Open act on the detail item, not the row (§5.5). Link taps fail when the label differs from the name (§5.7). A grouped value update is applied by index without checking the id (§5.24).
3. **Imports that don't work as imported.** Foundry roll tables can't be rolled by range (§5.8), large Foundry packages are refused on every non-Mac device (§5.10), table exports drop result images (§5.9).
4. **Twin drift.** A fix landed in one sibling and not the others: Spotlight tag decoding (§5.18), code-enforced tag rules (§5.42), intent readiness waits (§5.45), `TaggedIdRoute` (§9.2), the context-menu row id (§5.5).

**Confidence note:** nothing was run on a device. Each finding gives its confidence (Verified / Likely / Unverified). The lead re-opened the cited lines of every High finding (see §12).

---

## 0. Fix status

**User decisions (2026-11-29):** §5.14 the level search matches the tag band *or* a range in the text (tags stay bands). §5.17 a single tossed die is the whole result (the bag's other dice are cleared). §5.12 editing is fixed on tvOS, not hidden. §5.46 the entry editor asks before discarding unsaved typing. §5.44 a linked value of 0 keeps being ignored (no change).

| § | Status | Note |
|---|---|---|
| 3.1 | FIXED | Each write snapshots the change sets and clears only what it wrote; changes during the write go into the follow-up write. Test: `CodeAudit30ConcurrencyTests.bookmarkChangeDuringWriteIsKept` (CoreRPG). |
| 3.2 | FIXED | Each late-value removal in the limiter is raced against `lateCleanupDeadline` (30 s) and given up after it; `removeJournalAttachment` (the obsolete-session path) has the same bound. Test: `hungLateCleanupFreesTheSlot` (GameRPG). |
| 3.3 | FIXED | A `.shouldResume` end reactivates only when something played, through `enqueueSessionChange`. Test: `AudioSessionStateMachineTests.endedWithResumeWhileNotPlayingStaysInactive`. |
| 3.4 | FIXED | Statistics: both reloads stamp a generation, and only the latest publishes (achievements are still reported). One configuration snapshot is used per reload. `AsyncImageViewer` ignores a load for a photo it no longer shows. `OrnamentsView` no longer resets the 3D state the model resets for the right photo. Test: `supersededStatisticsReloadIsDropped` (GameRPG). The two view sites have no unit test: the state lives in SwiftUI views, and the 3D one needs RealityKit's `ImagePresentationComponent` on visionOS. |
| 3.5 | FIXED | Removals made while the register hydrates are kept out of its batch and mark their source pending; `savePendingLinks` waits while a hydration runs. Test: `deregisterDuringHydrationIsKept` (CoreRPG). |
| 3.6 | FIXED | Removals and saves are numbered when they are asked for (`nextSequence`), and the actor drops an operation that a later one superseded. Test: `earlierRemovalDoesNotRemoveLaterSave` (CoreRPG). |
| 3.7 | FIXED | The listener finishes its event stream before the init can throw. `reset()` and the scanner's disappear cancel a scheduled capture start. The shot listing runs `@concurrent`, and the unused `import Dispatch` is gone. Retry tokens are cleared with their tasks. `broadcastAudioPlay` rechecks the play generation after the send. Test: `clearingAPendingPlayForgetsItsRetryToken` (GameRPG). The other sites have no unit test: the listener init only throws inside the Network framework, the capture code is compiled for devices only (checked by a generic iOS device build), and the broadcast race needs a send that suspends while a pause arrives. |
| 3.8 | OPEN | Not changed. The blocking lookup only runs when duplicate rows exist, and it is not shown to deadlock (Unverified). The async two-phase path that TagController and LinkRegister use would need the three `CoreDataController` call sites restructured out of `context.perform`. That is not worth the risk without evidence of a hang. |
| 4.1 | FIXED | The macOS resize draws into a `CGContext` at twice the point size and wraps the result in an `NSImage` of the target size; `lockFocus` is gone, so the work is safe off the main thread. No failing test: the code path is macOS-only, and the unit test plan runs on iOS. The macOS build compiles it. |
| 4.2 | FIXED | Renamed to `Id`/`Url` casing: `AppThemeId`, `appThemeId`, `recentThemeIds`, `themeId`, `foundryIdComponents`, `SheetReviewEntryId`, `SheetReviewVersionId`, `entryId`, `selectedId`, `displayedFileUrl`, `productIds`, `SupporterProduct(productId:)`, and the tests and previews that use them. The `UserDefaults` keys keep their old spelling (`"appThemeID"`, `"recentThemeIDs"`), so saved settings are still read. StoreKit's `Product.ID` and `transaction.productID` are system names and stay. No failing test: it is a rename (the existing settings tests cover the stored keys). |
| 4.3 | FIXED | The unused UIKit/AppKit imports in `ExportControllable.swift` are removed. No failing test: an import change has no behaviour; all platform builds compile it. |
| 5.1 | FIXED | A flushed deletion is re-queued when a rollback restores it, so the next save deletes it. Test: `deletionSurvivesARollbackAfterItemDelete` (DiceRPG). |
| 5.2 | FIXED | Stopping a game resets the whole game config (roster, controls, features), not only the config value. Test: "A device that played in another game keeps none of its roster, controls or features" (GameRPG). |
| 5.3 | FIXED | Unplaced pins belong to the revealed room they are drawn in (`MapPinPlacement.defaultRoom`), for sending and for the battle. Tests: `CodeAudit30UnplacedPinTests` (MapRPG). |
| 5.4 | FIXED | Rolling a dice puts a copy into game memory. Test: "Rolling a dice puts a copy into game memory" (DiceRPG). |
| 5.5 | FIXED | Roll and Edit from a row's context menu carry the row's id. Tests: two "from a row's context menu" tests (DiceRPG). The view wiring has no unit test. |
| 5.6 | FIXED | Party sizes and level phrases are no search text or character count; the top level band reads back; the search token shows "Level 3-5". Tests: `CodeAudit30LevelSearchTests` (CoreRPG). |
| 5.7 | FIXED | `toggleLink` finds a link by its address when the rebuilt markdown differs (`linkRanges(likeMarkdown:)`). Test in `CodeAudit30LinkTests` (CoreRPG). |
| 5.8 | FIXED | An imported "Range: …" line selects the table entry (`TableRollRange.importedRange`). Test in `CodeAudit30TableTests` (TableRPG). |
| 5.9 | FIXED | Table export follows photo, audio and weather links (leaf modules, no recursion). Test in `CodeAudit30TableTests`. Other link types are still only logged. |
| 5.10 | FIXED | Each Foundry asset is bounded by the batch size, the running sum by the archive size. Test in `CodeAudit30ResourceTests` (CoreRPG). |
| 5.11 | FIXED | A NAT64 address is judged by its embedded IPv4 address. Test in `CodeAudit30ResourceTests`. |
| 5.12 | FIXED | tvOS edits plain text in a `TextField`; `resetText` keeps plain text. Test in `CodeAudit30EditorTests` (CoreRPG). The tvOS view has no unit test. |
| 5.13 | FIXED | A failed capture start shows an error with a Close button; the scanner offers Cancel outside capture. No unit test: the code is compiled for devices only. |
| 5.14 | FIXED | User decision: tag band *or* text range. Tests: `CodeAudit30AdventureLevelTests` (CoreRPG). |
| 5.15 | FIXED | Link repair replaces the markdown as it is in the text (`originalMarkDown`), not a rebuilt one. Test in `CodeAudit30LinkTests`. |
| 5.16 | FIXED | Replacing a dice set keeps the incoming dice; resetting a die's rotation goes through `setRolledDice`. Tests in `CodeAudit30DiceTests`. |
| 5.17 | FIXED | User decision: a single toss is the whole result. Values are positional, the other dice are cleared. Test in `CodeAudit30DiceTests`. |
| 5.18 | FIXED | Spotlight keywords come from the stored tag format (`StoredTags.keywords`) in all twelve modules; index version 3. Tests: `CodeAudit30SpotlightTests`, "A dice set's tags reach Spotlight". |
| 5.19 | FIXED | Weather compares values as stored (Float). Test in `CodeAudit30WeatherTests`. |
| 5.20 | FIXED | A table rolls over its range span when no dice can roll; the session store reads the roll as the dice do. Test in `CodeAudit30TableTests`. |
| 5.21 | FIXED | The Space game viewer reloads on a new version and can retry. No unit test: a SceneKit view. |
| 5.22 | FIXED | An empty history pass advances to the pass start. Test in `CodeAudit30HistoryTests` (CoreRPG). |
| 5.23 | FIXED | A failed fetch throws instead of reading as a missing row. Test: "A failed read of one item is reported" (DiceRPG). |
| 5.24 | FIXED | A grouped update checks the entry id at its path, else finds the entry by id, else is dropped. Tests in `CodeAudit30CharacterTests`. |
| 5.25 | FIXED | Repeated rule entry ids get deterministic new ids. Test in `CodeAudit30RuleTests`. |
| 5.26 | FIXED | Foundry object presentations encode with sorted keys. Test in `CodeAudit30RuleTests`. |
| 5.27 | FIXED | Repair never makes a visible Character a group item. Test in `CodeAudit30CharacterTests`. |
| 5.28 | FIXED | Turning a sharing option off broadcasts the master state. Test: "A sharing option the game master turns off reaches the players" (GameRPG). |
| 5.29 | FIXED | A rejected remembered master code is forgotten. Test in `CodeAudit30GameBugTests`. |
| 5.30 | FIXED | Every demo message gets a new counter. Test: `demoCountersGrow` (GameRPG). |
| 5.31 | FIXED | Move Earlier/Later swaps with the visible neighbour. Test: `moveSkipsHiddenCards` (GameRPG). |
| 5.32 | FIXED | One `WeatherSlider` saves on a change made without a drag and uses the `WeatherLimits` ranges. No unit test: the save is SwiftUI slider behaviour. |
| 5.33 | FIXED | The Weather and Adventure photo editors own their selection model; the unused root models are removed. Map's shared selection is reset by its controller and is left as it is. No unit test: view state. |
| 5.34 | FIXED | A track link is named by the entry's own id. Test in `CodeAudit30AudioTests`. |
| 5.35 | FIXED | `PdfPageNumber.pageIndex` checks `1...pageCount`; both extractions use it and drop pages outside the document. Tests in `CodeAudit30PdfTests`. |
| 5.36 | FIXED | Arrow keys walk the visible rows, nested ones included; `TableRootSheet` rebuilds on item change; only the root sheet reconciles and clears a nested `isEditing`; Move Up/Down compare with the first/last movable entry. Test: `arrowKeysWalkNestedRows` (CharacterRPG). The other parts have no unit test (view lifecycle). |
| 5.37 | FIXED | "Imported" keeps the imported entry order. Test in `CodeAudit30ImportReviewTests`. |
| 5.38 | FIXED | Manifests match the whole file name; a torn WAL tail keeps the records before it; system packages read live LevelDB files through the world reader's path (`liveLevelDBRecords`). Tests: manifest test, `tornTailKeepsEarlierRecords`. |
| 5.39 | FIXED | Placeholders are detected by downloading status too. Test in `CodeAudit30CloudScanTests`. |
| 5.40 | FIXED | Players without a table take no seat rank (seats are reassigned when a player's table becomes known); long dice sets wrap into rows. Tests in `CodeAudit30TableSeatTests`. |
| 5.41 | FIXED | Pin photo links are registered from the map. Test in `CodeAudit30MapLinkTests`. |
| 5.42 | FIXED | Every analyzer stores tags through `cleaned(_:title:)`. Tests: `CodeAudit30TagRuleTests` (GeneratorRPG). |
| 5.43 | FIXED | Added pins cascade around standing pins; saved games and library writes drop health and highlight; the memory-only `mapId` is no part of the live state; a mixed drop is one undo step. Tests in `CodeAudit30MapLowTests`. The mixed drop has no unit test. |
| 5.44 | FIXED | Battle clones take their game dice along; percent dice are not reordered. A linked value of 0 stays ignored (user decision). Tests in `CodeAudit30CharacterTests`, `CodeAudit30DiceTests`. |
| 5.45 | FIXED | `RollDiceAgainIntent`, `SearchAdventuresIntent` and `SearchInAppIntent` wait for the library (`requireReadyDatabase`) as their siblings do. Join refuses while a start is in flight, also after its awaits. The SharePlay join sets player mode only after the start succeeded; the local-network tip is donated once the game started; the player screen no longer writes an empty selection over the restored character at mount. No failing test: the intent runtime and the setup views cannot be driven by a unit test. |
| 5.46 | FIXED | Trimmed name/description compare; inspector rows use `memberRowIds()`; Undo is Cmd+Z (lowercase); removing a battle pattern re-resolves; the entry editor asks before a backdrop tap discards typing (user decision); a Space viewer selection made while opening is shown once open. Test: the trimmed compare (DiceRPG). The UI parts and the visionOS ScenesManager path have no unit test. |
| 5.47 | FIXED | The Human fallback race is localized; the single photo analysis downloads an evicted photo; a PDF without a file shows the unavailable view instead of a spinner. The generator filter is no bug: its entries are folder members without text (no change). Test: `humanFallbackIsLocalized` (GeneratorRPG). The class fallback stays English/German: the glossary has no other languages. |
| 5.48 | FIXED | The d3 has spatial audio; a CIImage-backed board image is rendered; a bolt grows in fixed steps so a shared strike is the same at any frame rate; the periodic strike is a sleeping task; the rain arrow points the way the drops fall. Test: `sameBoltAtAnyFrameRate` (WeatherRPG). The rest has no unit test (RealityKit, views). |
| 5.49 | FIXED | Only an attachment an earlier snapshot listed counts as gone. Test: `staleSnapshotKeepsTheNewUpload`; the existing reconcile test now lists the attachment first. |
| 5.50 | FIXED | tvOS shows the value-type indicator without a dead button, and the export panel says that Apple TV cannot save files. No unit test: tvOS views. |
| 6.1 | FIXED | Every item name (the shared emit step), entry names (embedded items, table results, cards, journal pages, combatants, Adventure links), sound and pin names and the chat transcript title go through `inertText`. Test: `CodeAudit30FoundryNameTests.namesAreInert` (RolePlayGameKit). |
| 6.2 | FIXED | The round announcement reads `BattleRoundController.announcedAttackerName`, which leaves out a hidden attacker. (`BattleRoundCounterView` also took the hidden pins at first; its announcement style turned out to be unused and was removed in §9.1.) Test: `announcementHidesHiddenAttacker` (GameRPG). |
| 6.3 | FIXED | The loose-JSON loop checks the collection cap. The folder listing already capped the file count at the document limit (100 000), not at the 1 000-collection cap. Test: `looseJSONDiscoveryIsBounded` (CoreRPG), with 1 001 files. |
| 7.1 | OPEN | Not changed. Folding finished sessions into stored counters means a new statistics store format with a migration, and the achievements are defined over the whole history. Launch and game end already share one fetch (CODE_AUDIT_28 §7.3), and no measurement shows the cost. |
| 7.2 | FIXED | Every `AdventurePartyFacts` and `LevelSearchQuery` regex is a static compiled once; the level search uses the new levels-only `AdventurePartyFacts.levels(inText:)`; the analyzer parses the whole text `@concurrent`. No failing test: speed only, the existing level and party tests cover the results. |
| 7.3 | PARTLY FIXED | The Photo editor encodes the JPEG off the main actor on macOS too (the `@concurrent` encoder already took an `NSImage` elsewhere). The 3D board conversion is not moved: it is cached per photo (CODE_AUDIT_26 §7.47), and moving it needs the board spec built asynchronously across its callers. No failing test: threading only. |
| 7.4 | PARTLY FIXED | Batch extraction skips a PDF that is only an iCloud placeholder (`pdfDocument(for:downloadsPlaceholder:)`), shown as "Skipped: PDF not available". Not changed: the thumbnail strip (letting `PDFThumbnailView` scroll itself is a layout change that needs checking on iOS and macOS by hand) and the bookmark page lookup (repeated labels need every label). No failing test: a placeholder cannot be made in a unit test. |
| 7.5 | FIXED | The preview is rebuilt on the decisions of the items it shows (`shownItemIds`: its own and every linked item, at any depth), not on every choice in the review; the first build does not trigger a second one. Only the shown item, as the audit proposed, would leave linked previews stale: they render from the review's memory. Tests: `CodeAudit30ImportReviewRebuildTests` (CoreRPG). |
| 7.6 | FIXED | The auxiliary-id set is built once per Adventure. No failing test: complexity only; the Adventure mapping tests cover the result. |
| 7.7 | FIXED | An unchanged snapshot is neither written nor reloaded. The stored snapshot is decoded and compared as a value: the plain encoder's bytes differ between two encodings of the same snapshot. Test: `unchangedWidgetSnapshotIsSkipped` (CoreRPG). |
| 7.8 | PARTLY FIXED | Pool die lookups use a stored `Sendable` list of kinds and a switch; lightning strikes share one material; clouds are tagged by number; the hand-tracking fields are `@ObservationIgnored`. The strike entities are still built per strike (one every few seconds, removed after it). No failing test: allocations only; `PoolDieLookupTests` follows the new list. |
| 7.9 | PARTLY FIXED | Fixed: the image cache LRU counts reads (test: `observableImageReadProtects`); a photo-less map on the 3D table no longer reloads on every update; the sheet refresh logs are debug level; in-memory stores get no history tracker; the Character digest keeps the category titles in a static. Not changed: the `CloudDocumentController` listing is used for the free name (claim not reproduced). |
| 8.1 | FIXED | With Reduce Motion the 3D clouds live five times longer, so they fade far less often (the stars already stopped twinkling); the Table Auto Roll, the Table dice change and the Weather photo editor animate only without Reduce Motion. Test: `reduceMotionSlowsCloudFades` (WeatherRPG). The three `withAnimation` sites have no test: view-only. |
| 8.2 | PARTLY FIXED | Moved out of views: the save-game match (`SaveGameImportController`), the sidebar visibility, placement and selected view (`GameScreenModel`), and the macOS sidebar display mode. Moving the match exposed a bug: the file name holds the sanitized title, so an Adventure named "Rise: Dawn" never matched its save game; names are now compared sanitized. Tests: `saveGameMatchesSanitizedTitle` (failed first), `sidebarVisibilityIsRememberedPerRole` (GameRPG). Not changed: the Table extraction text (the same formatting every module's extraction view does, no logic) and the Convert to Group steps (two states left after 8.4, driven by one `rootModel` call). |
| 8.3 | FIXED | The Character row falls back to its entry's id instead of a new `UUID()` per init, so equal rows compare equal (test: `rowWithoutEntryIdIsStable`, CharacterRPG); the review link text builds its model through a `LazyBox` (moved to CoreRPG) instead of in every init; the description row's lookup moved into `CacheItemListModel.itemLink(cacheType:itemId:text:highlightedText:)` and converts the Markdown once. No change for `EntryEditorContent`: its `TextEditModel` init only stores a reference. |
| 8.4 | FIXED | The iCloud status and Validate & Repair phase titles are literal localized keys with German and Thai entries (test: `statusAndPhaseTitlesAreTranslated`, CoreRPG); the search sections are sorted by their titles in the current language (test: `searchSectionsAreSortedPerLocale`, GameRPG); the "already a group" step with its "Not yet found" placeholder was never set and is removed. |
| 8.5 | FIXED | The quick editor button names its entry (test: `quickEditorNamesTheEntry`, CoreRPG); the side view toggle says Show/Hide Adventure for the master and Show/Hide Character for a player, using `isMaster` (test: `sideViewToggleNamesWhatItShows`, GameRPG). The old "Hide game view" / "Show game view inline" keys are now unused; Xcode marks them stale on the next build. |
| 8.6 | PARTLY FIXED | The Character add-entry inset scales with Dynamic Type (it covered the last entries at large sizes). Not changed: the remaining fixed paddings and spacings are deliberate layout values (the weather strip, the PDF game frame, the negative insets of `GroupBoxTV`, the 3D seat panels); replacing them changes the design on five platforms and needs checking each screen in the simulator, so it is left for a pass module by module. No failing test: layout only. |
| 8.7 | FIXED | Both Weather toolbars are `ToolbarContent` structs. No failing test: view structure only. |
| 9.1 | PARTLY FIXED | Deleted: `privatePersistentStore`; `duplicate(fileUrl:for:)` with its two tests; `hasEntry`; the unused `LinkData` struct; the three module `Localization+Extensions.swift` files (no callers); `AttributedString.toggleLink`; `OnboardingEmphasisAttribute` (applied, never rendered); the controller's test-only `resetGameDiceId` (the test calls the dice model); `StormDrop.rotationSpeed`; the counter view's `.announcement` style and its enum (the chrome shows `BattleRoundAnnouncementCounter` itself). Kept: `LinkDataModel` (the value type of a text attribute in stored formatted text, so replacing it is a format change); `GlobalSearchModel.playerMode` (never set, but the switch a player-side search needs to hide the master's content, with its tests); the generator sampling settings (they feed the request options; a settings UI would set them). No failing test: deletions; the gate proves nothing used them. |
| 9.2 | PARTLY FIXED | `OnlyGameView` and `OnlyPlayerGameView` use the shared `gameSidePanel` (the master's copy had drifted: no quick dice reservation); SpaceRPG's `rebuildFileReports` uses the shared `fileReportBaselines`/`setFileReport` and only adds its pruning; the flat pin hit box height is defined once. Not changed: the round-control chrome in five game views, the batch view's own counters, the routes not on `TaggedIdRoute`, and the seven die classes: each is a larger refactor of working code with no defect, left for its own change. No failing test: refactors; the existing file-report and pin tests cover the behaviour. |
| 9.3 | FIXED | The empty MARK sections of both Foundry readers are replaced by one note on where the code moved; the `checkForRemoval` comment describes the `Observations` loop instead of the removed `withObservationTracking` re-arming; the no-op `@ObservationIgnored` on `GameRoot` (not `@Observable`) is gone. |---

## 1. Executive summary

1. **[High] An item deletion is dropped from the in-flight ledger, so a failed save elsewhere brings the row back** — §5.1 — `Modules/CoreRPG/Controllable/ItemControllable.swift:227-229`, `Modules/CoreRPG/Persistence/CoreDataModel.swift:79-86`
2. **[High] A device that played in someone else's game hosts its next game with that game's roster, controls and features** — §5.2 — `Modules/GameRPG/Root/GameRoot+Stop.swift:63-98`
3. **[High] Unplaced pins: player visibility and room membership use `entries.first`, drawing uses `defaultRoom`** — §5.3 — `Modules/MapRPG/Model/MapModel+Geometry.swift:34-38, 62-69`
4. **[High] Rolling a dice puts the library model itself into game memory** — §5.4 — `Modules/DiceRPG/Controller/GameController.swift:192-196`
5. **[High] Context-menu Play/Roll, Edit and Open/Close act on the detail item, not the row** — §5.5 — `Modules/CoreRPG/Menu/ItemPrimaryAction.swift:16-26`
6. **[High] Tapping a link does nothing when its label differs from the target's current name** — §5.7 — `Modules/CoreRPG/Controllable/LinkControllable.swift:247-248`
7. **[High] Foundry roll tables never roll by their ranges** — §5.8 — `Modules/TableRPG/Controller/TableGenerationController.swift:246-264`
8. **[High] Foundry preflight refuses packages whose assets add up to more than 128 MiB on iOS, iPadOS, tvOS and visionOS** — §5.10 — `Modules/CoreRPG/Foundry/FoundryPackageResolution.swift:295-300`
9. **[High] Remote downloads are discarded on IPv6-only NAT64 networks** — §5.11 — `Modules/CoreRPG/Files/FileUrl.swift:330-342`
10. **[High] `FileBookmarkModel.save` loses bookmark changes made during its own write** — §3.1 — `Modules/CoreRPG/Files/FileBookmarkController.swift:125-164`

Counts: Critical 0 · High 14 · Medium 45 · Low 24 (83 numbered findings).

---

## 2. Quick wins (≤30 min each)

- **§5.4** Insert `model.copy()` into `gameModel.itemData` in Dice `createDiceResult`.
- **§5.34** Compare `$0.id == entryId` in `AudioModel.urlName(entryId:)`.
- **§5.41** Register pin-photo links with `typeId: .map`, not `.value`.
- **§5.26** Use `JSONCoding.sortedKeysEncoder` in Rule `presentation(.object)`.
- **§5.18** Decode Spotlight tags as `CRDT<[String]>` in the 11 modules, as RuleRPG does.
- **§5.45** Add the missing `DatabaseReadiness.wait()` / `requireReadyDatabase()` / `routeToModuleWhenReady` calls.
- **§6.3** Call `checkSpecCount` in the unmanifested JSON loop.
- **§9.1** Delete the dead code listed there.

---

## 3. Concurrency

### 3.1 `FileBookmarkModel.save` loses bookmark changes that arrive during its own write
- **Location:** `Modules/CoreRPG/Files/FileBookmarkController.swift:125-164`
- **What:** `save()` merges the three change sets, awaits two `replace` calls and `save()` on the store actor, then clears all three sets. A `changeBookmarks`/`removeBookmark` that ran during those awaits only set `needsSave`, so its entry is cleared without being written. The follow-up pass rebuilds `fileBookmarks` from the store, which lacks it.
- **Why:** A bookmark saved at that moment disappears from memory and disk (lost security-scoped access to a picked folder or file). A removal at that moment is undone.
- **Action:** Snapshot the change sets before the write and subtract only the snapshot after a successful write.
- **Severity:** High · **Confidence:** Verified

### 3.2 The Journal add limiter's late-value cleanup has no deadline and is never cancelled
- **Location:** `Modules/GameRPG/SharePlay/SharePlayJournalAddLimiter.swift:188-215`; `Modules/GameRPG/SharePlay/RPGSharePlayController+JournalPublication.swift:82-113, 196-221`
- **What:** A late add result is cleaned up with `journal.remove` wrapped only in the retrying loader, without a deadline; `cancelAll()` skips it on purpose. The publication queue got a bound for the same call (`removeBounded`, audit 29 §3.2); the limiter did not.
- **Why:** One hung `remove` blocks that slot for the session. After 8 such attempts (`maxObsoleteAttempts`), every Journal add in the process returns `.unavailable` until relaunch, and large packages are lost.
- **Action:** Race the cleanup against a deadline (reuse `removeBounded`), and clear the attempt on timeout. Same for the obsolete-session path in `publishAsset`.
- **Severity:** Medium · **Confidence:** Verified (code path)

### 3.3 Audio interruption resume bypasses the session-change queue and activates while nothing plays
- **Location:** `Modules/AudioRPG/Controller/AudioPlayerSession.swift:257-266`
- **What:** On `.ended` + `.shouldResume` the handler calls `setActive()` directly, not through `enqueueSessionChange`, even when `wasPlaying` is false.
- **Why:** It can interleave with a queued deactivation, and an active non-mixable session stops other apps' audio after a phone call although the app plays nothing.
- **Action:** Reactivate only when `wasPlaying`, and only through `enqueueSessionChange`.
- **Severity:** Medium · **Confidence:** Likely

### 3.4 Superseded async results overwrite newer state (grouped)
- **Location:**
  - `Modules/GameRPG/Statistics/Model/GameStatisticsModel.swift:316-344, 470-493` (dashboard reload)
  - `Modules/PhotoRPG/Photo/AsyncImageViewer.swift:90-122`
  - `Modules/PhotoRPG/Space/OrnamentsView.swift:27-34` (vs `Spatial3DImageState.swift:126-133`)
- **What:** Each assigns its result after an await without checking cancellation or that it is still the latest request. A slow "All time" statistics summary lands after the quicker "Last week" one; a slow photo decode replaces the next photo; a failed 3D conversion of photo A resets photo B's `.generating` state.
- **Why:** Wrong numbers under a filter, the wrong image on screen, and a duplicate 3D generation.
- **Action:** Stamp each load with a generation (as `renderBoard` does) or check `Task.isCancelled` and the requested id before assigning.
- **Severity:** Medium · **Confidence:** Likely

### 3.5 Links removed during launch come back when the link register finishes loading
- **Location:** `Modules/CoreRPG/Links/LinkRegisterController.swift:25-87, 191-193, 327-331`; `Modules/CoreRPG/Links/LinkRegisterListModel.swift:199-209`
- **What:** `setup(context:)` fills the register in an unstructured task. A `deregister` before that batch lands removes nothing and does not mark the source pending; the hydration then appends the stored row again.
- **Why:** "Used by" lists a reference that no longer exists, and the stale row is never deleted.
- **Action:** Track deregistrations since setup began and skip them during hydration.
- **Severity:** Low · **Confidence:** Likely

### 3.6 `removeBookmark` is fire-and-forget and can run after a later save for the same file id
- **Location:** `Modules/CoreRPG/Files/FileBookmarkController.swift:242-247`; called from `FileUrlDataController+Create.swift:282-336`
- **What:** The removal starts an unstructured task while `saveBookmark` is awaited; delete-then-recreate with the same file id can remove the new bookmark.
- **Action:** Make `removeBookmark` async and await it.
- **Severity:** Low · **Confidence:** Likely

### 3.7 Tasks and streams that outlive their owner (grouped)
- **Location:**
  - `Modules/GameRPG/Network/ListenerManager.swift:87-116, 174-186` — the events stream is not finished when `GameListener` init throws
  - `Modules/SpaceRPG/Record/AppDataModel.swift:186-207, 353-392` — `reset()` does not cancel `pendingCaptureStartTask`; no disappear teardown
  - `Modules/SpaceRPG/Record/CaptureFolderManager.swift:54-78` — directory listing on the main actor in an unowned task; unused `import Dispatch`
  - `Modules/GameRPG/Controller/MasterController+AudioMessages.swift:447-491` — `audioPlayRetryTokens` never cleared on cancel; test-only local-playback branch without a generation recheck
- **Why:** Small leaks and a capture session that can start with no UI.
- **Action:** Finish streams before throwing inits, cancel owned tasks in `reset()`, list folders `@concurrent`, clear tokens with their tasks, remove the dead branch.
- **Severity:** Low · **Confidence:** Verified / Likely

### 3.8 Duplicate-row ordering blocks the context queue on a CloudKit record-id lookup
- **Location:** `Modules/CoreRPG/Persistence/DuplicateRowOrder.swift:67-95`
- **What:** The sync `sorted(_:)` calls `recordIDs(for:)` inside `context.perform`; only `TagController` uses the non-blocking path.
- **Action:** Resolve record names before `perform`, or use a deterministic order inside it.
- **Severity:** Low · **Confidence:** Unverified

---

## 4. API modernity

### 4.1 macOS image resize uses the deprecated `NSImage.lockFocus` off the main thread
- **Location:** `Modules/CoreRPG/Extensions/Image+AKImage.swift:44-76`
- **What:** The `@concurrent` resize draws with `lockFocus()`/`unlockFocus()` and `NSGraphicsContext.current`.
- **Why:** Deprecated since macOS 14 and not documented as thread-safe; the iOS twin uses a renderer.
- **Action:** Draw into a `CGContext` like the iOS path, or use `NSImage(size:flipped:drawingHandler:)`.
- **Severity:** Medium · **Confidence:** Likely

### 4.2 `ID`/`URL` casing in new code
- **Location:** `Modules/CoreRPG/AppModels/AppSettingsModel.swift:22-78, 297` (`AppThemeID`, `appThemeID`, `recentThemeIDs`, about 60 uses); `Modules/CoreRPG/Foundry/FoundrySystemPackageReader.swift:421` (`foundryIDComponents`); `Modules/CoreRPG/Sheet/SheetReviewModels.swift:6-15`; `Modules/CoreRPG/FileViews/ImportReviewItemListView.swift:7`; `Modules/CoreRPG/ItemDetail/ItemFileImporterView.swift:114`; `Modules/RolePlayGameKit/InApp/InAppModel.swift:15-123`
- **Action:** Rename to `Id`/`Url`; keep stored `UserDefaults` key strings.
- **Severity:** Low · **Confidence:** Verified

### 4.3 Unused platform imports
- **Location:** `Modules/CoreRPG/Controllable/ExportControllable.swift:6-10` (UIKit/AppKit)
- **Action:** Remove.
- **Severity:** Low · **Confidence:** Likely

---

## 5. Bugs / logic errors

### 5.1 An item deletion is dropped from the in-flight ledger, so a rollback brings the row back
- **Location:** `Modules/CoreRPG/Controllable/ItemControllable.swift:227-229`; `Modules/CoreRPG/Persistence/CoreDataModel.swift:79-86`; `Modules/CoreRPG/Persistence/CoreDataController.swift:42-45`
- **What:** `delete(uuid:)` flushes the deletion into the context without saving and records it as in flight. `ItemControllable.delete` then calls `removePendingOperations(for:)`, which also removes that in-flight record.
- **Why:** If another module's save fails before the next save, the ledger rolls the context back and cannot re-queue the deletion. The row returns on disk and in CloudKit while memory shows it deleted.
- **Action:** After a successful delete, drop only queued upserts; keep in-flight and queued deletions.
- **Severity:** High · **Confidence:** Verified

### 5.2 The previous game's roster, controls and features carry into the next hosted game
- **Location:** `Modules/GameRPG/Root/GameRoot+Stop.swift:63-98`; `Modules/GameRPG/Root/GameRoot+Master.swift:23-91`; `Modules/GameRPG/Controller/PlayerController+Control.swift:32-50`; `Modules/GameRPG/Root/GameRootModel.swift:199-205`
- **What:** `performStopGame` sets only `gameConfig = .empty`; `reset(gameConfig:…)` is called only from tests. A player device keeps the other master's players, controls and features, and `startMaster` keeps them.
- **Why:** Ghost players get pins and dice, are broadcast to new players, and every audio play waits the full 20 s deadline for them. The old master's feature toggles carry over.
- **Action:** Reset all per-game state of `GameRootModel` at the end of `performStopGame`.
- **Severity:** High · **Confidence:** Verified

### 5.3 Unplaced pins: player visibility and room membership use `entries.first`, drawing uses `defaultRoom`
- **Location:** `Modules/MapRPG/Model/MapModel+Geometry.swift:34-38` (`isPin(_:in:)`), `:62-69` (`isVisibleToPlayers`); `Modules/MapRPG/Map/MapPinPlacement.swift:38`
- **What:** Audit 29 §5.15 moved drawing, placement and battle start to `MapPinPlacement.defaultRoom(in:)`, but these two checks still assume `entries.first`.
- **Why:** A shown monster in a revealed room can be kept from players and left out of the battle; with a coordinate-less first entry, a monster drawn inside an unrevealed room is sent to players (fog leak).
- **Action:** Decide unplaced pins by `defaultRoom` in both functions.
- **Severity:** High · **Confidence:** Verified (scenario 1), Likely (fog leak)

### 5.4 Rolling a dice puts the library model itself into game memory
- **Location:** `Modules/DiceRPG/Controller/GameController.swift:192-207`
- **What:** `gameModel.itemData[model.id] = model` stores the instance `item(for:)` returns, which outside a game is the library object. Result category, dice added in the game and rolled values then change the library model. Audit 29 §5.1 fixed this class elsewhere with `copy()`.
- **Why:** The next library save of that dice writes game-only state to Core Data and CloudKit.
- **Action:** Store `model.copy()`.
- **Severity:** High (raised from the agent's Medium: same class as audit 29 §5.1) · **Confidence:** Verified

### 5.5 Context-menu Play/Roll, Edit and Open/Close act on the detail item, not the row (grouped)
- **Location:**
  - `Modules/CoreRPG/Menu/ItemPrimaryAction.swift:16-26` with `Modules/DiceRPG/Root/DetailRootView.swift:17-23`, `Modules/AudioRPG/Root/DetailRootView.swift:19-24` — Play/Roll sets only `triggerSpaceAction = true`; the handler uses `model.id`
  - `Modules/CoreRPG/LGViews/ListRootContextMenu.swift:231-248` with `ItemDetail/ItemDetailRootView.swift:124-128` — Edit sets only `openHeaderEditor = true`
  - `Modules/CoreRPG/Menu/FolderPlacementMenu.swift:87-171` — Open/Close passes the item id, not the row id (the menu-bar twin was fixed in CODE_AUDIT_21 §5.31)
- **Why:** "Roll B" rolls and shares A; on iPhone it does nothing. "Edit B" edits A. Open toggles the first row that shows the folder.
- **Action:** Carry the target id in the request (or select the row first), and pass `rowId` to the folder buttons.
- **Severity:** High · **Confidence:** Verified (Play/Roll), Likely (Edit, Open/Close)

### 5.6 Level search keeps range ends, party sizes and German glue words as required search text
- **Location:** `Modules/CoreRPG/Model/LevelSearch.swift:61-87, 126-141, 200-213`; `Modules/CoreRPG/Model/AdventurePartyFacts.swift:38-56, 150-190`
- **What:** Every word that is not the first level number or on a word list becomes `query.text`, which must match. "level 3-5 adventures" leaves "5"; "Stufe 3 bis 5" leaves "bis 5"; "for 4 players" leaves "4". Edge cases: "one level 5" parses as level 1; "level 1-4 PCs" is read as 1-4 characters; the band for levels 29-30 ("29-32") cannot be read back.
- **Why:** Natural spoken searches (the Siri / Find-by-Level entry point) return nothing.
- **Action:** Parse ranges, drop numbers followed by a party noun, add the missing EN/DE fillers, prefer "level word + number", clamp the band.
- **Severity:** High · **Confidence:** Verified

### 5.7 Tapping a link does nothing when its label differs from the target's current name
- **Location:** `Modules/CoreRPG/Controllable/LinkControllable.swift:247-248`; `Modules/CoreRPG/LinkRenderer/String+Link.swift:7-8`; `Modules/CoreRPG/ItemList/ItemDataAccessible.swift:170-176`; every module's `toggleTextLink` (e.g. `Modules/TableRPG/Controller/LinkController.swift:50-51`)
- **What:** The toggle rebuilds `[<current name>](RPG://…)` and searches the text for that exact string.
- **Why:** Quick Link keeps the prose's casing on purpose ("wolf" → entry "Wolf"); renamed targets and hand-edited labels fail the same way. None of these links expand.
- **Action:** Find the occurrence by its address (`"](" + address + ")"`) or pass the tapped link's range.
- **Severity:** High · **Confidence:** Verified (string lookup), Likely (end to end)

### 5.8 Foundry roll tables never roll by their ranges
- **Location:** `Modules/TableRPG/Controller/TableGenerationController.swift:246-264`; `Modules/RolePlayGameKit/Import/Foundry/FoundryVTTDomainMapper+Documents.swift:168-186`
- **What:** `matchingEntry` reads ranges only from entry names; the importer keeps the result text as the name and writes "Range: 1–50" into the content.
- **Why:** A d100 table with three results reports "Roll 47 does not match"; low rolls pick by position.
- **Action:** Let `matchingEntry` read the importer's range (one shared source of truth), falling back to position.
- **Severity:** High · **Confidence:** Verified

### 5.9 Table export and game packages drop photo links in entries
- **Location:** `Modules/TableRPG/Controller/ExportController.swift:52-73`
- **What:** The link switch handles `.dice`, `.pdf` and `.table`; everything else only logs.
- **Why:** Foundry result images never reach the .gmz export or the players' package; Character export inherits it.
- **Action:** Resolve other-module links through the root manager, as Adventure's export does.
- **Severity:** High · **Confidence:** Verified

### 5.10 Foundry preflight refuses packages whose assets add up to more than the resource batch limit
- **Location:** `Modules/CoreRPG/Foundry/FoundryPackageResolution.swift:295-300`; callers `FoundryVTTDecoder.swift:77-85`, `FoundrySystemPackageReader.swift:224-232`
- **What:** Preflight hashes each asset and throws `fileTooLarge` once the running sum passes `maximumResourceBatchSize` (128 MiB off the Mac), although the bytes are dropped after hashing.
- **Why:** Ordinary Foundry worlds with large scene art cannot be imported on iPhone, iPad, Apple TV or Vision Pro.
- **Action:** Bound preflight with the per-entry and archive limits, not the batch limit.
- **Severity:** High · **Confidence:** Likely

### 5.11 Remote downloads are discarded on IPv6-only NAT64 networks
- **Location:** `Modules/CoreRPG/Files/FileUrl.swift:330-342`; `Modules/CoreRPG/Files/GuardedRemoteDownload.swift:39-42, 104-109`
- **What:** `64:ff9b::/96` is always classified as non-public, so the post-transfer check deletes every download reached through NAT64.
- **Why:** `.url` downloads fail on IPv6-only carriers and on App Review's NAT64 network (Guideline 2.5.5).
- **Action:** Classify the embedded IPv4 address, as mapped addresses already are.
- **Severity:** High · **Confidence:** Verified (classifier)

### 5.12 tvOS editors: the name field is missing and entry text edits are reverted on save
- **Location:** `Modules/CoreRPG/EntryEditor/TextEditorLinkView.swift:63-66`; `Modules/CoreRPG/EntryEditor/TextEditModel.swift:134-137`; `Modules/CoreRPG/LGViews/ItemHeaderEditorView.swift:359-367`; `Modules/CoreRPG/EntryEditor/EntryContentEditor.swift:16-23`
- **What:** `AttributedTextEditorSurface` is `EmptyView()` on tvOS, so the header and entry name editors have no field. `resetText()` rebuilds `text` from `attributedText`, which tvOS never updates, so typed text is replaced before saving.
- **Why:** A new item cannot be named on Apple TV (Save stays disabled); entry edits are lost.
- **Action:** Give tvOS a `TextField` surface; skip `resetText` when plain text is the source.
- **Severity:** High · **Confidence:** Likely (reachability traced, not run on tvOS)

### 5.13 The 3D scanner's full-screen cover has no way out when a capture cannot start or keeps failing
- **Location:** `Modules/SpaceRPG/Record/Scanner3DRootView.swift:35-45, 90-100`; `Modules/SpaceRPG/Record/AppDataModel.swift:197-207, 281-323, 433-444`
- **What:** Cancel exists only in the capturing overlay. A failed `startNewCapture()` only logs (endless spinner); a persistent session error loops "Failed" alert → restart → fail.
- **Why:** The user must force quit.
- **Action:** Switch to the error state on start failure; give the alert a Close action; show Cancel in every state.
- **Severity:** High · **Confidence:** Likely (device-only)

### 5.14 The extracted level band tag hides an adventure's real level range from the level search
- **Location:** `Modules/CoreRPG/Model/LevelSearch.swift:228-233`; `Modules/CoreRPG/Model/AdventurePartyFacts.swift:36-43`; `Modules/GeneratorRPG/BasicAI/Model/AdventureSummaryAnalysis.swift:85-88`
- **What:** The tag wins over the text, and extraction writes the band holding the range's middle (3-5 → "1-4"), so level 5 no longer finds it.
- **Action:** Product decision: store the exact range, or match on tag band or text range.
- **Severity:** Medium · **Confidence:** Likely

### 5.15 Link markdown edge cases (grouped)
- **Location:** `Modules/CoreRPG/Links/LinkReplaceController.swift:43-76`; `Modules/CoreRPG/LinkRenderer/LinkHighlightTextModel.swift:130-139, 237-251`; `Modules/CoreRPG/Links/ReferenceScanner.swift:30, 102`; `Modules/CoreRPG/Controllable/LinkControllable.swift:179-182, 279-292`; `Tests/TableRPGTests/LinkControllerTests.swift:146-156`
- **What:**
  - A link with a lowercase UUID or a legacy backslash label gets the whole text as its range; the renderer shows only that chip.
  - `repairLink` searches for the renumbered markdown, so a broken link with a stale stored number is never repaired.
  - The broken-link toggle searches the bare address, which matches inside the same table's entry links, and inserts before the closing `)`, breaking the link.
- **Action:** Use each match's real range from the scanner; carry the original markdown into repair; search `"(" + address + ")"` and insert after the parenthesis.
- **Severity:** Medium · **Confidence:** Verified / Likely

### 5.16 Dice writes that move the CRDT marker or discard the incoming dice
- **Location:** `Modules/DiceRPG/Game/Detail/DieViewerView.swift:63-76`; `Modules/DiceRPG/Model/DiceModel+ItemData.swift:72-96, 114-117`; `Modules/DiceRPG/Model/DiceModel.swift:140-161, 201-210`
- **What:** The rotation reset after each roll goes through the `dice` setter and bumps its marker (undoing audit 26 §5.35), and falls back to the library model outside the game. `replace(model:)` assigns `dice_` before `compareValue`/`addDiceEvery`, whose `didSet` regenerates the dice.
- **Why:** A device that only displayed a roll wins the next merge over a real edit; a replace ends with fresh die ids instead of the incoming ones.
- **Action:** Reset rotation through a marker-preserving path; assign the counters before `dice_` in `replace`, as `ApplyEdit` does.
- **Severity:** Medium · **Confidence:** Likely

### 5.17 A single-die toss on the 3D table is rejected by receivers and sums stale results
- **Location:** `Modules/DiceRPG/Controller/GameController+PlayerDice.swift:131-138`; `Modules/DiceRPG/Model/DiceModel.swift:212-222`; `Modules/GameRPG/Table3D/GameTableModel+Dice.swift:118-128`
- **What:** `rollDie` rolls one die without resetting the others; the shared values text has one value, and `applyResult(text:)` drops any count that differs from `dice.count`.
- **Action:** Product decision on what a single toss means; then reset the others and send a full-length result, or a per-die result.
- **Severity:** Medium · **Confidence:** Likely

### 5.18 Spotlight keywords are always empty in 11 modules (tags decoded as `CRDT<String>`)
- **Location:** `Modules/{Space,Table,Weather,Pdf,Dice,Adventure,Character,Photo,Generator,Map,Audio}RPG/Model/DataModel+Extensions.swift:25`; correct twin in RuleRPG
- **What:** Tags are stored as `CRDT<[String]>` but decoded with `defaultValue: ""`; the parse falls back to "" and logs an error for every indexed item.
- **Action:** Decode as `CRDT<[String]>`; bump the index attribute version.
- **Severity:** Medium · **Confidence:** Verified

### 5.19 Weather values drift through Float storage, so `contentVersion` and `isSame` change on reload
- **Location:** `Modules/WeatherRPG/Controller/DataController.swift:30-37, 55-62`; `Modules/WeatherRPG/Model/WeatherModel+VersionDigest.swift:11-38`; `Modules/WeatherRPG/Model/WeatherModel.swift:282-292`
- **What:** The model holds Doubles; Core Data stores Floats. An edited model and its reloaded copy differ.
- **Why:** The wire version differs across devices, and a phantom difference can win LWW over a real edit.
- **Action:** Quantize to Float precision at the model boundary.
- **Severity:** Medium · **Confidence:** Verified (round trip)

### 5.20 Dice tables without a resolvable Dice roll the wrong range; a shared roll ≤ 0 picks the first face
- **Location:** `Modules/TableRPG/Controller/TableGenerationController.swift:189-216, 255`; `Modules/TableRPG/Controller/LinkController.swift:69-73`; `Modules/TableRPG/Model/TableGenerationSessionStore.swift:58-62`
- **What:** Validation clears a dead `diceId` but keeps `tableType == .dice`, so rolls use `1...entries.count` against ranges; a deleted-but-unvalidated Dice rolls 0. A player's legitimate sum ≤ 0 is replaced by the first face.
- **Action:** Roll `1...maxRange` when no Dice resolves; use the sum whenever present.
- **Severity:** Medium · **Confidence:** Likely

### 5.21 The iOS/macOS Space game viewer keeps the old 3D model after the file is replaced
- **Location:** `Modules/SpaceRPG/Controller/ViewController.swift:43-56` (vs `Root/ViewerRootView.swift:21-22`)
- **What:** No `.id(SpaceViewerLoadKey(id:version:attempt:))` and no retry.
- **Action:** Key the view by id + version + attempt and pass a retry closure, as `ViewerRootView` does.
- **Severity:** Medium · **Confidence:** Likely

### 5.22 Persistent history is never cleaned in the main app
- **Location:** `Modules/CoreRPG/Persistence/PersistentHistoryTrackerManager.swift:96-99, 262-272, 296-310, 352-369`
- **What:** The main app's timestamp only advances when foreign transactions exist; without widget or share-extension writes it stays at the first launch, and cleanup never passes it.
- **Why:** History tables grow without bound and slow CloudKit mirroring and Spotlight.
- **Action:** Advance the current actor's timestamp when a pass finds nothing to merge.
- **Severity:** Medium · **Confidence:** Likely

### 5.23 `fetchSnapshot` swallows fetch errors, so the sync merge never reconciles a failed read
- **Location:** `Modules/CoreRPG/Persistence/CoreDataController.swift:167-172, 327-345`; `Modules/CoreRPG/Controllable/SyncDataControllable.swift:125-160`
- **Action:** Let the fetch throw so `needsReconciliation` is set.
- **Severity:** Medium · **Confidence:** Verified

### 5.24 The master applies a player's grouped value update by index path without checking the entry id
- **Location:** `Modules/CharacterRPG/Controller/GameController+Sync.swift:25-49`; `Modules/CharacterRPG/Controller/GameController+EntryResolution.swift:298-313`
- **Why:** When the group layouts differ, the player's HP update overwrites another entry's name and value.
- **Action:** Require the id at the path to match; otherwise search the group by id; otherwise drop.
- **Severity:** Medium · **Confidence:** Likely

### 5.25 Rule entries that share an id lose one entry on the second save
- **Location:** `Modules/RuleRPG/Controller/DataController.swift:66-73`; `Modules/CoreRPG/Persistence/CoreDataRelationship.swift:40-61`; `Modules/RuleRPG/View/RuleQuickEntryEditor.swift:25-31, 139`
- **What:** Shared ids are documented as possible for imported rules; `syncEntries` merges both onto one row.
- **Action:** Make ids unique on import and in `RuleEntryTree.normalized`.
- **Severity:** Medium · **Confidence:** Likely

### 5.26 Foundry object values are rendered with the unsorted JSON encoder
- **Location:** `Modules/RuleRPG/Model/RuleModel+FoundryFactory.swift:419-422`
- **Why:** Key order changes per import, so re-imports churn and the version digest differs between devices.
- **Action:** Use `JSONCoding.sortedKeysEncoder`.
- **Severity:** Medium · **Confidence:** Verified

### 5.27 Validate & Repair can turn a visible Character into a hidden group item
- **Location:** `Modules/CharacterRPG/Root/CharacterRootModel.swift:225-259`; `Modules/CharacterRPG/Controller/EditController+Repair.swift:35, 122-152`
- **What:** `checkFolders` adopts any `valueId` target of a group entry, clearing its photos, tags and dice; the guard exists only for top-level characters.
- **Action:** Apply the same target check to group items.
- **Severity:** Medium · **Confidence:** Unverified (how such a link arises)

### 5.28 Player sharing feature toggles change local state only and are not broadcast
- **Location:** `Modules/GameRPG/GameViews/LogSections.swift:13-14`; `Modules/GameRPG/GameViews/SharingOptionsSection.swift:12-45` (vs `GameRoot.swift:283-292` `setSharing`)
- **Why:** Players keep the old gates while the master drops their shares silently.
- **Action:** Route feature changes through a GameRoot method that broadcasts.
- **Severity:** Medium · **Confidence:** Likely

### 5.29 A remembered master join code that the host rejected is replayed on every tap
- **Location:** `Modules/GameRPG/Browser/BrowserRowView.swift:31-32, 91-94, 122-126`; `Modules/GameRPG/Network/GameJoinCodeModel.swift:132-141`
- **Why:** Each replay burns one of the host's failure allowances and can trigger the join throttle.
- **Action:** Forget the remembered code on `.badCode`.
- **Severity:** Medium · **Confidence:** Verified

### 5.30 The tvOS demo loop shows nothing new after its first round
- **Location:** `Modules/GameRPG/Root/GameRoot+Demo.swift:84-105`
- **What:** Demo messages reuse counters 1 and 2, so later rounds are dropped as duplicates or stale presentations.
- **Action:** Use a growing counter.
- **Severity:** Medium · **Confidence:** Likely

### 5.31 "Move Earlier/Later in Turn Order" swaps with hidden cards while "Hide Hidden Attackers" is on
- **Location:** `Modules/GameRPG/BattleRound/BattleRoundScreenModel.swift:273-281`
- **Action:** Compute the neighbour among visible cards.
- **Severity:** Medium · **Confidence:** Verified

### 5.32 Weather sliders save only when a drag ends; VoiceOver and keyboard changes are lost
- **Location:** `Modules/WeatherRPG/View/WeatherStormEditor.swift:106-130`; `WeatherThunderEditor.swift:82-130`; `WeatherConditionEditor.swift:68-70` (vs `CoreRPG/Editors/TextDoubleEditor.swift:103-106`)
- **Action:** Save on value change while not sliding, as `TextDoubleEditor` does; use `WeatherLimits` for ranges.
- **Severity:** Medium · **Confidence:** Likely

### 5.33 A photo selection model shared on the root lets two open editors overwrite each other's photo
- **Location:** `Modules/WeatherRPG/View/WeatherPhotoEditor.swift:12-18`; `Modules/AdventureRPG/View/PhotoDropSection.swift:14-23`
- **Action:** Give each editor its own selection model, or save only changes this view caused.
- **Severity:** Medium · **Confidence:** Likely

### 5.34 Audio track link names always read "0: <playlist name>"
- **Location:** `Modules/AudioRPG/Model/AudioModel.swift:224-227` (Photo twin `PhotoModel.swift:236-239`)
- **What:** The lookup compares `audioId` with an entry id; recovery by name then always picks track 1.
- **Action:** Compare `$0.id == entryId`.
- **Severity:** Medium · **Confidence:** Verified

### 5.35 PDF summary page numbers from the model are not validated
- **Location:** `Modules/PdfRPG/View/SummaryAnalysisView.swift:79-82` (batch twin guards at `Controller/ViewController.swift:46-47`)
- **Action:** Share one clamp helper `(1...pageCount)`, and clamp in `PdfBookmarkMerge.entry`.
- **Severity:** Medium · **Confidence:** Likely

### 5.36 Sheet selection and editing (grouped)
- **Location:** `Modules/CoreRPG/Sheet/TableRootSheet.swift:68-78` (not rebuilt when `itemId` changes; Rule viewer has no `.id`); `Sheet/SheetRootModel+Selection.swift:134-156` (arrow keys know only top-level entries); `Sheet/SheetView.swift:62-66` with `SheetRootModel+Editor.swift:145-156` (reconcile per nested view; nested `isEditing` stays set); `Sheet/SheetContextMenuView.swift:185, 207` (Move Up/Down enabled but no-op)
- **Action:** Rebuild on item change; walk the flattened visible order; reconcile once and clear recursively; compare with the first/last movable entry.
- **Severity:** Medium · **Confidence:** Verified / Likely

### 5.37 Import review: the "Imported" decision ignores the imported entry order
- **Location:** `Modules/CoreRPG/FileViews/SingleImportModels.swift:225-248, 313-331`
- **Action:** Order by the imported list when the decision is `.imported`.
- **Severity:** Medium · **Confidence:** Likely

### 5.38 Foundry reader gaps (grouped)
- **Location:** `Modules/CoreRPG/Foundry/FoundrySystemPackageReader.swift:131-196` (system reader lacks the world reader's LevelDB/MANIFEST/WAL/NeDB handling); `FoundryVTTDecoder.swift:137-140` (a file named `underworld.json` is taken as a manifest); `FoundryLevelDBWriteAheadLogReader.swift:42-47, 109-111` (a torn tail fails the collection)
- **Action:** Reuse the world decoder's live-record path; compare the whole file name; stop at a torn tail.
- **Severity:** Medium · **Confidence:** Verified / Likely

### 5.39 `CloudFolderScan` expects `.icloud` stub files; on OS 26 a dataless file is hashed and so downloaded
- **Location:** `Modules/CoreRPG/Files/CloudFolderScan.swift:171-191, 227-246`
- **Action:** Detect placeholders by `ubiquitousItemDownloadingStatus`.
- **Severity:** Medium · **Confidence:** Likely

### 5.40 3D table seat assignment and seat dice layout
- **Location:** `Modules/GameRPG/Table3D/TableSeatAssignment.swift:28-45`; `Modules/GameRPG/Table3D/TableSeatDice.swift:87-134`
- **What:** Seats are ranked among all participants, including players with no table, so two Vision Pro players can share a seat; seat dice rows never wrap and run off the table from 14 dice.
- **Action:** Rank only table-capable participants; wrap rows like `TableGuestDice`.
- **Severity:** Medium · **Confidence:** Likely

### 5.41 Pin-photo links are registered with the map as a `.value` item
- **Location:** `Modules/MapRPG/Model/MapModel+Sync.swift:40`
- **Why:** "Used by" never lists the map, and repair never clears the dangling pin photo.
- **Action:** Use `typeId: .map`.
- **Severity:** Medium · **Confidence:** Verified

### 5.42 Code-enforced tag rules apply only to PDF tags
- **Location:** `Modules/GeneratorRPG/BasicAI/Model/MapSummaryAnalysis.swift:227`, `AdventureSummaryAnalysis.swift:195`, `CharacterSummaryAnalysis.swift:165`, `Providers/TableSummaryAnalyzer.swift:54`, `Providers/PhotoSummaryAnalyzer.swift:174, 202` (only `PdfSummaryAnalysis.swift:108` uses `cleaned(_:title:)`)
- **Action:** Route every analyzer's tags through `cleaned(_:title:)`.
- **Severity:** Medium · **Confidence:** Verified

### 5.43 Map Lows (grouped)
- **Location:** `Modules/MapRPG/Controller/EditController+PinsAndGrid.swift:43-63`, `Map/MapEditController+Pins.swift:118-120` (cascade without `occupied:`); `Controller/ExportController.swift:74-81`, `Controller/GameController+Metadata.swift:312-319` (Save Game keeps session-only `healthPercent`/`isHighlighted`); `Controller/GameController+Sync.swift:64-73` (live-state diff compares memory-only `mapId`); `Map/MapEditor.swift:314-338` (mixed drop saves twice)
- **Severity:** Low · **Confidence:** Verified / Likely

### 5.44 Character and Dice Lows (grouped)
- **Location:** `Modules/CharacterRPG/Controller/GameController.swift:262-282` (battle clones leave their game dice); `Modules/DiceRPG/Controller/GameController.swift:297-298` (a linked value of 0 is ignored); `Modules/DiceRPG/Controller/GameController+DiceResult.swift:69-79, 226-249` (d100 pairing after reorder)
- **Severity:** Low · **Confidence:** Likely

### 5.45 Intent and setup twin drift (grouped)
- **Location:** `Modules/AdventureRPG/Intent/SearchAdventuresIntent.swift:25-30`; `Modules/DiceRPG/Intent/RollSpecificDiceIntent.swift:76-96` (RollDiceAgain); `Modules/RolePlayGameKit/Intent/SearchInAppIntent.swift:28`; `Modules/GameRPG/Intent/GameIntents.swift:165-167, 202-206` (Join while a start is in flight); `Modules/GameRPG/SetupViews/SelectedPlayerView.swift:76-78`; `SetupViews/PlayerStartView.swift:57, 100-110`, `MasterStartView.swift:74-78` (overlapping `gameModus` writes, tip donated before the join succeeds)
- **Action:** Match the sibling that already does it right.
- **Severity:** Low · **Confidence:** Verified / Likely

### 5.46 Core edit and menu Lows (grouped)
- **Location:** `Modules/CoreRPG/Controllable/EditControllable.swift:104-112` (untrimmed compare); `Controllable/SearchControllable+Inspector.swift:153-170` (`entry.id` vs `memberRowIds()`); `ScenesManager/ScenesManager.swift:229-242, 400-421` (Space viewer reveal dropped while opening); `Menu/UndoButton.swift:19` (uppercase "Z"); `Modules/GameRPG/BattleRound/BattleRoundSettingsView.swift:178-183` (removing a pattern does not re-resolve); `Modules/CoreRPG/EntryEditor/EntryEditorContent.swift:42-53` (backdrop tap discards unsaved typing)
- **Severity:** Low · **Confidence:** Verified / Likely / Unverified

### 5.47 Generator, Photo and PDF Lows (grouped)
- **Location:** `Modules/GeneratorRPG/BasicAI/Model/CharacterSummaryAnalysis.swift:180, 199` (race/class fallback English except German); `Modules/GeneratorRPG/Model/GeneratorModel.swift:175-177` (filter ignores entries); `Modules/PhotoRPG/Root/PhotoRootModel+PhotoAccess.swift:79-100` (single-photo analysis has no download path); `Modules/PdfRPG/Root/ViewerRootView.swift:95-106` (endless spinner without a file)
- **Severity:** Low · **Confidence:** Verified / Likely

### 5.48 3D table and weather rendering Lows (grouped)
- **Location:** `Modules/GameRPG/Table3D/GameDie3.swift` (no `SpatialAudioComponent`); `Table3D/GameTableEntities.swift:84` (iOS `cgImage` nil for CIImage-backed images); `Modules/WeatherRPG/Weather/Lightning.swift:111-134` (the "same bolt" depends on frame rate); `Weather/LightningView.swift:77-79, 162-173` (`.periodic(from: .now)` rebuilt per body); `View/WeatherStormEditor.swift:26-29` (rain direction arrow inverted)
- **Severity:** Low · **Confidence:** Verified / Likely / Unverified

### 5.49 The Journal ledger can forget a committed upload when a stale snapshot is reconciled after it
- **Location:** `Modules/GameRPG/SharePlay/SharePlayJournalLedger.swift:145-151`
- **Action:** Drop a publication only when its attachment was seen in an earlier snapshot.
- **Severity:** Low · **Confidence:** Unverified (system ordering)

### 5.50 tvOS controls that do nothing
- **Location:** `Modules/CoreRPG/Sheet/SheetEntryRowViews.swift:290-338` (popover compiled out); `Modules/CoreRPG/FileViews/ExportProgressPanelView.swift:76-93, 158-178` (`.fileMover` compiled out, OK stays disabled)
- **Action:** Hide on tvOS or give them a tvOS path.
- **Severity:** Low · **Confidence:** Unverified (reachability)

---

## 6. Security

### 6.1 Foundry document, entry and pin names are not link-neutralised
- **Location:** `Modules/RolePlayGameKit/Import/Foundry/FoundryVTTDomainMapper+SharedHelpers.swift:68`; entry names in `+Documents.swift:91, 172, 249-251`, `+JournalAndChat.swift:34-146`; pin names in `+Scenes.swift:165`
- **What:** Audit 29 §6.1 decided names are inert text, but only Rule names go through `inertText`; names render through markdown.
- **Why:** An imported archive can put live web or `RPG://` links into item and entry names.
- **Action:** Use `inertText` for every name.
- **Severity:** Medium · **Confidence:** Verified

### 6.2 The round announcement names a hidden attacker on the game master's screen
- **Location:** `Modules/GameRPG/GameViews/BattleRoundGameChrome.swift:51-53` (header and Siri already filter); `Modules/GameRPG/BattleRound/BattleRoundCounterView.swift:19-33`
- **Why:** "Hide Hidden Attackers" exists for a GM screen the table can see.
- **Action:** Use `activeAttackerName(hidingPins:)`.
- **Severity:** Medium · **Confidence:** Verified

### 6.3 Unmanifested JSON discovery has no collection-count cap
- **Location:** `Modules/CoreRPG/Foundry/FoundryVTTDecoder.swift:340-359`
- **Action:** Call `checkSpecCount` there.
- **Severity:** Low · **Confidence:** Verified

---

## 7. Performance

### 7.1 Statistics load every event of the whole history at launch and at every game end
- **Location:** `Modules/GameRPG/Statistics/Model/GameStatisticsModel.swift:73-89, 470-505`; `Controller/GameStatisticsDataController+Fetch.swift:11-54`
- **Action:** Aggregate fetches, or fold finished sessions into counters.
- **Severity:** Medium · **Confidence:** Likely

### 7.2 Level and party parsing compiles dozens of regexes per adventure on the main actor
- **Location:** `Modules/CoreRPG/Model/AdventurePartyFacts.swift:82-115, 152-202`; `Modules/CoreRPG/Model/LevelSearch.swift:100-105, 228-233`; `Modules/GeneratorRPG/BasicAI/Providers/AdventureSummaryAnalyzer.swift:30, 48`; `Model/AdventureSummaryAnalysis.swift:193, 220-228`
- **Action:** Static regexes, a levels-only entry point, and the analysis parse `@concurrent`.
- **Severity:** Medium · **Confidence:** Likely

### 7.3 Main-actor image work
- **Location:** `Modules/GameRPG/Table3D/GameTableEntities.swift:33-95` (board texture conversion up to 4096 px); `Modules/PhotoRPG/Controller/EditController.swift:133-144` (macOS JPEG encode)
- **Action:** Move the decode/orientation bake into the `@concurrent` renderer; use `encodedJPEG` on macOS too.
- **Severity:** Medium · **Confidence:** Verified / Likely

### 7.4 PDF: batch extraction downloads every evicted PDF; the thumbnail sidebar renders all pages
- **Location:** `Modules/PdfRPG/Controller/ItemController.swift:40-62` (Photo twin skips placeholders); `Modules/PdfRPG/Pdf/PdfContentView.swift:86-117`; `Modules/PdfRPG/Pdf/PdfBookmarkPage.swift:16-27`
- **Action:** Skip non-local PDFs in batch mode; let `PDFThumbnailView` scroll itself; look up only the target page label.
- **Severity:** Medium · **Confidence:** Likely

### 7.5 Import review rebuilds the shown `SheetRootModel` on any decision change in any item
- **Location:** `Modules/CoreRPG/FileViews/ImportReviewSheetDetailView.swift:60-62, 103-133`; `FileViews/ImportReviewModels.swift:102-112`
- **Action:** Key the rebuild on the shown item's decisions; keep the signature in the model.
- **Severity:** Medium · **Confidence:** Verified (cost)

### 7.6 `adventureLinkReference` rebuilds the auxiliary-id set for every Adventure child
- **Location:** `Modules/RolePlayGameKit/Import/Foundry/FoundryVTTDomainMapper+Documents.swift:270`
- **Action:** Compute it once before the loop.
- **Severity:** Medium · **Confidence:** Verified

### 7.7 The content widget snapshot rewrites defaults and reloads timelines on every publish
- **Location:** `Modules/CoreRPG/Widget/ContentWidgetSnapshot.swift:50-68`
- **Action:** Return early when the snapshot is unchanged.
- **Severity:** Medium · **Confidence:** Likely

### 7.8 Per-frame allocations (grouped)
- **Location:** `Modules/GameRPG/Table3D/GameDieSupport.swift:54-75` (computed `PoolDieLookup.types` array per lookup); `Modules/WeatherRPG/Weather3D/WeatherTableEffect.swift:156-185` (material and entities per strike); `Modules/WeatherRPG/Weather/CloudsView.swift:46` (string per cloud per frame); `Modules/GameRPG/Table3D/TableScaleGestureController.swift:18, 53-58` (observed per-hand-frame fields)
- **Action:** Static tables, reuse entities, precompute ids, `@ObservationIgnored`.
- **Severity:** Medium · **Confidence:** Verified / Likely

### 7.9 Small performance Lows (grouped)
- **Location:** `Modules/CoreRPG/Files/CloudDocumentController.swift:213-238` (root folder listing never used); `Controllable/ImageCacheControllable.swift:338-404` (LRU ignores reads); `Modules/GameRPG/Table3D/GameTableModel+MapSync.swift:86, 178` (photo-less maps reload on every update); `Modules/TableRPG/Controller/SheetController.swift:69-145` (info logs per refresh); `Modules/CharacterRPG/Model/ValueModel+VersionDigest.swift` (localized titles rebuilt per call); `Modules/CoreRPG/Persistence/CloudKitCoreDataPersistenceController.swift:62, 162` (history tracker for in-memory stores)
- **Severity:** Low · **Confidence:** Likely

---

## 8. SwiftUI / UI

### 8.1 Reduce Motion and Dim Flashing Lights gaps
- **Location:** `Modules/WeatherRPG/Weather3D/WeatherTableEffect.swift:250-309`, `Weather3D/WeatherSceneConfiguration.swift:84` (3D clouds keep fading, stars twinkle; the 2D twin pauses); `Modules/TableRPG/View/TableGenerationHeaderView.swift`, `Modules/TableRPG/View/DetailListView.swift`, `Modules/WeatherRPG/View/WeatherPhotoEditor.swift` (`withAnimation` without `reduceMotion`)
- **Severity:** Medium · **Confidence:** Verified

### 8.2 View logic that belongs in models
- **Location:** `Modules/GameRPG/SetupViews/ImportRouteDestinationView.swift:36-56`; `GameViews/IOSGameSidebarMenu.swift:213-259`; `GameViews/GameSidebarToolbarMenu.swift:92-116`; `Modules/CoreRPG/Sheet/SheetEntryConvertToGroupView.swift:18-175`; `Modules/TableRPG/Route/TableExtractionDestination.swift:9-27`
- **Severity:** Medium · **Confidence:** Verified

### 8.3 Work and state writes in `init`/`body`
- **Location:** `Modules/CoreRPG/FileViews/SingleReviewLinkText.swift:7-10`; `EntryEditor/EntryEditorContent.swift:13`; `LGViews/DescriptionItemNewRow.swift:29-39`; `Modules/CharacterRPG/View/AdditionalEntryRow.swift:27, 83-88`
- **Severity:** Low · **Confidence:** Verified / Likely

### 8.4 Localization gaps
- **Location:** `Modules/CoreRPG/Persistence/CloudKitAccountController.swift:22-37` (keys not extracted); `Modules/GameRPG/Search/SearchListView.swift:61-65` (hard-coded DE/EN section order); `Modules/CoreRPG/Sheet/SheetEntryConvertToGroupView.swift:157-175` ("Not yet found"); `Modules/CoreRPG/Model/ValidateRepairModel.swift:10-16`
- **Severity:** Low · **Confidence:** Verified

### 8.5 Accessibility labels
- **Location:** `Modules/CoreRPG/Sheet/SheetEntryQuickEditButton.swift:21` (names the sheet, not the entry); `Modules/GameRPG/GameViews/GameMainTabToggleButtonView.swift:12` (`isMaster` unused, wrong label for players)
- **Severity:** Low · **Confidence:** Verified

### 8.6 Hard-coded padding, spacing and sizes
- **Location:** listed per module in the agent notes; main sites: `Modules/CoreRPG/Views/CloudKitSyncStatusView.swift`, `Views/GroupBoxTV.swift`, `Buttons/QuickEditor*View.swift`; `Modules/GameRPG/Browser/BrowserRowView.swift`, `SetupViews/*`, `GameViews/*`, `Table3D/GameTableSeatPanels.swift:39, 111, 259`; `Modules/SpaceRPG/Record/*`; `Modules/AudioRPG/Audio/*`; `Modules/CharacterRPG/View/CharacterAddEntryOverlay.swift`; `Modules/GeneratorRPG/View/*`; `Modules/PdfRPG/Controller/ViewController.swift:70-75`; `Modules/WeatherRPG/View/OverlayViewer.swift:20-21`
- **Action:** Default spacing/padding or `@ScaledMetric`; keep 44 pt only as a documented tap target.
- **Severity:** Low · **Confidence:** Verified

### 8.7 Toolbars as computed properties
- **Location:** `Modules/WeatherRPG/View/DetailListView.swift:35-42`; `Modules/WeatherRPG/Root/ViewerRootView.swift:46-63`
- **Action:** `ToolbarContent` structs, as the Table twin does.
- **Severity:** Low · **Confidence:** Verified

---

## 9. Dead code / duplication / refactor

### 9.1 Dead code
- **Location:**
  - `Modules/CoreRPG/Persistence/CoreDataPersistenceController.swift:77`, `CloudKitCoreDataPersistenceController.swift:106` (`privatePersistentStore`)
  - `Modules/CoreRPG/Files/FileUrlDataController+Create.swift:526-541` (`duplicate(fileUrl:for:)`, test-only, shares the file)
  - `Modules/CoreRPG/ItemList/ItemDataAccessible.swift:150-152` (`hasEntry`)
  - `Modules/CoreRPG/Model/LinkData.swift`, `Model/LinkDataModel.swift` (SwiftData model used only for its `ID`)
  - `Modules/{GameRPG/Model,MapRPG/Resources,PdfRPG/Resources}/Localization+Extensions.swift`
  - `Modules/CoreRPG/LinkRenderer/AttributedString+Link.swift`, `Text/OnboardingEmphasisAttribute.swift`
  - `Modules/GameRPG/Search/GlobalSearchModel.swift:33` (`playerMode`, test-only)
  - `Modules/GeneratorRPG/Controller/ConversationSessionModel.swift:9-40` (sampling settings, test-only)
  - `Modules/GameRPG/BattleRound/BattleRoundCounterView.swift:19-33` (`.announcement` style)
  - `Modules/CharacterRPG/Controller/GameController+Dice.swift:74-77` (`resetGameDiceId`, test-only)
  - `Modules/WeatherRPG/Weather/StormDrop.swift:20, 39` (`rotationSpeed` never applied)
- **Action:** Delete (grep `Tests/` first; remove the matching tests).
- **Severity:** Low · **Confidence:** Verified

### 9.2 Twin code that already drifted or will
- **Location:** `Modules/GameRPG/GameViews/OnlyGameView.swift:23-36`, `OnlyPlayerGameView.swift:22-36` (copies of `gameSidePanel`); round-control chrome in five GameViews files (vs `RoundGameControlStyle`); `Modules/SpaceRPG/Controller/GameController.swift:238-336` (`rebuildFileReports` copy); `Modules/GeneratorRPG/View/BatchTextSummaryExtractionView.swift:85-295` (own counters); Dice, Character, Rule and Weather routes not using `TaggedIdRoute`; seven die classes; `Modules/GameRPG/Table3D/PinPawn.swift:164, 382` (collision height twice)
- **Severity:** Low · **Confidence:** Verified

### 9.3 Empty MARK sections and stale comments
- **Location:** `Modules/CoreRPG/Foundry/FoundryVTTImportReader.swift:258-295`; `FoundrySystemPackageReader.swift:309-330`; `Modules/GameRPG/Player/PlayerNetworkController+Browser.swift:37-47`; `Modules/GameRPG/Root/GameRoot.swift:112` (no-op `@ObservationIgnored`)
- **Severity:** Low · **Confidence:** Verified

---

## 10. Cross-cutting recommendations

- **Copy before inserting into game memory.** §5.4 is the third time this class was found (audit 29 §5.1). A helper `GameMemory.insert(_:)` that always copies would end it.
- **Find links by address, not by rebuilt markdown.** §5.7 and §5.15 share one root: the code rebuilds the markdown and searches for it. Pass the scanner's real range through.
- **One "target" in every request.** Flags like `triggerSpaceAction` and `openHeaderEditor` carry no id (§5.5). Requests should carry the id they act on.
- **Sibling sweeps when fixing.** Spotlight tags (§5.18), tag rules (§5.42), readiness waits (§5.45), routes (§9.2): each fix landed in one module. When fixing one, grep the siblings.
- **Stamp async results.** §3.4 is three instances of "assign after await without checking". A small generation-token helper would cover them.

---

## 11. What was NOT audited

- `Tests/`, `Snapshots/`, `Sources/` (the app targets), SPM packages, the vendored Navigator internals and the vendored CRDT.
- Files the agents could only grep, listed in their notes: Statistics views (about 2k lines), parts of RolePlayGameKit `Route/` and `View/`, part of the GeneratorRPG views and intents, small Character and Rule view/root/route files, preview and mock data, static help pages.
- Runtime behaviour: nothing was run on a device; SharePlay, Vision Pro, Apple TV and object capture claims are traced from code.
- Localization wording, build settings, Instruments profiling.

---

## 12. Verification

The lead opened the cited lines for every High finding:

- **§3.1** — `FileBookmarkController.swift:125-164`: the three sets are cleared after `await itemController.save()`; changes added during the awaits are cleared unwritten.
- **§5.1** — `CoreDataController.swift:38-45` (flush without save), `ItemControllable.swift:227-229` (call after success), `CoreDataModel.swift:79-86` (`inFlight.withLock { $0.removeAll … }`).
- **§5.2** — `GameRoot+Stop.swift:63-98` sets only `gameConfig = .empty`; grep shows `reset(gameConfig:` only in `Tests/`.
- **§5.3** — `MapModel+Geometry.swift:36` and `:68` use `entries.first`; `MapPinPlacement.swift:38` defines `defaultRoom`.
- **§5.4** — `DiceRPG/Controller/GameController.swift:193-194` stores `model` without `copy()`.
- **§5.5** — `ItemPrimaryAction.swift:23-26` sets the Bool and returns; `DiceRPG/Root/DetailRootView.swift:17-23` rolls `model.id`.
- **§5.6** — `LevelSearch.swift:74-87`: only `found.indices` are removed; the rest is joined into `text`.
- **§5.7** — `LinkControllable.swift:247-248` → `ItemDataAccessible.swift:170-176` builds `[escapedLabel(urlName())](…)`; `String+Link.swift:8` does `range(of: url)`.
- **§5.8** — `TableGenerationController.swift:256-258` checks `selectorRange(for: $0.name)`; `FoundryVTTDomainMapper+Documents.swift:180-183` writes `"Range: …"` into `entry.content`.
- **§5.9** — `TableRPG/Controller/ExportController.swift:56-72`: `default:` only logs.
- **§5.10** — `FoundryPackageResolution.swift:295-300`: `packagedBytes` accumulates against `maximumResourceBatchSize`.
- **§5.11** — `FileUrl.swift:335-342`: `isNAT64` makes the address non-public; the comment says the embedded IPv4 is not checked.
- **§5.12** — `TextEditorLinkView.swift:63-66` (`EmptyView()` on tvOS); `TextEditModel.swift:134-137` (`resetText` from `attributedText`).
- **§5.13** — traced from the agent's file and line list; device-only, kept Likely.
