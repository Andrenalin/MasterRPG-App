# MasterRPG Test Audit

Generated 2026-12-26 at commit `444f82fc5` (`develop`). Scope: every folder in `Tests/` (15 unit targets, 13 snapshot targets, UI tests, PDF extraction, shared support), all 9 test plans, the snapshot and verification scripts, and the reference images. No code was changed. The previous test audit is `Docu/CODE_AUDIT_TestGaps.md` (2026-11-19, 385 commits ago); items it marked fixed are not repeated.

Findings cite `path:line`. No finding is rated Critical.

---

## 0. Fix status

Fixing started 2026-12-26 at `df6396652`.

Decisions by the user:

- §4.3: retire `Scripts/generate_snapshot_tests.rb`; snapshot suites are maintained by hand.
- §4.4: the verification scripts run in the ship steps, not in Xcode Cloud.
- §9.3: won't fix (splitting changes no behaviour, and helper scripts may not rewrite Swift files).
- §8.1 / §9.5: the UI smoke and accessibility classes join the `MasterAppIntents` plan.

| Item | Status |
|---|---|
| §3.1–§3.6 | fixed; the three depth-limit tests are disabled under Thread Sanitizer (stack overflow there) |
| §4.1–§4.4 | fixed; the preview-layout rules of the coverage script are advisory, the accessibility script has accepted-file lists |
| §5.1, §5.2 | fixed (production bugs) |
| §5.3–§5.27, §5.29–§5.39 | fixed; §5.14 and §5.24 also uncovered production bugs (review apply overwrote edits, level-up saved game damage into the library) |
| §5.28 | fixed; also a production bug (messages over 64 MiB were cut off) |
| §5.40 | fixed |
| §5.41 | fixed on the iOS simulator: Magierturm floors lowered to what Vision reads now, one known issue for a missed stat block name, score baseline re-seeded in its new format. macOS still has failures, see below |
| §6.1–§6.6 | fixed |
| §7.1–§7.3 | fixed |
| §8.1 | fixed: a Debug-only `-uiTestingStore` argument opens an empty in-memory library, the tests use the Editors tab and the name field's identifier |
| §8.2 | fixed: 27 pictures got content, 61 tests that drew nothing were deleted, a guard rejects single-colour references |
| §8.3, §8.4, §8.5 | fixed |
| §8.6 | fixed as the action asks: rule view and widget suites, with dark, German and regular-width cases; the share extension, which the action does not name, still has no snapshot |
| §8.7 | fixed; the table presentation suite stays iOS and macOS only (it tests the toggle those have) |
| §9.1 | fixed |
| §9.2 | partly: in-memory stores, continuation gates, map editor setup, `.gmz` reader, edit distance, dead spy and screenshot settings are shared; the environment builders and assert helpers that set up their own module's types stay |
| §9.3 | won't fix |
| §9.4, §9.5 | fixed |

Verification (2026-12-26, Xcode 27.3):

- iOS 27.3: unit and snapshot targets pass; `MasterThreadSanitizer`, `MasterPdfExtraction` (1 known issue) and the classes of `MasterAppIntents` pass. One Thread Sanitizer run crashed inside the sanitizer's allocator, the next one was clean.
- visionOS: `MasterVisionOS` passes. tvOS, macOS and the iOS Release build succeed.
- Not run: the evaluation configurations, and nothing on a device.
- `MasterPdfExtraction` on macOS is not green. Not from this work: the import-run tests may not write to the app group folder, the Magierturm "1. Stock" map label is read as the page heading, one row of loot table C is empty, Barcamar has 7 tables where 8 are expected. The new picture-name check fails for the same floor label. Completeness can also lose map headings when the machine is busy.

---

## 1. Executive summary

### Run results

Every plan except the Apple Intelligence evaluations was run on a fresh iPhone 18 Pro simulator (iOS 27.3, Xcode 27.3), from a clean build. The build has no Swift compiler warnings.

| Plan | Result | Tests | Time |
|---|---|---|---|
| `MasterRPG` (unit) | passed | 6,001: 5,961 passed, 40 skipped | 14 min with clean build |
| `MasterSnapshot` | passed | 557 of 557 | 2.5 min |
| `MasterThreadSanitizer` | passed, no race report | 1,237 | 4 min |
| UI tests (`MasterAll`, UI target only) | **failed** | 74: 53 passed, 21 failed (§8.1) | 19 min |
| `MasterPdfExtraction` | **failed** | 74: 67 passed, 4 failed, 3 skipped (§5.41) | 16 min |
| `MasterVisionOS` | **failed** | 236: 235 passed, 1 failed (§5.40) | 2 min |
| `MasterEvaluations` | not run | needs Apple Intelligence model runs | |

### Measured coverage (unit plan only)

78.2 % of executable lines in non-view source files, 49.7 % including views. This is the first measured figure; the 2026-11-19 audit had only name matching.

| Module | Non-view files | All files |
|---|---|---|
| PdfRPG | 55.8 % | 25.0 % |
| PhotoRPG | 62.3 % | 29.1 % |
| SpaceRPG | 63.2 % | 42.8 % |
| RolePlayGameKit | 63.9 % | 30.4 % |
| DiceRPG | 72.3 % | 31.2 % |
| WeatherRPG | 73.0 % | 42.4 % |
| GeneratorRPG | 73.2 % | 62.0 % |
| GameRPG | 73.6 % | 45.2 % |
| RuleRPG | 76.6 % | 45.1 % |
| TableRPG | 77.8 % | 43.7 % |
| CoreRPG | 78.5 % | 47.8 % |
| AudioRPG | 79.4 % | 50.2 % |
| CharacterRPG | 80.9 % | 52.7 % |
| AdventureRPG | 82.5 % | 49.5 % |
| MapRPG | 89.3 % | 64.1 % |

The app, widget and share-extension targets are not in the coverage list of any plan. In this report "never runs" means zero executions in the unit plan; the UI, snapshot and PDF plans run code too but were not measured.

### Top items

The suite is large and mostly green. Its main weakness is that a number of tests cannot fail, and several destructive paths never run at all.

1. **[High] The map sent to players carries the game master's generator record** (production bug) — §5.1 — `Modules/MapRPG/Controller/ExportController.swift:57-62`.
2. **[High] 87 of 557 snapshot references are a single colour**, so those tests cannot notice a broken view — §8.2.
3. **[High] The spoofed-game-master test never reaches the code it protects**, and the relay gate never runs — §6.1, §6.2.
4. **[High] Destructive paths have no real test**: launch cleanup, import overwrite and rollback, review apply — §5.13–§5.15 — `Modules/RolePlayGameKit/Model/AppModel.swift:376`.
5. **[High] 21 of 24 UI smoke and accessibility tests fail** — §8.1.
6. **[High] Several important tests pass whatever the code does** — §5.3–§5.7.
7. **[High] Rules of the newest table features are unchecked**: the 3D editor preview must never broadcast, and the players’ external display never runs — §5.20, §5.21.
8. **[High] No test can show that a released Map store still migrates, or that new Map attributes survive a save** — §5.17, §5.18.
9. **[High] `record` with `-only-testing` deletes every other snapshot baseline** — §5.39 — `Scripts/run_snapshot_tests.sh:226-279`.
10. **[High] The visionOS and PDF plans are red**, and shipping runs neither — §5.40, §5.41.

