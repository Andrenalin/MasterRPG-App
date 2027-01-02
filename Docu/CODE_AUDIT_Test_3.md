# MasterRPG Test Audit

Generated 2027-01-02 at commit `0fd54d109` (`develop`). Scope: all test targets in `Tests/`, all 9 test plans and the check scripts, with the focus on what changed since the last test audit (`Docu/CODE_AUDIT_Test_2.md`, fixed in `da2b999b5`): 71 commits, about 28,000 added source lines and 8,500 added test lines. Items that audit marked fixed are not repeated. No code was changed.

No finding is rated Critical. "Never runs" means zero executions in the unit-plan coverage data.

---

## 1. Executive summary

### Run results

iPhone 18 Pro simulator (iOS 27.3, Xcode 27.3), fresh device, own DerivedData.

| Plan | Result | Tests | Time |
|---|---|---|---|
| `MasterRPGAndSnapshot` | **does not build** (§5.1) | 0 | |
| `MasterRPG` (unit) | passed | 6,552: 6,515 passed, 37 skipped | 12 min |
| `MasterSnapshot` | **does not build**; with §5.1 fixed in a scratch copy, **18 failed** (§8.1) | 526: 508 passed | 3 min |
| `MasterThreadSanitizer` | **1 failed**, no race report (§3.1) | 2,457: 2,453 passed, 3 skipped | 6 min |
| `MasterAppIntents` (UI) | **1 failed**, intermittent (§5.2) | 75: 74 passed | 20 min |
| `MasterPdfExtraction` | passed | 81: 78 passed, 3 skipped | 18 min |
| `MasterVisionOS` | passed | 272 of 272 | 2 min |
| `MasterEvaluations` | not run | needs Apple Intelligence | |

Against last week: the UI, PDF and visionOS results are much better (21 UI, 4 PDF and 1 visionOS failures then). The snapshot side got worse.

Source checks: `verify_accessibility.rb` passes, `verify_snapshot_view_coverage.rb` passes (80.15 %, floor 80 %), `verify_localization.rb` **fails** (§5.3).

### Coverage (unit plan)

81.9 % of executable lines in non-view files (78.2 % last week), 51.9 % with views (49.7 %). Non-view files added since last week average 86.6 %. "View file" means the file contains `some View`, which may not match last week's split exactly.

| Module | Non-view | All | Module | Non-view | All |
|---|---|---|---|---|---|
| PdfRPG | 61.9 | 27.5 | CoreRPG | 81.1 | 49.5 |
| PhotoRPG | 64.1 | 29.9 | AudioRPG | 81.2 | 51.3 |
| SpaceRPG | 65.7 | 45.3 | TableRPG | 81.7 | 45.9 |
| RolePlayGameKit | 72.6 | 36.8 | AdventureRPG | 84.3 | 51.5 |
| DiceRPG | 75.0 | 31.9 | CharacterRPG | 84.4 | 51.5 |
| WeatherRPG | 75.3 | 43.0 | MapRPG | 91.4 | 62.9 |
| GeneratorRPG | 76.7 | 65.9 | | | |
| GameRPG | 80.1 | 49.5 | | | |
| RuleRPG | 80.6 | 49.7 | | | |

### Top items

1. **[High] The snapshot test target does not compile on `develop`** (§5.1), so every plan with snapshots is dead and shipping is blocked.
2. **[High] "Continue East/West" writes over a neighbour map that is in the trash** (§5.4).
3. **[High] A failed or cancelled Replace import can leave an item missing from its old folder** (§5.5).
4. **[High] Reset Data deletes the item files even when deleting the database rows failed** (§5.6).
5. **[High] 18 snapshot references are stale**, hidden by item 1 (§8.1).
6. **[High] No test checks that players get no way or tile callouts**, which carry secret map names (§6.1).
7. **[High] "Look privately" versus "show everyone" has no test** (§6.2).
8. **[High] Picture and PDF map imports have no size limit and the PDF reader has no test** (§6.3).
9. **[High] None of the new map features is tested with a game running** (§5.17).
10. **[High] "Create 3D Landscape" never runs in a test** (§5.18).

---

## 2. Quick wins (≤30 min each)

