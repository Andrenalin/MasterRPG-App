# Table tag extraction eval report

Suite: `GeneratorRPGTests/TableSummaryEvaluationTests` (`TEST_RUNNER_TABLE_SUMMARY_EVAL=1`), which
runs `TableSummaryAnalyzer` with the on-device model in the iPhone 18 Pro simulator (iOS 27.2).
Every number here is from **5 runs per fixture** (`TEST_RUNNER_TABLE_SUMMARY_EVAL_RUNS=5`; the
default is 3). A run passes when the title, description and tags break no rule and the expected
concept groups are found. (`Docu/EVAL_REPORT.md` is the PDF tag report.)

## Result

| | Original 7 fixtures | With the 4 new fixtures |
|---|---|---|
| Baseline (`develop` 96bdb585d) | 26/34 = **76.5%** (1 simulator inference failure) | – |
| Final, eval 1 | 33/35 = **94.3%** | 53/55 = 96.4% |
| Final, eval 2 | 33/35 = **94.3%** | 53/55 = 96.4% |

- **Goal:** the first goal was 95% (34/35). The final version got 33/35 twice, one run short.
  The goal was then lowered to 90%+, which both final evals reach.
- **Format rules:** title, description and tag format rules are at 100% in both final evals.
- **Tag failures:** in both final evals no run failed on its tags. Every remaining failure is a
  description that misses the expected words. See "Remaining failures" below.