---

## 2. Quick wins (≤30 min each)

- **Clear `generation` on the redacted player copy** and assert it in the export test — §5.1.
- **Refuse test filters in `record` mode** — §5.39.
- **Delete the tautologies**: `#expect(model.entries.count >= 0)` in the Adventure, Table, Map and Audio `SheetControllerTests`, and `#expect(true)` in `SearchModelTests.swift:161` — §5.3, §5.10.
- **Add the two missing page-truth files, or remove the two cases** — §5.7.
- **Give the two UI text entry helpers an identifier** instead of `textFields.firstMatch`; this fixes two failing tests — §8.1.
- **Update the snapshot script defaults** (`Xcode27-RC.app`, `OS=27.0`) — §4.2.
- **Add the four missing evaluation configurations** to `MasterEvaluations` — §9.4.
- **Make `MockRoot` count checks `#require`** — §4.1.
- **Generate the stair-rule samples once** (`static let`); saves about two minutes of test time — §7.1.
- **Delete the empty suites, unused mocks and the two visionOS DiceSpace cases that can never compile** — §9.1.
- **Record one golden version digest per type** — §5.36.

---

## 3. Concurrency

Test isolation and timing. The Thread Sanitizer run was clean: 1,237 tests, no race report, and none of the load stalls in the older project notes.

### 3.1 Waits far below the 120 s rule
- **Location:** `Modules/CoreRPG/Fake/TestWait.swift:11-23` (2 s default, used by Audio, Photo and Space tests, including the known flaky seek test); `Tests/GameRPGTests/SimpleFileFlowTests.swift:412-423`; `GameMessagePipelineDrainOwnershipTests.swift:44-138`; `Mocks/LinkedGameEnvironment.swift:122`; `Tests/AdventureRPGTests/AdventureGeneratorTests.swift:70-72,124`; `Tests/TableRPGTests/TablePdfImportTests.swift:49-51,162`
- **What:** A second waiting helper and several hand-rolled loops use 2–10 s. `pendingAudioPlayHasADeadline` asserts that nothing played while a real 2 s deadline runs.
- **Why:** They fail under parallel load, and some fall through silently.
- **Action:** Route all waits through `awaitCondition`/`conditionHolds`; expire deadlines by hand as `AudioPlayStateMachineTests` does.
- **Severity:** Medium

### 3.2 Ordering by `Task.yield` counts and fixed sleeps
- **Location:** `Tests/GameRPGTests/SharePlayPackageTransportTests.swift:692-697` (known flake); `SharedWorkCoalescerTests.swift:66-68`; `PlayerFallbackListenerTests.swift:185-187` (unbounded `while` loop); `Tests/CoreRPGTests/PdfImportRunnerTests.swift:58,104,124`; `ImportMutationSessionTests.swift:120-124`; `Tests/RolePlayGameKitTests/FoundryImportModelTests.swift:200-238` (the cancel test accepts both outcomes); `Tests/MapRPGTests/MapWallSuggesterTests.swift:1204-1251`
- **What:** Tests assume a few yields or 50 ms are enough for the other side to run.
- **Why:** They flake, can hang, or prove nothing because the competing work never started.
- **Action:** Wait on an explicit signal from a gated fake; bound every loop.
- **Severity:** Medium

### 3.3 Process-wide state shared by parallel suites
- **Location:** `Tests/AudioRPGTests/AudioSessionStateMachineTests.swift:33-41` (posts fake interruptions on `NotificationCenter.default`); `AudioIntentGameTests.swift:50-75` (flips `IntentGameContext.canControlGameAudio` across awaits); `CloudDownloadAudioTests.swift:146,167,195` and `Tests/PhotoRPGTests/FolderAuditPhotoTests.swift:93-253` (bulk writes without the `.busy` retry); `Tests/AdventureRPGTests/CharacterGeneratorDS4.swift:27-44` (cached root that one test mutates); `Tests/GameRPGTests/Mocks/NetworkSpyingStubs.swift:21-31` (unprotected `@unchecked Sendable` spies, "tests run sequentially")
- **What:** `.serialized` orders only one suite, but these states are shared by the whole process.
- **Why:** Order-dependent failures. The audio interruption one is a plausible cause of the recorded seek flake (not proven).
- **Action:** Make the state per root or injectable; protect polled spies with `Mutex`.
- **Severity:** Medium

### 3.4 Tests write into real defaults and containers
- **Location:** `Modules/MapRPG/BattleRound/BattleRoundSettingsModel.swift:9` with `Modules/MapRPG/Controller/GameController.swift:20` (`UserDefaults.standard`); writers in `Tests/GameRPGTests/BattleRoundConfiguredValueScanningTests.swift:616`, `CodeAudit30Tests.swift:189-233`, `Tests/MapRPGTests/BattleRoundControllerTests.swift:404-546`; `Tests/CoreRPGTests/FileBookmarkControllerTests.swift:10-28`, `FilePersistenceControllerTests.swift:24-61`, `SharedContentTests.swift:110-137`
- **What:** Settings are changed and not always restored; store files and Documents folders accumulate on each run.
- **Why:** State leaks into later runs.
- **Action:** Let test roots inject a defaults suite and store folder; clean up with `defer`.
- **Severity:** Medium

### 3.5 Wall-clock budgets in the parallel unit plan
- **Location:** `Tests/MapRPGTests/CodeAudit31Tests.swift:190-202` (1 s); `Tests/GameRPGTests/FogRenderPerformanceTests.swift:81-93`; `SearchModelTests.swift:79-104`; `Tests/TableRPGTests/PerformanceBudgetTests.swift:24-78`; `Tests/CoreRPGTests/ReferenceScannerTests.swift:122-127` (2 s)
- **What:** Pass or fail depends on machine load.
- **Why:** Flakes on a slow runner or under Thread Sanitizer.
- **Action:** Assert the behaviour (one write, cancellation observed) or move budgets to a serialized plan.
- **Severity:** Medium

### 3.6 Thread Sanitizer covers one target
- **Location:** `TestPlans/MasterThreadSanitizer.xctestplan`
- **What:** Only `GameRPGTests`; the actor and `Mutex` heavy persistence and file code in `CoreRPGTests`, and `RolePlayGameKitTests`, are not included.
- **Why:** Races in shared code are caught only indirectly.
- **Action:** Add those two targets; the current run took 4 minutes.
- **Severity:** Low

---

## 4. API modernity

Test APIs and tooling.

### 4.1 Force unwraps and unchecked indexing can take down the runner
- **Location:** `Tests/GameRPGTests/MasterPlayerControllerTests.swift:128-150` (pattern to line 1420); `MultiConnectionTests.swift:831-1002`; `Mocks/MockRoot.swift:46`; `CoMasterControllerTests.swift:58,274-278`; `Tests/MapRPGTests/MapWallSuggesterTests.swift:83-132`, `EditControllerTests.swift:41-44`; `Tests/CharacterRPGTests/LinkRegisterControllerTests.swift:62-90`; `Tests/CoreRPGTests/SheetRootModelSelectionTests.swift:18`; `items[0]` after a count `#expect` in the Dice, Table and Audio link tests
- **What:** `!`, `try!`, `.unsafelyUnwrapped` and subscripts after a non-fatal count check.
- **Why:** One regression ends the whole parallel run and hides the other results.
- **Action:** `try #require`; move `var x: T!` plus `setUp()` into `init`.
- **Severity:** Medium

