# MasterRPG Code Audit 32

Generated 2026-12-29. Snapshot of `develop` at `b45c0471d` (clean tree). Read-only audit of every module, the app and extension targets, scripts, entitlements and privacy manifests, plus a scan of the test targets: about 332k non-test Swift lines and 177k test lines.

**Method.** 36 agent scopes, five at a time: 31 module folders read file by file, one for the app targets, and four repo-wide passes (dead code and duplication, SwiftUI/concurrency patterns, tests, and the security points inside the app scope). Since the last audit (`Docu/CODE_AUDIT_31.md`) about 148k lines were added, mostly in MapRPG, GeneratorRPG and CharacterRPG.

**Builds.** Clean Debug builds for iOS, macOS, tvOS and visionOS and Release builds for iOS (device), macOS and tvOS all succeeded. Warnings: §4.

**Tests.** `-testPlan MasterRPG` on an iOS 27.3 simulator passed: 6,289 tests in 15 targets, 0 failures. The snapshot, ThreadSanitizer, visionOS, PDF-extraction and evaluation plans were not run.

**Prior audits.** Recorded decisions (won't fix, by design, user decisions) were given to every agent and are not re-reported.

**Verdict:** 0 Critical, 19 High, 99 Medium, about 226 Low (grouped). Nothing was run on a device or driven in a simulator, so behaviour claims rest on reading the code; each finding says how sure it is. The lead re-read the cited code of every High finding (§12). Medium and Low findings carry the agent's own confidence and were not re-checked.

---

## 0. Fix status

**User decisions (2026-12-30):** §4.1 one app-wide search intent. §5.16 build a Story View for Solo Game on visionOS. §5.34 light reveals the hidden rooms under lit hex cells. §5.33 single-map export stays as it is (no child maps). §6.10 the user gives the privacy policy URL (not received yet).

| § | Status | Note |
|---|---|---|
| 2 | FIXED | All quick wins. Debug print, changelog markers, verify scripts (both pass), dead files, warnings. |
| 3.1 | FIXED | One load task per photo that later callers wait for; a slower load of an older state is dropped. Tests: `CodeAudit32ConcurrencyTests` (two). |
| 3.2 | FIXED | The preview build stops between steps and in the house and important-place loops, and is not drawn. Saving still builds to the end. Test: `cancelledSettlementStops`. |
| 3.3 | FIXED | "Replace File?" is asked before the conversion. No unit test (view code); not tried in a simulator. |
| 3.4 | FIXED | `startCoMaster` waits for the running stop first. Test: `SoloGameStartTests.startDuringTeardown` (fails without the fix). |
| 4.1 | FIXED | One `.system.search` intent, `SystemSearchIntent`; the 11 module intents stay as Shortcuts actions. Built metadata has one claim per search schema. UI test `testSystemSearchShowsTheSearchTab`. Which intent Siri picks is to be tried on a device. |
| 4.2 | FIXED | The two closures are `@MainActor`, the unused line is gone. The `@Entry` warning is §7.6, the schema warning §4.1. |
| 5.1 | FIXED | A choice is offered without its own slot's earlier choice. Test: `choicePerClass`. |
| 5.2 | FIXED | OCR boxes are scaled to page points. Test: `CharacterSheetScanPairingTests`. |
| 5.3, 5.4 | FIXED | One baseline and a three-way merge (`MapExternalChange`) for everything changed outside the editor, applied on change, commit and discard. Tests: `CodeAudit32EditorTests`. Not tried with two windows in a simulator. |
| 5.5 | FIXED | `story` is copied from RoomPlan. Test: `CodeAudit32QuickWinTests.wallsFollowTheirFloor` (the RoomPlan mapping itself cannot be built in a test). |
| 5.6 | FIXED | RoomPlan's error is forwarded in both delegate paths. iOS with LiDAR only: no test, not run on a device. |
| 5.7 | FIXED | Gate openings are collected around the whole wall ring. Test: `CodeAudit32TownWallTests` (fails on the old code). |
| 5.8, 5.9 | FIXED | References need a word boundary and end the sentence or are joined on; a section name is a bare number or a section word. Tests: `AdventureGamebookTests`. |
| 5.10 | FIXED | Padding (default 0.25) and background offset are subtracted. Tests: `FoundryCodeAudit32Tests`. Not compared with a real Foundry scene export. |
| 5.11 | FIXED | No id as a name; table results are sorted by range. Test: `unnamedResults`. |
| 5.12 | FIXED | A declared `x.db` falls back to the directory `x/`; a real NeDB pack gives no rule package, so the documents become Rules. Tests: two in `FoundryVTTImportReaderTests`. |
| 5.13 | FIXED | The shared move refuses a target that the moved group holds. Test: `movingAGroupIntoItselfIsRefused`. |
| 5.14 | FIXED | A player move that opens cells sends the map state. Test: `moveOpeningCellsSendsTheMap`. |
| 5.15 | FIXED | A host who plays sees no hit points or values of foes, cannot open their sheets and never sees hidden pins. The sheet stays closed, so the foe's defense is not shown either. Tests: `hostWhoPlaysSeesNoHiddenPins`, `hostWhoPlaysSeesNoFoeValues`. |
| 5.16 | FIXED | User decision: visionOS gets a Story window. The table shows the players' view without master tools and follows the story's map changes; a seat button reopens the story. Not run on a visionOS simulator or device. |
| 5.23 | FIXED | The overview is turned as the map shows it. Test: `turnsPictures`. |
| 5.24 | FIXED | Villages without a room are left out. Test: `leavesDeletedVillagesOut`. |
| 5.25 | FIXED | A trashed map is not opened or nested on; a spot, frame or building gets a new id and a link. A trashed map at a neighbour tile is replaced by the new map, because neighbours are found by id. Test: `forgetsTrashedMaps`. |
| 5.26 | FIXED | A frame records the map that covers it exactly; only those hold smaller maps. Atlases imported before this change no longer nest new pictures. Tests: `nestsOnlyOnCoveredGround`, `saves`. |
| 5.27 | FIXED | Frame and link are written after each map. Test: `saves`. |
| 5.28 | FIXED | Going to a map the way came through records no new way back. Test: `keepsTheWayBack`. |
| 5.29 | FIXED | The file dialog has its own flag; leaving the page picker ends the picking. View only, no test; not tried in a simulator. |
| 5.30 | FIXED | The export and its folder are removed. Test: `savesScan`. |
| 5.31 | FIXED | Records are merged; a new `editedAt` stamp decides frames, links and world. Tests: `mergesChangedRecords`, `mergesUndatedRecords`. |
| 5.32 | FIXED | A duplicate gets the record with its new room ids, and links where the maps followed from the original's id; not the world membership. Test: `duplicatesTheRecord`. |
| 5.33 | WON'T FIX | User decision: keep the current behaviour. |
| 5.34 | FIXED | A hex lit by the flashlight reveals the hidden rooms on it. Test: `revealsRoomsUnderLitCells`. |
| 5.35 | FIXED | "Refresh Shared Map" no longer writes the editor's whole working copy into the game map; the commit has written the editor's fields. No test; not tried in a simulator. |
| 5.36 | FIXED | Removing a combatant passes the turn over hidden pins. Test: `removalSkipsHiddenPins`. |
| 5.37 | FIXED | A further or rewritten place is the first one of a new name. No test: the answer comes from the model. |
| 5.38 | FIXED | The place's title is asked for until there is one, and a failure that would repeat stops the run. No test: on-device model. |
| 5.39 | FIXED | The wizard builds and saves in the picked language (or the map's) and records it. Test: `ownWordsFollowThePickedLanguage`. |
| 5.40 | FIXED | Parts are trimmed to the rooms there are to hand out. Test: `partsGetRooms`. |
| 5.41 | FIXED | A further part is compared with the part before it, and may go back left on the next page. Tests: `joinsThreePages`, `joinsColumnsAcrossPages`, `lowerColumnOnNextPageIsNotJoined`. |
| 5.42 | FIXED | Table cells mend broken words like Adventure text. Test: `joinsBrokenWords`. |
| 5.43 | FIXED | The external display also follows the pin size, the map's photo file and the structure textures. Test: `followsThePinSize`. |
| 5.44 | FIXED | In flashlight mode the village relief shows what is lit; what was seen before is dimmed, the rest is left out. Tests: `flashlightTerrain`, `rememberedBuildingIsDimmed`. |
| 5.45 | FIXED | A map package too large for one network message is answered with `.failed`. No test: needs a map of about 75 MB. |
| 5.46 | FIXED | A deleted Character no longer counts as chosen on the game start views. No test: view gating. |
| 5.47 | FIXED | Choice and check ids include the option's label. Test: `twoChoicesToOneStep`. |
| 5.48 | FIXED | A duplicated story Adventure links its own copies and entries. Test: `duplicateRelinksItsOwnEntries`. |
| 5.49 | FIXED | A text box that holds story beside a stat block keeps its text and gets the link appended. Test: `storyBesideStatBlock`. |
| 5.50 | FIXED | Conditions, class restrictions and ranks read linked values by their words; a raised entry keeps its link. Test: `linkedValues`. |
| 5.51 | FIXED | A value a point pool gives does not start at the blueprint's value. Test: `poolOverBlueprint`. |
| 5.52 | FIXED | Words and fractions are left as they are by spread, pool, spend, add and point counting; an empty number counts as 0. Test: `pointsOnWords`. |
| 5.53 | FIXED | The calculator reads parentheses. `ValueEntryModelTests.notCalculable` no longer lists them as errors. Tests: `parentheses`, `brokenParentheses`. |
| 5.54 | FIXED | Locks are carried into the new run; only the model's own story is cleared or replaced (a typed one also stays on "Fit to Concept"). Tests: `locksAreCarried`, `typedStoryStays`. |
| 5.55 | FIXED | An entry without words keeps its step when a read says nothing about it. Test: `handMadeStepStays`. A hand-made sub-step under an entry that is read again is still replaced with that entry's steps. |
| 5.56 | FIXED | Level-up reading reports the failed steps. No test: same message as the generator. |
| 5.57 | FIXED | Level and body height are read whenever the number of Characters changes. No test: needs the synced store. A package that only replaces existing Characters is read at the next launch. |
| 5.58 | FIXED | A battle clone's formulas link the clone and its group copies. Test: `cloneFormulas`. |
| 5.59 | FIXED | The portrait is written to the library Character and registered; a deleted Character gets none. Test: `portraitLink`. |
| 5.60 | FIXED | Link validation assigns only what it repairs. Test: `RuleWorkflowTests` (second repair). |
| 5.61 | FIXED | Imported Tables register their Dice link. Test: `registersDiceLink`. |
| 5.62 | FIXED | The Rule version is taken from the entries' values, not their registers. Test: `versionWithEntries`; the golden value of a Rule without entries is unchanged. |
| 5.63 | FIXED | Face text is added to the entry and the face or back picture is linked. Test: `cardFaces`. Not run against a real Foundry export. |
| 5.64 | FIXED | Links, and opened VTT or gmz files, wait while an import or repair runs. No test: needs a navigator. |
| 5.65 | FIXED | A web page is not stored as the item's file: the address stays and the item is reported as failed. Test: `webPage` (the check itself). |
| 5.66 | FIXED | A forced level-up records the game copy's own before and after, and undo and redo use them. Test: `levelUpDuringGame`. |
| 5.67 | FIXED | An unset register loses against one this build cannot read. Test: `unsetLosesToUnreadable`. |
| 5.68 | FIXED | Only traits changed in the header editor are written. Test: `changedTraitsOnly`. |
| 5.69 | FIXED | The review sheet has no quick value editor. No test: view. |
| 5.70 | FIXED | An unfolded item follows the sheet's mode, and a note is a button only for the shown item. No test for the button. |
| 5.71 | FIXED | "Move into" and "Move out to" update the moved group like the drag path. No test. |
| 5.72 | FIXED | The picker, toggle and number editors save only what differs from the last reset or save. No test: view. |
| 5.73 | FIXED | A single die tap is remembered for the value entry. No test: view. |
| 5.74 | FIXED | The copy made for a new compare value keeps the entry it rolls for. Test: `gameSessionStateAndPlayerDice`. |
| 5.75 | FIXED | Looping sounds resume after an interruption and are rebuilt after a media reset. Test: `rebuildsLoops`. Not tried with a real interruption. |
| 5.17, 5.18, 5.19 | FIXED | Covered by the merge of 5.3. Tests: `CodeAudit32EditorTests`. |
| 5.20, 5.21, 5.22 | FIXED | Edited room wins the entry lookup; pin writes go through one helper; a foreign selection is dropped. Tests: `CodeAudit32EditorTests`. |
| 5.76 | FIXED | All items but the three point-in-polygon copies, which belong to 9.3. With Reduce Motion a video map shows its still picture and keeps its sound. Textures of the app are cached purgeably; they are still drawn on the main actor. Tests: `CodeAudit32EditorTests`, `CodeAudit32MapSmallTests`. |
| 5.77 | FIXED | All items but: the point-in-polygon copies (9.3); settlement preview tiles (the saved picture needs the full tiles, which are now purgeable); `riverWidth` (read by tests). Atlas maps of a world go into the world's folder instead of a folder of their own. A cancelled preview skips its picture, not the builder. Tests: `CodeAudit32MapSmallTests`. Room scan, PDF page picker and atlas sheet not tried on a device or in the simulator. |
| 5.78 | FIXED | All items. The building layout comment is corrected; the layout itself is unchanged. The four story writers now fence the story; how the models answer the changed prompts was not checked. A book gives at most 200 map pictures. Tests: `CodeAudit32GeneratorSmallTests`. |
| 5.79 | FIXED | Reader coordinates start at (0,0) for every page (`PdfPageImage`), so the offset handling of the review overlay is gone. Tests: `PdfPageGeometryTests`, `MasterPdfExtraction` passed. |
| 5.80 | PARTLY | All fixed but one: whether a Solo Game records the host's Character in Statistics is left as it is (needs a decision). The debug print was already gone. The building lookup got a quick exit for far buildings instead of an index; not profiled. 83 Thai strings added (machine translated). Tests: `CodeAudit32TableSmallTests`, `BattleRoundDiceAttributionTests`, `GameScreenModelTests`, `CoMasterDirectorTests`. |
| 5.81 | FIXED | A cleared title or place name disables Create. Text moved into a Map as rooms leaves the review list. The test-only members are noted as such. Tests: `AdventureGeneratorTests`, `AdventurePdfReviewTests`; the alert and Cancel during a world save have none. |
| 5.82 | FIXED | All items. Chosen: stat blocks from a PDF are saved as monsters, filled sheets and generated Characters as Characters; items already stored keep their category. Steps are reordered with "Move Up"/"Move Down" in their context menu. The two story prompts are fenced; how the models answer them was not checked. Views not tried in a simulator. Tests: `CodeAudit32CharacterSmallTests`, `CharacterPdfImportTests`, `TablePdfImportTests`. |
| 5.83 | FIXED | All items. Universal VTT files name no length, so a grid square counts as 5 ft. Not tried with a real Foundry export. Tests: `FoundryCodeAudit32Tests`. |
| 5.84 | FIXED | All items. The header editor now scrolls on every platform but tvOS; name comparison during imports keeps normalized names instead of an index; a damaged source index is kept as `sources.damaged.json`. Views not tried in a simulator. Tests: `ExternalImportSourceRegistryTests`, `CharacterHeightTests`, `CloudDownloadAudioTests`. |
| 5.85 | FIXED | The two dead SpaceRPG files were deleted with §2. Item sounds are read memory-mapped rather than cached; `stopAll()` is removed. A texture scan reads pictures up to 2560 px. Audio output, the scan and the views were not tried. |
| 6.1 | FIXED | The fields kept in the memo count against the same total budget. Test: `FoundryTemplateDecoderTests`. |
| 6.2 | FIXED | One remembered `>` for the block openers; reference labels are read to 500 characters and the scan stops on cancel. Test: `unclosedOpeners`. |
| 6.3, 6.4 | FIXED | Every number of a step, cost and requirement is clamped when built and decoded; bonus rows with absurd amounts are not read; bonuses are added with the sheet's bounded sum. Test: `CodeAudit32CharacterSecurityTests`. |
| 6.5 | FIXED | The level is clamped where it is read and written. Test: `CodeAudit32CharacterSecurityTests`. |
| 6.6 | FIXED | Words over 40 letters stay out of the OCR vocabulary. Test: `longRunOfLetters`. |
| 6.7 | FIXED | Numbers the deriver takes from text are bounded. |
| 6.8 | FIXED | A picture over 12,000 px a side or 40 MP is skipped before its stream is copied. A stream that declares a small size and inflates far beyond it cannot be bounded with CGPDF. Test: `sizeLimit`. |
| 6.9 | FIXED | Atlas and Adventure PDF thumbnails go through `ImageDownsampler`. |
| 6.10 | OPEN | Waits for the privacy policy URL. |
| 6.11 | PARTLY | All but the macOS share extension, which needs a decision (embed it, or delete its macOS code). The StoreKit copy the tests read moved into `RolePlayGameKitTests`; the scheme's copy is left out of the framework. The verify scripts already passed. Bookmarks after a relaunch, the widget and the window width were not tried. |
| 7.1 | FIXED | Limits and cancellation checks in the grid finders, table marks, column splitting and stat icons; the grid's right edge is found in one pass. No new test. |
| 7.2 | FIXED | A room canvas is mounted only in the pass it draws in; outlines are computed once and fill paths cached. Test: `canvasPhases`. Not tried in a simulator. |
| 7.3 | FIXED | The overview picture is prepared off the main actor. No new test. |
| 7.4 | FIXED | One lighting answers for all pins; a pin write explores only when a player's light changed. Tests: `visiblePins`, `explorers`, `cacheFollowsChanges`. |
| 7.5 | PARTLY | The map caches its lighting until entries, walls, pins or size change, and the 3D table keeps the structure meshes that did not change. Lit structures (players' flashlight view) and landscape ones are still rebuilt, on the main actor. Not seen on the 3D table. |
| 7.6 | FIXED | The closure is wrapped in `SheetEntryNoteAction`, compared by item. Test: `SheetEntryNoteActionTests`. |
| 8.1 | FIXED | The step opens once. View state only, no test; not tried in a simulator. |
| 8.2 | FIXED | `MapEditorKind.isAvailable`, and the empty editor has a Close button. Test: `editorNeedsPhotoOnIOS`. Not tried in a simulator. |
| 8.3 | FIXED | The overlay takes the width its dice want, up to the width offered. Test: `cappedWidth`. Not tried in a simulator. |
| 8.4 | FIXED | The switch saves through the edit controller and marks a running game's map as not yet sent, like a photo change there. Test: `roomShownFromRow`. |
| 8.5 | FIXED | A measured run is identified by line and position. Test: `wrappedLink`. |
| 8.6 | FIXED | Escape now goes through the backdrop's question; the X button stays immediate. Not tried on a Mac. |
| 8.7 | FIXED | Closing a sheet removes only children that were presented. Test: `presentedChildrenOnly`. No deep link was run after a sheet in the app. |
| 8.8 | FIXED | The offset uses the drawn size. Test: `thumbnailIsCentred`. |
| 8.9 | FIXED | The editor's 3D view and the external display's table are silent. No test; not heard. |
| 8.10 | FIXED | A foe's damage field is always shown, also on a target of the active card. Test: `damageField`. The layout was not seen. |
| 8.11 | FIXED | "Show Map" under a Table in a Solo Game. No test; not tried. |
| 8.12 | FIXED | A video photo is shown as its poster frame. visionOS only compiles; not run. |
| 8.13 | FIXED | The player starts again when the view comes back. Not tried. |
| 8.14 | PARTLY | Row identities of the step lists (test: `identitiesFollowTheValues`), views instead of computed properties, the overlay calls. The warnings, the unused line and the download list were fixed before. `ID`/`URL` casing is left for when those types are touched; several are stored keys. |
| 9.1 | FIXED | Files and functions deleted, comments updated. |
| 9.2 | PARTLY | `standardToggleResult` deleted. The `shareResult` chain stays: the Table link controller's `toggleTextLink` reads it, so the report was wrong there. |
| 9.3 | FIXED | One `PolygonGeometry` in CoreRPG (non-zero winding, as rooms are filled on screen); the map and 3D table copies use it. The SIMD variants and the cached hex path stay. Test: `PolygonGeometryTests`. |
| 9.4 | OPEN | Waits for the user: the project rules forbid splitting Swift files with scripts. 59 sources are still over 500 lines. |
| 9.5 | FIXED | Tests: a redirect delivers the 302 and the refusal is asserted, a file URL is never requested, a public name that led to a private address delivers nothing. |
| 9.6 | FIXED | The download takes the remote addresses as a parameter; the unreachable-address test says what it checks. |
| 9.7 | FIXED | The five blank pictures and their tests are deleted (view coverage unchanged); the guard now rejects near-blank pictures (no channel 8 steps from its usual value). The snapshot plan also showed two pictures these fixes changed on purpose (widget "1 character", no "Shown" switch on a whole-map row) and one from before them (Rule steps): updated. Eight more (Character editor, map screens) were already different before the fixes and are left as they are. |
| 9.8 | FIXED | The Solo start tests use a mock listener and player store. |
| 9.9 | FIXED | `MapAtlasImportModelTests`. Writing them found a bug: an import cancelled before it began stayed at "reading". |
| 9.10 | FIXED | Dead code, never-thrown errors, unused environment values and test-only members removed; image encoding, SplitMix64, upper median, smoothstep, folded text keys, run editing and polygon helpers shared. The values of `EditMapToolBar` are all used, and `MapWallSuggester` keeps its averaging median (another result). |
| 9.11 | FIXED | The task test can fail now, `#require` instead of silent returns, the Thread Sanitizer plan sets the language, in-memory stores get no Spotlight indexer, the hung send ends with its test, shared test helpers. `RulePdfSaveTests` 95 s → 31 s (empty roots, no model calls). `MapRPGTests` measured one at a time: nothing hangs; the exhaustive generator tests (up to 350 layouts) take the time and are left. |

---

## 1. Executive summary

1. **[High] The map editor loses room text and undoes outside edits** — §5.3, §5.4. A description typed in the main window while the editor is open is overwritten by the next point edit, and Cancel erases it.
2. **[High] Flashlight hex map drops players' moves** — §5.14. After one move lights new cells the master rejects the next ones; master and players show different positions.
3. **[High] Solo Game shows the player what only a game master may see** — §5.15, §5.16. Monster hit points and sheets in the Battle Round (against the recorded decision); on visionOS the host gets the master table and no story.
4. **[High] Dragging a group row onto its own rows makes the group vanish** — §5.13. Character or Adventure values disappear; only Undo brings them back.
5. **[High] Gamebook conversion deletes story sentences and can start at a dead end** — §5.8, §5.9. "You see 2 guards." becomes a choice; a cover page takes over section 1.
6. **[High] Foundry system packages with NeDB or .db packs import no Rules** — §5.12. A regression from the fix of the last audit's §5.7.
7. **[High] Scanned character sheets pair values with the wrong labels** — §5.2. Point tolerances are applied to 0..1 coordinates.
8. **[High] Room scan: upper floors lose their walls, and a scan error loses every room** — §5.5, §5.6. Both need a LiDAR device to reproduce.
9. **[High] "Edit cover tile" on a map without a photo opens a screen that cannot be closed** — §8.2. iPhone and iPad users have to kill the app.
10. **[High] Foundry imports: table rows titled by random ids; walls and tokens offset on padded scenes** — §5.11, §5.10. Every pre-v13 roll table is affected; the offset needs one real export to confirm.

The other High findings: §5.1 A choice with one list per class excludes its own result from its options; §5.7 Town wall is built across roads next to a gate; §8.1 Step editor opened on a step cannot be left with Back; §8.3 The dice overlay can no longer scroll sideways, so the end of the dice bag is off screen.

---

## 2. Quick wins (≤30 min each)

- **Remove the temporary `print("DUO-DEBUG …")`** — `Modules/GameRPG/Root/GameRootView.swift:104`. Runs on every geometry change and is on `main` too.
- **Resolve the committed merge markers** — `CHANGELOG.md:3-7`.
- **Disable "Edit cover tile" without a photo** — `Modules/MapRPG/View/DisplayConfigEditor.swift:211-223` (§8.2).
- **Copy `CapturedRoom.Surface.story`** — `Modules/MapRPG/Scan/RoomScanPlan+RoomPlan.swift:38-53` (§5.5).
- **Open the rule step only once** — `Modules/CharacterRPG/View/CharacterRuleStepEditorView.swift:64-66` (§8.1).
- **Clear the three new source warnings** — §4.2.
- **Make the two verify scripts pass again** — stale GameRPG key "Hidden from Players"; fixed font size at `Modules/MapRPG/Map/MapPartyStandardArt.swift:234` (both `Scripts/verify_*.rb` exit 1, checked).
- **Delete the dead files** — §9.1.

---

## 3. Concurrency

No data race was found. The findings are about cancellation and ordering.

### 3.1 A structure or floor texture is lost when its load is cancelled and restarted
- **Location:** Modules/MapRPG/Map/MapStructureTextureStore.swift:73-86 (users: Modules/MapRPG/Map/MapRoomFloorLayer.swift:77-79; Modules/GameRPG/Table3D/GameTableModel+MapSync.swift:39-43, run inside the cancel-then-replace map-change and fog tasks)
- **What:** `load` marks a photo in `loadingKeys` and a second call skips it. The first call, when its task has been cancelled, returns after the await without storing the picture it just loaded.
- **Why:** Texture A is still downloading; another texture photo arrives on the player's device (the `.task(id: keys)` restarts, or the table replaces its task). The new task skips A because `loadingKeys[A]` matches, the old task then throws A away. No one loads A again until the keys or the map change again, so walls or floors stay untextured.
- **Action:** Store a successfully loaded picture before checking cancellation (the next `load` prunes ids no longer wanted), or keep one in-flight task per photo that later callers await.
- **Severity:** Medium
- **Confidence:** Verified (code paths traced; not reproduced at run time)
- **Also seen from the 3D table (two board renders overlapping):** Modules/GameRPG/Table3D/GameTableModel+MapSync.swift:39-43, 145, 243, 269 (cancel-then-replace); the dedupe it runs into is Modules/MapRPG/Map/MapStructureTextureStore.swift:65-82 (outside this scope). Open a map with a user-photo wall or floor texture that is not cached yet and let a second sync arrive during the load (second `handleMapChange`, flashlight pin move, room reveal). The new render draws without the texture, records that signature, and the walls stay untextured until some later map sync.

### 3.2 Cancelled preview builds keep running
- **Location:** Modules/MapRPG/Generator/Settlement/MapSettlementModel.swift:103-126; MapSettlementBuilder.swift:71-90
- **What:** `settingsChanged` cancels the previous `buildTask`, but neither `MapSettlementBuilder.build` nor the renderer checks cancellation.
- **Why:** With a huge city, several quick picker changes or taps on "Another Layout" run several full builds and renders in parallel; the latest preview arrives later and memory and energy use add up.
- **Action:** Check `Task.isCancelled` between the builder steps (and inside the important-place and house loops) and before rendering.
- **Severity:** Medium
- **Confidence:** Verified for the missing check; the cost was not measured

### 3.3 A long video import hangs and is lost when the replace question comes up after the view is gone
- **Location:** Modules/PhotoRPG/Photo/InlineImporterView.swift:174-222 (with Modules/CoreRPG/FileViews/FileReplacementConfirmation.swift:46-59, 135-137)
- **What:** The unstructured `videoImportTask` outlives the importer view (nothing cancels it on disappear) and asks "Replace File?" only after the conversion, through an alert of that view.
- **Why:** Pick a video for a photo that already has a file, leave the item while it converts. The view's `onDisappear` cancel ran before any request existed, so the new `Request` has no alert to answer it; the suspended call keeps the confirmation alive, the continuation never resumes, the video is not saved and `prepared.cleanUp()` and the picked-movie folder removal never run. The user gets no message.
- **Action:** Ask about the replacement before converting, or cancel the task in `onDisappear`, or let a model own the import and the question.
- **Severity:** Medium
- **Confidence:** Likely

### 3.4 Starting a Solo Game while the last game is still tearing down gives a plain master game
- **Location:** Modules/GameRPG/Root/GameRoot+Master.swift:27-40 (teardown: Modules/GameRPG/Root/GameRoot+Stop.swift:77-79)
- **What:** `startCoMaster` checks `state == .stopped` and assigns `gameModel.coMaster` before anything awaits the in-flight stop. `performStopGame` sets `.stopped` first, then awaits `masterController.stop()` (closes connections, resets all game copies) and only then sets `coMaster = nil`. `startMaster`/`startGame` await the stop first; this entry point does not.
- **Why:** Quit a hosted game and tap "Start Solo Game" while the teardown is still in `masterController.stop()`. The old teardown clears the new `coMaster`, `startMaster` resumes and starts an ordinary master game; `startCoMaster` returns true and the "player" host sees the master screen with every hidden room and pin.
- **Action:** `await awaitInFlightStop()` at the top of `startCoMaster`, then run the guards and assign the model.
- **Severity:** Medium
- **Confidence:** Likely

---

## 4. API modernity

No GCD, `String(format:)`, `Formatter` subclass or `ObservableObject` problem was reported.

### 4.1 Eleven search intents claim the same system search schema (known design, now a build warning)
- **Location:** `@AppIntent(schema: .system.search)` on `Search<Module>Intent` in `Modules/{Adventure,Audio,Character,Dice,Map,Pdf,Photo,Rule,Space,Table,Weather}RPG/Intent/` (e.g. `Modules/AdventureRPG/Intent/SearchAdventuresIntent.swift:8`); app-level sibling `Modules/RolePlayGameKit/Intent/SearchInAppIntent.swift:15`
- **What:** The extracted metadata of the lead's iOS build shows all 11 types with schema `ShowInAppSearchResultsIntent` 1.0.0 (`system.search`), discoverable, available on every OS version. `SearchInAppIntent` uses a different schema (`system.searchInApp`, 27 only) and does not take part in the clash. Xcode 27.3 now warns "Only 1 type per app is allowed" on iOS, macOS and visionOS (9-10 lines per build, none on tvOS). Audit 31 (2026-11-30) recorded no such warning.
- **Why:** For Siri and Apple Intelligence the schema is one app-wide entry point. On iOS/macOS 26 it is the only search schema, so "Search MasterRPG for dragon" has 11 candidates and nothing determines which one is used; the person can land in the Dice or 3D Object list instead of a cross-module search. On 27 there is a correct `searchInApp` intent, but the 11 deprecated claimants are still registered beside it. `CODE_AUDIT_AppIntents` §4.1 and `AppIntents2` §4.2 accepted this overlap as the price of iOS 26 support; what is new is that the toolchain now calls it a rule violation.
- **Action:** Remove the schema macro from the 11 per-module intents (keep them as ordinary search actions for Shortcuts) and add one app-level `.system.search` intent next to `SearchInAppIntent` that fills the cross-module search, for OS 26. This is the pattern already used for `.system.open` (one claimant). Needs a user decision because it changes an accepted design; verify with the metadata (one `system.search` entry) and on a device.
- **Severity:** Medium
- **Confidence:** Verified (warning and metadata) / Unverified (which intent Siri picks)

### 4.2 New compiler warnings (the last audit had none)
- **Location:** `Modules/MapRPG/Map/MapPlaceCalloutLayer.swift:50`, `Modules/GameRPG/Table3D/GameTableCalloutViews.swift:23`, `Modules/MapRPG/Drilldown/MapDrilldownSources.swift:137`; see also 4.1 and §7 (`@Entry`)
- **What:** Clean builds of all four platforms emit: two "converting non-Sendable function value to '@MainActor @Sendable () -> Void'" (closure literals in a ternary inside main-actor code), one never-used `record` (left behind when its body moved into a shared function, not a bug), the `@Entry` closure warning and the App Intents schema warning.
- **Why:** The two closure warnings are harmless today but hide real concurrency warnings when they appear.
- **Action:** Mark the two closures `@MainActor`; delete the unused line.
- **Severity:** Low
- **Confidence:** Verified (warnings read from the build logs; the closures judged harmless by the pattern sweep)

---

## 5. Bugs / logic errors

High findings first, then Medium by area, then the grouped small findings.

### 5.1 A choice with one list per class excludes its own result from its options
- **Location:** Modules/CharacterRPG/Generator/CharacterRuleRun.swift:283-335 (`offers(of:in:values:)`), 801-830 (`evaluated`, the result is applied at `slot.actions[0]`), 625-640 (`fits`)
- **What:** Plain choices of one value are merged into one slot. `offers` evaluates "what is held before" up to the first *active* action, but `evaluated` applies the slot's result at `actions[0]`, even when that action's condition does not hold. When the first action is inactive, the slot's own current choice counts as already held and is removed from the options.
- **Why:** "Sprache from A;B if Volk = Elf" and "Sprache from C;D if Volk = Dwarf" (the form the step reader is instructed to write), Volk = Dwarf. Roll: C. Next settle pass: offers are [D], C does not fit, re-rolled to D, then back, for 8 passes. The Picker's selection is not among its tags, and picking the other option is immediately rejected by `fits` even though locked. The user cannot choose a specific value for any class but the first. Also affects creation and level-up (shared run) and `CharacterAdvisor.request`.
- **Action:** Evaluate the "before" values without the slot's own result (stop at `slot.actions[0]`, or skip that slot id in `evaluated`); add a test where the matching condition is not the first of the merged steps.
- **Severity:** High
- **Confidence:** Verified
- **Lead check:** Re-read `CharacterRuleRun.offers` and `evaluated`: the slot result is applied at `slot.actions[0]`, which lies inside the "before" prefix when the first action is inactive.

### 5.2 Scanned sheets are paired with point-sized tolerances on 0..1 coordinates
- **Location:** `Modules/GeneratorRPG/BasicAI/Providers/CharacterSheetGeometryReader.swift:78-83, 292-294` (root); effects in `CharacterSheetPairing.swift:176, 196, 224, 294, 513, 526` and `CharacterSheetOrdering.swift:44`
- **What:** A page without a text layer is OCRed and its pieces keep Vision's normalized rectangles (0..1), paired with `pageSize` 1x1. The pairing and ordering code adds absolute point constants (`+ 1`, `>= -1`, `midY - 1`, `heading.minY - 1`, column tolerance 14, table gap 12) that then span the whole page.
- **Why:** User runs "New Character from PDF" on a scanned sheet. (1) `abs(midY difference) <= height*0.6 + 1` is always true, so a value in another row within 30 % of the width pairs as "right of the label" with a cost near its x gap, and labels get each other's values. (2) `gap >= -1` in `mergingAdjacentLabels` accepts a partner anywhere left on the same line, so `STR:` and `DEX:` on one row merge into one label "DEX: STR:". (3) Any colon label near a value in x blocks the above/below pairing whatever its height. (4) In `prosePair`, `midY <= heading.minY - 1` matches nothing when a heading exists, so a scanned background-story page is not read as prose and its long lines are then dropped by the 10-word filter. (5) All left edges fall into one column.
- **Action:** Scale OCR rectangles to page points (page bounds size, or pixel size for an image) where they become pieces, and pass that size as `pageSize`. Add a pairing test with two rows, two labels per row, and one with a prose page. The existing mixed-pages test only asserts that page 2 yields something.
- **Severity:** High
- **Confidence:** Verified (traced by reading, not run)
- **Lead check:** Re-read `CharacterSheetGeometryReader.swift:83` (OCR pages pass `pageSize` 1x1) and the `+ 1`, `>= -1` constants in `CharacterSheetPairing.swift`.

### 5.3 Point edits write the stale editor copy of the active room back over newer text (CODE_AUDIT_31 §5.23 only partly fixed)
- **Location:** Modules/MapRPG/Map/MapEditController+Rooms.swift:63 (`commitEntryCoordinates`), :118 (`applyPencilRoom`), :242 (`releaseAction`); Modules/MapRPG/Map/MapEditController+Boundary.swift:53
- **What:** §5.23 made `flush(_:into:)` write only outline and visibility, but these four paths still assign the whole `editEntries` entry (name, content, texture, height) into the working copy. `editEntries` is not refreshed after an external change; `mergeExternalEntries` updates only `workingCopy`.
- **Why:** macOS/visionOS. Select a room in the map editor, type its description in the main window's entry editor, then drag, add or remove a needle, tap a new point, draw with the pencil or move a max-size slider. The working copy gets the old (often empty) text again and the next commit (at most 30 s) stores it. The description is lost.
- **Action:** Route all four through one "write outline only" helper (as `flush` does), or refresh `editEntries` from the merged working copy after every external merge. Add a test that does a needle commit after an external text edit.
- **Severity:** High
- **Confidence:** Verified
- **Lead check:** Re-read `MapEditController+Rooms.swift` (`applyPencilRoom`, `releaseAction`), `+Tile.swift:36-42` (`write` assigns the whole entry) and `MapEditorSession+Content.swift:43-45` (the edited room keeps the old editor copy on an external change).

### 5.4 Cancel and Undo restore room names, texts and whole rooms that the editor did not change
- **Location:** Modules/MapRPG/Map/MapEditController.swift:73-83 (`discardChanges`), :110-117 (`applyEditorFields`), :188-233 (`restore`)
- **What:** `discardChanges` assigns `mapAtOpen.entries` and `mapPins` wholesale; undo/redo replace the working copy with a full map snapshot taken before any external merge. Entries include name and content, which the editor does not own.
- **Why:** (1) Open the editor, type a room description (or add a room or link) in the main window, press Cancel: it is erased, even when nothing was changed in the editor (`hasSameEditorFields` differs only because of the outside edit). (2) Draw a point, type a description outside, press Undo: the old text returns and the next commit stores it. (3) With the editor open during a game, Cancel also puts back the reveal/door/light states and pin positions from when the editor was opened. The §5.22 test only renames the map, so it does not cover this.
- **Action:** Cancel and undo should apply per-entry, per-field deltas (only what the editor changed), keeping current name/content, externally added entries and live state.
- **Severity:** High
- **Confidence:** Verified
- **Lead check:** Re-read `MapEditController.swift:73-83` and `:110-117`: `applyEditorFields` assigns `entries` and `mapPins` of the map at open wholesale.

### 5.5 Upper-floor walls, doors and windows are drawn on the wrong floor
- **Location:** Modules/MapRPG/Scan/RoomScanPlan+RoomPlan.swift:38-53; Modules/MapRPG/Scan/RoomScanPlan.swift:231-244
- **What:** `surface(_:kind:)` never copies `CapturedRoom.Surface.story` (it exists in the SDK), so every scanned surface has `story == nil`. `stories(of:)` then takes the first room whose x/z outline contains the surface's middle, ignoring height.
- **Why:** Scan the ground floor and the floor above. The rooms overlap in x/z, so upper walls resolve to the ground-floor room (first in the list): they are laid over the ground floor, and the upper rooms, placed beside it, stand without walls. The test `floorsBesideEachOther` checks only room outlines, so it passes anyway.
- **Action:** Set `story: surface.story` in the RoomPlan mapping; keep the outline lookup only as fallback. Extend the test to assert that wall pieces of story 1 lie beside those of story 0.
- **Severity:** High
- **Confidence:** Verified
- **Lead check:** Re-read `RoomScanPlan+RoomPlan.swift:38-53`: the `Surface` is built without `story`; `RoomScanPlan.swift:231-244` then falls back to the first outline that contains the middle.

### 5.6 A scan error leaves the scanner stuck and loses all scanned rooms
- **Location:** Modules/MapRPG/Scan/RoomScanSession.swift:147-176 (also 58-62)
- **What:** `captureView(shouldPresent:error:)` returns `false` on an error, after which `didPresent` is never called, and `captureSession(_:didEndWith:error:)` is not implemented. Nothing tells the session about the failure, and `.processing` has no deadline (only `.building` does).
- **Why:** RoomPlan ends the session with an error (scene size limit, world tracking lost, device too hot). The UI stays on "Finish Room"; tapping it sets `.processing` and stops an already stopped session, so the spinner never ends. The only way out is Cancel, which discards every room scanned before.
- **Action:** Forward the error (from `shouldPresent` or `didEndWith`) to `roomFailed(_:)`, so the failure alert appears and `recoverFromFailure` keeps the earlier rooms.
- **Severity:** High
- **Confidence:** Likely (code path verified; that RoomPlan reports these errors through these two callbacks is taken from its documentation)
- **Lead check:** Re-read `RoomScanSession.swift:147-176`: `shouldPresent` returns `false` on an error and no `didEndWith` exists. That RoomPlan reports these errors there was not re-checked (Likely).

### 5.7 Town wall is built across roads next to a gate
- **Location:** Modules/MapRPG/Generator/Settlement/MapSettlementBuilder.swift:208-275
- **What:** Road openings are computed per wall side (48 sides) and clipped to that side. The part of an opening that reaches past a corner is not carried to the neighbouring side, which is then walled over its full length.
- **Why:** Small walled village: the perimeter is about 3,570 px, a side about 74 px (7.4 m); a main road's opening is `4.4 + 2 x 1.5 = 7.4 m`, as long as a whole side. Any crossing not near the middle of a side spills over; with a 4.4 m road, roughly 6 of 10 gates get wall across part of the road. The tower at the clipped end (`along(0)`/`along(1)`) and the narrowed gatehouse also stand in the road. Cities are hit less often (sides 19-43 m).
- **Action:** Collect openings in arc length over the whole closed ring (all sides), merge them with wrap-around, then cut every side against that list.
- **Severity:** High
- **Confidence:** Verified (traced arithmetic; not rendered)
- **Lead check:** Re-read `MapSettlementBuilder.swift:208-275`: openings are clamped to 0...1 of one side and never carried to the next. The share of affected gates is the agent's arithmetic, not re-run.

### 5.8 Gamebook conversion turns ordinary sentences into choices and removes them from the story
- **Location:** Modules/AdventureRPG/CoMaster/AdventureGamebook.swift:58-82, 93-104
- **What:** The reference pattern has no word boundaries and accepts a bare "see", "siehe", "go to", "turn to" followed by any 1-4 digits. A sentence whose matches all name existing section numbers is removed from the section text and replaced by a choice.
- **Why:** In a detected gamebook (10 or more numbered sections), "You see 2 guards." removes the sentence and adds a choice "You guards" leading to section 2; "You return to 3 old friends." matches "turn to 3"; "see 3d6" matches "see 3". A keyed dungeon with numbered headings and "(see 3)" cross references can also pass the detection and be rewritten. The import saves the altered text; only the PDF still has the original.
- **Action:** Require a word boundary before the verb and that the number is followed by punctuation or end of sentence (not a noun or "d6"); require a section word (section, Abschnitt, §) or an arrow for the weak forms "see/siehe".
- **Severity:** High
- **Confidence:** Verified
- **Lead check:** Re-read the pattern in `AdventureGamebook.swift`: no word boundary, bare `see`/`siehe`, any 1-4 digits.

### 5.9 An untitled "Page N" entry is taken for gamebook section N
- **Location:** Modules/AdventureRPG/CoMaster/AdventureGamebook.swift:19-22, 46-53, 58-61 (with the fallback name from Root/AdventureRootModel+PdfImport.swift:92-96)
- **What:** `sectionNumber` accepts any word before the number, so the generated name of an untitled section ("Page 1", "Seite 3"), or a link-only entry such as "Level 1" or "Room 2", counts as a numbered section. The first entry with a number claims it.
- **Why:** A gamebook PDF whose cover or title page has text but no title yields entry "Page 1" before section "1". Every "turn to 1" then points at the cover, no "Begin the adventure" link is added (the first entry "has a number"), and the Co-Master game starts on the cover with no choice, so it starts at an ending.
- **Action:** Accept only a bare number or a known section word (Section, Paragraph, Abschnitt, §); exclude the "Page N" fallback names and link-only drafts (no `sectionIndex`) from the numbering.
- **Severity:** High
- **Confidence:** Verified
- **Lead check:** Re-read `sectionNumber` (accepts any word before the number) and `AdventureRootModel+PdfImport.swift:93-94` (the cover section is emptied of its title and becomes "Page N").

### 5.10 Foundry scene import ignores scene padding: walls and tokens are shifted against the map picture
- **Location:** Modules/RolePlayGameKit/Import/Foundry/FoundryVTTDomainMapper+Scenes.swift:152-198 (tokenPin), 200-295 (mapWall); FoundryVTTDomainMapper+SceneDocuments.swift:45-83, 172-225; FoundryVTTDomainMapper.swift:76-91 (sceneGeometry)
- **What:** Token `x`/`y` and wall `c` are taken verbatim as map coordinates. Map width/height are the scene's width/height (the picture), and neither `padding` nor the background offset (`background.offsetX/offsetY`, legacy `shiftX/shiftY`) is read anywhere in the decoder, sanitizer, bridge module or mapper.
- **Why:** Foundry stores placeable coordinates in canvas space, where the scene rectangle starts at (sceneX, sceneY) = padding rounded up to whole grid cells (default padding 0.25). A 4000x3000 scene with a 100 px grid puts every wall and token 1000 px right and 800 px down of its place in the picture, partly outside the map. The Universal VTT twin (`point - mapOrigin`) produces picture-relative coordinates, so the map model expects that. The geometry tests use padding-free fixtures.
- **Action:** Compute the scene-rectangle origin as Foundry does (grid-aligned padding minus background offset, padding default 0.25 when absent) and subtract it from token centres and wall endpoints; add a fixture with padding. Check one real scene export first.
- **Severity:** High
- **Confidence:** Likely (code path verified; the coordinate convention is from Foundry's SceneDimensions API docs, which define sceneX/sceneY as the scene rectangle's position inside the larger canvas; no real export was available in the repo)
- **Lead check:** No `padding`, `offsetX` or `shiftX` is read in the scene mapper files. The Foundry coordinate convention was not checked against a real export (Likely).

### 5.11 Roll table results, combatants, chat messages and ambient sounds without a name show Foundry's random id
- **Location:** Modules/RolePlayGameKit/Import/Foundry/FoundryVTTDomainMapper+Documents.swift:124-150 (mapRollTable); +JournalAndChat.swift:76-84 (combatant), 134-148 (chat speaker fallback); +Scenes.swift:52-60 (ambient sound, filename fallback is dead). The fallback that feeds them is Modules/CoreRPG/Foundry/FoundryVTTDocumentDecoder.swift:229 (`name ?? documentId`) and the sort at :221/:361.
- **What:** A TableResult before Foundry v13 has `text` but no `name`, so the decoder's name is the 16-character document id and the mapper copies it into `entry.name`. Results also carry no `sort`, so they are ordered by that random id instead of by range.
- **Why:** Import any v11/v12 RollTable. Every row is titled like "kJ3xQ9...", rows are shuffled, and `TableGenerationOutcomeText.writerText` returns "<random id>: <result text>" to the outcome writer. AmbientSound has no name field at all, so its link label is always the id.
- **Action:** In the mapper (or decoder) treat a missing `name` as empty: leave table entry names empty (or use `text` for document results), sort results by `range[0]`, use the file name for sounds, and a neutral label for combatants and messages.
- **Severity:** High
- **Confidence:** Verified (decoder, mapper and outcome text read; the CoreRPG fixture `results: [{_id: "rain", text: "Rain"}]` has no name either)
- **Lead check:** Re-read `FoundryVTTDocumentDecoder.swift:229` (`name ?? documentId`).

### 5.12 System packages with NeDB or ".db"-declared packs now import no Rules (regression from audit 31 §5.7)
- **Location:** Modules/CoreRPG/Foundry/FoundrySystemPackageReader.swift:130-156; twin Modules/CoreRPG/Foundry/FoundryVTTDecoder.swift:275-298 (declared path used as is); effect in Modules/RolePlayGameKit/Import/Foundry/FoundryVTTDomainMapper+Documents.swift:26-27, 136 and +SharedHelpers.swift:126, 157
- **What:** A pack whose declared path holds no LevelDB files is now skipped, so the reader returns a non-nil rule package with those packs (possibly all) missing. The mapper creates generic Item Rules only when `rulePackage == nil`, and builds system Rules only from the rule package's compendiums.
- **Why:** A v10 system ZIP (`"path":"packs/spells.db","type":"Item"`, NeDB file): the world reader decodes the documents, the system reader skips every pack, and the Rules import yields an empty system folder and no Rules (before the fix the reader threw and the per-document fallback created them). The same happens for a v11+ system that still declares `packs/spells.db` but ships the LevelDB directory `packs/spells/` (Foundry accepts that form); there the world reader also reports a false "missing-collection" and re-discovers the directory with the folder name as id, label and type hint. A package with mixed packs loses the Rules of the skipped ones.
- **Action:** In both readers, fall back from `x.db` to the directory `x/` when the file is absent. For a real NeDB file in the system reader, turn its lines into records for the compendium decoder, or return no rule package when a pack that exists in another form cannot be decoded (or make the mapper's Item fallback per pack). Extend `systemWithMissingPackKeepsRulePackage` with both shapes and assert the mapped Rules.
- **Severity:** High
- **Confidence:** Verified (NeDB); Likely (v11+ `.db` declaration with a directory)
- **Lead check:** Re-read `FoundrySystemPackageReader.swift:130-165` (a missing pack is skipped, the package stays non-nil) and the `rulePackage == nil` gates in the domain mapper.

### 5.13 Dropping a group row on one of its own rows moves the group into itself
- **Location:** Modules/CoreRPG/ItemList/EntryDataEditable.swift:380-398; Modules/CoreRPG/Sheet/SheetRootModel+ContextMenu.swift:123-135
- **What:** `move(itemId:entryId:into:)` and `handleDrop` never check whether the target item is the moved entry's own group (or a group inside it). The entry that stands for the group leaves the host and is appended to the group itself; `didMoveEntry` then sets `group.groupId` to the group's own id.
- **Why:** Character or Adventure editor, expand a group, drag the group row onto one of the rows shown under it (easy to do when trying to move it one place down). `droppedItem.itemId` (host) differs from the target's (group), so it is a cross-item move; `EditController.canMoveEntry` of CharacterRPG returns true because both resolve to the same Character, Adventure uses the `true` default. The group and all its values disappear from the sheet and are reachable from nowhere; only Undo brings them back. `repairGroupItemConstraints` sees the group as its own owner and leaves it that way.
- **Action:** In the shared move, refuse when the target is the moved entry's group or any group reachable from it (walk the entries' `groupItemId` with a visited set). Put it in the move itself, not in `canMoveEntry`, which CharacterRPG overrides. Add a test.
- **Severity:** High
- **Confidence:** Verified (by code reading)
- **Lead check:** Re-read `EntryDataEditable.move(itemId:entryId:into:)` (no self-group check) and `EditController+ValueOwnership.canMoveEntry` (same Character returns `true`).

### 5.14 Flashlight hex map: a player's next moves are rejected by the master after their light opens cells
- **Location:** Modules/GameRPG/Controller/MasterController+MapMessages.swift:87-136 (player `.mapPin` branch; nothing is sent unless `syncResult.healthChanged`, line 113)
- **What:** Applying a player's pin move runs `MapModel.exploreByLight()`, which on a hex map with the flashlight mode on sets `isShown` on newly lit cells. Entry `isShown` is part of the map's content version (`CanonicalMapEntry`), but the master sends neither content nor map state after a player move, so players keep the old content version.
- **Why:** Game master starts a game on a landscape (hex) map, turns the flashlight mode on, and does nothing else. A player moves into dark ground: the master applies it and its content version changes. The player moves again: `updatePinIfCurrentGeneration` fails `isCurrentGeneration` and the move is dropped on the master, while the group event is still relayed (`mayRelay` checks no generation) and the other players, equally stale, apply it. Master and players now show different pin positions and lit cells; the newer local timestamp keeps the player's position even when the master's next state arrives. Light switch requests (`applyLightSwitch`) and pointer moves of players are refused the same way, and newly opened cells stay without name and text on players until the game master sends something.
- **Action:** In the player-move branch, detect that the move changed the map's content version or live state (compare before and after), and if so send the map state when `mayShareMapState` allows it, as `applyObserverPinMove` and `applyPlayerLightSwitch` already do (`send()` then pushes the content first via `sendMapContentIfChanged`). Add a flow test: flashlight on a hex map, two consecutive player moves, both accepted.
- **Severity:** High
- **Confidence:** Verified (traced in code, not run)
- **Lead check:** Re-read `MasterController+MapMessages.swift:87-136` (nothing sent unless health changed) and `MapUpdatePayload.swift:152-188` (`isShown` is part of the content version).

### 5.15 Solo Game host (player view) sees and edits monster Hit Points and every monster value in the Battle Round
- **Location:** Modules/GameRPG/BattleRound/BattleParticipantColumn.swift:129-155 (HP line, attacker and defender columns), :46-105 (avatar opens the character sheet), :249-251 (hidden-value warning); BattleAttackerConfigRows.swift:123-265 (editable HP field); BattleRoundAttackerActions.swift:18-42 (context menu "Open Character Sheet", "Choose the Hit Points value"); BattleCharacterSheetFactory.swift:15-49 (full clone sheet); BattleRoundView.swift / BattleRoundSettingsView.swift (nothing in the module knows about a Solo Game)
- **What:** No file of the Battle Round checks `root.gameModel.coMaster`. The host, who plays in the player view, gets the unrestricted game master screen: monster HP as numbers, an editable HP field, and the monster's whole character sheet. Hidden pins are listed too unless the device-wide "Hide Hidden Attackers" switch (default off) is on.
- **Why:** Recorded user decision (Docu/CoMaster_Mode_Plan.md "Fights", third and fourth round): "Monster hit points stay hidden … hit points only as the existing health bar", defense visible; the host "never sees hidden rooms or hidden pins". Start a Solo Game with a library monster that has an HP entry, start the battle, open Battle Round: "HP: 12" is under the monster, the host can open its sheet.
- **Action:** Give the battle screen a "host plays" presentation (from `gameModel.coMaster != nil`): no HP numbers or HP field for non-player combatants (health ring only), the monster sheet limited to what is meant to be visible (defense) or closed, hidden pins always left out; keep the Damage field.
- **Severity:** High
- **Confidence:** Verified (code paths); whether the user has since accepted the full view is not recorded anywhere I found
- **Lead check:** No file under `GameRPG/BattleRound` mentions `coMaster` or `isSolo`; `BattleParticipantColumn.swift` shows `HP:` with the number. The decision is in `Docu/CoMaster_Mode_Plan.md` lines 17-25.

### 5.16 Solo Game on visionOS starts a game master's table with no story
- **Location:** Modules/GameRPG/Root/GameRootView.swift:30-35; Modules/GameRPG/SetupViews/GameSetupRoleContent.swift:20-27 (role offered for `!os(tvOS)`); Modules/GameRPG/SetupViews/GameSetupRole.swift:10 (all `#if !os(tvOS)`); Modules/GameRPG/CoMaster/CoMasterStoryView.swift
- **What:** The start screen offers the Solo role on visionOS (reached through RouteDestinationView `.game`), but the visionOS game view only shows `GameTableLaunchView` and never looks at `gameModel.coMaster`. `CoMasterStoryView` and `CoMasterStoryEffectsModifier` exist only under `PlayerGameScreen`, and `GameTableModel+Viewport` deliberately leaves `solo` unset on visionOS.
- **Why:** On Apple Vision Pro: choose Solo, pick a Character, make or choose a story, start. The host, who is meant to play, gets the game master's table (all rooms and pins visible) and no story text or choice buttons, so the story cannot be played.
- **Action:** Do not offer the Solo role on visionOS (card and `CoMasterStartView`), or add a Story View window for it before offering it.
- **Severity:** High
- **Confidence:** Verified
- **Lead check:** Re-read `GameRootView.swift` (visionOS only shows `GameTableLaunchView`), `GameSetupRole.swift` (role offered everywhere but tvOS); `CoMasterStoryView` is only used by the player screen.

### 5.17 Commit and Cancel overwrite display settings and scales changed elsewhere
- **Location:** Modules/MapRPG/Map/MapEditController.swift:58-66, :110-117; Modules/MapRPG/Map/MapEditor.swift:172-181 (no `displayConfig` onChange in edit mode)
- **What:** Every commit assigns `displayConfig`, `pinScale`, `hexMapScale` and `pixelsPerMeter` from the working copy. External changes are merged only for entries and pins.
- **Why:** With the editor window open, change cover colour, border, thickness or clear the cover tile in the inspector (`DisplayConfigEditor`): the 30 s auto-commit or the checkmark reverts it. With the map editor and tile editor both open, each reverts the other's `displayConfig`.
- **Action:** Compare with `mapAtOpen` (or the last aligned values) and write only fields the editor actually changed; take newer outside values into the working copy.
- **Severity:** Medium
- **Confidence:** Verified

### 5.18 External merge reverts uncommitted texture, height, visibility and focus
- **Location:** Modules/MapRPG/Map/MapEditController+Sync.swift:28 (root: Modules/MapRPG/Model/MapEntryModel.swift `merge`, "other wins", resets `focused`/`displayState`)
- **What:** The editor merges with `MapEntryModel.merge`, which takes `textureId`, `standingHeight`, `standingBase`, `isShown`, `furnitureKind`, `roomType` from the external side and resets `focused` to false. Audit 27 §5.21 noted the dropped fields as Low (open); the editor impact is larger.
- **Why:** (1) Change a wall texture or height or a room's visibility, and before the next auto-commit something else changes the map's entries (text typed in the main window, sync, game reveal): the edit is silently reverted. (2) Long-press to focus a room: the merge after the first auto-commit clears it in the working copy, the second commit stores that, and `resetEntries` then calls `focusedMap()`, which zooms back to fit while the user is editing.
- **Action:** Three-way merge against the values at last alignment (take an external field only if it differs from the baseline); never drop `focused`/`displayState`.
- **Severity:** Medium
- **Confidence:** Verified

### 5.19 After an external change the editor canvas shows deleted rooms and hides new ones
- **Location:** Modules/MapRPG/Map/MapEditor.swift:351-355; Modules/MapRPG/Map/MapEditorSession+Content.swift:41-97
- **What:** `handleExternalEntryChange` rebuilds the displayed rooms and structures from the stored map first, then merges into the working copy, and never re-syncs the display from the working copy.
- **Why:** Delete room A and draw room B (or wall W), then an outside change arrives before the auto-commit: A reappears, B and W vanish from the canvas until the next local mutation, although the working copy is right.
- **Action:** In edit mode, merge first and then call `syncDisplayEntries(from: workingCopy)`.
- **Severity:** Medium
- **Confidence:** Verified

### 5.20 Characters dropped on the room being edited (or a newly drawn one) are not linked to it
- **Location:** Modules/MapRPG/Map/MapEditorSession+Content.swift:175-177; callers Modules/MapRPG/Map/MapEditController+Pins.swift:70, Modules/MapRPG/Map/MapEditorActionRouter.swift (`handlePinAction`, `.character`)
- **What:** `entry(for:in:)` searches only the passive room store, and `syncDisplayEntries` excludes the active entry from it. It can also hold the outline the active room had before editing.
- **Why:** Draw a room with + or the pencil, then drag a monster into it: no room is found, the pin is added but the room text gets no character link. Same for switching a pin's character visibility on.
- **Action:** Hit-test the working copy's rooms with the active `editEntries` entry substituted.
- **Severity:** Medium
- **Confidence:** Verified

### 5.21 Pins added without a usable room are stored unplaced and drawn at the top-left corner
- **Location:** Modules/MapRPG/Map/MapEditController+Pins.swift:128-139, :169-176
- **What:** With no room, `location` stays `.zero` and `pins.mapPins = copy.mapPins + pins` bypasses `MapPinPlacement.displayPins`. A first room without coordinates, or the cover-tile id as `entryId`, cascades from an empty entry at (0,0).
- **Why:** On a photo map without rooms, choose Character Pins or Photo Pins: the pins appear half off the top-left corner until a later commit triggers a pin reload (up to 30 s); earlier unplaced pins jump there too. This is the §5.21 symptom on a path it did not cover.
- **Action:** Pick the target with `MapPinPlacement.defaultRoom` and assign `displayPins(...)` to the session pins.
- **Severity:** Medium
- **Confidence:** Verified

### 5.22 Switching maps from the editor keeps the old entry selected as a phantom room
- **Location:** Modules/MapRPG/View/MapEditWindow.swift:13-15; Modules/MapRPG/Route/MapEditorRoute.swift:44; Modules/MapRPG/Map/MapEditor.swift:315-328
- **What:** A drilldown switch (back, next landscape, zoom out, frame) changes only the map id; `sheetEditorModel.entryId` keeps the old map's entry. The new editor calls `changeMap` with it and gets `.empty(foreignId)` as the entry being edited.
- **Why:** While a room or wall is selected, go to another map: room taps are disabled and every tapped point is drawn but never saved (`write` ignores unknown ids) until Next/Previous is pressed.
- **Action:** Clear `entryId` when switching, or in `prepareEditorForCurrentMap` drop an id the working copy does not contain.
- **Severity:** Medium
- **Confidence:** Verified

### 5.23 Atlas import ignores the overview Photo's rotation, so frames land in the wrong places
- **Location:** Modules/MapRPG/PictureImport/MapAtlasImportModel.swift:89-94 and 116; Modules/MapRPG/PictureImport/MapAtlasImportView.swift:212-236
- **What:** The overview is read with `fetchPhotoAnalysisImage`, which is EXIF-upright only and does not apply the Photo/map `degrees`. The match rects are saved as frames, which the editor and the peek view read as fractions of the turned canvas (`MapAreaFrameLayer`, `MapAtlasView`). Picture terrain handles this (`MapPicturePixels(degrees:)`), the atlas does not.
- **Why:** Overview map whose Photo was rotated by 90/180/270 degrees -> "Add Maps from Files" -> the review preview looks right (also unrotated), every created frame is at a wrong position and size on the map.
- **Action:** Turn the overview image by the map's recorded degrees (else the Photo's) before building the locator and showing the preview, as `MapPictureTerrainModel.create` does.
- **Severity:** Medium
- **Confidence:** Verified

### 5.24 Closer look at a hex or frame shifts village names when a village room was deleted
- **Location:** Modules/MapRPG/Drilldown/MapDrilldownSources.swift:142, 151-153, 198-233 (consumed by Modules/MapRPG/Root/MapRootModel+Landscape.swift:49-51 and 84-96)
- **What:** `source.villages` (inherited settlements) comes from every `record.villages` entry, while `placement.villages` (names, texts, anchor ids) drops entries whose room no longer exists. The two lists are matched by index. `beside()` (line 296-304) skips both together; the area path does not. Deleting a room never removes its record entry.
- **Why:** Delete one of two villages under a frame, then "Create Map..." -> the deleted village is built again and takes the other village's name, text and anchor id (so its village map link too); the remaining one gets table words. With a single deleted village it reappears under a random name.
- **Action:** Filter the villages by existing rooms once, in `villages(on:...)`, and derive both lists from that result.
- **Severity:** Medium
- **Confidence:** Verified

### 5.25 Trashed maps still count as existing in drilldown and atlas import
- **Location:** Modules/MapRPG/Drilldown/MapDrilldownModel.swift:138-140, 161-171; Modules/MapRPG/Drilldown/MapDrilldownModel+Areas.swift:43-45 and 126; Modules/MapRPG/PictureImport/MapRootModel+Atlas.swift:19-26
- **What:** Existence is `item(for:) != nil` / `itemSync != nil`; neither excludes trashed (`isHidden`) maps. Only `linkableMaps()` does.
- **Why:** Trash the maps of a bad atlas import and import again: every picture is "Same area as <trashed map>" and unchecked; checking them nests new frames on the trashed maps (unreachable once the trash is emptied). A long press or frame tap also opens a trashed map instead of offering to create one.
- **Action:** Treat hidden maps as missing in `exists`, `loadAreas` and `atlasRegions` (and give a new map a fresh id when the derived one belongs to a trashed map, as `addPictureMap` does).
- **Severity:** Medium
- **Confidence:** Verified

### 5.26 Atlas nesting assumes every linked map covers exactly its frame
- **Location:** Modules/MapRPG/PictureImport/MapRootModel+Atlas.swift:19-27; Modules/MapRPG/PictureImport/MapPictureAtlas.swift:150-168
- **What:** `atlasRegions` takes `frame.rect` as the ground of the linked map, and `steps` draws new frames on that map with coordinates relative to it. This holds only for maps the atlas import itself made.
- **Why:** A frame drawn roughly and filled with "Choose Existing Map", "From Picture or PDF" or a generated landscape (which covers a hex-like area around the frame's middle, not the frame) -> a later import of a smaller picture inside it becomes a child of that map with its frame visibly displaced.
- **Action:** Only nest under maps whose coverage is known (mark atlas-made frames), or find the new picture on the existing map's own picture with `MapPictureLocator` and use that rect.
- **Severity:** Medium
- **Confidence:** Verified

### 5.27 Atlas frames are written only after all maps are saved
- **Location:** Modules/MapRPG/PictureImport/MapRootModel+Atlas.swift:46-71
- **What:** Each map is saved (and `itemController.save()`d) in the loop, but its frame and link go onto the parent only after the whole loop.
- **Why:** App killed or crashes (memory, background termination) during a 27-map import -> the finished maps exist with no frame and no folder; importing again does not see them in `atlasRegions` and creates duplicates.
- **Action:** Write frame and link on the parent directly after each successful map save.
- **Severity:** Medium
- **Confidence:** Verified

### 5.28 "Back to the Previous Map" ping-pongs after walking to a neighbour and back
- **Location:** Modules/MapRPG/Drilldown/MapDrilldownModel.swift:347-357 (also pinch-out, MapDrilldownModel+Areas.swift:125)
- **What:** `went` overwrites `wayBack[target]` for every non-back request, and `wayBack` wins over `generation.parentMapId`.
- **Why:** Region -> hex map A -> Continue East (B) -> Continue West (A). Now `wayBack[A] = B` and `wayBack[B] = A`: Back alternates between A and B, and the region map can no longer be reached this way until relaunch.
- **Action:** Keep a navigation stack (pop when going to a map already on it), or do not record neighbour continuation as a way back to a map that already has one.
- **Severity:** Medium
- **Confidence:** Verified

### 5.29 Leaving the PDF page picker re-opens the file importer
- **Location:** Modules/MapRPG/Drilldown/MapDrilldownPictures.swift:19-42
- **What:** `isImporting` is computed as `picturing != nil && picked == nil`. Dismissing the page sheet sets only `picked = nil`; `picturing` stays. The same condition is also true while a chosen file is still being read.
- **Why:** "From Picture or PDF..." -> pick a PDF -> Cancel on the page grid -> the binding flips back to true and the file dialog is presented again.
- **Action:** Clear `model.picturing` in the sheet's `onDismiss`, and drive the importer with its own flag instead of a derived condition with a no-op setter.
- **Severity:** Medium
- **Confidence:** Likely

### 5.30 The room scan still exports a USDZ that is only deleted
- **Location:** Modules/MapRPG/Scan/RoomScanSession.swift:130-140; Modules/MapRPG/Scan/RoomScanPlan.swift:77-78
- **What:** `build(from:)` writes `Rooms.usdz`, but its only consumer (`saveScannedMap`) deletes the folder. The use was removed in commit fddb32b9b; the export stayed.
- **Why:** The export costs time and memory on a large building inside the 180 s deadline, and if it throws, the whole scan fails for a file nobody reads. A throwing export also leaves the temporary folder behind.
- **Action:** Remove the export, `modelUrl` and the folder cleanup (and adjust `MapSaveRollbackTests`).
- **Severity:** Medium
- **Confidence:** Verified

### 5.31 Merge replaces the whole mutable `generation` record (lead confirmed)
- **Location:** Modules/MapRPG/Model/MapModel+Sync.swift:152-153 (callers: Modules/CoreRPG/Controllable/ItemControllable.swift:420-434, ItemControllable+Sync.swift:24-31; mutators: Modules/MapRPG/Root/MapRootModel+World+Records.swift:31-93, Modules/MapRPG/Drilldown/MapDrilldownModel+Areas.swift:56-76)
- **What:** `merged.generation = other.generation ?? generation`, where `other` is the local/current value and `self` the fetched or imported one. The comment says "written once", but `links`, `areas` and `world` are now edited after creation, and `generatorData` has no update stamp.
- **Why:** Device A draws a frame or links a map; device B has a queued edit of the same map when the sync arrives (`keepingLocalEdit`). B's old record wins, `replaceSync` writes it back, and A's frame/link/world membership is lost on all devices. A package import that merges with an existing map that already has a record likewise drops the imported frames and links.
- **Action:** Merge the record field by field (union `links`, union `areas` by id, first non-nil `world`/`parentMapId`). Give removals of frames and links a timestamp (or a last-changed stamp on the record) so a union does not resurrect them.
- **Severity:** Medium
- **Confidence:** Verified (merge path); the sync case needs a queued edit at the moment the sync arrives

### 5.32 Duplicating a map drops hand-drawn frames, map links and the map's scale/place kinds
- **Location:** Modules/MapRPG/Model/MapModel+DataAccess.swift:26-29
- **What:** `duplicate()` leaves `generation` nil. The reason given ("the answers name the rooms by id") covers village/room entries only, not `areas`, `area:`/`hex:` links, the landscape scale or the settlement's place kinds.
- **Why:** Duplicate an atlas overview map: every frame is gone. Duplicate a World landscape (`pixelsPerMeter` 0): `MapDrilldown.scale(of:)` now reports Region. Duplicate a village: squares and other open places offer "open building", landmarks on a landscape offer "open village".
- **Action:** Copy the record, remapping entry ids with the old-to-new table of the duplicated entries; keep frames, and store the currently derived child ids as explicit links so they still open.
- **Severity:** Medium
- **Confidence:** Verified

### 5.33 Library export of a map leaves out the maps its frames and drill-down links open
- **Location:** Modules/MapRPG/Controller/ExportController.swift:88-200
- **What:** The dependency walk follows photos, textures, the scanned scene and markdown links in room text, but not `generation.links` or the maps derived from `areas`/spots.
- **Why:** Export (or share) an atlas overview or world map on its own; the recipient gets the frames and link ids but none of the closer maps, so zooming and long press lead nowhere.
- **Action:** In a non-player export add the existing targets of `links` and of every `areas` spot to `childIds` (same visited-set walk as map links). Confirm with the user if single-map export is meant to stay shallow.
- **Severity:** Medium
- **Confidence:** Verified (walk) / Likely (intent)

### 5.34 Flashlight on a hex map reveals cells but not the hidden rooms under them
- **Location:** Modules/MapRPG/Model/MapModel+Flashlight.swift:36-41 (compare MapModel+Geometry.swift:303-322 `toggle(_:in:)`)
- **What:** `exploreByLight` sets `isShown` on the cells only. A manual hex reveal also shows every room overlapping the cell; hex maps keep the room fog layer in flashlight mode (MapEditorCanvasLayers.swift:229-236).
- **Why:** Switch flashlight on for your own hex map with hidden rooms and move a player pin: the cell opens but the room on it stays fogged and its name/text stay blanked for players, although the recorded decision is "light alone decides, rooms need no manual reveal". Generated landscapes are unaffected (rooms start shown).
- **Action:** Reveal newly lit cells through the same `toggle(_:in:)` rule, or confirm with the user that hidden rooms should stay hidden (e.g. secret places on a landscape).
- **Severity:** Medium
- **Confidence:** Likely (code verified, intent open)

### 5.35 "Refresh Shared Map" writes the editor's stale working copy over the whole game map
- **Location:** Modules/MapRPG/Controller/GameController.swift:457-461 (caller Modules/MapRPG/Map/EditMapToolBarButtons.swift:715-733)
- **What:** After `commitChanges` has already written only the editor-owned fields into the game map, `refreshSharedMap` applies the entire working copy. The working copy only takes external changes to pins and entries, so flashlight, `groupsPlayerPins`, `isSceneOnTable`, walls, terrain, photo and `generation` are as of editor open.
- **Why:** Open the editor window during a game, then switch flashlight mode or the party pin from the game toolbar (or flashlight in the library detail), change a room, press Refresh Shared Map: those choices revert (flashlight memory too) and the old state is sent to the players.
- **Action:** Drop the whole-model apply (the commit already updated the game copy) or restrict it to `applyEditorFields`.
- **Severity:** Medium
- **Confidence:** Likely (code paths read; the two-window sequence not run)

### 5.36 Removing the active combatant ignores "Hide Hidden Attackers"
- **Location:** Modules/MapRPG/BattleRound/BattleRoundModel+Roster.swift:69-80 and :129; caller Modules/MapRPG/Controller/GameController+Battle.swift:280-286 (twins at :228 and :238)
- **What:** `removeCombatant` calls `advanceTurn` without `skippingPins`. "Next Turn" and "Next Round" pass `battleHiddenPinIds()`.
- **Why:** With hidden attackers left out of the list, the game master removes the active card (or the active player's pin disappears). The turn goes to a hidden attacker: no card in the list is active, and that pin is highlighted by `applyActiveBattleHighlights`.
- **Action:** Give `removeCombatant`/`dropPlayerCombatants` a `skippingPins` parameter and pass the hidden set from both GameController callers.
- **Severity:** Medium
- **Confidence:** Verified

### 5.37 An echoed outline line is accepted as the new or rewritten location
- **Location:** `Modules/GeneratorRPG/BasicAI/Providers/AdventureOutlineWriter.swift:132-148, 206-207, 227-228, 284-287, 317-365`
- **What:** The "write one more place" and "rewrite place N" prompts list the existing places in the exact `number | kind | name | summary` layout the parser accepts, and both callers take `locations.first` without checking its number or name.
- **Why:** When the small model repeats the list before (or instead of) its answer, place 1 is appended a second time, or replaces place N.
- **Action:** Take the first parsed location whose name is not already in the outline (and prefer the one with the expected number).
- **Severity:** Medium
- **Confidence:** Likely (parser path verified; how often the model echoes is not)

### 5.38 Room writer lacks two fixes its place-writer twin has
- **Location:** `Modules/GeneratorRPG/BasicAI/Providers/MapRoomWriter.swift:143-165` (compare `MapPlaceWriter.swift:111, 117-120`)
- **What:** (1) `isFirst` is cleared before the first request, so Title and Summary are asked once only. (2) A failure that every further request repeats (rate limit, unavailable, unsupported language) does not end the loop.
- **Why:** The first answer fails or omits the Title line: without Private Cloud Compute the map never gets a title or summary, although the second round runs. With a rate limit, every chunk of a 40-room map is still sent twice.
- **Action:** Ask for the place lines while `result.title == nil`; break on `AdventureWriterFailure(error).stopsTheRun`.
- **Severity:** Medium
- **Confidence:** Verified

### 5.39 The Map generator wizard writes its own words in the app language, not in the language picked for the writer
- **Location:** Modules/MapRPG/Generator/MapGeneratorModel.swift:117-144 and 172-205 (preview, create and save run without `MapGeneratorLanguage`); Modules/MapRPG/Generator/MapGeneratorResult.swift:132-135 (`ceilingLine` also formats the number with the app locale)
- **What:** `language` only reaches `writerRequest(language:)`. Fallback names and descriptions, floor labels, and the entry labels ("Inventory", "Exits", "Way in from outside", "Ceiling height") resolve with the default task-local bundle. The Adventure path (`MapRootModel+Place.swift:135-137,168`) wraps both generating and saving in `MapGeneratorLanguage.withAsync`; this wizard does not.
- **Why:** in an English app, pick German as output language: every room entry gets German model text with English "Inventory:", "Exits" and "Ceiling height:" lines, floor maps are named "... – Ground Floor", and rooms the model skipped are fully English. The same happens when drilling from a German village into a house (`MapDrilldownModel.swift:216` passes `language: "de"`, and the save closure at :109-115 passes none).
- **Action:** when the writer is used, or the wizard was opened with a map's language, build the result and save it inside `MapGeneratorLanguage.withAsync(code: language.id)` (rebuild if the picker changes), and pass that code into the saved `MapGeneratorRecord.language`. Format the ceiling height with `MapGeneratorLanguage.locale`.
- **Severity:** Medium
- **Confidence:** Verified

### 5.40 Room-count check for building parts is off by one when the main room counts as a room
- **Location:** Modules/MapRPG/Generator/MapGeneratorWing.swift:118-126 and 212-215; consumed in Modules/MapRPG/Generator/MapGeneratorProgram+Building.swift:25-31 and 86-95
- **What:** with `hubCounts`, only `roomCount - 1` rooms exist to hand out, but parts are trimmed only when `requiredRooms > roomCount`, and `requiredRooms` has already subtracted the hub. When the two are equal, one floor of one part gets no room.
- **Why:** tavern (hub is not circulation), 9 rooms, 3 floors, cellar on, U shape, arms rolling 3 and 2 floors: required = 9, rooms = 8, slot minimums sum to 9. The second arm's ground floor gets none. It then holds only the staircase, which `layoutInRow` stretches to the whole arm length (`MapGeneratorBuildingLayout.swift:67-70`), so the arm's ground floor is one large "Staircase" room; a one-floor arm would be missing altogether.
- **Action:** compare against the number of rooms really available (`roomCount - 1` when `hubCounts`), or have `requiredRooms` not subtract the hub. Add a test that sweeps shapes, room counts and floor counts and asserts every part's floor has a non-stair room.
- **Severity:** Medium
- **Confidence:** Verified (by reading; not executed)

### 5.41 A dice table continued a second time, or from a right column to the next page, loses rows
- **Location:** Modules/GeneratorRPG/BasicAI/TablePdfImport/TablePdfValidator.swift:29-66 (`merged`, `continues`)
- **What:** A joined draft keeps the `page` and `keyColumn` of its first part, and `continues` compares every further part with those. A part must be on `base.page + 1` and within 40 pt of the first part's column.
- **Why:** (a) A W100 table over three pages: part 2 joins, part 3 fails `draft.page == base.page + 1`. (b) Page 1 left column, page 2 left and then right column: the last part is compared with the left column and is not joined. (c) A table that breaks from the right column of a page to the left column of the next one is about 250 pt off and is not joined. The orphan part has no die and does not start at 1, so `table(from:)` returns nil and its rows are dropped; with a repeated die header it becomes a second half-empty table instead. Only the 2-page, same-column case is tested.
- **Action:** Keep the page, column and bounds of the last appended part on the draft and compare against those. For the next-page case, accept "previous part at the bottom, next part at the top" instead of requiring the same x. Add 3-part and right-to-left-column tests.
- **Severity:** Medium
- **Confidence:** Verified

### 5.42 Table PDF line joining drops suspended hyphens (four copies of hyphenation joining, drifted)
- **Location:** Modules/GeneratorRPG/BasicAI/TablePdfImport/TablePdfGridFinder.swift:388; TablePdfImport/TablePdfEntryFinder.swift:314; twins AdventurePdfImport/AdventureTextCleaner.swift:92-115 and Providers/PdfAnalysisTextCleaner.swift:96-110
- **What:** The two Table finders remove the line-end hyphen whenever the next line starts with a lowercase letter; they lack the conjunction check both text cleaners have, and the capitalised-compound case of `AdventureTextCleaner.joined`. `PdfAnalysisTextCleaner`'s conjunction list also lacks "bis".
- **Why:** A table cell wrapped as "Volks-" / "und Klassenbonus" becomes "Volksund Klassenbonus"; "Kultur-" / "und ..." becomes "Kulturund ..."; "Fallen-" / "Schriftrolle" becomes "Fallen- Schriftrolle".
- **Action:** Route all four through `AdventureTextCleaner.joined` (one conjunction list); add the three cases to the Table finder tests.
- **Severity:** Medium
- **Confidence:** Verified

### 5.43 External display table follows only part of what it draws
- **Location:** Modules/GameRPG/Table3D/GameTableModel+ExternalDisplay.swift:19-104; Modules/GameRPG/Controller/PlayerController+Photo.swift:27 (texture arrival reaches `gameTableModel` only)
- **What:** `ExternalDisplayState` has no `pinScale` and nothing about whether photo or texture files have arrived, and no controller refreshes this table otherwise.
- **Why:** (1) The game master moves the toolbar's pin size slider: the main table resizes its pins, the external 3D table keeps the old size until a pin changes. (2) On a player device a structure texture that arrives after the map is never loaded on the external table. (3) A map photo whose metadata is known before its bytes leaves the external board empty, because version and degrees do not change when the bytes land.
- **Action:** Add `pinScale`, the texture store keys (`MapStructureTextureStore.keys`) and the map photo's file state (as in `PinPhotoLoadAttempt`) to the observed state.
- **Severity:** Medium
- **Confidence:** Verified (pinScale), Likely (late files)

### 5.44 The flashlight mode does not reach the 3D terrain of a village or city map
- **Location:** Modules/GameRPG/Table3D/TableTerrain.swift:65-84 (init) and 87-105 (isHidden / surfaceHeight); TableTerrainScenery.swift:69, 85, 95; TableTerrainBuildings.swift:35-135; callers GameBoard.swift:150-156 and GameTableProjection.swift (`ground = ...` in syncPins)
- **What:** `TableTerrain` hides ground, scenery and buildings by the rooms' reveal state only and never consults the light. The board picture (`BoardTextureInput`, GameBoard.swift:720-725) and the walls/doors/furniture (`TableStructureVisibility`, `TableStructureLight`) follow the light in the flashlight mode of a map without hexes.
- **Why:** Village or city map with buildings, flashlight mode on, players' view. Every house, roof and tree in a shown area is drawn at full brightness although the picture under it is black, so the whole layout shows in the dark. A place room the master has hidden stays flat and without buildings even when a torch lights it, while the picture there is visible. The recorded decision is "light alone decides ... 2D and 3D".
- **Action:** Give the terrain the same visibility value the structures use: in light-only mode decide hidden/shown from the light (not the room state), leave out unlit and unexplored buildings and scenery, and dim remembered ones; rebuild the relief when the lighting changes.
- **Severity:** Medium
- **Confidence:** Verified (code paths read; not run)

### 5.45 A map package over the frame limit is dropped silently instead of answered with `.failed`
- **Location:** Modules/GameRPG/Controller/MasterController+MapMessages.swift:60-72 (compare the guard at Modules/GameRPG/Controller/MasterController+NetworkStoreDelegate.swift:246-252)
- **What:** The map asset-request branch sends the package itself and returns `nil`, so it never passes the `GameLimits.fitsOneMessage` check that every other asset answer goes through (the fix of CODE_AUDIT_Game_Shareplay §5.1).
- **Why:** A map whose package is larger than about 75 MB (large animated background, scanned 3D building) is shown to a local-network player: the push and the answer to the request are both skipped by `ConnectionController.send` with only a log line, no `.failed` is sent, and the player keeps waiting for a map that never arrives.
- **Action:** Apply the same size check in the map branch (throw `AssetRequestUnavailable.tooLarge` for `.direct`/`.proxy` origins before sending), or better move the check into the one place that sends asset answers so no branch can bypass it.
- **Severity:** Medium
- **Confidence:** Likely (path verified; whether a real map reaches that size was not measured)

### 5.46 Solo Game card treats a deleted Character as chosen
- **Location:** Modules/GameRPG/SetupViews/GameSetupRoleContent.swift:23, Modules/GameRPG/SetupViews/CoMasterStartView.swift:66, Modules/GameRPG/SetupViews/SelectedPlayerView.swift:64
- **What:** The Solo card gates the story, the start buttons and the "Selected Character" title only on `selectedCharacter != nil`. Nothing clears that id when the Character is deleted; `PlayerStartView.swift:44` checks it with `linkControllable.validateLink`, the Solo path does not.
- **Why:** Pick a Character, delete it, open the Solo card: the chooser shows the empty drop button, but the title says a Character is selected and "Start Solo Game" runs. `startMaster` then adds a host table player for a Character that does not exist, so the host has no usable pin.
- **Action:** Use the same existence check as `PlayerStartView` for all three gates.
- **Severity:** Medium
- **Confidence:** Verified (gating); Likely (effect on the host pin)

### 5.47 Two story choices to the same step get the same button id
- **Location:** Modules/GameRPG/CoMaster/CoMasterDirector.swift:80-93 (rendered in CoMasterStoryView.swift:114)
- **What:** `.option` ids are `option-<target>-<kind>`; the label is not part of them, and `CoMasterTree` does not merge options with one target. `.check` ids have the same weakness for two identical check titles.
- **Why:** A step with `→ [Open the door](E5)` and `→ [Climb through the window](E5)` (easy in an imported gamebook, "If you have the key turn to 12 ... otherwise turn to 12", or a hand-edited Adventure) feeds `ForEach` two equal ids: SwiftUI shows one label twice or drops a button.
- **Action:** Make the id unique per button (include the label, or identify by position in the list).
- **Severity:** Medium
- **Confidence:** Likely

### 5.48 Duplicating a Solo Game or gamebook Adventure gives a copy whose story is dead
- **Location:** Modules/AdventureRPG/Controller/EditController.swift:131-182; Modules/AdventureRPG/Model/AdventureModel.swift:258-265 (`duplicate`); read by CoMaster/CoMasterTree.swift:147-166
- **What:** A duplicate gets new entry ids, but the links inside the entry texts keep the original Adventure id and the original entry ids. `CoMasterTree` drops every choice whose target is not an entry of the Adventure.
- **Why:** Duplicate a generated Solo Game: the copy has no valid choice, `CoMasterTree.init` returns nil, the copy is not offered as a Solo story, and tapping its links shows the original's entries (which break when the original is deleted).
- **Action:** After duplicating, rewrite links that point at the source Adventure's own entries to the copy's id and the matching new entry ids (an old-to-new id map, as the merge path in AdventureRootModel+PdfSave does).
- **Severity:** Medium
- **Confidence:** Verified

### 5.49 PDF review "Photo to Character" replaces the whole neighbouring text entry, and its story text is then overwritten
- **Location:** Modules/AdventureRPG/Controller/AdventurePdfReviewController+Photo.swift:143-188; 131-139 (`describe`)
- **What:** The nearest entry in which `AdventureStatBlockReader` finds at least two number labels is replaced by the link to the new Character. Its non-value text goes into the Character's description, which the following "Extract Information" run replaces.
- **Why:** An entry that mixes story paragraphs and a stat block (the case the import failed to split) loses the story from the Adventure when a Photo next to it is made a Character. It survives only in the in-memory `sourceText`, so after Done it is gone.
- **Action:** Leave the text that is not part of the stat block in the Adventure entry (link appended), or only take over an entry that is almost entirely stat block.
- **Severity:** Medium
- **Confidence:** Likely

### 5.50 Values that are Markdown links are not recognised by conditions, class restrictions or ranks
- **Location:** Modules/CharacterRPG/Generator/CharacterRuleRun.swift:897-915 (`isMet`), 342-347 (`offers(rows:)` identity), 786-799 (`appending`); compare `held` (412) and `listOffers` (391), which strip links
- **What:** Three of the five matching paths compare the raw value text. A level-up's base values are the Character's entry texts as stored.
- **Why:** A Character whose Klasse entry is `[Krieger](RPG://…)` (linked with the editor's link buttons, or a blueprint value holding a link). Level Up: every step "if Klasse = Krieger" is silently skipped, class-restricted Table rows are all excluded, and a ranked entry held as a link is appended a second time instead of raised.
- **Action:** Strip links (`withoutLink()`) once when the base values are taken over, or in all matching paths.
- **Severity:** Medium
- **Confidence:** Verified

### 5.51 Point pool adds its points on top of the blueprint's value
- **Location:** Modules/CharacterRPG/Generator/CharacterRuleComposer.swift:71-80 (`base(of:creation:)`), effect in CharacterRuleRun.swift:841-848
- **What:** `spread` names are removed from the blueprint base ("a point spread replaces it"), `pool` names are not. At level 1 the pool result is an absolute value (starts at the row's minimum), and `evaluated` adds it to whatever is held.
- **Why:** User sets Body = 4 in the blueprint ("Edit Blueprint" invites this); the pool rolls Body = 6 within 4-8. The Character gets `min(4 + 6, 8)` = 8; every pool value drifts to its maximum and the points shown in the stepper do not match the result.
- **Action:** Treat the names of pool rows as decided too (`base` needs the Table rows).
- **Severity:** Medium
- **Confidence:** Verified

### 5.52 Spread, pool and spend overwrite values that are not whole numbers
- **Location:** Modules/CharacterRPG/Generator/CharacterRuleRun.swift:841-865; `.add` (866-874) guards against this
- **What:** `Int(value) ?? 0` is used as the current value, so words or decimals are treated as 0 and replaced, also when 0 points go to the name. The reverse case in `.add`: an empty string counts as words and the bonus is dropped.
- **Why:** Level Up with "spread 1 on A, B" where B is a decimal "12.5" or the text "5 (10)": the change list shows B "12.5 -> 0" (or the point alone) and Apply writes it. A spend step likewise sets its points value to "0". An empty number entry never receives an `add` bonus at level-up.
- **Action:** One helper for "current number" (nil/empty = 0, non-number = leave the value alone) used by add, spread, pool and spend; write only names that got points.
- **Severity:** Medium
- **Confidence:** Verified

### 5.53 Formulas with parentheses give "?" and "0 Error"
- **Location:** Modules/CharacterRPG/Generator/CharacterRuleSheet.swift:136-205 (`replacingNames`, `names`, `values(from:)`)
- **What:** The sheet treats "(" and ")" as operators (short names are resolved and linked inside them), but `Calculator.calculate` has no parentheses support.
- **Why:** Formula step `(KÖR + AU) / 2` (typed in the step editor or read by a model): preview shows "?", the created Character's linked entry shows "0 Error".
- **Action:** Support parentheses in the calculation, or reject/flag such an expression in the step editor and drop it in the reader.
- **Severity:** Medium
- **Confidence:** Verified

### 5.54 Locked choices and the typed background story are thrown away without asking
- **Location:** Modules/CharacterRPG/Generator/CharacterGeneratorModel.swift:195-200 and 294-320 (`setLevel`/`load`), 277-284 (`cancelAdvice` sets `story = ""`), 383 (`rollAll`); CharacterLevelUpModel.swift:128-133, 178-200
- **What:** Any level step, level-up Rule change or closing the step editor builds a new run, so all locks and manual choices are lost. `cancelAdvice` also clears the story field, which the user can edit, on Roll All, level change and model change (also with "No AI"). A story typed while the model writes is overwritten.
- **Why:** Lock race and class, type a story, then tap "+" on Level: race and class are re-rolled and the story is empty. "Locked choices stay" holds only for Roll All.
- **Action:** Carry locked results (keyed by slot id) into the new run; clear the story only when it is the model's own text.
- **Severity:** Medium
- **Confidence:** Verified

### 5.55 "Read the Rule Again" removes hand-made steps of entries the model never reads
- **Location:** Modules/CharacterRPG/Generator/CharacterGeneratorModel.swift:352-380 (`steps(applying:to:)`), with CharacterRuleActionWriter.swift:95 (`where !step.text.isEmpty`)
- **What:** An entry without words is not sent to the on-device model, so it has no result and is not "failed"; `steps(applying:)` then treats it as "read, nothing there" and clears its step.
- **Why:** Add a step in the editor (it has no words by default), fill its fields, later "Read the Rule Again" on device: the step is gone, although the model never saw it.
- **Action:** Keep the step of entries that were not part of the request (report which entries were read).
- **Severity:** Medium
- **Confidence:** Verified

### 5.56 Level-up reading ignores failed steps
- **Location:** Modules/CharacterRPG/Generator/CharacterLevelUpModel.swift:144-165
- **What:** The generator reports `reading.failedStepIds` ("These steps could not be read…"); the level-up screen's `readRule` drops them.
- **Why:** The on-device model fails on two of five level-up entries: the screen looks successful, and the user applies a level-up without those bonuses.
- **Action:** Same failure message as `CharacterGeneratorModel.readRule`.
- **Severity:** Medium
- **Confidence:** Verified

### 5.57 Level and body height of imported older packages stay unread until the next launch
- **Location:** Modules/CharacterRPG/Root/CharacterRootModel.swift:93-106 (only trigger at `setUp`), :111; Modules/CharacterRPG/Controller/Controllers.swift:8 (generic import controller, no follow-up)
- **What:** `readSheetTraits()` runs once after the launch load and after the Foundry import only. A `.gmz` import, a player's package or a CloudKit insert from an older build arrives with `.unset` traits and is not read in this session.
- **Why:** Import a `.gmz` made before the level property, with a sheet entry "Level 5" and "Height 190": the Character shows level 1 and normal size, is missed by level search and the adventure generator's levels, and its map pin has the wrong height until the app is relaunched.
- **Action:** Call `readSheetTraits()` after an item import of this module (and after a sync batch that inserted Characters).
- **Severity:** Medium
- **Confidence:** Verified

### 5.58 Formulas of a battle clone still read the template's values
- **Location:** Modules/CharacterRPG/Controller/GameController.swift:235-272 (`createBattleCharacterCopy`, `copyValueGroups`); Modules/CharacterRPG/Model/ValueModel.swift:246-248 (new entry ids)
- **What:** The clone gets new entry ids and copied groups, but the value links inside its entries (`RPG://VALUES/.../templateId/entryId`) are not repaired, unlike `duplicateSubValue`, which calls `repairDuplicateLinks`. `LinkController.calculate` therefore resolves them against the template and the template's groups.
- **Why:** Place two goblins whose "Defense" is a formula of "Body", then change "Body" on one clone (or on the template during the battle). The clone's Defense ignores its own value and follows the template.
- **Action:** Run the same link repair over the clone and its group copies, with the old-to-new item mapping (memory only, no register writes).
- **Severity:** Medium
- **Confidence:** Verified

### 5.59 `setPortrait` does not register the portrait's link
- **Location:** Modules/CharacterRPG/Root/CharacterRootModel+CreaturePdfImport.swift:129-134 (callers Modules/AdventureRPG/Controller/AdventurePdfReviewController+Photo.swift:91,151)
- **What:** It writes through plain `replace(model:isInsert:forceSave:)`, which leaves the link register alone. It also starts from `copy(of:)`, which returns an empty placeholder for a missing id and the game copy during a game.
- **Why:** Give a Photo to a Character in the Adventure-from-PDF review: the Photo's "used by" does not list the Character (the case fixed for `generateQuickCharacter`, CODE_AUDIT_31 §5.34). If the Character was deleted in the meantime, a nameless item is inserted under its id.
- **Action:** Start from the library item (`itemSync(noGame:)`, return when missing) and write with `replaceImportedModel`.
- **Severity:** Medium
- **Confidence:** Verified (missing registration); Likely (reachability of the deleted case)

### 5.60 Link validation rewrites every Rule that has entries, also when no link is broken
- **Location:** Modules/RuleRPG/Controller/LinkController.swift:139-161 (`validateLinks`)
- **What:** For each entry `updated.content` is assigned even when the repaired string equals the old one. The `@CRDT` setter bumps the register clock on any set, the synthesized `updated != entry` compares clocks and is therefore always true, and `replacement[entry.id] = updated` gives the entry list a new update stamp, which `isSame` compares. `replacement.description` is also always assigned. The Table twin compares with `isSame`.
- **Why:** Validate & Repair, or deleting/moving an item a Rule links to, saves and uploads Rules in which nothing changed. The fresh entry-list stamp and description clock can then win last-writer-wins over a real edit of the same Rule made on another device and not yet synced, so that edit is lost.
- **Action:** Assign description and content only when the repaired string differs, and decide whether to replace an entry by a value comparison as the Table controller does.
- **Severity:** Medium
- **Confidence:** Verified

### 5.61 "New Table from PDF" does not register the Dice link of the imported Tables
- **Location:** Modules/TableRPG/Root/TableRootModel+PdfImport.swift:129-133 (`saveImportedTables`; used by the Table, Rule and Adventure PDF imports through `importPdfTables`)
- **What:** Imported Tables are saved with `itemController.replace`, not `replaceImportedModel`, so the `diceId` link never reaches the link register. The twin in TableRootModel+Generator.swift:59 uses `replaceImportedModel`.
- **Why:** Import a PDF with dice Tables, then delete the Dice item made for them: it is shown as unused by any Table, and the Tables keep a `diceId` that points nowhere (nothing revalidates them until Validate & Repair). Later edits register only differences, so the link is never added.
- **Action:** Save imported models with `replaceImportedModel`.
- **Severity:** Medium
- **Confidence:** Verified

### 5.62 A Rule's wire version changes on every reload
- **Location:** Modules/RuleRPG/Model/RuleModel.swift:214-218, 387-412 (`CanonicalRuleContent`); Modules/RuleRPG/Controller/DataController.swift:93-107
- **What:** The digest encodes `[RuleEntryModel]` with its CRDT registers (clock and actor id). Core Data stores name, content and kind as plain values, so each load builds new registers with a random actor id and the current time; an unset `step` register carries the device's own actor id. Table and Value strip registers for this reason (`CanonicalTableContent`, `CanonicalValueContent`).
- **Why:** After the master relaunches or a sync reload, a Rule with entries has a different version than the unchanged copy a player holds, so availability checks treat it as outdated and transfer it again.
- **Action:** Encode a canonical entry with plain values only, keeping the digest of a Rule without entries as GoldenRuleVersionTests pins it.
- **Severity:** Medium
- **Confidence:** Likely (read from the code; no test or two-device run)

### 5.63 Imported Foundry cards never get their art or face text
- **Location:** Modules/RolePlayGameKit/Import/Foundry/FoundryVTTDomainMapper+JournalAndChat.swift:41-70 (mapCards)
- **What:** Card art is linked only from `card.imagePath`, which the decoder reads from the top-level `img`/`image`/`texture.src`. A Foundry Card stores pictures and text in `faces[]` and `back`, with no top-level `img`.
- **Why:** Import a deck from a v10+ export. Entries have no picture link and no face text, although Docu/FoundryImport.md says card art becomes Photo content; the images arrive as unlinked photos.
- **Action:** Fall back to `faces[face ?? 0].img` / `back.img` for the link and add `faces[].text` to the content.
- **Severity:** Medium
- **Confidence:** Likely (external format)

### 5.64 Widget links and opened VTT files still dismiss a running import and roll it back (incomplete CODE_AUDIT_31 §5.26)
- **Location:** Modules/RolePlayGameKit/Route/RootURLHandler.swift:40-50; Model/AppModel+Routing.swift:24-34 (presentVTTImport), 172-189 (presentVTTImport(with:))
- **What:** The §5.26 fix parks routes only inside `routeToModuleWhenReady`. `RootURLHandler` calls it only while the database is not ready; once ready it performs the route directly with no `DataMutationCoordinator` check. `presentVTTImport` likewise performs `KnownRoutes.settings`, which in the compact layout contains `.reset`.
- **Why:** Start a Foundry or gmz import on iPhone/iPad, leave the app and tap a content widget item (`RPG://...` link, delivered to RootURLHandler), or open a .uvtt from Files. `.reset` dismisses the import cover, `FoundryImportView.onDisappear` / the native panel cancels the commit and the import is rolled back. The existing test covers only `routeToModuleWhenReady`.
- **Action:** Send the ready path of RootURLHandler through `routeToModuleWhenReady` (or apply the same park-and-replay guard, including same-window routes), and hold the VTT/gmz presentation while a mutation is active.
- **Severity:** Medium
- **Confidence:** Likely (`.reset` = dismiss any + pop any; not run)

### 5.65 Replace URL with iCloud file does not check what was downloaded
- **Location:** Modules/CoreRPG/Controllable/EditControllable+RemoteFile.swift:37-54 (entry point Modules/CoreRPG/Controllable/CloudDownloadController.swift:134-139)
- **What:** Any 2xx response body is copied into the iCloud folder, the item is re-pointed at it and the address is dropped. The file extension falls back to the module's own when the address has no matching one, and neither the response MIME type nor the file content is checked.
- **Why:** A link that answers 200 with an HTML page (share page, login wall, expired-link page, captive portal over http) is saved as `name.png`/`.pdf`/`.mp3`. "Replace All" then loses the URL for good (no undo), and the item holds an unreadable file on every device.
- **Action:** Before `reset(fileUrl:)`, verify the copied file matches the module's `fileTypes` (MIME type or content sniff / decodable). On mismatch delete the copy and report the item as failed.
- **Severity:** Medium
- **Confidence:** Verified (code path); how often users hold such links is not known

### 5.66 Undo of a level-up made during a game overwrites the game's damage
- **Location:** Modules/CoreRPG/Controllable/EditControllable+Persistence.swift:36-46 (with applyForced, EditControllable+Undo.swift:83-95)
- **What:** `saveForced(library:game:)` exists so library and game copy get separate values, but it records an ordinary `.forced` undo step holding only the library before/after. `applyForced` applies that library delta to the game copy, and `ValueEntryModel.applyEdit` replaces the whole `value` string.
- **Why:** Character damaged in the game, Level Up raises the entry, then Undo: the game copy's entry becomes the library's pre-level value, so the session damage is gone (and redo writes the library's new value, not the damaged one).
- **Action:** Record the game copy's own before/after with the step (second delta applied to game memory), or record no undo step for this path.
- **Severity:** Medium
- **Confidence:** Verified (code path: CharacterRootModel+LevelUp.swift:116 calls it during a game; Level Up sits in the Character detail, whose toolbar offers Undo, ItemDetailRootView.swift:280-282)

### 5.67 A merge of an unset register with one this build cannot read erases the newer value
- **Location:** Modules/CoreRPG/CRDT/CRDT.swift:148-154 (with `unset`, :51-55)
- **What:** `merged` treats "readable" as "has a value" and returns the readable side. The new `unset` registers are readable but hold only an epoch default, so they beat the preserved raw text and `unreadableRawValue` is lost, in both operand orders.
- **Why:** A later build adds a case to an Int/enum backed register added in this period (`CharacterVision`, `RuleStep.Kind`). An older install holds that field unset and receives the newer value through sync: the merge yields the unset side, the Character mapper then stores "" for an unset trait (Modules/CharacterRPG/Controller/DataController.swift:78-81) and CloudKit carries the erasure back to the newer device. This defeats what `unreadableRawValue` exists for (CODE_AUDIT_28 §5.4). Not reachable until such a case is added.
- **Action:** When one side is unreadable and the other `isUnset`, return the unreadable side.
- **Severity:** Medium
- **Confidence:** Verified (merge traced); future-version only

### 5.68 Header editor writes all three traits from the snapshot taken when it opened
- **Location:** Modules/CoreRPG/LGViews/ItemHeaderEditorView.swift:22-25, 157-159 (writer: Modules/CharacterRPG/Controller/EditController.swift:69-83)
- **What:** When any one of level, body height or sight differs, `saveChanges` passes the whole `CharacterTraits` snapshot to `updateTraits`, which calls `saveField` for all three. `saveField` skips only a value equal to the current one, so a stale value is written over a newer one. The other header fields are saved only when the user changed them (CODE_AUDIT_29 §5.5).
- **Why:** Open the header editor, let the level or height change meanwhile (CloudKit sync, another window, or the Character view's 1 s delayed height commit firing just after the pencil tap), change only the sight, Save: level and height go back to the old values.
- **Action:** Apply the "only changed fields" rule per trait (pass optionals, or compare each against `initialValues.traits` and merge onto the current item).
- **Severity:** Medium
- **Confidence:** Verified

### 5.69 Import review sheet offers the value quick editor, which writes to the library before Apply
- **Location:** Modules/CoreRPG/Sheet/SheetEntryRowViews.swift (`SheetEntryMainRowView` edit button and `SheetEntryInlineEditorRowView`); Modules/CoreRPG/Sheet/SheetRootModel+Selection.swift (`offersInlineEditing`); Modules/CoreRPG/FileViews/ImportReviewSheetDetailView.swift (review `SheetRootModel`)
- **What:** The review sheet is a viewer (`isEditor: false`), so every Character entry with an `editType` shows the pencil button. The inline editor reads and writes through the module's edit controller on the real library item, not the review memory.
- **Why:** Manual import of a changed Character, tap the pencil on a value, use the stepper or toggle. `EditController.applyEntryUpdate` saves the library Character at once (`forceSave: true`); Cancel does not revert it. The editor also shows the library value while the row shows the reviewed one.
- **Action:** Make `offersInlineEditing` false for a review sheet (`rootManager.reviewSheetMemory != nil`).
- **Severity:** Medium
- **Confidence:** Verified (by code reading)

### 5.70 A linked Rule expanded on a sheet gets step notes where none belong
- **Location:** Modules/CoreRPG/Sheet/SheetRootModel+Links.swift:169-172 (`unfold`); root also in Modules/CoreRPG/Controllable/SheetControllable.swift:21-25; shown by Modules/CoreRPG/Sheet/SheetEntryNote.swift
- **What:** The default `unfold` builds the entries with `isEditor: true` regardless of the sheet's mode, and RuleRPG only sets `SheetEntryNote` when `isEditor`.
- **Why:** A Rule links another Rule with steps (built folded, `moduleDepth + 1`). Expanding it in the reading view shows the step summaries under its sections (until a later reconcile with `isEditor: false` removes them). In the Rule editor the same expansion shows the note as a button, and tapping it does nothing because `RuleSectionsView.noteAction` only accepts the shown Rule's id.
- **Action:** Give `unfold` the sheet's `isEditor` and pass it from `SheetRootModel.unfold`; make the note a button only for entries of the item the action serves.
- **Severity:** Medium
- **Confidence:** Verified (by code reading)

### 5.71 The "moved group follows its item" rule is applied in only one of three move paths
- **Location:** Modules/CoreRPG/ItemList/EntryDataEditable.swift:399-410 (`move(itemId:sourceEntryId:into:)`) and `moveOutOfGroup` (same file, below); Modules/CoreRPG/Sheet/SheetContextMenuView.swift (`SheetContextMenuMoveIntoButton`, offered on group rows too)
- **What:** Only `move(itemId:entryId:into:)` calls `didMoveEntry`. "Move X into" and "Move X out to" move a group entry without updating the group's `groupId`.
- **Why:** Choose "Move into <other group>" on a group row: the moved group still names the outer item. "Move out to" on its rows then names the wrong parent, and `removeStaleGroups` (which requires `groupId == owner`) would leave it behind as a hidden orphan. CharacterRPG's launch repair corrects `groupId`; AdventureRPG was not seen to have one.
- **Action:** Call `didMoveEntry` inside the undo step of both paths, or do not offer "Move into" on group rows if nesting is unwanted.
- **Severity:** Medium
- **Confidence:** Verified for the missing call, Likely for the consequences

### 5.72 The Weather reset-save fix (CODE_AUDIT_31 §5.43) covers sliders only; pickers, toggles and number editors still save their own resets
- **Location:** Modules/CoreRPG/Editors/ValuePickerEditor.swift:36-42; Modules/CoreRPG/Editors/ToggleEditor.swift:31-33; Modules/CoreRPG/Editors/TextDoubleEditor.swift:125-128; Modules/CoreRPG/Editors/TextIntEditor.swift:66-69
- **What:** These editors call `model.save()` on every change of `model.value`, including the change made by `EditIdentifierModel.reset`. Only `WeatherSlider` uses `saveUserChange()`.
- **Why:** During a game the weather's game copy has another cloud thickness, storm type or rain direction than the library. Selecting it in the weather editor resets the edit model, the picker or toggle calls the save handler with `forceSave: true`, and `saveField` writes the game value into the library (the case §5.43 described). The Dice option editors and `ToggleDiceValue` use the same editors.
- **Action:** Use `saveUserChange()` in the `onChange(of: value)` handlers of all four editors (keep `save()` for the explicit commit and drag end).
- **Severity:** Medium
- **Confidence:** Verified (traced through WeatherStormEditor/WeatherConditionEditor and `saveField`; not run)

### 5.73 Tapping a single die on the game screen is not remembered for the Character value entry
- **Location:** Modules/DiceRPG/Game/Detail/DiceRoll.swift:62-68
- **What:** The single-die tap calls `roll(die:for:)` and `shareRoll` but not `recordEntryRoll(of:)`, unlike `rollDice(itemId:...)` and `rollDie(_:of:networkActions:)` in GameController+PlayerDice.swift.
- **Why:** Roll a value entry's dice from the Character sheet, then tap one of the focused dice on the game screen. The new result is shared, but the sheet keeps showing the old one, although the documented rule is that every roll of the entry's dice is remembered.
- **Action:** Record the entry roll in the one path every roll passes (for example inside `shareRoll`), or call it here as `rollDie` does.
- **Severity:** Medium
- **Confidence:** Verified

### 5.74 Changing the compare value in the game quick editor detaches the dice from their entry
- **Location:** Modules/DiceRPG/Controller/GameController+PlayerDice.swift:72-80 (called from Modules/DiceRPG/Game/Detail/DiceGameResult.swift)
- **What:** `resetCompareValue` copies the dice to a new id and focuses the copy, but does not carry `rollEntryKeys[source.id]` over to the new id.
- **Why:** Focus a Character value's dice, change the compare value, roll again from the game screen. That roll passes no result category, so nothing is recorded and the sheet keeps the old result.
- **Action:** Carry the entry key to the copy (or learn it from the copied result category).
- **Severity:** Medium
- **Confidence:** Verified

### 5.75 A looping weather sound does not come back after an audio interruption
- **Location:** Modules/AudioRPG/Controller/ItemSoundController.swift:57-86
- **What:** The loop players are `AVAudioPlayer`s that nothing observes. Interruption and media-services-reset handling in `AudioPlayerSession` reaches only the playlist player, and a player that stays in `loops` is never started again.
- **Why:** A weather's ambient sound loops on the 3D table or in a viewer, then a phone call or alarm interrupts. The sound stays silent until the view goes away and appears again; a second owner of the same Audio also reuses the stopped player.
- **Action:** Forward interruption-ended and media reset to `ItemSoundController` and restart (or rebuild) the wanted loops.
- **Severity:** Medium
- **Confidence:** Likely

### 5.76 Small findings: Map editor (grouped)
- Modules/MapRPG/Map/MapEditController+Boundary.swift:59 — a max-size slider while the cover tile is edited replaces it with `.empty(coverId)` via `copy[$0.id]`; further taps are not saved — use `Self.entry(withId:in:)` and `write` (Verified)
- Modules/MapRPG/Map/EditMapToolBar.swift:243-250 — pins chosen while a wall or furniture piece is selected are cascaded into it and links are written into its hidden content — pass `entryId` only for rooms (Verified)
- Modules/MapRPG/Map/MapEditController.swift:58 — `?? copy.copy()` re-inserts a map that was permanently deleted while its editor was open — return when `itemSync` is nil, as `discardChanges` does (Verified)
- Modules/MapRPG/Map/MapEditController+Pins.swift:18 — `commitPinMutation` and `rescaleEntries` write display locations into the copy, so any pin edit places all unplaced pins (bypasses `storedPins`) (Verified)
- Modules/MapRPG/Map/MapEditController+HexGrid.swift:44 — moving the editor's hex slider with the grid off creates a grid; the game paths only keep the scale (Likely)
- Modules/MapRPG/Map/MapEditorCanvas.swift:27-34 — `skippedOrdinaryPinIds` builds `MapLighting` and ray-tests every pin in `body`, so on every pan/zoom frame in the flashlight player view — move into a child view that does not depend on the transform (Likely)
- Modules/MapRPG/Map/AnimatedMapVideo.swift:95-117 — no `scenePhase` handling to resume after backgrounding, and the loop ignores Reduce Motion (Unverified)
- Modules/MapRPG/Map/EditMapToolBarButtons.swift:28 — the Next button reads "Next Entry" to VoiceOver when it shows plus and adds an entry — label it "Add Entry" then (Verified)
- Modules/MapRPG/Map/EditMapToolBar.swift:15-17; Modules/MapRPG/Map/GameToolBar.swift:34-35 (also `editController`, only stored) — unused environment values/properties — remove (Verified)
- Modules/MapRPG/Map/HexMapScaleView.swift:8, Modules/MapRPG/Map/MapEntryViewer.swift:227, Modules/MapRPG/Map/MapEditController+Tile.swift:108 — unused `gameOverlay` case, unused `selectedNeedlePoint` property, pass-through `addTileCoordinateFromCanvas` (Verified)
- Modules/MapRPG/Map/MapWallImageOperations.swift:22-23, 37-38 — `Int(Double)` of a finite but huge coordinate traps; `MapRoomSuggester.areas` and the wall search only filter non-finite values, and imported maps can hold such coordinates (the CODE_AUDIT_23 §5.13 clamp was not carried here; crafted files only) — clamp in Double before converting (Likely).
- Modules/MapRPG/Map/MapRoomSuggester.swift:132, 206 — each suggested room scans the whole bitmap (up to 5.8 million pixels) for its bounding box, and the room search never checks cancellation, so Stop leaves it running — collect all boxes in one pass and check `Task.isCancelled` per area (Verified).
- Modules/MapRPG/Map/MapSystemTexture.swift:52-65 — each app texture is rendered at 1024x1024 synchronously on the main actor (a generated town can need many in one load loop) and about 4 MB per texture stays cached for the process lifetime — yield between textures and/or use a smaller or purgeable cache (Verified).
- Modules/MapRPG/Map/NeedleMapPin.swift:142-144 — `updateCoordinate()` has no callers — remove (Verified, grep of Modules, Tests, Sources).
- Modules/MapRPG/Map/MapOpeningPlacement.swift:51-87, MapStructureTexture.swift:190-214, MapRoomStructures.swift:60-75 — three private copies of point-in-polygon / point-to-segment distance — share one helper (Verified).

- **Severity:** Low

### 5.77 Small findings: Maps: model, drill-down, atlas, scan (grouped)
- Modules/MapRPG/Drilldown/MapDrilldownModel+Areas.swift:93-96 and MapDrilldownPictures.swift:47-50 — an undecodable picture or unreadable file reports "It is no longer in your library" — add a "could not be read" failure (Verified)
- Modules/MapRPG/Drilldown/MapDrilldownModel.swift:151-158, 185-187 — on tvOS `longPressed` returns true although `makeOffer` drops all choices without a map, so the long press no longer focuses the room — fall back when nothing is offered (Verified)
- Modules/MapRPG/PictureImport/MapAtlasImportView.swift:15-21, 27-29 — an importer failure leaves `choosingFor` set, so choosing the same map again may not present the importer — clear it on every result (Likely)
- Modules/MapRPG/PictureImport/MapAtlasImportModel.swift:87-94, 241-251 — after Cancel during reading, the old task can still set `.failed(.noOverview)`, `overview`, `files`, `thumbnails` and `completed` (also inflating a new import's progress) — check cancellation or a run id after each await (Verified)
- Modules/MapRPG/PictureImport/MapAtlasImportModel.swift:101-104, 250, 268-269 — all file and PDF picture bytes are held in memory through the review, and each picture is decoded twice — spill to temporary files; derive the thumbnail from the search copy (Verified)
- Modules/MapRPG/PictureImport/MapAtlasImportModel.swift:214, 218 — unreadable files and locked PDFs are dropped silently when others succeed — list them in the review (Verified)
- Modules/MapRPG/PictureImport/MapRootModel+Atlas.swift:72 — atlas maps skip `addToWorld`, unlike `addPictureMap` and the wizards, so maps under a world overview are not filed in its folder or chronicled — call it or document why not (Verified)
- Modules/MapRPG/PictureImport/MapRootModel+Atlas.swift:77-87 — duplicates `fileGeneratedMaps` in Root/MapRootModel+Place.swift — reuse with a minimum count (Verified)
- Modules/MapRPG/PictureImport/MapPictureLocator.swift:151-154, 329 — the template is allocated before its height is checked against the level (a strip-shaped picture can allocate hundreds of MB), and an FFT setup is created per transform — reject oversize heights first; reuse one setup per Level (Verified)
- Modules/MapRPG/Drilldown/MapDrilldownPictures.swift:155-163 — Cancel while a page is being rendered still creates the map — cancel the task on back/dismiss (Verified)
- Modules/MapRPG/Drilldown/MapDrilldownPictures.swift:174-191, 244-277 — every thumbnail parses the whole PDF again, and a locked PDF shows spinners forever — render through one shared document actor; report locked files (Likely)
- Modules/MapRPG/Drilldown/MapAtlasView.swift:85-88, 173 — a map whose picture cannot be loaded (no photo, not downloaded) shows a spinner forever — show an unavailable state (Verified)
- Modules/MapRPG/Generator/Landscape/MapLandscapeModel.swift:168-191 — a cancelled preview build still runs builder and renderer to the end, so quick picker changes stack builds — check cancellation between builder steps (Verified)
- Modules/MapRPG/Generator/Landscape/MapWorldWizard.swift:46-65 — if the Adventure cannot be written the sheet closes and nothing opens or says why, although the map was saved — open the map or tell the user (Verified)
- Modules/MapRPG/Drilldown/MapDrilldownSources.swift:254-312; Generator/Landscape/MapLandscapeBuilder+Inheritance.swift:109-117, 152-154; MapLandscapeBuilder.swift:449-461 — values from a stored or imported record are used unchecked (`tileX/tileY` overflow, huge course widths loop or trap in `markTaken`, `isWater` indexes negatively for an invalid terrain) — clamp on decode and skip terrain that is not `isValid` (Verified; crafted files only)
- Modules/MapRPG/Scan/RoomScanSession.swift:77-98 — after the 180 s watchdog and a retry, the first (stale) merge still passes `guard phase == .building`; it can miss a newly scanned room, and the second merge calls `onFinished` again (two maps). Use a run token and nil `onFinished` after delivery (Verified; needs a merge slower than 180 s).
- Modules/MapRPG/Scan/RoomScanSession.swift:104-108 — `cancel()` during `.building` leaves `phase` unchanged, so the late merge runs on and its temporary folder is never removed. Set a cancelled state or remove the folder when the outcome is dropped (Verified; goes away if the export is removed).
- Modules/MapRPG/Scan/RoomScanImageRenderer.swift:47-58 — the plain floor plan is rendered and PNG-encoded on the main actor, up to 8192 px a side. Encode off the main actor as the textured path does (Verified).
- Modules/MapRPG/Generator/Settlement/MapSettlementRenderer.swift:44-52 — the first preview renders every needed 1024 px system texture on the main actor, only to shrink them to 8-60 px; the full tiles stay cached. Offer a smaller tile size (Likely).
- Modules/MapRPG/Generator/Settlement/MapSettlementSettings.swift:92 — synthesized `Codable` needs every key, and `MapGeneratorRecord` decodes with `try?`: the next added setting silently drops the settlement record of saved maps. Add a tolerant `init(from:)` before adding a field (Verified; no field added since records exist).
- Modules/MapRPG/Generator/Settlement/MapSettlementGeometry.swift:96-107 and Modules/MapRPG/Scan/RoomScanPlan.swift:316-346 — point-in-polygon and point-to-segment distance repeat helpers found elsewhere in MapRPG; candidate for one shared geometry type (Verified).
- Modules/MapRPG/Generator/Settlement/MapSettlementPart.swift:36 — `MapSettlementMaterial.earth` is unused; `MapSettlement.riverWidth` (MapSettlement.swift:62) is read only by tests (Verified).
- Modules/MapRPG/Model/MapModel+DataAccess.swift:28 — `duplicate()` passes `degrees` but not `hasRecordedDegrees` (defaults true); a not-yet-repaired legacy map with a rotated photo gets its rooms/pins rotated a second time on the copy's first photo repair — pass the flag through (Verified)
- Modules/MapRPG/Model/MapSnapshot.swift:153-162 — `apply` keeps newer live pin fields but not `lightRadius`/`vision`, so an older structural update undoes a torch or spell picked in the game — add both to the preserved list (Verified)
- Modules/MapRPG/Controller/GameController+PinPlacement.swift:139-148 — `carry(from:to:)` on a player/companion pin handover omits `lightRadius`, `vision`, `heightRoll` — carry them too (Verified)
- Modules/MapRPG/Model/MapPictureTerrainModel.swift:61-65 (also :72-75) — during a game, on a map not loaded into the game, the forced save drops `terrain` entirely (MapModel has no `applyModuleEdit`, and CoreRPG writes game memory only when entries differ), so "Create 3D Landscape" silently does nothing — save it as library metadata or report it (Likely)
- Modules/MapRPG/Model/MapModel+Sync.swift:36-118 — entry `textureId` and `sceneObjectId` are not registered as links, so "Used by" never lists the map for a texture Photo or 3D Object (same pattern as CODE_AUDIT_30 §5.41 for pin photos) — register them like `photoId` (Verified)
- Modules/MapRPG/Model/MapDrilldown.swift:20-33, :212, :247 — `Int(...)` of `corner / radius` and `tileX * step` / `tile.x + 1` trap for a crafted package (`hexMapScale` near 0, huge `tileX`) on long press/continue — bound `hexMapScale` and tile values on decode (Likely)
- Modules/MapRPG/Root/MapRootModel+PdfImport.swift:97-122 — `folderName` falls back to `first.name` and `first` may be a reused library map: with one reused and one new level the alert says "The map <reused name> from the PDF was created" — take the name from `models.first` (Verified).
- Modules/MapRPG/Root/MapRootModel+PdfImport.swift:164-168 — `setBackground` copies the map before awaiting the photo geometry, prefers the game copy (`copy(of:)`), and for a deleted map writes an empty one back; `resetImageSize(save: true)` guards all of this — take the library copy after the await and return if the map is gone (Verified, narrow window).
- Modules/MapRPG/Root/MapRootModel.swift:201-209 — the doc comment of `worldChronicle` sits above `zoomArrival` — move it (Verified).
- Modules/MapRPG/Root/MapRootModel.swift:187-190 — the `spaceRoot` comment says a room scan's 3D model is kept and shown; `saveScannedMap` discards it and only ExportController reads `spaceRoot` — correct the comment (Verified).

- **Severity:** Low

### 5.78 Small findings: Generators (grouped)
- `Modules/GeneratorRPG/BasicAI/Providers/PdfContentExtractor.swift:146` — the handler message is logged `privacy: .public`; for unknown errors it carries `localizedDescription` (same class as PDF_Generation §6.3, marked fixed) — use `.private` (Verified)
- `AdventureEncounterWriter.swift:294-299` — a room list echoed by the model ("3: kitchen") creates an empty room 3, and the real "Room 3" block is then ignored while the run counts as complete — let a header block with no fields be overwritten (Verified parser path, model echo unverified)
- `AdventureOutlineWriter.swift:128-153` — a rate limit while asking for a missing place or ending throws away the outline that was already usable — return the outline and stop asking (Verified)
- `AdventureOutlineWriter.swift:267-271` — the game master's idea is fenced but not passed through `UntrustedPromptText.withoutOrders`, unlike both map writers — apply it here too (Verified)
- `AdventureChoiceWriter.swift:86-102`, `AdventureStoryWriter.swift:190-240`, `AdventureLootWriter.swift:61-70`, `AdventureRoomStoryWriter.swift:156-170` — outline text and library creature names go into prompts unfenced, three of these writers also lack the untrusted-text instruction — one shared fenced story block (Verified)
- `TableSummaryAnalyzer.swift:61`, `CharacterSummaryAnalyzer.swift:39`, `MapSummaryAnalyzer.swift:44`, `AdventureSummaryAnalyzer.swift:54` — only the PDF analyzer retries with less input on context overflow; number-dense tables can exceed the 3-characters-per-token estimate — wrap with `retryingWithLessInput` (Likely)
- `PhotoSummaryLanguage.swift:62-64` — `conformed` swallows `CancellationError` and returns normally — rethrow cancellation (Verified)
- `CharacterSheetGeometryReader.swift:80-83` — OCR pieces never consult the reference Character's `knownLabels` or the printed-phrase list, unlike text-layer pieces (Verified)
- `CharacterSheetGeometryReader.swift:260` — `Int((token.size * 10).rounded())` traps on an absurd font size from a crafted PDF — clamp the size in `PdfLayerReader.fontInfo` (Unverified: whether PDFKit passes such a size through)
- `PdfMapPictures.swift:34-49` — no de-duplication (unlike `contentKey` in the Adventure import) and no cap, so a repeated background picture is rendered and kept once per page (Verified)
- `CharacterSummaryAnalyzer.swift:65-71` — language recognition runs twice on the same text — take one result with its probability (Verified)
- `CharacterSheetPairing.swift:183` — empty `if best > index` statement — delete (Verified)
- Modules/MapRPG/Generator/MapGeneratorBuildingLayout.swift:29-30,133,153-159 — the comments promise the staircase lies in the same place on every floor, but its x depends on `spineWidth` and its y on the other blocks' heights, both of which differ when one floor needs two blocks (more than 8/10 rooms) and another one; only the floor pictures are affected, links go by id — compute block count and spine once per part, or correct the comment (Likely)
- Modules/MapRPG/Generator/MapRoomGenerator.swift:56 — `selectableKinds` sorts localized names with `<`, so names with umlauts or Thai text order wrongly in the Generate Room picker (`MapRoomGenerationViews.swift:129`) — sort with `localizedStandardCompare` (Verified)
- Modules/MapRPG/Generator/MapGeneratorFloorPlanView.swift:759 — `Text.foregroundColor` is the deprecated spelling — use `foregroundStyle` (Verified)

- **Severity:** Low

### 5.79 Small findings: PDF import (grouped)
- Modules/GeneratorRPG/BasicAI/TablePdfImport/TablePdfEntryFinder.swift:102-106; AdventurePdfImport/AdventureImageSelection.swift:86; AdventureTextAssembler.swift:168-170, 249-256; AdventureImageText.swift:78,113 — page margins and background tests assume the media box starts at (0,0), while `PdfPageImage.bounds` keeps the box origin; on a page with a large offset the list finder drops every word — subtract the origin (or normalise reader coordinates once) (Verified; such pages are rare)
- Modules/GeneratorRPG/BasicAI/AdventurePdfImport/AdventurePdfText.swift:80-123 — a cancel during the last page returns a truncated text normally (the word reader breaks off silently), so only a later caller check catches it — add `try Task.checkCancellation()` before returning (Verified)
- Modules/GeneratorRPG/BasicAI/RulePdfImport/RulePdfStepDeriver.swift:95,102,107,174,307 — the `all` parameter and the local it comes from are never read — remove (Verified)

- **Severity:** Low

### 5.80 Small findings: Game and 3D table (grouped)
- Modules/GameRPG/Table3D/GameTableModel+MapSync.swift:145-155 — the photo-less branch of `loadMapPhoto` has no cancellation / `currentMapId` check after `await loadStructureTextures`; a superseded load of a textured photo-less map can clear the newer map's board — add the same guard as the photo branch (Verified)
- Modules/GameRPG/Table3D/GameBoard.swift:216-219 — `updateMap` returns `true` when `applyStructures` bailed out as cancelled or superseded, and `updateFogOfWar` then stores that signature (no cancel check after `renderBoard`), so a later state equal to it is skipped with old walls or a stale board — return `false` and check cancellation before committing (Likely, narrow window)
- Modules/GameRPG/Table3D/GameTableModel+MapSync.swift:63-138 — a fog task started during `performMapChange` (flashlight pawn sync, display mode change) supersedes its render; `handleMapChange` then returns before the board is shown and no pawn sync follows the commit — await the newest `fogOfWarTask` too (Verified)
- Modules/GameRPG/Table3D/GameTableModel+PinThumbnails.swift:45-57, 81-99 — `PinPhotoLoadAttempt` is captured after the failed load; a file that arrived during the load is recorded as the failed state and never retried — capture the attempt before loading (Verified)
- Modules/GameRPG/Table3D/GameTableModel+Weather.swift:104-135 — the change key holds the weather id only, so editing the shown weather's contents does not update the 3D weather — key on the scene configuration (Verified)
- Modules/GameRPG/Table3D/GameTablePreviewView+VisionOS.swift:54-122 — the editor's volume never calls `board.updateCutaway`, unlike the game table and the flat preview, so near walls are not lowered (Verified)
- Modules/GameRPG/Table3D/GameBoard.swift:337-341 — `Board.updateStructures(_:)` has no caller — remove (Verified)
- Modules/GameRPG/Table3D/GameBoard.swift:382-389 — `updateCutaway` builds a pieces array and a set on every frame although nothing changes — keep the pieces array and skip when the camera has not moved (Verified)
- Modules/GameRPG/Table3D/GameTableModel.swift:125-142 — doc comments are shuffled: the text for `isLocalSeatPlacedBySystem` sits on `lastOrientedSeat` — move each to its property (Verified)
- Modules/GameRPG/Table3D/TableTerrainBuildings.swift:56, 250 and TableStructureLight.swift:56 — `Int(length / (meter * 2.6))` and `Int((hypot / step).rounded(.up))` run before the `min(...)` clamp. A crafted imported map with a tiny positive `terrain.meter` (about 1e-44) or `pixelsPerMeter` (about 1e-18) makes the quotient infinite or larger than Int.max and traps. Clamp in floating point before converting, or ignore scales below a sane floor (Verified arithmetic; needs a crafted file).
- Modules/GameRPG/Table3D/TableTerrain.swift:105, 111-145 (with MapTerrain.buildingTop) — each `surfaceHeight` scans every building (up to 8 000, with trigonometry per building), and `intersection` asks up to about 70 times per pin-drag event on the main actor (GameTableModel+Terrain `boardPoint`). Precompute building bounds or a coarse grid in `TableTerrain` (Likely; not profiled).
- Modules/GameRPG/Table3D/GameBoard.swift:382-389 with TableCutaway.swift:42-58 — the "cheap" per-frame cutaway allocates a pieces array and a Set and recomputes the middle on every rendered frame on all platforms. Cache pieces and middle when the structures are set and skip when the camera has not moved (Verified).
- Modules/GameRPG/Table3D/GameTableSeatPanels.swift:173-197 — `GameSeatGroupPanel.content` is a computed view property, against the project rule. Make it its own `View` struct (Verified).
- Modules/GameRPG/Table3D/GameTableView+PlatformFlat.swift:480-496 — the doc comment of `installPinMenuTracking` sits on top of `dropPins`'s comment, leaving the former undocumented. Move it (Verified).
None worth reporting.
- Modules/GameRPG/SharePlay/RPGSharePlayController+SessionLifecycle.swift:46-51 — on macOS `RPGActivity.titleImage` is set only when the new image is non-nil, while the other platforms also assign nil, so hosting an Adventure without a picture after one with a picture shows the old picture in the SharePlay invitation — assign the optional result on macOS too (Verified)
- Modules/GameRPG/SetupViews/CoMasterStartView.swift:23 — `hasStory` loads the Adventure and regex-parses every entry's text on each body evaluation (the "Read once" comment means once per evaluation) — compute it when the selection or the Adventure changes and keep it in state or the model (Verified)
- Modules/GameRPG/Resources/Localizable.xcstrings (strings of CoMasterStartView, GameSetupRole, SelectedPlayerView) — "Solo", "Master", "Solo Game", "Selected Character", "Start Solo Game", "New Solo Game…", the decision-tree hint and the Solo subtitle have German but no Thai, unlike their siblings; the catalog as a whole lacks Thai for 82 of 484 live keys — add the translations (Verified)
- Modules/GameRPG/BattleRound/BattleRoundController.swift:356-410 (`recordDiceResult`) — Solo Game: the host's pin is a table-player pin (own id, not `gameConfig.id`), so the host's unlinked quick-dice roll (`isMaster == true`), also on the host's own turn, is listed under the first/selected monster, never under the host's Character — when a Solo Game is running and the active attacker is the host's Character, attribute the unlinked roll to it (match by `selectedCharacter`; `hostTablePlayerId` is nil when the Character was already a table player) (Likely; intent for monster rolls by the host is not recorded)
- Modules/GameRPG/BattleRound/BattleRoundController.swift:494-524 — the long doc comment of `broadcast(mapId:)` now sits above `sendMapContent` (inserted between them), and `broadcast` has none — move the comment back (Verified)
- Modules/GameRPG/BattleRound/BattleAttackerConfigRows.swift:75-120 — a rejected damage entry is marked only by red text (no `.help`/`accessibilityValue`, unlike the value fields below), and "not a number" and "could not write" look the same — reuse the value row's invalid marking (Verified)
- Modules/GameRPG/Statistics/Controller/GameRoot+Statistics.swift:17 — a Solo Game is recorded as "Game Master" with no Character although the host plays; it counts toward the Storyteller achievement and is missing from the Characters chart — decide whether a Solo Game records the host's Character (Verified behaviour; may be intended)
- Modules/GameRPG/Root/GameRootView.swift:103-104 — temporary `print("DUO-DEBUG …")` in an `onGeometryChange` closure, outside `#if DEBUG`, ships in Release — remove it (Verified).
- Modules/GameRPG/GameViews/PlayerPrimarySidebarContent.swift:19 — the Story View is chosen only while `showMainTab == .game`, so hiding the sidebar or opening the Battle Round swaps the sliding-out panel to the Character View and discards the Story View — decide by `soloPrimaryModule` (Verified).
- Modules/GameRPG/Root/GameRoot+Master.swift:111-126 — the solo host plays a Character but gets the Adventure's focus dice; the players' path (`GameRoot+Player.swift:136-137`) loads the Character (`startGame(for:)`) and sets its focus dice — do the same for the host (Likely).
- Modules/GameRPG/CoMaster/CoMasterDirector.swift:145-151 — a check is hidden as soon as either outcome step was visited, so a hand-written "it fails: back to this step" (or back to an earlier hub) hides the check before it was ever rolled, possibly leaving only "Finish" — record rolled checks instead of testing the targets (Verified).
- Modules/GameRPG/GameViews/GameScreenModel+SidebarSizes.swift:30-37 — in the vertical split each column is bounded by the other's stored, unclamped width: stored 500 and 400 px on a 656 px share render as 256 and 240 and resizing feels stuck — clamp the other width first (Verified).

- **Severity:** Low

### 5.81 Small findings: Adventure (grouped)
- Modules/AdventureRPG/Generator/AdventureRootModel+Generator.swift:428-433 — `saveWorld` returns nil also when cancelled, so Cancel while a Solo Game's world is saved shows "A place could not be saved" instead of returning to the outline — check cancellation before throwing `saveFailed` (Verified)
- Modules/AdventureRPG/Controller/AdventurePdfReviewController.swift:173-181, 253-254 — a Map without a background (made from text in the review) still offers the "Adventure" (Photo) segment, which always fails with "This item cannot be changed" — offer it only when `photoId` is set (Verified)
- Modules/AdventureRPG/Model/AdventurePdfReviewModel.swift:388-395 — a failed Photo assignment keeps the sheet open while the failure alert is attached to the view below it, so the message is likely not shown; `addCurrentText` closes the sheet first — do the same here (Likely)
- Modules/AdventureRPG/Model/AdventurePdfReviewModel.swift:406-425 — entries moved into a Map as rooms stay offered as room/Table/Character text; choosing one again copies the map link into another item — remove or exclude them (Likely)
- Modules/AdventureRPG/Generator/AdventureGeneratorAssembler.swift:66-76 — a title or place name the game master cleared is accepted by Create, giving an unnamed Adventure, folders and Maps — fall back to a default name or disable Create (Verified)
- Modules/AdventureRPG/Generator/AdventureGeneratorView.swift:511-517 — `@ViewBuilder` computed property `progressText` against the project convention — merge into `AdventureGeneratorProgressText` (Verified)
- Modules/AdventureRPG/CoMaster/CoMasterTree.swift:131-142 and Root/AdventureRootModel+PdfEntries.swift:41-45 — `reachableIds`, `endings` and `importedEntries` are used only by tests — remove or note as test seams (Verified)

- **Severity:** Low

### 5.82 Small findings: Character, Rule and Table (grouped)
- Modules/CharacterRPG/Generator/CharacterRuleRun.swift:329,642,670 — `isOptional` is documented as "not offered again once the value has something", but another option stays offered (a second hero class can be added at a later level-up) — offer nothing when the value is non-empty, or fix the doc (Verified)
- Modules/CharacterRPG/View/CharacterGeneratorView.swift:453-500 — a `countFrom` choice with 0 points still offers enabled toggles (`count <= 1` returns 1); the tap bounces back and silently locks the slot; with count 1, a ranked offer's stepper reaches 2 but the setter refuses — use `count` as the limit when `countFrom` is set (Verified)
- Modules/CharacterRPG/View/CharacterRuleStepEditorView.swift:22-41 — the footer says steps run from top to bottom but they cannot be reordered; `CharacterRuleStepEditorModel.move` is used only by a test — add `.onMove` or remove `move` (Verified)
- Modules/CharacterRPG/Generator/CharacterLevelUpModel.swift:258-266 — `apply` does not check `isPresented`; a second tap during dismissal would add formula amounts twice — guard on `isPresented` (Likely)
- Modules/CharacterRPG/Generator/CharacterRuleRun.swift:660-665,752-760 — a choice with explicit options plus one dice Table only ever rolls Table rows (`weighted` ignores the options) — weight only when `options` is empty (Verified)
- Modules/CharacterRPG/Generator/CharacterRuleRun.swift:145-155,215-222 — plain sub-choices of a list entry taken twice share the key by entry name, so two ranks give one sub-choice — key by the pick id (Likely)
- Modules/CharacterRPG/Generator/CharacterAdvisor.swift:35-58 — the same choice name of several levels is listed once per level and uses up `maximumChoices` = 12, dropping later choices — merge by name (Verified)
- Modules/CharacterRPG/Generator/CharacterAdvisor.swift:98-106, CharacterStoryWriter.swift:100-120 — Rule/Table words and concept are not wrapped in `UntrustedPromptText.fenced`, unlike the two Rule readers (output only affects story, tags and picks among offered options) (Verified)
- Modules/CharacterRPG/Generator/CharacterRuleCleanup.swift:17-31 — `withoutSharedNames` ignores conditions and levels, so a conditional sub-spread strips names from the main spread — compare only spreads that apply together (Likely)
- Modules/CharacterRPG/Generator/CharacterRuleSheet.swift:51 — every `sheet` builds a whole `CharacterRuleRun` (lowercasing all Table rows) just to call `poolEntries`, twice per render of the values section — make `poolEntries` static (Verified)
- Modules/CharacterRPG/View/CharacterRuleStepDetailView.swift:336-355,540-560 — empty or duplicate option/cost names are stored and give duplicate `ForEach` ids and an empty rollable option — filter when building actions (Likely)
- Modules/CharacterRPG/Controller/DataController.swift:91-97 — `storeTraits` changes rows without `save()` or in-flight marking; a session without another save, or another module's rollback, drops them and they are recomputed at the next launch — save after writing (Verified)
- Modules/CharacterRPG/Controller/EditController.swift:383-401 — a Character made from a generated table sheet (`addItem(sheet:)`) never calls `takeSheetTraits` and is already marked read, so a "Level"/"Height" entry is ignored, unlike PDF import and the Siri create intent — call it after the entries are added (Verified)
- Modules/CharacterRPG/Controller/EditController+PdfImport.swift:108-113 — PDF sheet and non-blueprint stat block Characters are saved with the legacy `.item` category (Validate converts it to `.entry`), so "New Monsters & NPCs from PDF" results are never found by "level N monster" or by `monsterIds(named:)`; `generateQuickCharacter` and `addItem(sheet:)` use `.item` too — decide the intended category (Verified; intent Unverified)
- Modules/CharacterRPG/Root/CharacterRootModel+RuleGenerator.swift:78 — `withGroups` uses the depth limit (10) as a cap on the number of models, so nested groups are skipped for Characters with many groups (blueprint sheet, `groupIds(of:)`) — track depth instead (Verified)
- Modules/CharacterRPG/Root/CharacterRootModel+RuleGenerator.swift:400 — `addCreature` compares `entry.name.lowercased()` with the level names, so a linked level entry is not filled; `createCharacter` uses `ruleName(of:)` — use it here too (Verified)
- Modules/CharacterRPG/Root/CharacterRootModel.swift:111-145 — `readSheetTraits` never checks cancellation, so after a store swap the old run goes on with the old data controller and the new item list — check `Task.isCancelled` in the loop (Likely)
- Modules/CharacterRPG/Controller/EditController+PdfImport.swift:27-35 — `saveImportedCharacter` is called by tests only — move the tests to `importCharacter` and remove it (Verified)
- Modules/TableRPG/Root/TableRootModel+PdfImport.swift:218-238 and Modules/RuleRPG/Controller/RulePdfReviewController.swift:98-133 — Dice items made by the table import are not review items, so "Discard" in the Rule review leaves them behind — report the Dice ids the import made and delete those nothing else uses (Verified).
- Modules/RuleRPG/Model/RulePdfImportModel.swift:503-507, 660 — a book with only stat blocks and "Make Monsters" off passes the text check, saves nothing and ends with "The rules could not be saved." — check for something to save under the chosen options, or say why nothing was made (Verified).
- Modules/TableRPG/Root/TableRootModel+PdfImport.swift:135-146 and View/TableFromPdfPresentationModifier.swift:79-88 — with one new and one reused Table no folder is made and `folderName`/`firstTableId` come from the first imported one, so the alert can say the new table was created "in" the reused Table's name; a count of 1 also reads "1 tables" — take name and target from the new model and add plural variants (Verified).
- Modules/TableRPG/Controller/TableGenerationController.swift:`matchingEntry` — a dice table with a gap in its ranges still falls back to the entry by position and shows an unrelated row; open since CODE_AUDIT_27 §5.28, and PDF import now produces such tables and only notes the gap in the description — fall back by position only when no entry has a range (Verified).
- Modules/TableRPG/Intent/CreateRandomTableIntent.swift:101-108 — up to 100 rows are added one by one, each saving the whole table with its own undo step — build the model with its entries and save once (Verified).

- **Severity:** Low

### 5.83 Small findings: Foundry import and app shell (grouped)
- Modules/RolePlayGameKit/Import/Foundry/FoundryVTTDomainMapper.swift:86 — legacy (v9, NeDB) scenes store `grid` as a number and `gridType` beside it, so `grid.size` is missing and 100 px is assumed: pin centres and hex scale are off — read a numeric `grid` too (Likely).
- Modules/RolePlayGameKit/Import/Foundry/FoundryVTTDomainMapper+Documents.swift:30-31 — with "Adventures" switched off, the actors, scenes and journals inside an Adventure document are not imported even though their own categories are on; recurse into the children regardless and only skip the wrapper item (Verified).
- Modules/RolePlayGameKit/Import/Foundry/FoundryVTTDomainMapper+SceneDocuments.swift:70-83, UniversalVTTDomainMapper.swift:83-95 — `MapModel.pixelsPerMeter` is left 0 although the grid size (and for Foundry `grid.distance`/`units`) is known, so light and sight radii on imported maps are guessed from the canvas — set it from the grid (Verified).
- Modules/CoreRPG/Foundry/FoundryLevelDBReader.swift:186-216 — the reconstructed-bytes limit is per data block, not per table as the comment intends; prefix sharing lets about 1 MiB of table build about 400 MB of keys before `includeDecoded` rejects it — sum `decodedBytes` across blocks in `records(in:)` (Verified)

- **Severity:** Low

### 5.84 Small findings: CoreRPG (grouped)
- Modules/CoreRPG/Controllable/CloudDownloadController.swift:107 — an iCloud entry whose item changed since the list was shown is not counted in `skipped` (URL entries are), so the summary under-reports — count it (Verified)
- Modules/CoreRPG/Controllable/CloudDownloadController.swift:165-169 — `currentFileUrl` checks only the location, not that it is still the listed file, against the doc comment at 71-73; an item re-pointed to another address meanwhile gets the irreversible Replace chosen for the old one — compare with the plan entry's file (Verified)
- Modules/CoreRPG/Controllable/CloudDownloadController.swift:85-93 — with any Replace, the DataMutationCoordinator lock is held over all remote downloads (up to 300 s each), so CloudKit sync batches, imports and external routes wait — take the lock only around each item's re-point (Verified)
- Modules/CoreRPG/Controllable/ImageCacheControllable.swift:218-225 — a failed download is swallowed by `try?` and thumbnail creation then asks for the same file again, a second request for a dead link — return nil on failure (Likely)
- Modules/CoreRPG/Model/CharacterHeight.swift:47-57,69-75 — German feet are not recognized ("6 Fuß" reads as 6 m, stored as 600 cm, size category Huge) and "1m80" reads as 1 m — treat "fuß"/"fuss" as feet and read digits after "m" as centimeters (Verified).
- Modules/CoreRPG/Persistence/CoreDataController.swift:75-83 — `updateRows` writes into the shared context outside `chainedFlush`, without `markInFlight` and without saving, unlike every other write of this controller: another module's rollback drops the upgrade until the next launch — record it like a flushed operation, or save in the same `perform` (Verified; only caller is the Character traits upgrade, which is retried).
- Modules/CoreRPG/LGViews/ItemHeaderEditorView.swift:146-159 — one Save records up to four undo steps (`update` plus three `saveField`), so Undo takes back only part of it — wrap in `asOneUndoStep` as `GroupEditorController.save` does (Verified)
- Modules/CoreRPG/LGViews/CloudDownloadView.swift:151 — the footer says "after you tap Download", the button is "Apply" (line 92) — name the right button, update the translations (Verified)
- Modules/CoreRPG/LGViews/CloudDownloadView.swift:74-82 — Cancel is disabled while downloading, but swipe or Escape still dismisses the sheet; the work (including Replace) goes on and the summary with the failures is never shown — add `interactiveDismissDisabled(isDownloading)` (Likely; `CloudFolderScanView` has the same gap while syncing)
- Modules/CoreRPG/LGViews/CloudDownloadView.swift:222 — failed files are listed by item name with `id: \.self`; equal or empty names give duplicate ids and blank rows (also rows at 304 and 359 are blank for an unnamed item) — list by item id and fall back to "Untitled" (Verified)
- Modules/CoreRPG/LGViews/CloudDownloadView.swift:282-286 — the destructive menu item "Remove All" only clears cached copies but reads as removing the items — label it "Remove All Caches" (Verified)
- Modules/CoreRPG/Views/PanelResizeHandle.swift:88-100 — `startValue` is cleared only in `onEnded`; a cancelled `DragGesture` (macOS, visionOS) leaves it set, so the grip stays dark and the next drag starts from the old size — keep the start in `@GestureState` (Likely)
- Modules/CoreRPG/Views/PanelResizeHandle.swift:40-86 — the custom control has no hover effect on visionOS, and VoiceOver gets no value and no action for the double-tap reset — add `hoverEffect`, `accessibilityValue`, a named reset action (Verified)
- Modules/CoreRPG/LGViews/ItemHeaderEditorView.swift:209-249 — the card now also holds the traits section, but only iOS puts it in a scroll view; in a short macOS or visionOS window Save and Tags may be cut off — scroll on every platform or check with a small window (Unverified)
- Modules/CoreRPG/FileViews/ExportProgressPanelView.swift (`.fileMover`) — SwiftUI does not call the completion when the mover is cancelled (the import panel's comment says the same for the importer), so the panel stays on "Exporting N of N" and the file in Caches is kept; use the variant with `onCancellation` (Likely)
- Modules/CoreRPG/FileViews/SingleImportModels.swift:325-350 (`keepChanges`) — no finding in behaviour traced; the doc comment says "all that the review left as it was" but only the reviewable fields (name, description, tags, file, entry name/content) are restored, which relies on the merge keeping the newer clock for all other fields; say so in the comment (Unverified for non-CRDT fields such as `displayState`, which `merge` takes from the current item anyway)
- Modules/CoreRPG/Import/ImportReuse.swift:206-217 — `removeImportAdditions` queues the changed library items but never saves, unlike the delete of made items; when a review removes only reused items, the removal waits for the next unrelated save or app backgrounding — call `save()` after the loop (Verified).
- Modules/CoreRPG/Import/ImportReuse.swift:208-211 — a group made for a merge is removed with `ItemControllable.delete`, which does not take its links out of the register (they were registered by `replaceImportedModel`), so stale rows stay stored; harmless to "used by" (missing sources are skipped) — deregister the group's links first (Likely).
- Modules/CoreRPG/Import/ImportReuse.swift:184-192 — `importCandidates` normalizes every library item name (split, lowercase, regex) on the main actor, once per imported thing; n x m work in large Rule or Adventure imports — build one name index per import (Verified, cost not measured).
- Modules/CoreRPG/Links/LinkReplaceController.swift:80 (with :101-117) — a link whose occurrence is not found gets `range` = the whole text; `LinkHighlightTextModel` keys links by range start and would then skip the whole text after position 0. Reachable only if one text holds the same link both canonically and with a lower-case id or other escaping — drop unfound links instead of giving them the full range (Verified in code, trigger unlikely).
- Modules/CoreRPG/Import/ExternalImportSourceRegistry.swift:58-78 — a truncated or unreadable `sources.json` makes `resolve`/`claim` throw on every later import with no recovery path — move an undecodable (not newer-version) index aside and start a new one (Verified).
- Modules/CoreRPG/Tips/MasterRPGTips+Sharing.swift:14, 18 — "See your join code" and its message have no Thai translation — add `th` to the CoreRPG catalog (Verified).
- Modules/CoreRPG/Navigator/Core/NavigationSend.swift:105-112 — `resume(.auto)` with no remaining values still cancels the pending `resumeTask`, so an unrelated single send consumed within the delay can drop the rest of a running multi-step route (project patch; depends on delivery timing) — return early when `values` is empty (Unverified)
- Modules/CoreRPG/ScenesManager/ScenesManager.swift:315-327 — `dismissWindow(_:closed:)`: no caller passes `closed` — remove the parameter (Verified)
- Modules/CoreRPG/Widget/ContentWidgetSnapshot.swift:90-96 — `rootURL` / `itemURL` break the `Url` casing rule — rename (Verified)
- Modules/CoreRPG/Route/AppNavigationModel.swift:6-15 — the two `#if` branches declare the same `init` — declare it once outside the condition (Verified)

- **Severity:** Low

### 5.85 Small findings: Dice, Audio, Pdf, Photo, Space, Weather (grouped)
- Modules/AudioRPG/Controller/ItemSoundController.swift:66,83 and Modules/AudioRPG/Root/AudioRootModel+ItemSound.swift:31-44 — a loop loads the whole (possibly long) ambient file into memory and every one-shot reads it again — play from a file URL or cache the one-shot data (Verified)
- Modules/AudioRPG/Controller/ItemSoundController.swift:57-97 — item sounds never set up the audio session, so in the library, before the game or the playlist configured it, the sound plays under the default category (muted by the ring switch, stops other apps' music) — prewarm the session category first (Likely)
- Modules/AudioRPG/Controller/ItemSoundController.swift:88-95 — `stopAll()` is called only by tests — remove it or call it where the game stops (Verified)
- Modules/AudioRPG/Audio/VolumeSliderScale.swift:7,15,19,53 — doc comments still describe a drawn tick; `VolumeSlider` says none is drawn — reword (Verified)
- Modules/AudioRPG/Root/AudioRootModel.swift:113-118 — `setUp` without a context keeps the old sync controller and task, unlike the twins fixed in CODE_AUDIT_31 §5.55; production never passes nil — drop both first (Verified)
- Modules/AudioRPG/Resources/Localizable.xcstrings, Modules/DiceRPG/Resources/Localizable.xcstrings — 3 intent texts (Audio) and 12 keys (Dice, e.g. "Sum Up", "Compare", "Rerolls", "R%lld: %@") have German but no Thai — add the translations (Verified)
- Modules/PhotoRPG/View/PhotoSummaryExtractionView.swift:52-64 — `.task` reruns on every appearance: no `guard case .loading` and no `Task.isCancelled` check (both are in PdfRPG/View/SummaryAnalysisView.swift:66-68), so a finished analysis is discarded and a cancelled load can show "unavailable" — add the two guards (Likely)
- Modules/PhotoRPG/View/DetailListView.swift:29-33 — Extract Information is offered for video photos, but `analysisImage` returns nil for them and the user is told the file could not be loaded — hide it for video or analyze the poster (Verified)
- Modules/PhotoRPG/Intent/PhotoManagementIntents.swift:45, 55-58 — Create Photo accepts `.movie` through `config.fileTypes` but stores with `resetPhoto(data:)`, which only decodes pictures, so a video fails with a generic error — allow `.image` only, or import videos through the video path (Verified)
- Modules/PhotoRPG/Root/ModuleConfiguration.swift:11, Modules/PhotoRPG/Photo/InlineImporterView.swift:78-83 — `.movie` also offers avi/mpg/3gp, which are classed as `.image` (CoreRPG/Files/PhotoMediaKind.swift:20-31) and stored unconverted as a broken photo — route every type conforming to `.movie` through `PhotoVideoImporter` (Likely)
- Modules/PhotoRPG/Photo/InlineImporterView.swift:181-209 — a second video import cancels the first, whose late `videoImportProgress = nil` hides the new import's progress and Cancel button — only clear it when the task was not cancelled (Likely)
- Modules/PhotoRPG/Texture/PhotoTextureScanController.swift:39-41, PhotoTextureScanner.swift:62 — the scan reads the 1280 px analysis image, so tiles stay far below the intended window size (`maximumWindowSide` 640 is effectively not reached) and very wide pictures get no window yet count as scanned — decode the scan image with a larger bound (Verified)
- Modules/PhotoRPG/Texture/PhotoTextureScanModel.swift:93-101 — history is written only from Add, so a scan that finds nothing rereads the whole library next time; a tile whose file write fails is swallowed (PhotoTextureScanController.swift:57-62) and its source photo is still recorded as scanned — record finished scans without finds, and leave failed sources out (Verified)
- Modules/PhotoRPG/Texture/PhotoTextureScanView.swift:70, 118 — `photosToScan` walks every library item and parses the UserDefaults history twice per body evaluation — cache the count in the model (Verified)
- Modules/PhotoRPG/Texture/PhotoTextureScanView.swift:249 — the accessibility label ends in "texture from " when the source photo has no name — use a second string without the source (Verified)
- Modules/SpaceRPG/Space/SpaceSceneView.swift:6-93 and Modules/SpaceRPG/Root/SpaceRootModel+Import.swift:6-20 — dead public API (`SpaceSceneView`, `hasScene`, `loadSceneEntity`, `SpaceSceneLoadError`, `sceneVersion`, `addSpace`): no caller in Modules, Sources or Tests since commit fddb32b9b removed the map scene overlay and table building layer — delete both files (ask first) (Verified).
- Modules/SpaceRPG/Root/SpaceRootModel.swift:102-107 — `setUp` cancels the old sync task but keeps `syncDataController` when called without a context; twin of the teardown that CODE_AUDIT_31 §5.55(7) applied to Table/Pdf/Dice/Map/Weather, Space was not covered — drop both before the `if`, like `WeatherRootModel.setUp` (Verified).
- Modules/WeatherRPG/View/WeatherViewer.swift:122-126 with Modules/WeatherRPG/Weather/LightningView.swift:137-141 — if a player's own periodic strike is running when the game master's shared strike arrives, the shared bolt is dropped (`strike` refuses) but the lightning sound still plays, so sound and picture do not match — let an incoming strike replace the running one, or play the sound only for a strike that started (Verified).
- Modules/SpaceRPG/Space/SpaceViewerSubviews.swift:76 — "Moved to Immersive Space" has a German but no Thai translation (the only translatable key in either module missing a language) — add `th` (Verified).
- Modules/SpaceRPG/Intent/SpaceEntity.swift:14 and OpenSpaceIntent.swift:20 — the English entity type name and the Open intent's parameter title read "Space", while every other intent string says "3D Object" (German already translates the key as "3D-Objekt") — use "3D Object" (Verified).
- Modules/SpaceRPG/Root/ViewerRootView.swift:44-52 — `toolbarContent` is still a computed property in an extension; the Weather twin became a `ToolbarContent` struct (CODE_AUDIT_30 §8.7) and CLAUDE.md asks for that — same change here (Verified).
- Modules/SpaceRPG/Space/SpaceViewerSubviews.swift:272-275 — the iOS/macOS `RealityView` `update:` closure only holds a `guard` and does nothing — remove the closure (Verified).

- **Severity:** Low

---

## 6. Security

Untrusted input (imported packages, PDFs, pictures) and App Review. No secret was found in tracked files (history not scanned); App Group, iCloud container, `aps-environment` and privacy manifests are consistent.

### 6.1 Template memo table still allows quadratic memory from a few MiB of template.json
- **Location:** Modules/CoreRPG/Foundry/FoundrySystemPackageDecoders.swift:142-163, 186-213
- **What:** The memo stores a fully merged dictionary per template. The inheritance depth cap counts only the live recursion stack, so it does not apply when parents are already memoised, and the 500,000-field cap is checked only after a subtype is flattened.
- **Why:** 4,096 templates where `t_i` lists `t_(i-1)` and adds 100 fields, listed in order by one subtype: each resolves at depth 2, and the memo holds about 100 x 4096^2 / 2 = 800 million entries from about 4 MiB of JSON. Importing such a system package is killed for memory (gap in audit 26 §6.1 / audit 27 §6.2).
- **Action:** Count the fields stored in the memo against the same total budget (throw while resolving), or memoise each template's chain depth and apply the depth cap to it.
- **Severity:** Medium
- **Confidence:** Verified

### 6.2 Two more quadratic scanners over package text (twins of audit 26 §7.4 / audit 28 §6.3)
- **Location:** Modules/CoreRPG/Foundry/FoundryTextDecoder.swift:129-160; Modules/CoreRPG/Foundry/FoundrySystemPackageDecoders.swift:273-300
- **What:** `invisibleOpener` searches to the end of the text for `>` at every `<script`/`<style` opener and remembers nothing when there is none. `FoundryReferenceDecoder.references` searches to the end for `}` after every `@Item[...]{` that is never closed. Neither checks for cancellation.
- **Why:** A description of 1 MiB of repeated `<script ` (no `>`), or of `@Item[a]{` (no `}`), costs about 10^10-10^11 comparisons; the preflight spinner runs for minutes and cannot be cancelled. The reference scan runs on every string of every document.
- **Action:** Stop searching once a search has failed (a "no closer ahead" flag, as `strippingTags` and `removingComments` have); bound the label length; add a timing test for both shapes.
- **Severity:** Medium
- **Confidence:** Verified

### 6.3 Numbers of a decoded Rule step are not bounded
- **Location:** Modules/CoreRPG/Model/RuleStep.swift:136-158 (decoder); same gap for the amount in Modules/CoreRPG/Model/RuleBonusRow.swift:18-29. Consumers: Modules/CharacterRPG/Generator/CharacterRuleRun.swift:691-696 and :873
- **What:** `RuleStepLines` states that a shared or imported Rule must not make the generator count for minutes or overflow, and clamps to `largestNumber` (the step editor and the model-draft path do too). The typed decoder, which is what packages and CloudKit rows go through, takes `amount`, `minimum`, `maximum` and `count` as they are; `RuleBonusRow.rows` takes any amount that fits in `Int` from a Table row.
- **Why:** An imported Rule with a spread step whose `minimum` is near `Int.max` traps on `minimum * names` when the step is rolled; a huge `amount` with a huge `maximum` loops one point at a time and hangs; a huge `add` amount traps when added to a held value.
- **Action:** Clamp every numeric field (step, cost, requirement) in the decoder and in `RuleBonusRow` with `RuleStepLines.clamped`.
- **Severity:** Medium
- **Confidence:** Verified (crafted or absurd input only)

### 6.4 Numbers of an imported Rule are not limited when they are run
- **Location:** Modules/CharacterRPG/Generator/CharacterRuleRun.swift:676, 689-697, 866-874 (decode site without clamping: Modules/CoreRPG/Model/RuleStep.swift, `init(from:)`)
- **What:** `RuleStepLines.clamped` is applied to old text lines and model answers only; typed steps from a package or sync are used as decoded.
- **Why:** A shared Rule with `spread` amount/maximum near `Int.max` loops forever on the main actor; a huge `minimum` or two huge `add` amounts trap on overflow; a huge requirement `rank` makes `Array(repeating:count:)` allocate without bound. `largestNumber` documents that this must not happen.
- **Action:** Clamp all numbers of `RuleStep`, `RuleStepCost` and `RuleStepRequirement` in decoding (or when the actions are built).
- **Severity:** Medium
- **Confidence:** Verified

### 6.5 A decoded Character level is never range-checked and can trap
- **Location:** Modules/CharacterRPG/Model/ValueModel.swift:75 (`init(from:)`), Modules/CharacterRPG/Controller/DataController.swift:36-37; consumers Modules/CoreRPG/Model/LevelSearch.swift:62-66, Modules/CharacterRPG/Generator/CharacterLevelUpModel.swift:98-100
- **What:** `level` is decoded as any `Int`. Only the header editor (`updateTraits`) and the sheet reader clamp to `levelRange`; `.gmz` import, peer packages and the store mapping do not.
- **Why:** A crafted or damaged package with level `Int.min` traps in `levelDistance` (`lowerBound - characterLevel` overflows) on the next level search such as "level 3 monster", and `Int.max` traps in `newLevel` (`level + 1`) when Level Up is opened. The value is persisted and synced, so the crash repeats.
- **Action:** Clamp to `levelRange` where the value is read (the `level` getter is the single choke point) and keep the setter clamped too.
- **Severity:** Medium
- **Confidence:** Verified

### 6.6 A very long word in a PDF makes the OCR vocabulary use quadratic memory
- **Location:** Modules/GeneratorRPG/BasicAI/AdventurePdfImport/AdventureImageText.swift:409-417, 449-456 (`AdventureOcrVocabulary.init`, `masks(of:)`)
- **What:** For every distinct word of 5 letters or more, one copy of the word per letter is built and kept in a dictionary. The word is any run of letters in `rawText` (all pages), with no length limit.
- **Why:** A crafted or broken PDF with 100,000 letters drawn without a space gives 100,000 strings of 100,000 characters (about 10 GB), so the Adventure, Map, Character and Rule imports are killed while reading picture text. The same growth, much smaller, applies to scripts written without spaces (Thai).
- **Action:** Skip words longer than about 40 letters in `init` and in `correction(of:)`.
- **Severity:** Medium
- **Confidence:** Likely (the code is traced; that PDFKit returns such a run as one token was not run)

### 6.7 Unchecked numbers from the book text can trap on integer overflow
- **Location:** Modules/GeneratorRPG/BasicAI/RulePdfImport/RulePdfStepDeriver.swift:352-353, 508-514, 537-539; source of bonus amounts Modules/CoreRPG/Model/RuleBonusRow.swift:22 (`steps` passes it on at :64)
- **What:** Amounts matched with `(\d+)` become `RuleStep.amount` without `RuleStepLines.clamped`, which the typed-line parser applies. `limit + limitBonuses...reduce` adds them with plain `+`.
- **Why:** A table row such as "Stärke oder Härte +9223372036854775807" is stored in the imported Rule, and the generator then traps at `current + step.amount` (CharacterRuleRun.swift:873), every time and on every synced device. With a cost grid and a "maximum ... 12" sentence, a row "Stärke und Härte +9223372036854775807" traps during the import itself.
- **Action:** Clamp every number the deriver and `RuleBonusRow` take from text with `RuleStepLines.clamped`, and drop rows that are out of range.
- **Severity:** Medium
- **Confidence:** Verified (needs a crafted or broken PDF)

### 6.8 Embedded-picture search decodes PDF image streams of any size
- **Location:** Modules/PdfRPG/Pdf/PdfEmbeddedImageExtractor.swift:96-136, 199-230 (caller PdfCharacterSource.swift:68)
- **What:** `candidate(from:)` bounds only the minimum side, aspect ratio and background shape, then `CGPDFStreamCopyData` inflates the whole stream and `jpegData(fromRaw:)` / the JPEG 2000 path decode and re-encode it at full size. There is no maximum dimension or pixel count.
- **Why:** "New Character from PDF" on a PDF with a huge (or flate-bombed) image in its first three pages allocates hundreds of MB to GB and can get the app killed. The other decode paths are bounded (`ImageDownsampler` 16,384 px / 150 MP, `PdfPageImageFinder.maximumKeyedPixels`); CODE_AUDIT_Pdf_Extraction 6.1 only fixed the integer overflow.
- **Action:** Skip the stream before copying it when `ImageDownsampler.declaredSize(width:height:)` says it is over the limits (a tighter cap is enough for a portrait).
- **Severity:** Medium
- **Confidence:** Likely

### 6.9 Map atlas import decodes pictures with its own thumbnail helper and skips the declared-size limit
- **Location:** Modules/MapRPG/PictureImport/MapAtlasImportModel.swift:262-283
- **What:** `copy(of:side:)` calls `CGImageSourceCreateThumbnailAtIndex` directly. `ImageDownsampler.downsampledImage` (CoreRPG/Extensions/Image+AKImage.swift:237-247) does the same but first refuses images whose header declares more than the limits (CODE_AUDIT_23 §6.7).
- **Why:** A user picks a small PNG (or a map book holding one) declaring e.g. 30000 x 30000; it is decoded twice, several in parallel, which can exhaust memory and kill the app.
- **Action:** Replace `copy(of:side:)` with `ImageDownsampler.downsampledImage(from:maxPixelSize:)`. `AdventurePdfImportModel.thumbnail(of:)` (AdventureRPG/Model/AdventurePdfImportModel.swift:514-524) is the same copy and can use it too.
- **Severity:** Medium
- **Confidence:** Likely (missing guard verified; memory peak not measured)

### 6.10 No privacy policy link inside the app
- **Location:** `Modules/RolePlayGameKit/View/SettingsView.swift` (Settings sections); no other Swift file or catalog holds a privacy policy link
- **What:** A search of all Swift files under `Modules/` and `Sources/` finds no privacy policy link or text; Settings has Support, Manage Data, Data Checks, Siri, Tips, Join Codes and Reset only. The support screen sells in-app purchases.
- **Why:** App Review Guideline 5.1.1(i) requires every app to link its privacy policy in App Store Connect and inside the app in an easily accessible way. A review can reject the build for this.
- **Action:** Add a "Privacy Policy" link to Settings (all four platforms; on tvOS show the address as text or a QR code).
- **Severity:** Medium
- **Confidence:** Verified (absence) / Likely (review outcome)

### 6.11 Small findings: app targets, entitlements, metadata, scripts (grouped)
- Sources/RPGShare/Resources/InfoPlist.xcstrings, Sources/DiceRollerWidget/InfoPlist.xcstrings — `CFBundleDisplayName` is "Master RPG" in German only; English and Thai are the target names "RPGShare" (shown in the share sheet) and "DiceRollerWidget" — use "Master RPG" in all languages; the German-only `NSHumanReadableCopyright` mismatch (en empty) goes with it (Verified)
- MasterRPG.xcodeproj/project.xcproj:94, 1620-1680; Sources/RPGShare/ShareViewController.swift:66-99 — the MasterMac "Embed Extensions" entry for RPGShare.appex is filtered to ios/xros, so the Mac app ships no share extension (the Release Mac product has no PlugIns folder) although RPGShare keeps a macOS branch and macOS settings — embed it on macOS or delete the macOS code (audit 27 §6.11 still open) (Verified)
- Resources/MasterRPG-Mac-Debug.entitlements, MasterRPG-Mac-Release.entitlements — no `com.apple.security.files.bookmarks.app-scope`, while `FileBookmarkController` creates `.withSecurityScope` bookmarks on macOS; the signed Release build confirms the key is absent (audit 27 §6.9 still open) — add the key, then check a bookmark survives a relaunch (Verified absent / Unverified effect)
- MasterRPG.xcodeproj/project.xcproj:1628, 1652-1654 — MasterMac asks for the Downloads folder read-only entitlement and ships Desktop/Documents/Downloads usage descriptions, but no code reads those folders directly (user-selected access covers the pickers) — drop both, App Review questions unused sandbox access (Likely)
- MasterRPG.xcodeproj/project.xcproj:1428-1432 and the TV/Mac copies, Resources/InfoPlist.xcstrings — the camera text does not mention LiDAR room scanning (RoomPlan); "other player", "if the user select files", "Download folder" are user-visible typos; MasterTV carries camera and photo library texts for hardware it does not have — reword in all three languages (Verified)
- Sources/MasterRPG/Window/WindowUtilityList.swift (Table Players window) with WindowViewerList.swift `WindowViewerSetUpViewModifier` — the content asks for `minWidth: 340`, then the shared modifier applies `minWidth: 600`, so the window cannot be narrowed below 600 — let the modifier skip its frame for this window (Verified)
- Sources/DiceRollerWidget/ContentWidgets.swift:20-22, 108-111 — the small widget shows the count and a fixed plural word, so one item reads "1 characters" / "1 adventures" — use an inflected or plural-varied string with the count (Verified)
- Sources/DiceRollerWidget/AccessoryDiceView.swift (circular case) — before the first roll the Lock Screen widget shows "0" as if it had been rolled — show the die symbol only (Verified)
- Resources/RPGResources/Resources/MasterRPG.storekit, Modules/RolePlayGameKit/InApp/MasterRPG.storekit — the StoreKit test configuration is copied into both frameworks of the Release app — remove it from the target resources (Verified in the Release-iphoneos product)
- .build/.lock, .build/workspace-state.json, Resources/RPGTabletopGameContent/.swiftpm/**/xcuserdata/** — build state and per-user Xcode files are tracked in git — untrack and add to .gitignore (Verified)
- Sources/MasterRPG/Window/WindowViewerList.swift, WindowLinkList.swift — unused `@Environment(\.colorScheme)` in both set-up modifiers, which only adds invalidations — delete (Verified)
- Scripts/verify_localization.rb, verify_accessibility.rb — both currently exit 1: one stale key "Hidden from Players" in the GameRPG catalog, and a fixed font size at Modules/MapRPG/Map/MapPartyStandardArt.swift:234 — fix in those modules (root cause outside this scope) (Verified, ran both; verify_snapshot_view_coverage passes at 80.63%)

- **Severity:** Low

---

## 7. Performance

Found by reading; nothing was profiled.

### 7.1 Per-page passes of the table and text readers have no element limit and no cancellation
- **Location:** Modules/GeneratorRPG/BasicAI/TablePdfImport/TablePdfRuledGridFinder.swift:25-30, 49-57, 165-178; TablePdfImport/TablePdfGridFinder.swift:257-272 (`drawnRightEdge`); TablePdfImport/TablePdfImport.swift:192 with TablePdfMark.swift:60-83; AdventurePdfImport/AdventureReadingOrder.swift:99-127 (`narrowRowSplit`); AdventurePdfImport/AdventureStatIcons.swift:48-68
- **What:** These steps are quadratic in what one page draws and never check for cancellation. The ruled-grid finder gets up to 200,000 shapes (`CharacterSheetDrawingReader.maximumShapes`) and compares each rule with every group, while `PdfLayerBoxes` stops at 20,000 for exactly this reason. `TablePdfMark.shaded` renders the whole page once for every tall one- or two-digit word.
- **Why:** A page with 100,000 short lines of different widths needs billions of comparisons, and Cancel does nothing until the page is done. A page with a damaged text layer and hundreds of tall numbers triggers hundreds of page renders, although the marks matter only for headings of lists.
- **Action:** Apply the same shape cap to the grid finders and a cap to marks per page (or render the page once and sample all marks from it). Poll `Task.isCancelled` in the group, rule and split loops.
- **Severity:** Medium
- **Confidence:** Verified (code paths); run times are estimates, not measured

### 7.2 Room canvases that draw nothing still build the whole room list on every pan and zoom frame
- **Location:** Modules/MapRPG/Map/MapRoomCanvas.swift:56-57, 96-116, 135-160 (both passes mounted by MapEditorCanvas via MapRoomOverlayCanvas); fill outlines also Modules/MapRPG/Map/MapStructureViews.swift:65, 86
- **What:** `orderedSnapshots` is computed in `body` for every (phase, display mode) pair, although (base, player), (fog, master) and (fog, reader) draw nothing. It also computes `MapFillOutline.path` for every visible fill in player mode, where the fog never strokes it.
- **Why:** One of the two overlay canvases is always wasted work plus an empty viewport-sized layer. On a hex map fitted to the screen that is a second pass over up to 20,000 cells per frame; a generated "surroundings" fill with many points has its edge set rebuilt twice per frame on player devices.
- **Action:** Do not mount (or return early from) a canvas whose phase draws nothing; build the outline only for the stroking pass, and cache it with the room node's path as `bounds` already is.
- **Severity:** Medium
- **Confidence:** Verified (work traced; frame cost not measured)

### 7.3 Overview locator is built on the main actor
- **Location:** Modules/MapRPG/PictureImport/MapAtlasImportModel.swift:90; Modules/MapRPG/PictureImport/MapPictureLocator.swift:47-52, 187-233
- **What:** `MapPictureLocator.init` draws the overview three times, builds two padded copies with summed-area tables and runs two 2D FFTs (about 1024x1024), synchronously inside the `@MainActor` `read`.
- **Why:** Choosing files freezes the UI before the progress sheet can animate, longest in Debug and on older devices.
- **Action:** Build the locator in a `@concurrent` function.
- **Severity:** Medium
- **Confidence:** Verified

### 7.4 Lighting is rebuilt once per pin and once per pin write in flashlight mode
- **Location:** Modules/MapRPG/Model/MapModel+Geometry.swift:28-30 (callers GameController+Sync.swift:45-52, GameController+Pins.swift:23 and :50); Modules/MapRPG/Model/MapModel.swift:166-173 with MapModel+Flashlight.swift:31-58 (loops: GameController+PinHeight.swift:34-72, GameController+PinUpdate.swift:133-142, GameController+BattleSync.swift:101-112, GameController+Metadata.swift:341-346)
- **What:** `isPinVisibleToPlayers` constructs a full `MapLighting` (wall cutting against openings, seers) for every pin; `pinsVisibleToPlayers` uses it and runs for every `.mapState` and live-state comparison. Every `mapPins` write also runs `exploreByLight` (lighting, outlines, raster of up to 192x192 cells), including writes that move nothing (highlight, health, dead, height, photo flag).
- **Why:** A settlement or dungeon with flashlight, hundreds of wall/room edges and 30 pins computes the lighting 30+ times per broadcast and once per pin in battle/health loops, all on the main actor.
- **Action:** Build the lighting once and filter (as `hiddenPinIds(seenBy:)` does); in `exploreByLight` skip when no light source position/radius changed, and batch multi-pin updates into one write.
- **Severity:** Medium
- **Confidence:** Verified (call structure); cost not measured

### 7.5 Flashlight mode rebuilds lighting and every structure mesh on the main actor at each render
- **Location:** Modules/GameRPG/Table3D/GameBoard.swift:343-482, 721-722; GameTableModel+MapSync.swift:303-362; GameTableModel+Fixtures.swift:29-39
- **What:** One pin move in the players' flashlight view computes `MapLighting` about three times (`MapDarkness`, two `TableStructureVisibility`), samples each structure outline for light, shades every wall face strip by strip, and regenerates all structure meshes. All of it is synchronous on the main actor. Outside flashlight mode every room reveal or focus change also regenerates all structure meshes.
- **Why:** A generated building or village with a few hundred walls and furniture parts: each pin move or light switch costs work proportional to structures x strips x lights x walls, which can hitch the table and, on visionOS, drop frames.
- **Action:** Compute one `MapLighting` per map state and pass it through; keep structure entities whose inputs (outline, height, texture, light shade) did not change; do the light sampling off the main actor like the board composite.
- **Severity:** Medium
- **Confidence:** Likely (cost not measured)

### 7.6 Compiler warning: closure stored in `@Entry var sheetEntryNoteAction`
- **Location:** Modules/CoreRPG/Sheet/SheetEditorEnvironment.swift:18; set in Modules/RuleRPG/View/RuleStepsSection.swift:27-37
- **What:** `noteAction` creates a new closure on every body pass of `RuleSectionsView`. SwiftUI cannot compare closures, so each pass counts as an environment change.
- **Why:** Every `SheetEntryNoteRowView` in the Rule's sheet (one per entry row) is re-evaluated whenever `RuleSectionsView` updates. No wrong result and the views are small: a performance/warning item only.
- **Action:** Replace the closure by a small `Equatable` value type (for example `SheetEntryNoteAction`) holding the id it serves (the Rule's id) plus the handler, with `callAsFunction`, and compare the id only. The handler captures only that id and the `editing` binding, both stable for one Rule. The same id lets the note row decide whether to be a button (previous finding).
- **Severity:** Medium
- **Confidence:** Verified

---

## 8. SwiftUI / UI

### 8.1 Step editor opened on a step cannot be left with Back
- **Location:** Modules/CharacterRPG/View/CharacterRuleStepEditorView.swift:64-66 (caller: Modules/RuleRPG/View/RuleStepsSection.swift:97 passes `stepId`)
- **What:** `.onAppear` on the root list sets `openedId = openStepId` every time the list appears, not only the first time.
- **Why:** In a Rule, tap the step line under a section: the editor opens on the step. Tap Back: the list reappears, `onAppear` runs again and pushes the same step. The list and its Done button are unreachable; on macOS there is no swipe to dismiss the sheet.
- **Action:** Open the step once (a `@State` flag, or seed `openedId` once on first load).
- **Severity:** High
- **Confidence:** Likely (relies on the standard NavigationStack re-appearance on pop; not run)
- **Lead check:** Re-read `CharacterRuleStepEditorView.swift:64-66`: `.onAppear` sets `openedId` on every appearance. The navigation behaviour was not run (Likely).

### 8.2 "Edit cover tile" opens an editor that cannot be closed on a map without a photo
- **Location:** Modules/MapRPG/View/DisplayConfigEditor.swift:211-223 (compare View/MapEditorButton.swift and View/EditTileButton.swift; Map/RootEditCanvasMap.swift:40-58)
- **What:** The button calls `MapEditorKind.map.open` with no `photoId` check. `RootEditCanvasMap` draws nothing, not even a toolbar, while it has no image, and on iOS the route is a `.managedCover` full-screen cover.
- **Why:** New map (or a map made from text by the PDF Adventure review), Config section, "Edit cover tile" on iPhone or iPad: a blank full-screen cover with no way out, so the app has to be killed. The two sibling buttons are disabled for this reason. `requestedDrawingType = .cover` also stays set, because no editor consumes it, so the next map editor opens in cover-tile drawing.
- **Action:** Disable the button under the same condition as `MapEditorButton`/`EditTileButton` (better: put the rule in `MapEditorKind` so all three share it), and give the empty editor state a dismiss control.
- **Severity:** High
- **Confidence:** Verified
- **Lead check:** Re-read `DisplayConfigEditor.swift` (no `photoId` check, unlike `MapEditorButton`/`EditTileButton`) and `RootEditCanvasMap` (nothing drawn without an image).

### 8.3 The dice overlay can no longer scroll sideways, so the end of the dice bag is off screen
- **Location:** Modules/DiceRPG/Game/RootDiceOverlay.swift:19-33 (affects Modules/DiceRPG/Game/Editor/GameDiceBag.swift:12-30 and Modules/DiceRPG/Game/Editor/DiceInlineEditor.swift:14-40)
- **What:** The overlay is wrapped in a vertical ScrollView with `.fixedSize(horizontal: true, vertical: false)` (commit e5c0a3e0d), which proposes no width. The nested horizontal ScrollViews then take their full content width instead of the screen width.
- **Why:** On an iPhone in portrait, turn on "Edit dice" in the game overlay (master or player). The bag row of eight dice (roughly 600 pt) is wider than the screen and no longer scrolls, so the last dice cannot be reached. A set with many dice behaves the same, and long result texts no longer wrap.
- **Action:** Keep the "only as wide as the dice" behaviour but cap it at the offered width (a layout that proposes min(ideal, available)), or apply the fixed width only while not editing.
- **Severity:** High
- **Confidence:** Likely
- **Lead check:** Re-read `RootDiceOverlay.swift:30-34` and the horizontal scroll views it wraps. Layout not run (Likely).

### 8.4 The "Shown" switch in a map room's list row is never saved or sent
- **Location:** Modules/MapRPG/View/AdditionalEntryRow.swift:20-24 (used by CoreRPG `EntryEditRow` in the link inspector row and the quick editor)
- **What:** The toggle binds to `model[entryId].isShown` on the live item instance. Nothing calls a save, a replace or a game update.
- **Why:** Turning a room on or off from an inspector link row changes memory only. It is lost at the next launch or sync merge unless another edit of the same map happens to write it, and during a game the players are not told.
- **Action:** Route the setter through the edit controller (copy, save with the editor's policy, update the game copy), as other room visibility changes do. Also drop the `entryId ?? UUID()` fallback.
- **Severity:** Medium
- **Confidence:** Likely (the row and both hosts read; an observer outside these files that saves on entry changes was not found but not exhaustively excluded)

### 8.5 Wrapped link can lose its tap area on the second line (run id collision)
- **Location:** Modules/CoreRPG/LinkRenderer/LinkHighlightTextRenderer.swift:60, 72; Modules/CoreRPG/LinkRenderer/LinkHighLightLocations.swift:17
- **What:** `runId` is derived only from `run.indices.upperBound` (the glyph count of the run, doubled plus 10000). `LinkHighLightLocations.replace` treats a second measurement of the same link with the same `runId` as already known and drops it.
- **Why:** A link label that wraps onto two lines with equally many glyphs per line (for example "Red " / "Wolf"), or a one-glyph label run next to the one-glyph icon run, records only the first rect. The other part gets no highlight background and no button, so tapping it does nothing.
- **Action:** Identify a measurement by its position (line index plus run index, or the rect) instead of the glyph count.
- **Severity:** Medium
- **Confidence:** Likely (assumes `Text.Layout.Run.startIndex` is 0 per run; not run)

### 8.6 Escape closes the entry editor without asking and drops the typing
- **Location:** Modules/CoreRPG/EntryEditor/EntryEditorHeaderView.swift:159-179 (close button with `.keyboardShortcut(.cancelAction)`); compare Modules/CoreRPG/EntryEditor/EntryEditorContent.swift:47-55
- **What:** On macOS, Escape triggers the close button, which sets `entryId = nil` directly. Only the backdrop tap checks `hasUnsavedChanges()` and asks.
- **Why:** Type into an entry, press Escape (for example to leave the field or dismiss a completion): the editor closes and the text is lost. CODE_AUDIT_31 §5.45 made the item header editor ask "before a backdrop tap or Escape discards changes, like the entry editor", so the two editors differ now.
- **Action:** Route the Escape shortcut through the same check-and-confirm path as the backdrop tap (the explicit X button may stay immediate if that is wanted).
- **Severity:** Medium
- **Confidence:** Likely (read; not run)

### 8.7 Tab navigation stacks leave the Navigator tree for good after a root-level sheet closes
- **Location:** Modules/CoreRPG/Navigator/Views/ManagedNavigationStack.swift:100-147 (`ChildRegistration`); Modules/CoreRPG/Navigator/Core/Navigator.swift:240-249 (`onDismissRemovePresentedChildren`); Modules/CoreRPG/Navigator/Core/NavigationPresentation.swift:88,96
- **What:** Closing a sheet or cover removes all children of the presenting navigator, not only the presented one. Since the Audit 26 §8.7 patch (status "Partly fixed"), `CreateNavigationStack` registers its navigator only once per view identity (and again only when `isPresented` changes), so a removed stack is never re-added. Upstream re-added it on the next body pass.
- **Why:** iPhone tab layout: the tab stacks are direct children of `gameNavigator`. Import a .gmz (cover presented on `gameNavigator`, or the "Validate" sheet in `DestinationReadyView`), close it. `root.children` no longer holds the existing tab stacks, so `.reset` (`popAny` / `dismissAny`) and `named(_:)` miss them: a later Siri/link/widget route `[send(root), reset, send(detail)]` neither pops the old pushed pages nor dismisses their sheets, and the detail lands on the old stack.
- **Action:** Remove only presented children in `onDismissRemovePresentedChildren` (those with `isPresented`), or let `CreateNavigationStack` register again when its parent no longer lists it. Add a unit test: add a stack child and a presented child, dismiss, the stack child stays.
- **Severity:** Medium
- **Confidence:** Likely (all code paths read; not run)

### 8.8 iOS thumbnail of a landscape photo is cropped left of center
- **Location:** Modules/CoreRPG/Extensions/Image+AKImage.swift:151-166 (UIKit `resize(to:topAligned:)`); caller Modules/PhotoRPG/Controller/CacheController.swift:80
- **What:** In the `topAligned` landscape branch the image is drawn scaled by `heightRatio`, but its horizontal offset is scaled by `minRatio` (the width ratio). The macOS implementation crops centered.
- **Why:** 64x64 target, 16:9 source (256x144): the offset is -14 pt instead of about -25 pt, so the thumbnail shows the picture left of center. A 4:1 panorama gets -24 instead of -96 and shows mostly its left part. Applies to iOS, iPadOS, visionOS and tvOS photo thumbnails.
- **Action:** Derive the offset from the drawn size (half of target width minus drawn width), so scale and offset use the same ratio. Cover with a test on a two-color source.
- **Severity:** Medium
- **Confidence:** Verified

### 8.9 Animated map video plays with sound in the editor's 3D view (and twice with an external display)
- **Location:** Modules/GameRPG/Table3D/GameBoard.swift:538-544
- **What:** `Board` always creates `MapAnimatedVideoPlayer(playsSound: true)`, for every table.
- **Why:** The map editor's 3D view (`previewLink`) of an animated map plays the video's sound, although editor and viewer are documented silent (`AnimatedMapVideo.swift:12`, `MapEditorCanvasLayers.playsVideoSound`). The external display table also plays its own copy next to the main table's; weather sound is switched off there for that reason (`GameTableWeatherSync.playsSound`).
- **Action:** Make sound a property of the table (off for preview and external display) and pass it to `Board`.
- **Severity:** Medium
- **Confidence:** Verified

### 8.10 Damage field is not shown for a monster whose Hit Points were detected
- **Location:** Modules/GameRPG/BattleRound/BattleAttackerConfigRows.swift:56-67 (Damage row inside `if showsHitPoints`); BattleRoundCard.swift:16-19; BattleDefenderStrip.swift:36-48 (defender tiles have no config rows)
- **What:** The Damage row exists only while the attacker's HP config row is shown, and that row is shown only while the HP value is missing (when it is missing there is no Damage row either). For a combatant whose HP entry is resolved at battle start the field never appears unless the game master finds the gear button next to "HP:" on that monster's own card; a highlighted target tile offers nothing.
- **Why:** Start a battle with a library monster that has "HP": no "Damage:" field anywhere. The players report damage; the host must scroll to that monster's card and tap "Configure Hit Points", which also opens the HP value editor.
- **Action:** Show the Damage row whenever `hitPoints(for:)` is non-nil on a non-player combatant, independent of the config-row override (on the attacker card, ideally also on the defender tile of the active card).
- **Severity:** Medium
- **Confidence:** Verified

### 8.11 Solo host cannot close a rolled Table to get the map back
- **Location:** Modules/GameRPG/CoMaster/CoMasterController.swift:99-105; Modules/GameRPG/CoMaster/CoMasterStoryView.swift:93-112; Modules/GameRPG/GameViews/PlayerOverlayMenu.swift
- **What:** "Roll <table>" shows the Table full screen to everyone. The solo screen has no module menu that shows a map, no close button on the Table view, and its toolbar only exists while the map is shown. Only a later story action that sends a map message (enter, door, stairs, a step on the same Map) brings the map back.
- **Why:** The party searches a room, the find links a Table, the host rolls it: the map is gone for host and players, doors cannot be tapped, and search/listen actions or a step without a Map leave the Table up.
- **Action:** Give the solo host a "back to map" control (show the party's Map again), or a close button for a Table shown in a Solo Game.
- **Severity:** Medium
- **Confidence:** Likely

### 8.12 visionOS: a video photo revealed in a game opens an empty spatial window
- **Location:** Modules/PhotoRPG/Space/Spatial3DImageState.swift:60-101 (callers Modules/GameRPG/Table3D/GameTableGameHost.swift:67-84, Modules/WeatherRPG/Space/WeatherSpaceView.swift:53)
- **What:** `createImagePresentationComponent` passes the item's file to `ImagePresentationComponent.Spatial3DImage(contentsOf:)` whatever its media kind. For an mp4/mov the call throws after the old component was removed. No caller filters video photos.
- **Why:** The GM shows a video photo; a visionOS player gets `imageSpaceViewer` opened with nothing in it. The recorded design is that the in-game photo viewer shows the poster. A video used as weather photo is affected the same way.
- **Action:** For `mediaKind == .video`, build the spatial image from the poster frame, or show the 2D viewer instead.
- **Severity:** Medium
- **Confidence:** Likely

### 8.13 A video photo stays paused after its view reappears
- **Location:** Modules/PhotoRPG/Photo/PhotoVideoPlayerView.swift:28-46, 63-70
- **What:** `onDisappear` pauses the player. On reappearance `.task(id:)` runs again, finds the player and calls `replace(with:)`, which returns early for an unchanged source without calling `play()`.
- **Why:** Open a video photo, switch tab or push another view and come back: the picture is frozen and there is no play control. `@State` keeps the player, so it is not rebuilt.
- **Action:** Call `player.play()` in the task (or in `onAppear`) also when the source is unchanged.
- **Severity:** Medium
- **Confidence:** Likely

### 8.14 Small findings: repo-wide SwiftUI and warning patterns (grouped)
- Modules/MapRPG/Map/MapPlaceCalloutLayer.swift:50 — compiler warning "converting non-Sendable function value to '@MainActor @Sendable () -> Void'" (in the build logs since commit of 2026-12-27). The closure literal in the `condition ? { ... } : nil` argument captures a view that is already main-actor isolated, so no real race; it is not an error today — mark the closure literal `@MainActor` (Verified that it is harmless; cause in type inference Likely)
- Modules/GameRPG/Table3D/GameTableCalloutViews.swift:23 — same warning, same shape (the closure captures the `GameTableModel` and starts a Task) — same fix (Verified harmless; cause Likely)
- Modules/MapRPG/Drilldown/MapDrilldownSources.swift:137 — unused `record` in `area(entryId:on:)`. Not a bug: when the body moved into the shared `area(middle:width:villages:on:)` (commit 109cb5ea1) the line stayed behind, and the helper reads `map.generation?.landscape` itself at :159 — delete the line (Verified, checked with git history)
- Modules/CharacterRPG/View/CharacterRuleStepDetailView.swift:210, 321, 359, 441, 493 — five editable, deletable lists use `ForEach(x.indices, id: \.self)`, so after a delete the row identity (focus, keyboard, swipe and removal animation) stays at the position and not with the item. The bounds-checked bindings prevent a crash — give the draft rows a stable local id (Verified)
- Modules/CoreRPG/LGViews/CloudDownloadView.swift:222 — `ForEach(summary.failed, id: \.self)` over plain file names; two failed files with the same name in different folders give duplicate ids — identify by path or wrap with an id (Likely)
- Modules/DiceRPG/View/DiceSharingActionView.swift:28,42; Modules/RolePlayGameKit/Route/ExtendedTabRouteDestinationView.swift:36; Modules/AdventureRPG/Generator/AdventureGeneratorView.swift:511; Modules/GameRPG/GameViews/GameSidePanelModifier.swift:378; Modules/GameRPG/Table3D/GameTableSeatPanels.swift:140; Modules/RuleRPG/View/RulePdfExtractionView.swift:65 — view bodies split into computed properties, against the CLAUDE.md convention — make them `View` structs (Verified by signature)
- Modules/DiceRPG/Game/Detail/DieViewerView.swift:34,50 (`.overlay(Circle()...)`, the unlabelled overlay form) and Modules/MapRPG/Generator/MapGeneratorFloorPlanView.swift:759 (`Text.foregroundColor`) — soft-deprecated calls — use `.overlay { }` and `.foregroundStyle` (Verified)
- `ID`/`URL` casing against the CLAUDE.md convention in the project's own identifiers: Modules/CoreRPG/Foundry/FoundryVTTImportModels.swift (`sourceUUID`, `documentID`, `folderID`, `parentID`, `systemID`; Codable keys, keep the wire names), Modules/CoreRPG/Widget/ContentWidgetSnapshot.swift:90-94 (`rootURL`, `itemURL`), Modules/CoreRPG/Files/FileUrlDataController+Manage.swift (`cacheURL`, `remoteCacheURL`), Modules/CoreRPG/Files/FileManager+Coordination.swift (`fromURL`, `toURL`, `readURL`, ...), Modules/CoreRPG/Persistence/CoreDataController.swift:110,264 (`operationsByID`, `rowsByUUID`), the module `DataController.swift` locals (`photoUUID`, `adventureUUID`, ...), Modules/GameRPG/Root/GameRoot.swift (`lastAdventureUUID`, `lastPlayerUUID`) — rename when touched (Verified)

- **Severity:** Low

---

## 9. Dead code / duplication / refactor (and tests)

### 9.1 Dead files and types (no reference in production; not listed in 31 §9.1)
- **Location:**
  - Modules/SpaceRPG/Space/SpaceSceneView.swift (whole file: `hasScene`, `SpaceSceneView`, `SpaceSceneLoadError`, `loadSceneEntity`, `sceneVersion`) and Modules/SpaceRPG/Root/SpaceRootModel+Import.swift (whole file: `addSpace`)
  - Modules/GameRPG/GameViews/GameTableSideMenu.swift (whole view; used only by its own two previews)
  - Modules/GeneratorRPG/BasicAI/Configuration/SamplingStrategyConfiguration.swift (whole file; already reported in audit 15, still there)
  - Modules/GeneratorRPG/BasicAI/Engine/FoundationModelInputLimiter.swift:7-11 `PageText`, :47 `reproducedPageCharacterBudget`
  - Modules/GeneratorRPG/BasicAI/Engine/TranscriptTokenCounting.swift:33 and :65 (both `foundationLabTokenCount` overloads)
- **What:** Repo-wide search including Tests, previews, App Intents and protocol requirements finds no caller. The SpaceRPG files lost their callers in fddb32b9b (confirmed). `GameTableSideMenu` lost its caller when the table controls moved to panels, yet its doc and comments in GameTableView+VisionOS.swift:32, GameTableWindowOpenButton.swift:7 and CoreRPG/Model/NetworkModules.swift:34,43 still describe it as in use.
- **Why:** Public API and documentation that suggest features which do not exist; edits to them have no effect.
- **Action:** Delete, and fix the stale comments. `GeneratorCommands` and `MeshAnimationView` are also unreferenced but were kept by earlier decisions: leave them.
- **Severity:** Medium
- **Confidence:** Verified

### 9.2 `shareResult` is threaded through link toggling but no live code reads it
- **Location:** Modules/CoreRPG/Controllable/LinkControllable.swift:61, 63, 146-152, 227-252 (`standardToggleResult`); CoreRPG/LinkRenderer/LinkHighlightTextModel.swift:9, 24, 99; CoreRPG/Sheet/SheetRootModel+Links.swift:13; CoreRPG/Simple/SimpleLinkController.swift:20, 24; CoreRPG/Fake/FakeLinkController.swift:12, 16; every module's `Controller/LinkController.swift` `toggleTextLink`
- **What:** Commit 5810a1be8 removed share/show/generate from link actions. `standardToggleResult` now has no caller and was the only reader of `shareResult`; the parameter remains in `handleTextLink`, all `toggleTextLink` implementations and `LinkHighlightTextModel`. The helper's doc still says Photo and Space share it.
- **Why:** About fifteen signatures carry a value that does nothing, and a reader assumes link text still depends on the game's share state.
- **Action:** Delete `standardToggleResult` and the `shareResult` parameter chain. Keep `LinkType.share` if stored links are still parsed with it.
- **Severity:** Medium
- **Confidence:** Verified

### 9.3 Polygon and segment geometry re-implemented across MapRPG (and GameRPG)
- **Location:**
  - Point in polygon: MapRPG/Generator/Settlement/MapSettlementGeometry.swift:96; Map/MapOpeningPlacement.swift:59; Map/MapWallSuggestionModel.swift:524; Model/MapDrilldown.swift:197; Model/MapEntryModel.swift:152; Map/MapHexGridGeometry.swift:200; Scan/RoomScanPlan.swift:318 (SIMD2<Float>)
  - Point to segment or outline: MapSettlementGeometry.swift:77 and :150; MapOpeningPlacement.swift:74; Map/MapStructureTexture.swift:191-212; Map/MapRoomStructures.swift:59; Map/MapPencilStroke.swift:123; Model/MapHexTravel.swift:47; Generator/Landscape/MapLandscapeOrigin.swift:72; Generator/MapGeneratorGeometry.swift:353; Scan/RoomScanPlan.swift:340
  - Polygon area: Map/MapWallImageOperations.swift:61; Generator/MapRoomGenerator.swift:118; Generator/MapGeneratorSurroundings.swift:71; Generator/MapGeneratorCaveFloor.swift:119; GameRPG/Table3D/TableTerrain.swift:209; Table3D/PolygonTriangulation.swift:73; Table3D/TableStructureMesh.swift:133
- **What:** The same three formulas are written many times. Point-in-polygon mixes even-odd (hand-written) and non-zero winding (`CGPath.contains`) rules.
- **Why:** The two rules disagree for self-crossing outlines (a pencil-drawn room), so hit tests, lighting and drilldown can answer differently for one point; fixes to degenerate cases have to be repeated.
- **Action:** One polygon helper in CoreRPG (contains with an explicit fill rule, distance to segment/outline, nearest point, signed area, centroid) for `CGPoint`; keep SIMD variants only where the type differs.
- **Severity:** Medium
- **Confidence:** Verified (copies read for the MapRPG sites; rule difference not reproduced)

### 9.4 Files over 500 lines
- **Location:** about 60 non-test sources; the largest and suggested splits:
  - GameRPG/Table3D/GameBoard.swift 1051: `Board+Relief`, `Board+Structures`, `BoardTextureRenderer` (line 757 on) as own files
  - GeneratorRPG/BasicAI/RulePdfImport/RulePdfStepDeriver.swift 969: extensions by its MARKs (Creation, LevelUp, Tables, Sentences+Costs+Formulas, Lists)
  - CharacterRPG/Generator/CharacterRuleRun.swift 923: `+Steps`, `+Options`, `+Roll`, `+Values`
  - MapRPG/Generator/MapGeneratorFloorPlanView.swift 846: `MapGeneratorTextureBrush` (144-441) and the furniture extension out
  - MapRPG/Generator/Landscape/MapLandscapeBuilder.swift 831: value types (1-86) to `MapLandscape.swift`; Heights, Water, Ground, Settlements, Vegetation extensions
  - MapRPG/Map/EditMapToolBarButtons.swift 783: one file per group (navigation, display mode, drawing/structures, undo/redo)
  - MapRPG/Generator/MapGeneratorFurnisher.swift 748: placement (437-654) and materials out
  - MapRPG/Generator/Settlement/MapSettlementRenderer.swift 707: drawing (from line 140) out
  - GeneratorRPG/BasicAI/Providers/PdfLayerText.swift 698: `PdfLayerLines` (101-501) to own file, then reader/font
  - GeneratorRPG/BasicAI/Providers/TableOutcomeWriter.swift 690: focused questions, text answer, prompt, output types
  - RuleRPG/Model/RulePdfImportModel.swift 687: support types; `+Flow`, `+Run`
  - MapRPG/Model/MapFurniture.swift 664: drawing parts as an extension file
  - MapRPG/Generator/MapGeneratorBuilder.swift 651: `+Exits`, `+Walls`
  - CharacterRPG/View/CharacterGeneratorView.swift 637: the `CharacterGeneratorSlot*` views into their own file
  - AdventureRPG/Generator/AdventureRootModel+Generator.swift 631: the types above line 130 into `AdventureGeneratorTypes.swift`
  - Next, 500-625 lines: MapEditorActionRouter, PinPawn, EditMapToolBar, GameTableView+PlatformFlat, RuleRootModel+PdfImport, AdventurePdfReviewView, CharacterRuleStepDetailView
- **What:** Files well past the 500-line mark, most of the largest new since audit 31.
- **Why:** Hard to review and slow to type-check.
- **Action:** Split by the existing MARK sections, with targeted edits only (project rule: no scripted rewrites).
- **Severity:** Medium
- **Confidence:** Verified (line counts and outlines; bodies not read for this item)

### 9.5 Refused-redirect tests wait out a real 60 s timeout, and one of them cannot fail
- **Location:** Tests/CoreRPGTests/GuardedRemoteDownloadTests.swift:47-49 (stub), :141 (`redirectToPrivateHostIsRefused`, 7 cases), :168 (`fileSchemeRedirectIsRefused`)
- **What:** The stub calls `wasRedirectedTo` and then nothing else. When the delegate refuses the redirect, the task hangs until the 60 s request timeout, and the tests accept `(any Error)`.
- **Why:** Log: both tests pass after 60.2 s / 60.3 s with `NSURLErrorDomain -1001` for `*.example.com/file`, so the whole 952-test CoreRPG run takes 60.4 s. `fileSchemeRedirectIsRefused` has no `wasRequested` check: if the redirect were allowed, the stub has no answer for `file:///etc/hosts` and fails too, so it passes either way.
- **Action:** After `wasRedirectedTo`, also deliver the 302 response and finish loading (the documented URLProtocol pattern). Assert the specific error (`badServerResponse`) and, for the file case, that the target was never requested.
- **Severity:** Medium
- **Confidence:** Verified (timing and hang); Likely (file case cannot fail)

### 9.6 The post-transfer private-address guard is never exercised; the test that claims it only hits a closed port
- **Location:** Tests/CoreRPGTests/GameBundleBrowserModelTests.swift:10 (comment), :71 (`privateAddressFails`); Modules/CoreRPG/Files/GuardedRemoteDownload.swift:39-42 (uncovered branch)
- **What:** The suite says `http://127.0.0.1:9` is "refused by GuardedRemoteDownload before it connects". The initial URL is not checked; the log shows real connection attempts ending in `-1004 Could not connect` on `lo0`.
- **Why:** Deleting the `connectedToPrivateAddress` check (the DNS-rebinding defence) leaves every test green: the stubbed tests report no remote address, and only the pure `containsPrivateAddress` helper is tested.
- **Action:** Make the address source injectable (or test the decision after the transfer as a function), and correct the test name and comment.
- **Severity:** Medium
- **Confidence:** Verified

### 9.7 Five snapshot references show nothing, and the single-colour guard lets them through (the §8.2 fix is incomplete)
- **Location:** Tests/CoreRPGSnapshotTests/CoreRPGGeneratedPreviewSnapshotTests.swift:740, :749, :802; CoreRPGAccessibilitySnapshotTests.swift:122; Tests/WeatherRPGSnapshotTests/WeatherRPGGeneratedPreviewSnapshotTests.swift:89; guard at Tests/CoreRPGSnapshotTests/SnapshotReferenceTests.swift:62
- **What:** `ItemRootListView` (default and accessibility3), `ItemRootView` and `ListRootView` are only a dark background gradient (42 colours, max deviation 5/255; accessibility3 identical to default). `StormView` is white with 2 colours, max deviation 1/255. The guard rejects only pixel-exact single colour.
- **Why:** Every row, title, button or rain drop can disappear and, at `perceptualPrecision: 0.98`, all five tests still pass.
- **Action:** Render these with real content (navigation container, data, a contrast background with visible particles) or delete them; make the guard reject images whose largest deviation from the dominant colour is below a small threshold.
- **Severity:** Medium
- **Confidence:** Verified (images opened and pixel-counted)

### 9.8 Solo Game start tests open a real Bonjour-advertised listener
- **Location:** Tests/GameRPGTests/SoloGameStartTests.swift:36, :69 (`startCoMaster` / `restartCoMaster` on `MockRoot.createGameRoot()`); Modules/GameRPG/Root/GameRoot.swift:96-97; Network/GameNetworkController.swift:35-37
- **What:** The test root keeps the default `GameNetworkController`, so `startMaster` reaches `MasterNetworkController` with the real listener builder, the stored join code, and the process-wide `RPGSharePlay.store` (`setup`, `pendingActivation`). `stopGame()` is reached only if the preceding `#require`s pass.
- **Why:** Every unit run advertises a game on the developer's or CI network, writes into a singleton that parallel SharePlay suites share, and can leave the listener running after a failure.
- **Action:** Inject `MasterNetworkControllableMock` / `PlayerStoreAbstractionMock` into `networkStore` and `networkProxyStore` (as `GameIntentGuardTests.makeBattle` does) and stop in all paths.
- **Severity:** Medium
- **Confidence:** Likely (code path traced; no listener line is visible in the log to prove it)

### 9.9 New "Add Maps from Files" state machine has no test
- **Location:** Modules/MapRPG/PictureImport/MapAtlasImportModel.swift:16-190 (tests: only Tests/MapRPGTests/MapPictureAtlasTests.swift)
- **What:** `start`/`read`/`create`/`save`/`cancel`, the three failure phases, the fallback to the given name when the typed one is empty, and security-scoped/PDF source reading are never run; placement and `saveAtlas` are covered.
- **Why:** Cancel during reading or saving, "no overview picture", and "nothing saved" can regress unseen; this is the path that writes new maps and frames into the user's overview map.
- **Action:** Model tests with a fixture root: each failure phase, cancel while reading and while saving, a second `start` while busy, empty typed name.
- **Severity:** Medium
- **Confidence:** Verified (no test names the type)

### 9.10 Small findings: dead code and duplication (grouped)
- Modules/GameRPG/Root/GameRootView.swift:103-104 — a "TEMPORARY" `print("DUO-DEBUG ...")` outside DEBUG runs on each geometry change; it is on `main` too (the only such print in the repo) — remove it (Verified)
- Modules/CoreRPG/Model/LinkDataTransferable.swift:113, 131, 137, 155, 161, 167 — six `Link*Data` typealiases unused; :107, 143, 149 used only by tests — delete (Verified)
- Modules/CoreRPG/Files/FileManager+Coordination.swift:120 — `copyReplacingItem` has no caller left — delete (Verified)
- Modules/CoreRPG/Persistence/CoreDataController.swift:360 — `fetchCoreData(uuid:)` unused (only its throwing twin at :369 refers to it in a comment) — delete (Verified)
- Modules/CoreRPG/Controllable/LinkActionTasks.swift:39 — `runningCount` unused — delete (Verified)
- Modules/DiceRPG/Model/DiceModel+ItemData.swift:126 — `resetDie` unused — delete (Verified)
- Modules/GameRPG/GameViews/GameScreenModel.swift:153 — `resetToSettingsTab` unused — delete (Verified)
- Modules/AdventureRPG/Model/AdventurePdfReviewModel.swift:67, 181 — `maximumCachedPages`, `cachedPageCount` unused — delete (Verified)
- Modules/CharacterRPG/Generator/CharacterLevelUpModel.swift:167 — `waitForReading` not even used by tests — delete (Verified)
- Modules/MapRPG/Generator/MapGeneratorFloor.swift:92 `extendArea`; MapGeneratorSettings.swift:44 `isRectilinear` — unused — delete (Verified)
- Modules/RolePlayGameKit/Route/ExtendedTabRoute.swift:76 — `limitedTabs` unused — delete (Verified)
- Modules/SpaceRPG/Record/AppDataModel.swift:122 — `endCapture` has no caller, while nearby comments describe it as part of the flow — delete or wire up (Verified)
- Modules/MapRPG/Map/HexMapScaleView.swift:8 — `HexMapScaleAppearance.gameOverlay` is never constructed (the game bar has its own view), so the appearance switch is dead — remove the enum (Verified)
- Modules/GeneratorRPG/BasicAI/Errors/PhotoSummaryAnalysisError.swift:9 and RolePlayGameKit/Model/ShareExtensionDatabaseService.swift:107 — error cases never thrown — delete (Verified)
- Modules/AudioRPG/Controller/ItemSoundController.swift:89 — `stopAll()` confirmed test-only (sounds stop through `stopLoop(ownerId:)`) — delete, or call it at game end (Verified)
- Unused `@Environment` properties: CoreRPG/Sheet/TableRootSheet.swift:92-93; DiceRPG/View/InlineRowViewer.swift:10 (`root`); GameRPG/GameViews/GameRootViewer.swift:32 (`theme`); GameRPG/SetupViews/MasterStartView.swift:11, PlayerStartView.swift:36 (`scenesManager`); MapRPG/Map/EditMapToolBar.swift:17; RolePlayGameKit/Route/GameSetupDestinationView.swift:9 — delete (Verified)
- Modules/CoreRPG/Views/CloudKitSyncStatusView.swift:83 — `visibleDuration` is unused; the literal 60 is written twice below it — use the constant (Verified)
- Production members only tests call (tests may cover a path the app no longer takes): CoreRPG/Model/LevelSearch.swift:312 `adventureLevels` (superseded by `adventureLevelRanges`); PhotoRPG/Photo/ImageViewportGeometry.swift:104, 112 `zoomedViewport`/`doubleTapViewport` (views call `viewportGeometry` directly); DiceRPG/Controller/ViewController.swift:59, 64, 102; CharacterRPG/Root/CharacterRootModel.swift:469 `importStatBlocks`; CharacterRPG/Controller/EditController+PdfImport.swift:27 `saveImportedCharacter`; RuleRPG/Root/RuleRootModel+PdfImport.swift:258 `importRules`; CharacterRPG/Controller/GameController.swift:25 `resetGameDiceId` — move tests to the live path, then delete (Verified)
- PNG encoding of a `CGImage` written four times: MapRPG/Generator/MapGeneratorImageRenderer.swift:36-42, Settlement/MapSettlementRenderer.swift:63-68, Landscape/MapLandscapeRenderer.swift:36-41, Scan/RoomScanImageRenderer.swift:52-57 (JPEG likewise in PdfEmbeddedImageExtractor:232, PdfPageImageFinder:253, MapDrilldownPictures:267, PhotoTexturePixels+CGImage:53) — one `CGImage.pngData()` / `jpegData(quality:)` in CoreRPG (Verified)
- SplitMix64 written three times: MapRPG/Generator/MapGeneratorGeometry.swift:134, WeatherRPG/Weather/Lightning.swift:12, GeneratorRPG/BasicAI/Providers/CreatureCandidateRanker.swift:87 — one seeded generator in CoreRPG; keep the output identical (shared seeds) (Verified)
- `smoothstep` twice (MapLandscapeBuilder.swift:256, MapPictureTerrainAnalyzer.swift:127) and `median` four times (AdventureTextAssembler.swift:275, AdventureImageText.swift:63, PdfLayerText.swift:327, MapWallSuggester.swift:391) — small shared helpers (Verified)
- The case/diacritic folding key `folding(options:locale: nil)` is repeated about twenty times in CoreRPG, AdventureRPG, CharacterRPG and GeneratorRPG, only some with `.widthInsensitive` — one `String.foldedKey` in CoreRPG (Verified)
- CharacterRPG/Generator/CharacterGeneratorModel.swift:383-409 and CharacterLevelUpModel.swift:238-258 — `roll`, `change`, `toggleLock` are identical — default implementations on `CharacterRunEditing` (Verified)
- MapRPG/PictureImport/MapAtlasImportModel.swift (`sources(at:name:)`) — raw `startAccessingSecurityScopedResource` instead of `URL.startSecurityScopedAccess()` — use the helper (Verified)

- **Severity:** Low

### 9.11 Small findings: tests (grouped)
- Tests/GameRPGTests/SearchModelTests.swift:81-105 — `assigningNewTaskCancelsPreviousViaDidSet` cannot fail: it checks after 50 ms that a 1 s task has not completed (regression of the §5.10 "fixed" claim; `onlyTheLastAssignedTaskSurvives` already covers it) — await `firstTask.value` or check `isCancelled` (Verified)
- Tests/CharacterRPGTests/GroupEntryInspectorBugFixTests.swift:104 (and 3 more), Tests/PdfRPGTests/InspectorToggleBugFixTests.swift:149 — `guard let ... itemSync ... else { return }` passes silently when the fixture is missing — `try #require` (Verified)
- TestPlans/MasterThreadSanitizer.xctestplan — no `language`/`region`, unlike the unit plan, while GameRPG tests compare English dialog texts (ModuleIntentPerformTests `joinGuards`, `playbackIntents`) — set en/US (Verified setting; failure on a non-English simulator is Likely)
- Modules/CoreRPG/Persistence/CoreDataPersistenceController.swift:183 (seen from tests) — every in-memory test store gets a Core Data Spotlight indexer: the run donates fixtures to the system index and does ~108 "full reimports" — skip the indexer when `inMemory` (Verified in code and log)
- Tests/GameRPGTests/SharePlayPackageTransportTests.swift:1787 — `packageSendTimesOut` never resumes its continuation; the log prints "SWIFT TASK CONTINUATION MISUSE" on every run, which hides a real one — resume it from a gate at the end of the test (Verified)
- Tests/MapRPGTests — §7.1 is marked fixed, but MapRPGTests is still 364 s of the run and most of its tests report 290-362 s because they queue behind long work — measure serially again (Verified from log; cause not re-measured)
- Tests/AdventureRPGTests/RulePdfSaveTests.swift:20 — the `.serialized` suite takes about 100 s after the rest of the target has finished (~8-12 s per test, mostly silent after `importTestData`) and sets the target's 168 s — profile one test; a smaller fixture than the 112-item import would likely do (Unverified cause)
- Tests/GameRPGTests/GameIntentGuardTests.swift:51-66 and ModuleIntentPerformTests.swift:50-60 (dialog reflection), RuleRPGSnapshotTests / AdventurePdfImportSnapshotTests (`wait(until:)`) — duplicated helpers — move to TestSupport / SnapshotTestSupport (Verified)

- **Severity:** Low

---

## 10. Cross-cutting recommendations

1. **Write deltas, not snapshots.** Editors and sheets hold a copy taken when they opened and write the whole object back: the map editor (§5.3, §5.4, §5.17, §5.18), the header editor (§5.68), level-up undo (§5.66), the map `generation` record on merge (§5.31). One rule ("a writer writes only the fields it changed") closes the group. Several earlier audits fixed single instances, and M1 shows one of those fixes reaching only one of five write paths.
2. **The Solo Game is a third role that most gates do not know.** Code asks "is this the game master?" and the Solo host is both. See §5.15, §5.16, §3.4, §8.11, §5.46. A single "what may this screen show" value, derived once from role and Solo state, would replace the scattered checks.
3. **New fields and features stop halfway along the twin paths.** Map frames, links and scale are dropped by duplicate, export and merge (§5.32, §5.33, §5.31); the flashlight does not reach 3D terrain (§5.44); one of three move paths repairs group ids (§5.71). A round-trip test per model (duplicate, export, import, merge, game copy) that fails on any unmapped property would catch most of them.
4. **Bound numbers where they are decoded.** Levels, step values, rows and dice numbers from imported packages and PDFs reach arithmetic unchecked (§6.4, §6.5, §6.3, §6.7).
5. **Test the thing, not its outline.** Several defects sit under a passing test that asserts a proxy: room outlines instead of walls (§5.5), a renamed map instead of edited room text (§5.4), "page 2 yields something" instead of correct pairs (§5.2), a closed port instead of the address guard (§9.6).

---

## 11. What was NOT audited

- Nothing was run on a device or driven in a simulator: no UI, gesture, SharePlay, LAN, RoomPlan or visionOS behaviour was exercised.
- `swift-snapshot-testing` and other packages; the vendored Navigator outside the project's own patches.
- Preview fixtures (`Fake*`, `*PreviewData`, `*MockData`) were skimmed only.
- Tests were scanned for quality, not reviewed line by line; only the unit plan was run.
- Accuracy of the PDF heuristics, generator output quality and Apple Intelligence behaviour on real books.
- The Solo host's pin menus and dragging on the 2D map and pin actions on the 3D table were not checked as a topic of their own.
- Git history for secrets; localization wording; performance profiling; the Xcode project beyond what the app-target scope needed.

---

## 12. Verification

What the lead re-read for each High finding. "Likely" marks the ones whose effect depends on framework or third-party behaviour that was not run.

- **§5.1** — Re-read `CharacterRuleRun.offers` and `evaluated`: the slot result is applied at `slot.actions[0]`, which lies inside the "before" prefix when the first action is inactive.
- **§5.2** — Re-read `CharacterSheetGeometryReader.swift:83` (OCR pages pass `pageSize` 1x1) and the `+ 1`, `>= -1` constants in `CharacterSheetPairing.swift`.
- **§5.3** — Re-read `MapEditController+Rooms.swift` (`applyPencilRoom`, `releaseAction`), `+Tile.swift:36-42` (`write` assigns the whole entry) and `MapEditorSession+Content.swift:43-45` (the edited room keeps the old editor copy on an external change).
- **§5.4** — Re-read `MapEditController.swift:73-83` and `:110-117`: `applyEditorFields` assigns `entries` and `mapPins` of the map at open wholesale.
- **§5.5** — Re-read `RoomScanPlan+RoomPlan.swift:38-53`: the `Surface` is built without `story`; `RoomScanPlan.swift:231-244` then falls back to the first outline that contains the middle.
- **§5.6** — Re-read `RoomScanSession.swift:147-176`: `shouldPresent` returns `false` on an error and no `didEndWith` exists. That RoomPlan reports these errors there was not re-checked (Likely).
- **§5.7** — Re-read `MapSettlementBuilder.swift:208-275`: openings are clamped to 0...1 of one side and never carried to the next. The share of affected gates is the agent's arithmetic, not re-run.
- **§5.8** — Re-read the pattern in `AdventureGamebook.swift`: no word boundary, bare `see`/`siehe`, any 1-4 digits.
- **§5.9** — Re-read `sectionNumber` (accepts any word before the number) and `AdventureRootModel+PdfImport.swift:93-94` (the cover section is emptied of its title and becomes "Page N").
- **§5.10** — No `padding`, `offsetX` or `shiftX` is read in the scene mapper files. The Foundry coordinate convention was not checked against a real export (Likely).
- **§5.11** — Re-read `FoundryVTTDocumentDecoder.swift:229` (`name ?? documentId`).
- **§5.12** — Re-read `FoundrySystemPackageReader.swift:130-165` (a missing pack is skipped, the package stays non-nil) and the `rulePackage == nil` gates in the domain mapper.
- **§5.13** — Re-read `EntryDataEditable.move(itemId:entryId:into:)` (no self-group check) and `EditController+ValueOwnership.canMoveEntry` (same Character returns `true`).
- **§5.14** — Re-read `MasterController+MapMessages.swift:87-136` (nothing sent unless health changed) and `MapUpdatePayload.swift:152-188` (`isShown` is part of the content version).
- **§5.15** — No file under `GameRPG/BattleRound` mentions `coMaster` or `isSolo`; `BattleParticipantColumn.swift` shows `HP:` with the number. The decision is in `Docu/CoMaster_Mode_Plan.md` lines 17-25.
- **§5.16** — Re-read `GameRootView.swift` (visionOS only shows `GameTableLaunchView`), `GameSetupRole.swift` (role offered everywhere but tvOS); `CoMasterStoryView` is only used by the player screen.
- **§8.1** — Re-read `CharacterRuleStepEditorView.swift:64-66`: `.onAppear` sets `openedId` on every appearance. The navigation behaviour was not run (Likely).
- **§8.2** — Re-read `DisplayConfigEditor.swift` (no `photoId` check, unlike `MapEditorButton`/`EditTileButton`) and `RootEditCanvasMap` (nothing drawn without an image).
- **§8.3** — Re-read `RootDiceOverlay.swift:30-34` and the horizontal scroll views it wraps. Layout not run (Likely).