**Noise.** At the default temperature the unchanged baseline prompt scored 69–77% across evals
(baseline 76.5%; hypothesis D's runs with the baseline prompt unchanged: 71.4% and 68.6%). The same
code once moved from 91.4% to 77.1% between two evals. A difference of 2–3 runs is not a measured
effect. That is why every kept change was measured in at least two evals.

## Baseline failures and their causes

All 8 failing baseline runs were tag concept misses. No rule was broken.

| Cause | Fixture | Failing runs | Example tags |
|---|---|---|---|
| Information hidden from the model: the entries never name the environment or the purpose | Mountain weather (German entries, English output) | 5/5 | Encounter, Weather, Snow, Wind, Visibility |
| Information hidden from the model: genre only implied | Dockside gossip (sci-fi rumors) | 2/5 | Rumors, Unauthorized, Dockside, Refinery, AI |
| Ambiguous rule / copied example: vague kind word, no genre | Wildmagie-Patzer | 1/5 | Ereignis, Magie, Dunkelheit, Schmetterlinge, Drache |

- **Copied example:** 3 of the 5 weather runs tagged "Encounter", copied from the prompt's
  example list "(rumors, encounters, loot …)".
- **Formatting:** no failure came from formatting.
- **Missing context:** tables have no portrait or group values. The only context besides the
  entries is the optional table name.

## Hypotheses (one agent each, own worktree, baseline prompt otherwise)

| | Hypothesis | Change | Result | Kept? |
|---|---|---|---|---|
| A | Hidden information → structured fields | `@Generable` fields before or after the free tags (kind, genre, place, situation); final: a `TableGenre` enum after the tags | 20–60% across 8 variants; final 74.3% twice | **Only the closed genre list**: it fixed Dockside (0/10, "Cyberpunk"). Place/situation fields were vague ("Open terrain", "forest" for every table) and also degraded titles and descriptions. "Genre of the game world" made the model decline Dockside 10/10 |
| B | Prompt-only tag guidance | Rewrote what the tags cover (purpose, genre, inferred place) in the instructions, prompt and `@Guide`, kept identical in all three | 17.6–71.4% across 9 wordings; final 64.9% over 3 evals | **No.** The place slot fixed Mountain (2/15 failed) but gave place-less tables fake places ("Dunkelheit", "Mindscapes"). Without the "rumors, encounters, loot" examples, Tavern/Forest/Treasure lost their kind tag |
| C | Input formatting hides the gestalt | Entry-name overview line, count/die line, roll prefixes stripped, "Table name:" label | 62.9–77.1%; final 74.3% over 3 evals | **No.** The model copies the overview line into the description. Without roll prefixes it no longer sees a random table (Treasure: "valuable objects"). Mountain still 3/15 passing |
| D | Ambiguous, duplicated rules and copyable examples | Removed examples, stated each rule once; code-side drop of "Table/Tabelle/Entries" tags | 10–63% for every rewording; final (baseline prompt + code drop) 71.4% / 68.6% | **No.** The examples carry weight; rules only in `@Guide` gave generic titles and Dockside refusals. The code drop is harmless but had no effect (the model never wrote those tags) |

Conclusion of the four: **every change to the main prompt or its input cost more passing
fixtures than it fixed.** The baseline prompt is a fragile local optimum, so the combined
version leaves it as it is.

## Combined version: each step and its measured effect

All rows keep the baseline prompt for title, description and tags. "All 11" includes the new
fixtures. Failed runs are given per fixture.

| Step | Original 7 | All 11 | Effect |
|---|---|---|---|
| **v1** second generation `TableUseContext` (purpose, place, free-text genre) in a fresh session; its answers become tags after the model's first two | 29/35 = 82.9% | 49/55 = 89.1% | Mountain 5→2 failed ("Travel challenges", "Snowy wilderness"), Wildmagie 1→0. Dockside 3 failed: its context was refused 5/5 |
| v2 = v1 with the context logged (diagnosis) | 29/35 = 82.9% | 49/55 = 89.1% | Mountain 0 failed. Log: "The model refused to answer" in all 5 Dockside runs |
| **v3** closed `TableGenre` list (from A), no "world" wording, model tags over 3 words dropped | 30/35 = 85.7% | 48/55 = 87.3% | The long-tag drop removes a baseline failure pattern ("Gerüchte über Kapelle Steinbruch Archiv Markt Landstraße"). Dockside still refused 5/5 |
| v4 context as a follow-up in the main session | 32/35, then 27/35 | 52/55, then 47/55 | Still refused 5/5. The second eval lost 4 runs to description noise (Forest "woodland", Treasure "valuable objects") |
| Temperature 0.3 **alone** (baseline otherwise, separate worktree) | 26/35 = 74.3% | – | No gain: Mountain 5/5 still failed. Temperature does not supply the missing context |
| **v5** v4 + temperature 0.3 for both generations | 33/35, 33/35, 30/35 | 53/55, 53/55, 50/55 | Description noise mostly gone. Dockside still refused (1–3 failed per eval) |
| v6 context in a fresh session with only the untrusted-text instruction | 33/35, 31/35 | 53/55, 51/55 | Still 5 refusals per eval |
| **v7 (final)** same, but "Answer in X and translate words from the entries" first instead of last | **33/35, 33/35** | **53/55, 53/55** | **0 context failures.** Dockside 0/10 failed |

**Refusal probe** (temporary test, Dockside only, 3 runs per variant):
- Fresh session, fenced entries plus the question: answered 3/3 ("Spaceport", science fiction).
- The same prompt ending in "Translate words from the entries into English.": "May contain unsafe content" 9/9.
- The same sentence placed first: answered 3/3.
- Asking only "what is it rolled for and where is it used": "May contain sensitive content" 3/3.

The guardrail reacts to exact wording, not to meaning. That explains why v1–v6 kept failing on
the same table.

## The final change

- **`TableUseContext`** (`Modules/GeneratorRPG/BasicAI/Model/TableUseContext.swift`, new):
  - A second, small generation after the main one: `purpose` and `place` (free text, one or two
    words) and `genre` (`TableGenre`, 10 cases, a fixed name per output language in the
    `MapPlaceKind.languages` order).
  - `tagCandidates(outputLanguage:)` drops empty answers, answers over 3 words and answers over
    30 characters.
- **`TableSummaryAnalyzer`**:
  - `useContext(entriesText:outputLanguage:)` runs that generation in a fresh session with only
    the untrusted-text instruction, using the wording measured above. A failure or refusal logs
    a notice and keeps the main tags; only a cancellation is thrown.
  - `storedTags(_:context:title:outputLanguage:)` builds the stored tags in this order: the
    model's first 2 tags (kind and subject), then purpose, place and genre, then the model's
    other tags. It runs `GeneratedTagRules.cleaned(_:title:)` (title repeats, generic and banned
    words, duplicates) and caps at 5.
  - Model tags with more than 3 words are dropped.
  - `generationOptions = GenerationOptions(temperature: 0.3)` for both generations. Low, not
    greedy, so analyzing again can still give another wording.
- **Unchanged:**
  - the main prompt, instructions and `@Guide` texts;
  - `GeneratedTagRules`, the evaluator and the thresholds;
  - the Map, Adventure and Character analyzers and `formatEntries`.
- **Cost:** about 1 s more per table analysis (baseline 2.6 s per run; final 3.5 s per run on
  the 11 fixtures). The streamed title, description and tags appear as before; the context tags
  arrive with the final result.
- **Tests:** `TableUseContextTests` (candidates, genre names in every language, merge order,
  cleaning, long-tag drop, no-context path).

## New fixtures (`TableSummaryFixture.failurePatterns`)

`TableSummaryFixture.all` is now `original + failurePatterns`, so the original 7 stay comparable.

| Fixture | Pattern it covers | Final evals |
|---|---|---|
| Desert travel hazards | The environment is never named (like the mountain weather) | 5/5, 5/5 |
| Scrap heap finds (named) | The genre is only implied, and the table name doesn't say what kind of table it is (like Dockside) | 5/5, 5/5 |
| NPC quirks | A kind of table outside "rumors, encounters, loot" (the "Encounter" copy on the weather table) | 5/5, 5/5 |
| Kritische Treffer (German) | German table outside the usual kinds (the vague "Ereignis" kind) | 5/5, 5/5 |

These fixtures were added during the combined work, so they have no baseline numbers. In v3 the
desert table failed 2/5 ("random threats" instead of a travel or hazard word).

## Remaining failures (final evals: 4 runs)

All four are descriptions from the main generation, which is unchanged except for its temperature:
- **Treasure hoard, 2/5 in eval 1:** the title is "Loot Items" or "Treasure Items", but the
  description calls the entries "valuable objects" and uses none of
  treasure/loot/hoard/reward/item/gem/coin/magic.
- **Forest encounters, 2/5 in eval 2:**
  - one description says "woodland area" and none of encounter/forest/woods/creature;
  - one also says "natural settings", which contains the banned word "Setting".

The same misses happen with the baseline prompt unchanged, at the default temperature: Forest
1–3 and Treasure 0–1 failed runs per eval in hypothesis D's runs. Temperature 0.3 makes them
rarer but not impossible.

## Suggestions not tried

1. **Description check in code.** `GeneratedTagRules.containsBannedWord` already exists. When the
   description contains a banned word ("settings"), regenerate only the description, or remove
   the phrase. That would fix the "natural settings" failure for good.
2. **Description from the kind tag.** When the description doesn't mention the table's first tag
   or title noun ("Loot", "Encounters"), retry once with the description alone. That is one more
   generation for a minority of runs.
3. **Retry the context once on a guardrail error,** with a second wording (e.g. without the place
   question). A per-table fallback would make the context pass robust against wording the
   guardrail rejects. It is no longer needed for the fixtures.
4. **Context pass for the Map, Adventure and Character analyzers.** Their tags have the same
   blind spot (genre, environment). They have their own evals, so it can be measured there.
5. **Run more than 5 times per fixture** (10) when comparing close variants. At 5 runs, one
   fixture moving by 2 runs is still noise.
6. **Agent D's code-side drop of "Table/Tabelle/Entries" tags** (branch
   `worktree-agent-acc4b87d69f369d80`). It is correct and tested, but had no measured effect,
   so it was left out.

## How to run

```bash
TEST_RUNNER_TABLE_SUMMARY_EVAL=1 TEST_RUNNER_TABLE_SUMMARY_EVAL_RUNS=5 xcodebuild test \
  -workspace MasterRPG.xcworkspace -scheme MasterRPG -testPlan MasterRPG \
  -destination 'platform=iOS Simulator,id=<iPhone 18 Pro on iOS 27.2>' \
  -only-testing:GeneratorRPGTests/TableSummaryEvaluationTests
```

- About 3.5 minutes for 11 fixtures × 5 runs.
- Only one eval may use the on-device model at a time.
- The `FAILED sample N` lines map to fixtures in `TableSummaryFixture.all` order:
  `(N - 1) % 11`.
- The context answers are logged at debug level in the `GeneratorRPG` category; refusals are
  logged at notice level ("Table use context failed …").