### 4.2 Snapshot tooling defaults point at a toolchain that is gone
- **Location:** `Scripts/run_snapshot_tests.sh:144-145`; `Docu/SNAPSHOT_TESTING.md:57-59`
- **What:** Defaults are `Xcode27-RC.app` and iOS 27.0; the baselines are iOS 27.3.
- **Why:** The documented command fails as shipped.
- **Action:** Derive the app from `xcode-select` and pin the baseline runtime in one place.
- **Severity:** Medium

### 4.3 The snapshot generator has drifted from the committed suites
- **Location:** `Scripts/generate_snapshot_tests.rb:283,436,533`
- **What:** A dry run into the scratchpad would drop 96 committed cases, add 61, and inject `OptionKeyDownModel()`, which no longer exists. The generated files say "Do not edit by hand" but were hand-edited.
- **Why:** Running it destroys coverage and breaks the build.
- **Action:** Retire it and remove the headers, or update it and keep hand-written cases separate.
- **Severity:** Medium

### 4.4 All three verification scripts fail and nothing runs them
- **Location:** `Scripts/verify_snapshot_view_coverage.rb`, `verify_accessibility.rb`, `verify_localization.rb`; `ci_scripts/ci_post_clone.sh`
- **What:** All exit 1 today. View coverage is 78.75 % against a required 80 % (89.8 % on 2026-11-19); accessibility and localization report real items, for example unlabelled sliders in `Modules/WeatherRPG/View/WeatherSlider.swift:21,23`.
- **Why:** The gates give no protection.
- **Action:** Fix or baseline the current output, then run them in CI.
- **Severity:** Medium

---

## 5. Bugs / logic errors

5.1–5.2 are production bugs, 5.3–5.12 tests that cannot fail or prove too little, 5.13–5.38 behaviour with no real test, 5.39 a tooling bug, 5.40–5.41 failing plans.

### 5.1 PRODUCTION BUG: the player map package carries the generator record
- **Location:** `Modules/MapRPG/Controller/ExportController.swift:57-62`; `Modules/MapRPG/Model/MapSnapshot.swift:181,248`; `Modules/MapRPG/Model/MapModel.swift:294,315-318`
- **What:** `playerExportData` copies the item, `generation` included, then applies the redacted snapshot. The snapshot's `generation` is `nil` and `apply` only assigns non-nil values, so the original survives and is encoded.
- **Why:** Players receive the wizard settings (idea text, secret-door flag), village and place entries with positions, rivers and roads, against the code's own comment that these are the game master's. Traced in the source; not reproduced on two devices.
- **Action:** Set `generation` to `nil` on the redacted copy. Test the decoded player export, and add an allow-list test over its encoded keys so a new `MapModel` property does not reach players by default. `MapDrilldownTests.swift:248` checks only the snapshot, which is why it passes.
- **Severity:** High

### 5.2 PRODUCTION BUG: terrain limits are skipped on decode
- **Location:** `Modules/MapRPG/Model/MapTerrain.swift:160-166`; `MapModel.swift:103-104`; `MapSnapshot.swift:309-310`
- **What:** The scenery and building maximums are trimmed only when reading the database, not when decoding a package.
- **Why:** A crafted `.gmz` or game package can load any number of objects into the 3D mesh builder (practical effect not measured).
- **Action:** Trim in the decoder; test with limit + 1.
- **Severity:** Low

### 5.3 Sheet tests whose assertions may never execute
- **Location:** `Tests/AdventureRPGTests/SheetControllerTests.swift:53-90,322-501`; `Tests/TableRPGTests/SheetControllerTests.swift:47-107`; `Tests/CharacterRPGTests/SheetControllerTests.swift:149-213`; `Tests/MapRPGTests/SheetControllerTests.swift:45-158`; `Tests/AudioRPGTests/SheetControllerTests.swift:62-119`
- **What:** Assertions sit inside `if let`, loops over possibly empty lists or after `guard … return`, plus four `count >= 0` tautologies.
- **Why:** "Links default to hidden" (what players see) may be asserted zero times.
- **Action:** Small fixtures with known children and links, `try #require`, exact counts.
- **Severity:** High

### 5.4 "Game master sends play after all players report" cannot fail
- **Location:** `Tests/GameRPGTests/MultiConnectionTests.swift:873-906` (also 763-765, 831-836)
- **What:** Only one player reports, and the only assertion is that the spy's last value is not nil; earlier sends already set it.
- **Why:** A game master that never sends play passes.
- **Action:** Clear the spy before acting, require the play subtype, report from all players, and add the one-report-missing case.
- **Severity:** High

### 5.5 "Overlapping map changes end on the newest map" cannot fail
- **Location:** `Tests/GameRPGTests/TablePinVisibilityTests.swift:145-155`; `Modules/GameRPG/Table3D/GameTableModel+MapSync.swift:63-73`
- **What:** The "older" task starts only after the second map is already set, so both requests read the second map.
- **Why:** Removing cancellation, the fix this guards, leaves it green.
- **Action:** Hold the first photo load behind a gate, switch maps, release, then assert board, photo and pins.
- **Severity:** High

### 5.6 Space delete tests never check that anything was deleted
- **Location:** `Tests/SpaceRPGTests/EditControllerTests.swift:507-598,680-708`
- **What:** After `delete` they assert `itemOrEmpty(for:).displayState == 0`, which a missing item also satisfies.
- **Why:** Delete is permanent, and a delete that does nothing passes.
- **Action:** Assert `itemSync(for:) == nil` and that the id left the item list.
- **Severity:** High

### 5.7 The page-truth test passes with no truth file
- **Location:** `Tests/PdfExtractionTests/AdventurePdf/Evaluation/PdfPageTruthTests.swift:107-115,164`
- **What:** Seven cases, five `.truth.txt` files; `guard … else { return }` passes the Sternenmeer and Barcamar books without comparing anything.
- **Why:** The two largest books are reported as matching word for word.
- **Action:** Remove the cases or add the files, use `#require`, and test that every case has one.
- **Severity:** High

### 5.8 Cancel tests that cannot detect a broken cancel
- **Location:** `Tests/CoreRPGTests/LinkActionTasksTests.swift:12-21`; `Tests/GeneratorRPGTests/ConversationEngineTests.swift:213-287`
- **What:** The first checks that a 30 s sleep has not finished after 20 yields. The second waits on a condition that is true at once and then cancels the task itself.
- **Why:** An empty `cancelAll()` or `cancelActiveResponse()` passes.
- **Action:** Await a signal from the cancellation path.
- **Severity:** Medium