- **Fix the snapshot closure** (`Tests/GameRPGSnapshotTests/RuleRPGSnapshotTests.swift:238`): drop one `_` (§5.1).
- **Re-record the 18 references** after looking at them (§8.1).
- **Delete the stale `Remove All` key** in CoreRPG's `Localizable.xcstrings` (§5.3).
- **Clear the 4 compiler warnings in tests** (§4.1).
- **Assert the fill, not the size** (§5.10) and **require the slot** (§5.11).
- **Add the missing precondition** to the undo and cancel tests (§5.13).

---

## 3. Concurrency

### 3.1 The Thread Sanitizer plan fails under its own load
- **Location:** `Tests/GameRPGTests/AudioPlaylistGameFlowTests.swift:170-178`
- **What:** `theNextTrackIsSentAhead()` failed after 127 s in the full plan, past its 120 s wait. Run alone under the sanitizer, the suite's 10 tests pass in 5.5 s. Other tests in the full run took about 81 s.
- **Why:** The ship steps require this plan. Your notes record the same failure on earlier ships, then explained by a 30 s wait; raising it to 120 s did not cure it.
- **Action:** Find what holds the main actor in the full plan, or serialize the heavy suites in this plan only. Not a race: no sanitizer report.
- **Severity:** Medium

### 3.2 The texture-sharing test hangs instead of failing
- **Location:** `Tests/MapRPGTests/CodeAudit32ConcurrencyTests.swift:35-37, 46-56`
- **What:** `wait(until:)` is an unbounded `Task.yield` loop and the two callers are ordered by 20 yields. If the load were no longer shared, the second caller would wait on a continuation that is never resumed.
- **Why:** The one regression the test guards shows up as a 10-minute timeout.
- **Action:** Use `awaitCondition`, signal when the second caller joins, and resume every pending continuation before awaiting.
- **Severity:** Medium

### 3.3 A teardown race that may not be exercised
- **Location:** `Tests/GameRPGTests/SoloGameStartTests.swift:77-91`; `Tests/GameRPGTests/SearchModelTests.swift:81-97`
- **What:** The first spins until `.stopped` and assumes teardown is still running, but nothing holds it open. The second awaits a one-hour sleep that only ends if cancellation works.
- **Why:** The first can pass without the wait it tests; the second hangs on regression.
- **Action:** Gate the mock stop with `AsyncGate`; bound the cancel check with `awaitCondition`.
- **Severity:** Medium

### 3.4 Snapshot waits use a 30 s sleep loop
- **Location:** `Tests/SnapshotTestSupport/SnapshotModelWait.swift:8-14`
- **What:** 3000 × 10 ms, against the 120 s rule, because snapshot targets do not compile `TestSupport`.
- **Why:** Flaky on a loaded machine.
- **Action:** Add `AwaitCondition.swift` to the snapshot targets and delete the helper.
- **Severity:** Medium

### 3.5 Tests write into the real containers
- **Location:** `Tests/CoreRPGTests/FileStorageTests.swift:283-293`; `ExternalImportOverwriteTests.swift:59-94`
- **What:** Bookmarks land in the App Group and package folders under the real root, and only the files are removed.
- **Why:** Breaks the project rule; folders pile up.
- **Action:** Inject both roots as `StorageFixture` does.
- **Severity:** Low

---

## 4. API modernity

Read here as test tooling and test-code hygiene.

### 4.1 Four compiler warnings in test code
- **Location:** `Tests/GameRPGTests/MapMasterMessageFlowTests.swift:347` (two); `Tests/MapRPGTests/CodeAudit32EditorTests.swift:29`; `Tests/MapRPGTests/MapAtlasImportModelTests.swift:39`
- **What:** Redundant `#require` and a cast that always succeeds. Production code built without warnings.
- **Why:** The ship steps require zero warnings in tests.
- **Action:** Remove them.
- **Severity:** Low