### 5.9 Folder and search tests that assert over nothing
- **Location:** `Tests/PhotoRPGTests/FolderListControllerTests.swift:415-511` (guards from line 135); `Tests/SpaceRPGTests/SearchListResultsTests.swift:492-536`, `SearchListControllerTests.swift:214-233`; `Tests/PdfRPGTests/InspectorToggleBugFixTests.swift:104-110`; `Tests/CoreRPGTests/FileUrlDataControllerTests.swift:141,520-566`
- **What:** `if let` around the action under test, loops over empty results, `#expect(true)` and a condition that is always true.
- **Why:** Open, close, search order and file delete can regress unseen.
- **Action:** `try #require` each node, seed matching data, assert non-empty first.
- **Severity:** Medium

### 5.10 Tautologies and assertions weaker than the test name
- **Location:** `Tests/GameRPGTests/SearchModelTests.swift:49-161`; `Tests/AudioRPGTests/AudioModelTests.swift:15-55` (and the PDF, Photo, Space equivalents merge an object with itself); `Tests/RuleRPGTests/RuleMergeRiskTests.swift:15-32` (name says the entries take existing identities, production takes neither); `Tests/PhotoRPGTests/ImportReviewApplyTests.swift:63-70`; `Tests/MapRPGTests/MapGeneratorTests.swift:65,144`, `MapSettlementTests.swift:319`, `GameControllerTests.swift:277-313`; `Tests/CharacterRPGTests/LastIsOpenTests.swift:92-350`; `Tests/GameRPGTests/MasterNetworkControllerTests.swift:186-193`, `EndToEndJoinTests.swift:92-102`, `PolygonTriangulationTests.swift:47-57`
- **What:** No assertion, self-comparison, or any outcome accepted.
- **Why:** Each reads as coverage it does not give.
- **Action:** Assert recipients, ids and values; give negative tests a positive control.
- **Severity:** Medium

### 5.11 PDF fixture checks weaker than they say
- **Location:** `Tests/PdfExtractionTests/AdventurePdf/Evaluation/AdventureCompletenessTests.swift:25-110` (compares only the number of missing lines, and uses a production filter it says it avoids); `PdfScoreBaseline.swift:48-51` (unreadable baseline turns off the ratchet); `AdventurePicturesTests.swift:103-109` (names never set, map minimum never read); `AdventurePdf/AdventureStatBlockEvaluationTests.swift:89-144`; `Import/PdfReviewDoneLinksTests.swift:23-92`
- **What:** Checks that pass on empty output or on a different set of losses.
- **Why:** Reader regressions on real books go unnoticed.
- **Action:** Store accepted missing lines, require non-empty results, assert the baseline decodes with an entry per case.
- **Severity:** Medium

### 5.12 Evaluation gates are far below the recorded scores
- **Location:** `Tests/GeneratorRPGTests/ModelFeature/ModelFeatureEvaluation.swift:114-162`; `ModuleSummary/ModuleSummaryEvaluationTests.swift:28-73`; `CharacterPdfImport/CharacterSheetPairsEvaluation.swift:72-273`; `CharacterSheetEvaluationSupport.swift:27-48`
- **What:** Thresholds are mostly 0.8 against recorded 92–100 %, on one aggregate, with errored runs left out. A requested evaluation with no model or no sheets ends green, and the sheet scorer has no unit test.
- **Why:** A fixture that always fails can hide in the average.
- **Action:** Thresholds just under the record, a per-fixture floor, errors count as failures, a preflight failure when a switch is set but cannot run.
- **Severity:** Medium

### 5.13 Launch cleanup that deletes data has no test
- **Location:** `Modules/RolePlayGameKit/Model/AppModel.swift:376-390`; `Modules/CoreRPG/Controllable/ItemRootControllable.swift:95-102`
- **What:** `cleanDatabase` and `itemDataCleanup` never run in the unit plan. The UI tests launch the app, which runs them, but assert nothing about them.
- **Why:** They run at every launch and delete irreversibly; a wrong filter loses library data.
- **Action:** Only hidden items are purged; visible items, folder members and referenced files survive; skipped while the data lock is held.
- **Severity:** High

### 5.14 Applying a review import is untested
- **Location:** `Modules/CoreRPG/FileViews/ImportReviewApplyController.swift:17,74`; `ItemControllable+ImportedFiles.swift:35-49`
- **What:** `apply` and `applyAll` have zero executions; every test passes `appliedIds: []`.
- **Why:** This removes previous files and merges onto items that changed meanwhile.
- **Action:** Applied, rejected, shared file kept, item changed during review, trashed item restored.
- **Severity:** High

### 5.15 External import never commits over an existing item
- **Location:** `Tests/CoreRPGTests/ExternalImportTests.swift:94-360`; `Modules/CoreRPG/Import/ExternalImportReviewSession.swift:89-346`; `ExternalImportReviewSession+Internals.swift:142-431` (44 % covered)
- **What:** Every commit uses new items and no attachment is installed.
- **Why:** Replace, rollback and superseded-file deletion can lose data.
- **Action:** Replace then fail the save (old model and file return); shared superseded file survives; wrong size and hash; item changed during load; cancel after the first item.
- **Severity:** High

### 5.16 `.gmz` import has no malformed-input tests
- **Location:** `Modules/CoreRPG/Controllable/InputStream+GmzFraming.swift:55-90`; `ImportControllable.swift:51-340`
- **What:** Only well-formed streams, cancellation, folders and subset overwrite are fed in.
- **Why:** The main path for untrusted files and peer payloads.
- **Action:** Truncated, oversize block, wrong header or version, unknown token, undecodable item counted in `failedItems`.
- **Severity:** High

### 5.17 New Map attributes have no save-and-fetch test
- **Location:** `Modules/MapRPG/Controller/DataController.swift:59-63,116-123,211-212,293-298`
- **What:** Pin light and sight, flashlight with explored memory, `pixelsPerMeter`, scene object, furniture kind: tests check JSON or copy, never the store.
- **Why:** A dropped mapping line loses data on relaunch and in sync.
- **Action:** Set all to non-default values, save, fetch, compare, then clear each; repeat as a `.gmz` round trip.
- **Severity:** High

### 5.18 Migration tests cannot show that a released store opens
- **Location:** `Tests/MapRPGTests/MapEntryMigrationTests.swift:23-64`; `MapModelMigrationTests.swift:22-55`
- **What:** The "old" schema is today's model minus the attributes under test, so it already contains every later one.
- **Why:** A change that breaks lightweight migration from a shipped version passes, and users' stores would not load.
- **Action:** Keep a small store made by each released version as a fixture and migrate it.
- **Severity:** High

### 5.19 Solo Game start, restart and host-pin exclusion
- **Location:** `Modules/GameRPG/Root/GameRoot+Master.swift:27,47`; `GameRoot+TablePlayers.swift:16-22`; `Tests/GameRPGTests/SoloRestartTests.swift:14-32`
- **What:** Only the refusal while busy is tested; nothing names `startCoMaster` or the host filter.
- **Why:** A regression saves the host's temporary player into the Adventure, which syncs.
- **Action:** Start, failed start, restart state, save without the host entry.
- **Severity:** High

### 5.20 The 3D editor preview must never broadcast, and no test checks it
- **Location:** `Modules/GameRPG/Table3D/GameTableModel+Preview.swift:17-60`; preview branches in `+PinSelection.swift:90-154`, `+Fixtures.swift:69`, `+PinPhoto.swift:19`
- **What:** No `GameTableModel` test sets `previewLink`.
- **Why:** A lost early return lets the editor change or leak a running game.
- **Action:** Preview link plus network spy plus live map: every gesture changes only the editor copy and sends nothing.
- **Severity:** High

### 5.21 Players' view on the external display is at 0 %
- **Location:** `Modules/GameRPG/Table3D/GameTableModel+ExternalDisplay.swift:43,79`; `GameTableModel+Viewport.swift:29-45`; `Tests/GameRPGTests/GameTableControlTests.swift:127-139` (re-implements the line under test)
- **What:** `externalDisplayState` and `followGameMap` never execute.
- **Why:** Wrong wiring shows the game master's fog and hidden pins on a shared screen.
- **Action:** Configure for game master, player and Solo and assert role and display state.
- **Severity:** High

### 5.22 Statistics opt-out and session deletion
- **Location:** `Modules/GameRPG/Statistics/Model/GameStatisticsModel.swift:124-377`; `GameStatisticsDataController+Delete.swift:34,73`
- **What:** Nothing calls `setCollectionEnabled` or `deleteSessions(ids:)`; all stores are in-memory, so the on-disk batch delete never runs.
- **Why:** Privacy and user-requested deletion.
- **Action:** Opt-out records nothing; delete chosen ids on a SQLite store.
- **Severity:** High

### 5.23 Rule engine limits are never asserted
- **Location:** `Modules/CharacterRPG/Generator/CharacterRuleRun.swift:266-330,524-610`; `Tests/RuleRPGTests/RulePdfStepDeriverTests.swift:243-344`; `Modules/CharacterRPG/Root/CharacterRootModel+LevelUp.swift:90-136`
- **What:** No test asserts that spending stays within its maximum, or talents and spells within rank and level. Level-up is applied only to a simple Character.
- **Why:** Overspending, or a level-up that edits a linked Character, passes.
- **Action:** Seeded runs checking the arithmetic; level-up with groups and a linked Character, during a game, and applied twice.
- **Severity:** High

### 5.24 "Save outcome as value" is untested
- **Location:** `Modules/TableRPG/Controller/TableGenerationController+OutcomeEditing.swift:72-124`
- **What:** `flattenOutcomeText` and `endEditingOutcomeSheet` never execute.
- **Why:** It writes a library value with `forceSave`; the code comment records an earlier empty value from this path.
- **Action:** 0, 1 and several rows; saved value content; during a game.
- **Severity:** High

### 5.25 Siri and Shortcuts: update, value-change, roll-table and generator intents have no test
- **Location:** `Update*Intent` in each module's `Intent/` folder except `UpdateTableIntent`; `Modules/CharacterRPG/Intent/ChangeCharacterValueIntent.swift:105-130` (6 % in the unit plan); `GeneratorManagementIntents.swift`, `RunGeneratorIntent`, `RollTableIntent`, `CreateRandomTableIntent`, `CreateCharacterWithEntriesIntent`, `CreateAdventureOutlineIntent`, `JoinGameIntent`, `NextTrackIntent`, `ResumeAudioIntent`
- **What:** The UI intent tests cover create, open, add, delete, search, navigate, play, pause and dice rolls, and they pass. The intents above have no unit or UI test (a search of `Tests/`). (Partly open since 2026-11-19, item 5.9 there.)
- **Why:** They change user data from outside the app.
- **Action:** Unit-test `perform()` with an in-memory root: field mapping, nothing changed, deleted target, running-game refusal.
- **Severity:** Medium

### 5.26 Map wizard models are almost untested
- **Location:** `Modules/MapRPG/Drilldown/MapDrilldownModel.swift` (4 %); `Modules/MapRPG/Generator/Landscape/MapLandscapeModel.swift` (14 %); `Generator/Settlement/MapSettlementModel.swift` (17 %)
- **What:** `begin`, `create`, cancel and dismiss never execute; the generators behind them are well tested.
- **Why:** These are the state machines that save new maps and photos.
- **Action:** Create, cancel while writing, failed save, open an existing child map.
- **Severity:** Medium

### 5.27 SharePlay receive pipeline and session loops
- **Location:** `Modules/GameRPG/SharePlay/RPGSharePlayController+SessionTasks.swift` (0 %), `+JournalPublication.swift` (3 %), `+JournalAttachments.swift` (22 %), `+SessionLifecycle.swift` (30 %); `Tests/GameRPGTests/SharePlayLifecycleAuditTests.swift:74-88` (tests its own loop)
- **What:** Attachment ordering, retry, budget release and session replacement do not run. (Open since 2026-11-19, item 3.3 there.)
- **Why:** Failures appear only over FaceTime.
- **Action:** Test the pure `journalMetadataComesBefore` now; add a seam for attachment load and session streams.
- **Severity:** High

### 5.28 No game message crosses the real transport
- **Location:** `Tests/GameRPGTests/Mocks/LinkedGameEnvironment.swift:182-262`; `EndToEndJoinTests.swift:67-86`
- **What:** Flows run over fake stores; the real transport only carries two raw test strings.
- **Why:** Framing, size and ordering faults between master and player cannot show.
- **Action:** One loopback file share, one near the frame limit, one disconnect mid-delivery.
- **Severity:** Medium

### 5.29 Co-Master choices and player follow-ups
- **Location:** `Modules/GameRPG/CoMaster/CoMasterController.swift:79-302`; `Tests/GameRPGTests/CoMasterControllerTests.swift:38-40`
- **What:** `tapLight`, `showTable`, `mapActions` never run; nothing asserts what is sent to players; `settle()` discards its wait result.
- **Why:** A joined player can see a stale map with a green suite.
- **Action:** Parameterise over every choice and refusal, with a network spy.
- **Severity:** Medium

### 5.30 The player guard on battle intents is never reached
- **Location:** `Modules/GameRPG/Intent/GameIntents.swift:37-91,134-270`; `Tests/GameRPGTests/GameIntentGuardTests.swift:46-92`
- **What:** Every case has no running battle and returns before the `isMaster` check; `JoinGameIntent` has no test.
- **Why:** Removing a guard lets a player's device drive the battle.
- **Action:** Running battle as player expects refusal; as master advances; join failure rolls flags back.
- **Severity:** High

### 5.31 Table actions that reach players or check permission
- **Location:** `Modules/GameRPG/Table3D/GameTableModel+PinSelection.swift:120-267`; `+ToolBar.swift:48-158`; `+Fixtures.swift:69-95`; `+Dice.swift:139,261`
- **What:** Drop pins, hex toggle and its player guard, game-master door toggle, light request, guest dice control, player structure filtering.
- **Why:** Each is a permission check or a change players must see.
- **Action:** Role-parameterised tests with a network spy.
- **Severity:** Medium

### 5.32 Persistence failure paths
- **Location:** `Modules/CoreRPG/Persistence/FilePersistenceController.swift:44-167` (corrupt-file backup); `PersistentHistoryTrackerManager.swift:143-370` (36 %); `CloudKitCoreDataPersistenceController.swift` (0 %); `CoreDataController.swift:208-245` (batch delete rollback); `Controllable/CloudDownloadController.swift:79-160`
- **What:** The failure branches were added after real loss risks and have no test.
- **Why:** Silent data loss on the rare path.
- **Action:** Garbage file keeps a backup; history processing across two authors; failed batch delete re-queues; download fails or item changes mid-copy.
- **Severity:** Medium