### 4.2 Unchecked indexing after a non-fatal check
- **Location:** `Tests/AdventureRPGTests/RulePdfSaveTests.swift:312, 333`; `Tests/RuleRPGTests/RuleListLevelUpTests.swift:147-150`; `Tests/CharacterRPGTests/CharacterRuleListTests.swift:206-214`; `Tests/MapRPGTests/MapPictureAtlasTests.swift:129-133`; `Tests/RuleRPGTests/RulePdfListStepTests.swift:40-45`; and two more in TableRPG and GeneratorRPG PDF tests
- **What:** `steps[4]` or `made[1]` directly after an `#expect` on the count.
- **Why:** A regression crashes the runner and hides the other results (the same pattern as last audit's §4.1).
- **Action:** `try #require` the count, or use `TestSupport/RequiredElement.swift`.
- **Severity:** Medium

### 4.3 No routine macOS unit run
- **Location:** `MasterRPG.xcodeproj/xcshareddata/xcschemes/MasterMac.xcscheme`
- **What:** The Mac scheme references only `MasterPdfExtraction`.
- **Why:** `#if os(macOS)` paths are built but never tested (still open from last audit's §8.7).
- **Action:** Add a macOS unit plan, or record that Mac is verified by hand.
- **Severity:** Low

---

## 5. Bugs / logic errors

**Red now**

### 5.1 `GameRPGSnapshotTests` does not compile
- **Location:** `Tests/GameRPGSnapshotTests/RuleRPGSnapshotTests.swift:238`
- **What:** `189bc5802` (2027-01-01) removed a `Bool` from `RulePdfImportSteps.finish`; the test closure still takes four parameters.
- **Why:** `MasterSnapshot`, `MasterRPGAndSnapshot` and `MasterAll` cannot run. Eight commits followed without anyone noticing; `main` does not have the break yet.
- **Action:** Fix the closure. Then build all test targets before pushing `develop` (§10.1).
- **Severity:** High

### 5.2 Dice added by intent were not rolled
- **Location:** `Tests/MasterRPGUITests/DiceIntentTests.swift:108-120`; `Modules/DiceRPG/Intent/DiceManagementIntents.swift:89-106`, `Intent/DiceIntents.swift:137-142`
- **What:** After six "Add Die" runs with D100, the roll was at most 20, which only the original d20 can give. Failed in 2 of 3 runs (rolled 7 in the full plan, 17 in the first rerun, passed in the second).
- **Why:** A shortcut that adds a die and rolls the set may roll without the new dice. The cause is not established: it could be an outdated copy read by the roll, or a timing effect of the test harness.
- **Action:** Log the set's die count in `rollFromIntent(diceId:)` during this test to tell the two apart.
- **Severity:** Medium

### 5.3 The localization check fails
- **Location:** `Modules/CoreRPG/Resources/Localizable.xcstrings`
- **What:** One stale key, `Remove All`; no source uses the literal.
- **Why:** Ship step 4 must exit 0.
- **Action:** Delete that block only.
- **Severity:** Low

**Production bugs found while auditing** (read in the code, not reproduced by running)

### 5.4 Continuing a landscape writes over a trashed neighbour
- **Location:** `Modules/MapRPG/Drilldown/MapDrilldownModel.swift:158-168, 359-390`; `Modules/CoreRPG/Controllable/ItemControllable.swift:283-292`
- **What:** `continueLandscape` asks `exists`, which is false for a trashed map. The new map gets the same tile id, and `replace` finds the trashed one and overwrites it, including its display state.
- **Why:** Continue East, play there, delete the map, continue East again: the played map with its revealed hexes, pins and notes is gone and can no longer be restored.
- **Action:** Test it, then decide: restore the trashed map, or refuse. A fresh id alone will not do, because neighbours are found by id.
- **Severity:** High (only trashed maps are affected)

### 5.5 A rolled-back import does not restore the old folder
- **Location:** `Modules/CoreRPG/Import/ExternalImportReviewSession.swift:262-294`; `Controllable/ItemControllable+ExternalImport.swift:84-94`; `Controllable/EditControllable.swift` (`repairFolders`)
- **What:** A Replace import that moves X from folder A makes `repairFolders` remove X from A and save. The rollback snapshot covers only new parents and entry children, not A.
- **Why:** If the save fails or the user cancels, X says its parent is A but A does not list it, so it is missing from the folder tree. The repair call came in with `6acd8417f`.
- **Action:** Add the folders that currently list an imported item to the repair scope. Test: Replace moves X to the root, `consolidatedSave` throws, A still lists X.
- **Severity:** High

### 5.6 Reset Data continues after a failed row delete
- **Location:** `Modules/RolePlayGameKit/Model/AppModel.swift:355-366`; `Modules/CoreRPG/Controllable/ItemControllable+Sync.swift:73-80`
- **What:** `batchDelete` errors are caught and only recorded; `resetData` then removes all App Group files and returns `.completed`. The catch never runs in any test.
- **Why:** In local mode the items come back after relaunch without their files.
- **Action:** Propagate the failure and keep the files. Test with a data controller whose `batchDelete` throws.
- **Severity:** High

### 5.7 An import can take a path that is still waiting to be migrated
- **Location:** `Modules/CoreRPG/Files/FileUrlDataController+Create.swift:372-381`; `Files/AppGroupFileStore.swift:105-126`
- **What:** New file names avoid `pendingFileNames`, but `importDestination` returns the sender's path whenever nothing is there. The next migration then sees a file and marks the path done.
- **Why:** The older item shows the imported file from then on. The original stays in iCloud Drive.
- **Action:** Consult the pending names there too, and test it.
- **Severity:** Medium

### 5.8 The Foundry import registry and archives are not migrated
- **Location:** `Modules/CoreRPG/Import/ExternalImportSourceRegistry.swift:107`; `Foundry/FoundryImportArchive.swift:236`
- **What:** Both live under `preferredRootUrl`, which now follows the storage mode; the migration copies only files items reference.
- **Why:** A local-mode user who imported a world before the update reads an empty registry, so a re-import can duplicate items.
- **Action:** Copy both folders in `prepareFileStorage` and test it.
- **Severity:** Medium

### 5.9 A recreated world Adventure is not linked from its parent
- **Location:** `Modules/AdventureRPG/Root/AdventureRootModel+World.swift:52-66`
- **What:** The parent gets an entry only if none mentions the map id, so after the child Adventure was deleted the old link stays.
- **Why:** The parent points at a deleted Adventure.
- **Action:** Match on the Adventure id too; test delete and recreate.
- **Severity:** Low

**Tests that cannot fail**

### 5.10 Fill test asserts the allocated size
- **Location:** `Tests/MapRPGTests/CodeAudit32MapSmallTests.swift:14-23`
- **What:** `mask.count == 12` is true before anything is filled (`MapWallImageOperations.swift:12-16`).
- **Why:** Only a crash would be caught.
- **Action:** Expect every pixel set.
- **Severity:** Medium

### 5.11 Optional-choice test passes with no slot
- **Location:** `Tests/CharacterRPGTests/CodeAudit32CharacterSmallTests.swift:46-54`
- **What:** `activeSlots.first.map { … } ?? [] == []`.
- **Why:** An empty slot list satisfies it, and the kept value is never read.
- **Action:** `try #require` the slot and assert the value.
- **Severity:** Medium

### 5.12 The StoreKit test reads a private copy
- **Location:** `Tests/RolePlayGameKitTests/InAppControllerTests.swift:125-140`
- **What:** It loads `Tests/RolePlayGameKitTests/MasterRPG.storekit`; the scheme uses `Modules/RolePlayGameKit/InApp/MasterRPG.storekit`. Identical today, kept so by nothing.
- **Why:** Changing the real file leaves the test green.
- **Action:** Bundle the real file and delete the copy.
- **Severity:** Medium

### 5.13 Undo, cancel and mid-import cancel never establish the "before"
- **Location:** `Tests/MapRPGTests/CodeAudit32EditorTests.swift:78-115`; `MapAtlasImportModelTests.swift:112-122`
- **What:** The editor tests end on the starting outline without showing the point was added. `cancelledWhileReading` cancels before the task has run.
- **Why:** Both pass if the action under test did nothing.
- **Action:** Assert five points first; suspend the read behind a gate, then cancel.
- **Severity:** Medium

### 5.14 Negative-only checks
- **Location:** `Tests/CoreRPGTests/ExternalImportOverwriteTests.swift:52-57`; `GuardedRemoteDownloadTests.swift:190-200`; `Tests/PdfExtractionTests/TablePdf/TablePdfSampleSheetTests.swift:16-23`; `Tests/MapRPGTests/CodeAudit32TownWallTests.swift:19-32`; `MapGeneratorModelTests.swift:98-115`
- **What:** Each passes if nothing happened (no file found because listing failed, every address refused, empty streets, no split).
- **Why:** No positive control.
- **Action:** Add one per test.
- **Severity:** Low

**Gaps: data and destructive writes**

### 5.15 Map targets that are already taken
- **Location:** `Modules/MapRPG/Drilldown/MapDrilldownModel+Areas.swift:111-128`; `MapDrilldownModel.swift:143-154, 253-300`
- **What:** `.unreadable` never runs; links written after a wizard saves (`linkSpot`, `sharedLinks`) are not asserted.
- **Why:** A picture or new map can be orphaned and offered again.
- **Action:** Bad data gives `.unreadable`, no link, no map; after choose and create, assert the stored links.
- **Severity:** Medium

### 5.16 Merging generator records
- **Location:** `Modules/MapRPG/Model/MapModel+Sync.swift:169`; `MapGeneratorRecord.swift:62-110`
- **What:** `record.merged` is tested, not the argument order through `MapModel.merge`. A part with an unknown enum value is dropped on decode and saved back without it.
- **Why:** Removed tiles can return, and an older device can erase newer data through CloudKit.
- **Action:** Merge two models both ways; decode an unknown `scale` and pin what a re-save keeps.
- **Severity:** Medium

### 5.17 No new map feature runs during a game
- **Location:** `Modules/MapRPG/Root/MapRootModel+World+Records.swift:33-46`; `Drilldown/MapDrilldownModel.swift:359-390, 425-445`
- **What:** None of the drilldown, wizard, atlas or terrain tests starts a game.
- **Why:** A tile added mid-game can vanish at game end, session fog and pins can reach the library, or the party arrives in the wrong place.
- **Action:** Started game with a moved pin: add a tile, continue East, stop; check library and game copy.
- **Severity:** High

### 5.18 "Create 3D Landscape" never runs
- **Location:** `Modules/MapRPG/Model/MapPictureTerrainModel.swift:64-103` (file at 52 %)
- **What:** `create(for:)` has no test: success, unreadable picture, photo replaced while reading, double start, in-game save.
- **Why:** Terrain can be written to the wrong picture or lost.
- **Action:** One test per case.
- **Severity:** High

### 5.19 File storage wiring and reset during migration
- **Location:** `Modules/CoreRPG/Files/CloudDocumentController.swift:221`; `Files/AppGroupFileStore.swift:50-68`; `Modules/RolePlayGameKit/Model/DataBaseModel.swift`, `ShareExtensionDatabaseService.swift`
- **What:** Only the static `pendingFileNames` is tested, not that a new file avoids them; cancel-and-wait during a running migration and the mode set by app and share extension are untested.
- **Why:** Wrong file shown, deleted files returning, or shared files written where the app does not look.
- **Action:** Make mode and defaults suite injectable; test the three.
- **Severity:** Medium

### 5.20 Discarding a merged list Rule
- **Location:** `Modules/RuleRPG/Root/RuleRootModel+PdfImport.swift:543-582`; `Tests/AdventureRPGTests/RulePdfSaveTests.swift:253-290`
- **What:** Lists are tested only for an identical re-import. Adding one row to an edited list and discarding is not.
- **Why:** This writes into a Rule the user may have changed.
- **Action:** Edit, import one extra talent, discard: the edit stays.
- **Severity:** Medium

### 5.21 A web page must not replace a file link
- **Location:** `Modules/CoreRPG/Controllable/EditControllable+RemoteFile.swift:45-49`
- **What:** The rejection path never runs; only the detector is tested.
- **Why:** A login wall or captive portal could replace the item's address.
- **Action:** A source returning HTML gives `false`, same URL, no file or cache entry.
- **Severity:** Medium

### 5.22 Other new paths with no test
- **Location:** `Modules/PhotoRPG/Texture/PhotoTextureScanController.swift:51-80` and `PhotoTextureScanModel.swift` (both 0 %); `Modules/CharacterRPG/Generator/CharacterRuleSheetApplyModel.swift:105-178`; `Root/CharacterRootModel+RuleGenerator.swift:285-301`; `Modules/RuleRPG/Model/RulePdfImportModel.swift:480-495`; `Modules/GeneratorRPG/BasicAI/Providers/PdfScannedPage.swift`; `BasicAI/TablePdfImport/TablePdfMark.swift` (4 %)
- **What:** Adding texture tiles; applying a sheet twice; filing a blueprint in its folder; cancel between the two saves of a Rule import; scanned-page detection; talent and spell marks (covered only by the PDF plan).
- **Why:** Duplicated steps, empty photos, wrong class permissions.
- **Action:** One test each; for the marks, unit tests on brightness values.
- **Severity:** Medium

### 5.23 Map pin and navigation gaps
- **Location:** `Modules/MapRPG/Controller/GameController+PinPlacement.swift:148-150`; `Drilldown/MapDrilldownModel+Areas.swift:137-142`; `Modules/GameRPG/Table3D/GameTableModel+PinSelection.swift:208-222`; `Root/GameRoot+Master.swift:136-142`
- **What:** Light, sight and height on pin handover; pinch out to go back; light and sight from the 3D pin menu; the Solo host's focus dice.
- **Why:** A late player silently resets a torch; fog is not redrawn.
- **Action:** Extend `PinHandoverTests`; test the threshold and a trashed parent.
- **Severity:** Low

**Gaps: game messages**

### 5.24 Asset request answers
- **Location:** `Modules/GameRPG/Controller/MasterController+MapMessages.swift:67-69, 126-137`
- **What:** "Too large" for a direct connection never runs. No test isolates a player light that reveals cells without a health change, or a paused share.
- **Why:** Players wait forever, or their moves are dropped as stale.
- **Action:** One test for each.
- **Severity:** Medium

### 5.25 The one-hex party limit is applied by the sender only
- **Location:** `Modules/MapRPG/Map/MapPartyPinView.swift:116`; `Modules/GameRPG/Table3D/GameTableModel+PinSelection.swift:103-107`; `Modules/MapRPG/Controller/GameController+PinUpdate.swift:18`
- **What:** The master accepts any location from a controlling player.
- **Why:** A faulty or modified client can reveal the whole map. A hardening point; the shipped client clamps.
- **Action:** Decide whether the master should clamp, and pin it with a test.
- **Severity:** Low

### 5.26 Imports and deep links during a data operation
- **Location:** `Modules/RolePlayGameKit/Model/AppModel+Routing.swift:26-28, 169`
- **What:** `presentImport` and `RootURLHandler` are tested, but the wait while an import or repair runs never executes.
- **Why:** A navigation reset can dismiss a running import.
- **Action:** Hold the exclusive token, open a link, release, expect one navigation.
- **Severity:** Medium

---

## 6. Security

### 6.1 Secret map names: no player-side test
- **Location:** `Modules/GameRPG/Table3D/GameTableModel+Fixtures.swift:43-49, 83-89`
- **What:** Way titles ("Back to …", "Cellar") and tile labels are gated on `renderIsGameMaster`; no GameRPG test reads either.
- **Why:** One changed condition shows them on a player's or external display.
- **Action:** Sync a map with stairs and a linked tile as master, player, external display and Solo host.
- **Severity:** High

### 6.2 Private look versus show everyone
- **Location:** `Modules/MapRPG/Drilldown/MapDrilldownPresentation.swift:57-83` (0 of 642 lines)
- **What:** The choice between peek, share-to-players and editor is inside a `ViewModifier`.
- **Why:** One flipped condition reveals a secret map to everyone.
- **Action:** Move `open` into `MapDrilldownModel`; test game × private × volume × same map, and that a private request never shares.
- **Severity:** High

### 6.3 Unbounded picture and PDF imports
- **Location:** `Modules/MapRPG/PictureImport/MapAtlasImportModel.swift:235`; `Drilldown/MapDrilldownPictures.swift:81`; `Modules/GeneratorRPG/BasicAI/Providers/PdfMapPictures.swift` (0 %)
- **What:** Files are read whole with no byte, page or file-count limit. Locked or non-PDF data, the 200-picture cap, deduplication and cancellation are untested.
- **Why:** A large map book can exhaust memory; failures look like "no maps".
- **Action:** Decide on a byte cap; test with generated PDFs.
- **Severity:** High

### 6.4 Hidden pins and party figures
- **Location:** `Modules/GameRPG/Table3D/GameTableModel+Party.swift:38-69` (11 %); `Modules/MapRPG/Map/MapPartyPortraits.swift` (0 %)
- **What:** `PartyHero.party(includesHidden:)` is tested, not what the table passes to it, nor a stale portrait load.
- **Why:** Hidden players can show on the external display.
- **Action:** Player-view table with one hidden pin; split the party mid-load.
- **Severity:** Medium

### 6.5 Hostile names and archives
- **Location:** `Modules/CoreRPG/Import/ExternalImportReviewSession+Internals.swift:280-317`; `Foundry/FoundryLevelDBReader.swift:77`; `Foundry/FoundrySystemPackageDecoders.swift:170`
- **What:** Folder names like `..` or over 255 bytes are not tested. The rebuilt-key size guard and the total-field guard across schemas never run (the per-template cap does).
- **Why:** Removing either guard keeps all tests green.
- **Action:** One hostile fixture for each.
- **Severity:** Medium

### 6.6 Crafted map records
- **Location:** `Modules/MapRPG/Model/MapGeneratorRecord.swift:62-77`; `Root/MapRootModel+Atlas.swift:14-34`
- **What:** No test with out-of-range frames, cyclic links or huge tile numbers.
- **Why:** An imported map could hang the atlas.
- **Action:** Decode a hostile record and run `atlasRegions` and `loadAreas`.
- **Severity:** Low

---

## 7. Performance

### 7.1 MapRPG and AdventureRPG tests mostly wait
- **Location:** `Tests/MapRPGTests`, `Tests/AdventureRPGTests`
- **What:** 1,011 of 1,097 MapRPG cases report over 60 s (longest 386 s), and 115 of 275 in AdventureRPG. No other target has one over 20 s.
- **Why:** Durations hide the real cost, timeouts become meaningless, and this is the load behind the known timing flakes (still open from last audit's §7.1).
- **Action:** Time the generator suites alone; serialize them or share generated samples.
- **Severity:** Medium

---

## 8. SwiftUI / UI

### 8.1 18 snapshot references are stale
- **Location:** `Snapshots/Xcode27/` in `CharacterRPGSnapshotTests` (6), `GameRPGSnapshotTests/RuleRPGSnapshotTests` (9), `MapRPGSnapshotTests` (3)
- **What:** I compared the images. All are intended UI changes never re-recorded: the Vision row and Fixed/Range height on Character views (21–42 % of pixels), the single "Rule Source: VTT" line and new Rule buttons (up to 13 %), and the map button now hidden when it offers nothing (0.4 %).
- **Why:** The plan cannot pass, so a real regression would be lost among these.
- **Action:** Fix §5.1, then `./Scripts/run_snapshot_tests.sh record 27`.
- **Severity:** High

### 8.2 Header title barely visible in light references
- **Location:** `Tests/GameRPGSnapshotTests/RuleRPGSnapshotTests.swift` (`detail`), Character detail references
- **What:** The item name is near-black on the dark header in light mode, in old and new images alike. Dark mode shows it white.
- **Why:** Either a real contrast problem or an effect of rendering without a window. Not checked in the app.
- **Action:** Look at a Rule and a Character detail on the simulator in light mode.
- **Severity:** Low

### 8.3 Logic inside views is invisible to tests
- **Location:** `Modules/MapRPG/Drilldown/MapDrilldownPresentation.swift`, `MapDrilldownPictures.swift` (0 of 633 lines, includes `MapPdfRenderer`); `Modules/MapRPG/Scan/RoomScanSession.swift` (0 %, needs LiDAR)
- **What:** Decisions and a PDF renderer sit in view files.
- **Why:** The project rule is to put view logic in models so it can be tested.
- **Action:** Extract the decisions (§6.2) and the renderer; test crop, rotation, locked file and the size cap.
- **Severity:** Medium

### 8.4 Snapshot coverage is at its floor
- **Location:** `Scripts/verify_snapshot_view_coverage.rb` output
- **What:** 80.15 % against a floor of 80 %; share extension 0 of 10, app 0 of 3.
- **Why:** Two more uncovered views fail the ship step.
- **Action:** Add share-extension snapshots.
- **Severity:** Low

---

## 9. Dead code / duplication / refactor

### 9.1 New duplicated fixtures
- **Location:** `GeneratedPictureStore` stub in `MapDrilldownTests.swift:26`, `CodeAudit32MapTests.swift:15`, `MapWayTests.swift:15`, `MapWizardModelTests.swift:178`, `MapWorldTests.swift:48`; image builders in three MapRPG files; RuleRPG-plus-Character roots in `RuleListLevelUpTests.swift:22-33, 95-106` and `RuleTableImportTests.swift:21-34`
- **What:** Copies of the same setup.
- **Why:** They drift.
- **Action:** One support file per target.
- **Severity:** Low

### 9.2 60 test files are named after audits
- **Location:** `Tests/*/CodeAudit*.swift`, `*Audit*Tests.swift`
- **What:** `CodeAudit30/31/32…` files mix unrelated subjects in almost every target.
- **Why:** You cannot find the tests of a type, and gaps and duplicates are hard to see.
- **Action:** Put new tests in the suite of the type; move old ones when touching them.
- **Severity:** Medium

---

## 10. Cross-cutting recommendations

1. **Compile every test target before pushing `develop`.** `build-for-testing` with `-testPlan MasterRPGAndSnapshot` takes a few minutes and would have caught §5.1; a pre-push hook or Xcode Cloud on `develop` would do it without being remembered.
2. **Run the snapshot plan with each UI change**, not only at ship time, so references change in the same commit as the view (§8.1).
3. **Test every new feature twice more: with a game running, and from the player's side** (§5.17, §6.1, §6.2, §6.4).
4. **Treat the trash as occupied** wherever an id is derived (§5.4, §5.9, §5.15).
5. **Inject failures into destructive paths**: delete, reset, rollback, migration (§5.5–§5.7, §5.19).
6. **Move decisions out of view modifiers** (§8.3).
7. **Assert the precondition before the negative** (§5.10–§5.14).

---

## 11. What was NOT audited

- Apple Intelligence evaluations were not run.
- macOS and tvOS have no test run to audit; no device, two-device SharePlay or Vision Pro hardware.
- The snapshot results come from a scratch copy of the tree with the one-line fix for §5.1.
- Coverage of the snapshot, UI and PDF plans was not measured, so a "0 %" file may run there.
- Production code was read only around the findings. Not read in depth: settlement and landscape builders, picture analysis, room scan, character-sheet grid readers, level-up point details, the Solo story tree.
- The SwiftUI expert pass of the audit skill was skipped: the request was about tests.
- Xcode Cloud configuration beyond `ci_scripts/`, and `.claude/worktrees/`.

---

## 12. Verification

**Measured by running:** the run table; §3.1 (including the isolated rerun); §4.1; §5.1; §5.2; §7.1; §8.1 (image pairs compared and viewed); all coverage percentages.

**"Never runs" checked line by line in coverage:** §5.6, §5.15 (`.unreadable`), §5.18, §5.21, §5.24 (too large), §5.26, §6.5.

**Checked by opening the code:**

- **§5.3** — script output and a search for `"Remove All"`.
- **§5.4** — `MapDrilldownModel.swift:158-168, 359-390`, `MapRootModel+Landscape.swift` (the model takes `placement.mapId`), `ItemControllable.swift:283-292`, `ItemListable.swift:34-36` (hidden means fully hidden).
- **§5.5** — `ExternalImportReviewSession.swift:262-294`, the scope function, `repairFolders` and the rollback loop.
- **§5.6** — `AppModel.swift:355-366`, `ItemControllable+Sync.swift:70-80`.
- **§5.7** — `FileUrlDataController+Create.swift:372-381`; the only caller of `pendingFileNames`.
- **§5.8** — both `preferredRootUrl` uses and the migration's input.
- **§5.9** — `AdventureRootModel+World.swift:52-66`.
- **§3.2, §5.10–§5.12** — test and production lines.
- **§5.17, §5.25, §6.1, §6.2** — searches of `Tests/` and the cited lines.

**Reported by the reviewing agents and not re-checked by me:** the line lists in §3.3–§3.5, §4.2, §5.13, §5.14, §5.16, §5.19, §5.20, §5.22, §5.23, §6.4, §6.6 and §9.1.