### 5.33 Other save and merge paths never run
- **Location:** `Modules/GeneratorRPG/Model/GeneratorModel.swift:121-165` (`merge`, `duplicate`); `Modules/MapRPG/Root/MapRootModel+RoomScan.swift:14-58` (`saveScannedMap`, 0 %); `MapRootModel+World.swift:209-213` (rollback); `Modules/RuleRPG/Root/RuleRootModel.swift:208-232` (the launch migration never rewrites a stored Rule)
- **What:** Sync merge, delete-on-failure and in-place rewrite logic.
- **Why:** A wrong field or filter loses data.
- **Action:** Newer field wins; failed world save removes only its own maps; migration converts once and persists.
- **Severity:** Medium

### 5.34 PDF import entry points
- **Location:** `Modules/PdfRPG/Pdf/PdfRuleSource.swift:54-119`; `PdfCharacterSource.swift:46-74`; `PdfSourceSteps.swift:23-41`; `Modules/GeneratorRPG/BasicAI/TablePdfImport/` (1–5 % in the unit plan)
- **What:** No test calls `ruleContent`, `sourceContent` or `tableContent`; map, creature and table reading run only in `PdfExtractionTests`, outside the default plan.
- **Why:** Untrusted PDF handling can break while the everyday run is green.
- **Action:** Generated mini PDFs in `PdfRPGTests`, including locked file and cancel.
- **Severity:** Medium

### 5.35 Foundry and Universal VTT mapping
- **Location:** `Modules/RolePlayGameKit/Import/Foundry/FoundryVTTDomainMapper+JournalAndChat.swift` (0 % of 210 lines); `UniversalVTTDomainMapper.swift:12-216` (wall geometry never run); `FoundryRuleImportModel.swift` (33 %)
- **What:** Journal and chat mapping, and every coordinate conversion.
- **Why:** Imported content is silently wrong.
- **Action:** Fixture tests for journals; origin, scale, portals and door state for walls.
- **Severity:** Medium

### 5.36 No golden version values (open since 2026-11-19, item 2.4 there)
- **Location:** `Modules/CoreRPG/Model/StableVersionDigest.swift:18-26`; `Modules/MapRPG/Model/MapUpdatePayload.swift:44-162`
- **What:** Tests compare versions only within one run.
- **Why:** An encoding change alters every version between app builds and re-transfers or replaces content.
- **Action:** One literal expected value per type.
- **Severity:** Medium

### 5.37 Dice, table and formula limits
- **Location:** `Modules/TableRPG/Controller/TableGenerationController.swift:158-379` (auto roll, 500 cap); `Modules/DiceRPG/Model/DieModel.swift:182-204` (reroll attempt cap); calculator cases in `Tests/CharacterRPGTests/ValueEntryModelTests.swift:131-234`
- **What:** No self-linking table, cover-all reroll, divide by zero or parentheses cases.
- **Why:** These bound runaway growth and read imported formulas.
- **Action:** Parameterised edge cases.
- **Severity:** Medium

### 5.38 Smaller module gaps
- **Location:** `Modules/WeatherRPG/Controller/DataController.swift:39-67` (sound ids never checked through the store); `Modules/PhotoRPG/Texture/PhotoTextureScanner.swift:67-99` (both tests expect nothing); `Modules/DiceRPG/Intent/DiceIntents.swift:87-120` (newest widget roll wins); `Sources/MasterRPG/` save-before-quit and Spotlight indexer lists; no test enforces the CloudKit optional-or-default rule over all Core Data models
- **What:** Each is small and cheap to test.
- **Why:** Silent loss of a feature or of a sync requirement.
- **Action:** One focused test each; a parameterised model-rule test across modules.
- **Severity:** Medium

### 5.39 A filtered snapshot record deletes every other baseline
- **Location:** `Scripts/run_snapshot_tests.sh:226-279`
- **What:** Extra arguments filter the recording, then the staged tree replaces all of `Snapshots/Xcode27`.
- **Why:** Loses uncommitted references; it has happened before.
- **Action:** Refuse filters in record mode, or merge instead of replace.
- **Severity:** High

### 5.40 The visionOS plan is red: a stale pin broadcast test
- **Location:** `Tests/GameRPGTests/GameTablePinPawnTests.swift:408,418`; `Modules/GameRPG/Table3D/GameTableProjection.swift:252-258`
- **What:** The test expects 4 map-state sends and gets 6. The likely cause is the pin-height refresh added to `syncPawnsWithMapPins` on 2026-12-03 (`91c759ff0`), which broadcasts on its own; the test was last changed on 2026-11-30. Not bisected.
- **Why:** The ship steps (`.claude/skills/ship-rpg/SKILL.md:14`) do not run this plan; if that is the cause it has been red for about three weeks, and some edits now send the map state twice.
- **Action:** Confirm which actions send twice; either fold the refresh into the action's broadcast or update the expected count. Move the test so it also runs on iOS (§8.7).
- **Severity:** High

### 5.41 The PDF extraction plan is red
- **Location:** `Tests/PdfExtractionTests/AdventurePdf/Evaluation/AdventureCompletenessTests.swift:108`, `PdfPageTruthTests.swift:175-181`, `AdventureClassificationTests.swift:87`, `AdventureEvaluationTests.swift:162-165`
- **What:** Four tests fail: completeness for two books (in the recorded baseline), the Magierturm page truth (recall 96.1 % against 98 %) and titles, and no "konsortium" character in Barcamar.
- **Why:** With a permanently red plan a new reader regression is not noticed. The last three are not in the known-failure notes; the cause (reader change or Vision runtime) was not investigated.
- **Action:** Bisect the three, then fix or record them with a reason, so the plan is green again.
- **Severity:** High

---

## 6. Security

### 6.1 The spoofed game master test cannot fail
- **Location:** `Tests/GameRPGTests/NetworkStoreTests.swift:328-360`; `Modules/GameRPG/Network/GameNetworkController+SharePlayDelegate.swift:92-95`
- **What:** The test calls `setupLocal()`, so every message claiming to be the game master is dropped before the sender check it is meant to test.
- **Why:** Removing the sender-id check would go unnoticed.
- **Action:** Deliver without `setupLocal()`; add wrong-sender, player-with-master-state and pre-discovery rejections.
- **Severity:** High

### 6.2 The game master's relay gate never runs
- **Location:** `Modules/GameRPG/Controller/MasterController+NetworkStoreDelegate.swift:102-121`
- **What:** `mayRelay` has zero executions; relay tests use a spy that always allows.
- **Why:** Disabled or implausible rolls, bad transforms and duplicates would reach other players.
- **Action:** Real `MasterController` as delegate, on both transports.
- **Severity:** High

### 6.3 Foundry archive safety checks
- **Location:** `Modules/CoreRPG/Foundry/FoundryZIPArchive.swift:100-400`; `FoundryVTTDataSource.swift:115-160`; `Tests/CoreRPGTests/Foundry/FoundryZIPArchiveTests.swift:20-143`
- **What:** Traversal, encryption, entry size and CRC are tested; symlinks, absolute or drive paths, duplicates, lying sizes, ZIP64 and entry-count limits are not. No test creates a symlink.
- **Why:** The security boundary for third-party files.
- **Action:** Extend the fixture builder and add a parameterised rejection test.
- **Severity:** High

### 6.4 Share extension input handling
- **Location:** `Sources/RPGShare/ItemProviderImporter.swift`; `Sources/RPGShare/SharingView.swift:140-175`; `Tests/RolePlayGameKitTests/ShareExtensionSaveTests.swift:145-160`
- **What:** The importer's size caps, type gate and URL fetch have no test (the 2026-11-19 audit recorded it as covered; no test names it today). The save rollback test accepts any error.
- **Why:** Untrusted input in a memory-limited process.
- **Action:** Move the importer into a module and feed it in-memory providers; assert the specific error and that files are gone.
- **Severity:** High

### 6.5 Light-switch requests are only partly authorised in tests
- **Location:** `Modules/MapRPG/Controller/GameController+Pins.swift:149-157`; `Tests/GameRPGTests/MapMasterMessageFlowTests.swift:235-280`
- **What:** Out of reach, behind a closed door, non-light id and stale generation are not tested.
- **Why:** This authorises a player-sent request.
- **Action:** Add the four refusals.
- **Severity:** Medium

### 6.6 The forged table-weather check sits in a disabled test
- **Location:** `Tests/GameRPGTests/TableWeatherTests.swift:101-179`; `Modules/GameRPG/Controller/MasterController+TableWeather.swift:20`
- **What:** Sending is switched off, but players still accept `.tableWeather`.
- **Why:** The live receive path is unguarded by tests.
- **Action:** Ungated receive test, or remove the parked path.
- **Severity:** Low

---

## 7. Performance

### 7.1 MapRPGTests takes most of the unit run
- **Location:** `Tests/MapRPGTests/MapGeneratorStairRuleTests.swift:37-97`
- **What:** 969 tests, 429 s, against 0.2–160 s for every other target; 961 tests report over 60 s because they wait for a thread.
- **Why:** Slow feedback, and unrelated tests in the target sit in the queue, so timeouts and timing assertions become unreliable.
- **Measured alone, serially:** the five generator suites (90 of the 969 tests) take 609 s. Five tests in `MapGeneratorStairRuleTests.swift` account for 338 s: one sweeps 150 fortresses (158 s), and four take about 45 s each because `samples` (line 64) is a computed property, so each test generates the same 150 buildings again.
- **Action:** Generate the samples once (`static let` of the finished stacks) and share them; reduce the 150-seed sweep or move it to a nightly plan.
- **Severity:** Medium

### 7.2 Fixtures import everything, then wipe it
- **Location:** `Tests/MapRPGTests/MockRoot.swift:20-62`
- **What:** About 100 full imports, often followed by a reset that skips Weather.
- **Why:** Slow, and possible leftovers.
- **Action:** An empty-root factory.
- **Severity:** Low

### 7.3 Each evaluation configuration reruns the whole target
- **Location:** `TestPlans/MasterEvaluations.xctestplan`
- **What:** 17 configurations each run all of `GeneratorRPGTests`.
- **Why:** Long runs with unrelated noise.
- **Action:** Select by tag.
- **Severity:** Low

---

## 8. SwiftUI / UI

### 8.1 21 of 24 UI smoke and accessibility tests fail on iPhone
- **Location:** `Tests/MasterRPGUITests/MasterRPGUITestCase.swift:36-78,110-127`; `ContentModuleUITests.swift:21`; `GameSettingsAndSearchUITests.swift:27`
- **What:** All App Intent UI tests pass (50 of 50). The others fail for four reasons: **17** never find the module or Settings tab, which on iPhone is behind the Editors tab; **2** type the name into the Body Height (Character) and Tags (Adventure) field because they use `textFields.firstMatch`, so Save stays disabled; **1** does not get the Ask AI field (cause not checked); **1** expects the empty-statistics heading but sees "No Games in This Range".
- **Why:** The UI journeys and nearly all accessibility audits protect nothing. They sit only in `MasterAll`, which the ship steps (`.claude/skills/ship-rpg/SKILL.md:14`) do not run. (Open since 2026-11-19, item 8.6 there.)
- **Action:** Open `module.editor.<token>` through the Editors tab; identify the name field; seed a clean state by launch argument; add the classes to a plan that runs regularly.
- **Severity:** High

### 8.2 87 of 557 snapshot references are a single colour
- **Location:** `Snapshots/Xcode27/`; for example `Tests/GameRPGSnapshotTests/GameRPGGeneratedPreviewSnapshotTests.swift:39,108,264,366,399`
- **What:** 87 images are one colour (white, transparent, grey or black); 195 more have under 2 % content. By target: Game 22, Core 20, Table 7, Map 6, others 3–5.
- **Why:** All 557 tests pass, and these pass even if the view is broken. Byte size does not show it.
- **Action:** Give each a container, data or state so something renders, or delete it; fail the run on a single-colour reference.
- **Severity:** High

### 8.3 `precision: 0.98` lets a small view disappear
- **Location:** `Tests/CoreRPGSnapshotTests/CoreRPGGeneratedPreviewSnapshotTests.swift:1686`, `CoreRPGDynamicPreviewSnapshotTests.swift:563`, `CoreRPGAccessibilitySnapshotTests.swift:180`; `Tests/GameRPGSnapshotTests/RolePlayGameKitGeneratedPreviewSnapshotTests.swift:316`
- **What:** 2 % of pixels may differ, and many of these images have less content than that.
- **Why:** A vanished button or row still passes.
- **Action:** Use full precision with perceptual precision, or render at fitted size.
- **Severity:** High

### 8.4 Intent UI tests that only assert "did not throw"
- **Location:** `Tests/MasterRPGUITests/DiceIntentTests.swift:14-94`; `ItemIntentTests.swift:80-299`; `NavigateIntentTests.swift:35-66`
- **What:** Roll results, added dice or content and opened screens are not read.
- **Why:** A silently empty intent passes.
- **Action:** Assert the returned value or exported text.
- **Severity:** Medium

### 8.5 UI tests depend on simulator state and leave data behind
- **Location:** `Tests/MasterRPGUITests/ContentModuleUITests.swift:6-38`; `AppIntentsUITestCase.swift:153-160`
- **What:** Needs "00 Adventure" and Apple Intelligence; items are left behind; cleanup errors are swallowed.
- **Why:** Results differ between a fresh and a used simulator.
- **Action:** Seed a clean store; skip visibly without Apple Intelligence.
- **Severity:** Medium

### 8.6 Views with no snapshot, and one configuration only
- **Location:** `Scripts/verify_snapshot_view_coverage.rb` output; `Tests/SnapshotTestSupport/SnapshotTestEnvironment.swift:236-254`
- **What:** RuleRPG 0 of 38 views, widget 0 of 10, share extension 0 of 10. Apart from 10 accessibility cases everything is 390×844, English, light; two of those 10 are identical to the default size.
- **Why:** Dark mode, German truncation and iPad widths are never seen.
- **Action:** Add RuleRPG and widget suites; a few dark, German and regular-width cases.
- **Severity:** Medium

### 8.7 Platform coverage
- **Location:** `TestPlans/`; `Tests/GameRPGTests/GameTablePinPawnTests.swift:3`; `Tests/DiceRPGSnapshotTests/DiceRPGDynamicPreviewSnapshotTests.swift:215-236`
- **What:** No macOS or tvOS test run. The only tests of `pinTapped` and the pin menu are visionOS-gated although the code is shared. Two DiceSpace cases can never compile.
The `MasterVisionOS` plan selects only `.table3D`, so table presentation, seating and auto-open suites never run there.
- **Why:** iOS regressions in the main table interaction go unnoticed.
- **Action:** Ungate the model-level tests; tag the visionOS-relevant suites; delete the dead cases.
- **Severity:** Medium

---

## 9. Dead code / duplication / refactor

### 9.1 Dead test code
- **Location:** `Tests/GameRPGTests/Mocks/PlayerStoreMocks.swift:53`, `GameListenerMocks.swift:20`; `MultiConnectionTests.swift:306`; `SharePlayPackageTransportTests.swift:1949-2087,2584`; empty suites in `MasterControllerConnectionTests.swift:34-38` and `Tests/CoreRPGSnapshotTests/CoreRPGViewSnapshotTests.swift:8-11`; stale testables in `RPGShare.xcscheme:55-352`
- **What:** Declared and never used.
- **Why:** An empty suite suggests coverage that does not exist.
- **Action:** Delete.
- **Severity:** Low

### 9.2 Duplicated fixtures
- **Location:** `PersistentTestStore` and in-memory stores in most `DataControllerTests`; continuation gates in about ten GameRPG files; environment builders in seven; map editor `makeContext` in seven `MapRPGTests` files; `editDistance` and `.gmz` PDF extraction twice; snapshot assert helper per file
- **What:** Copies that drift (one copy still wires a dead spy, `PlayerControllerTests.swift:45`).
- **Why:** Every change is made many times.
- **Action:** Move to `TestSupport`.
- **Severity:** Low

### 9.3 Oversized files
- **Location:** `SharePlayPackageTransportTests.swift` (2663), `MapWallSuggesterTests.swift` (2016), `CoreRPGGeneratedPreviewSnapshotTests.swift` (1693), `PhotoRPGTests/FolderListControllerTests.swift` (1582), `MasterPlayerControllerTests.swift` (1424), `CharacterRPGTests/EditControllerTests.swift` (1321)
- **What:** Several suites per file.
- **Why:** Hard to navigate.
- **Action:** Split by type under test.
- **Severity:** Low

### 9.4 Tests that never run
- **Location:** `TestPlans/MasterEvaluations.xctestplan`; `Tests/AdventureRPGTests/*EvaluationTests.swift`; `Tests/TableRPGTests/TablePdfImportDescribeProbeTests.swift:20`
- **What:** The unit plan skips 40 tests. Four switches (`CHARACTER_RULE_ACTION_EVAL`, `CHARACTER_GENERATOR_EVAL`, `SOLO_STORY_EVAL`, `ADVENTURE_GENERATOR_EVAL`) are set by no plan.
- **Why:** "Run all evaluations" leaves them out.
- **Action:** Add the four configurations; delete or document the probes.
- **Severity:** Medium

### 9.5 Plan gaps
- **Location:** `TestPlans/MasterAll.xctestplan`, `MasterAppIntents.xctestplan`
- **What:** `MasterAll` runs `PdfExtractionTests` without the 3600 s allowance its own plan sets; the UI smoke classes are only in `MasterAll`, which shipping does not run. No target is missing from every plan.
- **Why:** Possible timeouts, and failures that shipping does not catch.
- **Action:** Add the allowance; widen the UI plan.
- **Severity:** Low

---

## 10. Cross-cutting recommendations

1. **See each new test fail once.** §5.3–§5.12 and §6.1 would all have been caught by breaking the production line and running the test.
2. **No assertion inside `if let`, `for` or after `guard … return`.** `try #require` the precondition and assert the list is not empty first.
3. **Inject process-wide state** (defaults, notification center, clock, classifier, photo store). That removes most of §3 and unlocks §5.38 and §6.4.
4. **Watch never-run functions, not percentages.** The most serious gaps sit in modules with good totals (MapRPG 89 %). Export the zero-execution list after each run.
5. **Test destructive paths first:** delete, replace, rollback, cleanup and migration (§5.13–§5.18, §5.33).
6. **Run the slow plans on a schedule** (PDF extraction, UI, Thread Sanitizer, visionOS) so their state is known.
7. **Check that a snapshot has content** when recording it.

---

## 11. What was NOT audited

- **Apple Intelligence evaluations** were not run; their code and gates were reviewed.
- **macOS, tvOS** have no test run to audit. No physical device, two-device SharePlay or Vision Pro hardware.
- **Coverage of PDF, snapshot and UI plans** was not measured; percentages are from the unit plan, so a "0 %" file may run in one of those.
- **Production code** was read only around the findings, not reviewed as a whole.
- **SwiftUI expert pass** (skill step 4) was skipped: the request is about tests.
- **Xcode Cloud** configuration is not in the repository.
- **`.claude/worktrees/`** was excluded.

---

## 12. Verification

**Measured by running:** the run table (§5.40, §5.41); all coverage figures and "never runs" statements (§5.13, §5.14, §5.21, §5.24, §5.26, §5.27, §5.33, §6.2); §8.1 (results plus failure screenshots); §7.1 (serial timing run); §8.2 (pixel count over all 557 images); §4.4 (script exit codes).

**Checked by opening the cited lines:**

- **§5.1** — `ExportController.swift:57-62`, `MapSnapshot.swift:181` and `248`, `MapModel.swift:315-318`.
- **§5.3** — search for `count >= 0` in `Tests/`: four hits.
- **§5.4** — `MultiConnectionTests.swift:873-906`: the last assertion is `playCommand != nil`.
- **§5.5** — `TablePinVisibilityTests.swift:145-155`.
- **§5.6** — `EditControllerTests.swift:507-526`.
- **§5.7** — seven cases at lines 108-114, five truth files on disk.
- **§5.15–§5.19, §5.22, §5.23, §6.3, §6.4** — searches of `Tests/` for the named symbols; §5.18 also `MapModelMigrationTests.swift:20-30`.
- **§5.39** — `run_snapshot_tests.sh`, `record_and_verify` passes `"$@"` to the recording and then promotes the staged tree.
- **§6.1** — `NetworkStoreTests.swift:332` and `GameNetworkController+SharePlayDelegate.swift:92-95`.
- **§8.3** — `CoreRPGGeneratedPreviewSnapshotTests.swift:1686`.

**Reported by the reviewers, not re-checked by me:** the line lists in §3, §4.1, §4.3, §5.2, §5.8–§5.12, §5.20, §5.29–§5.32, §5.34–§5.38, §6.5, §8.4–§8.6 and §9. They come from full reads of the test files, without a run that breaks the production code.
