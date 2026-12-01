# Character summary eval report

Suite: `GeneratorRPGTests/CharacterSummaryEvaluationTests` (`TEST_RUNNER_CHARACTER_SUMMARY_EVAL=1`),
which runs `CharacterSummaryAnalyzer` with the on-device model in the iPhone 18 Pro simulator
(iOS 27.2). Every number here is from **5 runs per fixture** (the default). A run passes when the
name, description and tag parts (race, occupation, up to two traits, player) break no rule and the
expected concepts are found. (`Docu/EVAL_REPORT.md` is the PDF tag report; this report has its own
name like `TABLE_EVAL_REPORT.md` and `ADVENTURE_EVAL_REPORT.md`.)

## Result

| | Original 12 fixtures | With the 3 new fixtures |
|---|---|---|
| Baseline eval 1 (`develop` b8dbe5cb6) | 51/60 = **85%** | – |
| Baseline eval 2 (same code) | 48/60 = **80%** | – |
| Final, eval 1 (A + race grounding + occupation rule) | 59/60 = **98.3%** | 73/75 = 97.3% |
| Final, eval 2 (+ German race word) | 59/60 = **98.3%** | 74/75 = **98.7%** |

- **Goal reached:** at least 95% in both final evals; the one miss on the original fixtures in each
  final eval is a simulator inference failure (dwarf run 1, `SensitiveContentAnalysisML error 15`
  "Simulator is not supported"), which every eval of this session had, baseline included. Final eval
  2 had no rule or concept failure at all.
- **No regressions:** every fixture that passed 5/5 in a baseline eval passed 5/5 in both final
  evals (innkeeper, goblin, freighter, Ärztin, Fjordzwerg, cave bear, Adalbert).
- **Per fixture (baseline 1 / baseline 2 → final 1 / final 2):** Ash Wyrm 3/1 → 5/5, Aquater 2/2 → 5/5,
  Brakka 3/1 → 4/4 (every eval lost Brakka's run 1 to the inference failure), elven ranger 4/5 → 5/5, Anaja 4/4 → 5/5.

**Noise.** The unchanged baseline scored 51 and 48 on the same day. A difference of 1–3 samples in
one eval is no measured effect; the final version was measured twice.

## Baseline failures and their causes

All failures of both baseline evals (20 samples), grouped by cause:

| Cause | Fixture | Failing runs (eval 1 + 2) | Expected vs. actual |
|---|---|---|---|
| Formatting / parsing: the model copies pieces of a long value as traits | Ash Wyrm | 2 + 4 | Traits "60 ft cone", "recharges on 5 or" (cut out of the Breath Weapon text, >3 words) instead of fire / breath / ash |
| Formatting / parsing: `cleanedTrait` cut an entry name at "+" and left half a parenthesis; an ordinary weapon taken as a trait | Aquater Kämpfer | 3 + 3 | "Speer" / "Speer (WB" (from "Speer (WB+1)"), "Schießfähigkeit" instead of the sheet's "Schiessen"; expected Schiessen, Schuppen |
| Ambiguous rule ("an ordinary weapon only when nothing else stands out"): a named weapon of 5 words | Brakka Ironvein | 1 + 3 | Trait "Warhammer of the Deep Halls" (>3 words) |
| Information leaking from the prompt: the instructions' example world race | Anaja | 1 + 1 | Race "Fjordzwerg" (from "(Fjordzwerg, Kaiter)" in the instructions) instead of Mensch; `verifiedRace` only replaced common races |
| Cross-language: German values in English output | Elven ranger | 1 + 0 | Traits "18 Geschicklichkeit", "Langbogen" (untranslated, a leading number, a weapon) |

- **Missing context (portrait, group values):** no baseline failure came from a missing portrait or
  unexpanded groups; the portrait lines are first and groups are expanded since earlier work.
- What the model cannot see: computed values. Formula values reach it as formulas ("KÖR+HÄ+10"),
  so "the clearly highest value" only works for plain numbers. No baseline failure depended on it.

## Hypotheses (one agent each, own worktree)

Each agent could change only the prompt, the rules or the input formatting for its hypothesis and
ran the full suite (5 runs, 60 samples) up to three times. All evals of all agents ran serially
through one script with a shared lock, so they never fought over the model.

| Hypothesis | Evals | Effect | Kept |
|---|---|---|---|
| A. Traits checked against the sheet in code (cleanup and rules, prompt unchanged) | 56/60, **57/60** | Ash Wyrm, Aquater, Brakka and the elven ranger fixed; nothing newly broken | **Yes, whole** |
| B. No copyable examples in the prompt, an unambiguous weapon rule, race grounded in code | 45, 50, 48 /60 | Race grounding fixed Anaja every time; the prompt rewording broke Ash Wyrm (single words "burning, sluggish"), the elven ranger (untranslated traits), cave bear (occupation "Bear"/"Beast") and the dwarf (banned "setting") | **Only the race grounding (code)** |
| C. Input formatting: group headings, the sheet's language named, format described in the instructions | 47, 54, 52 /60 | Group headings helped Aquater; goblin descriptions lost "goblin"; v1's language note made the ranger 0/5 | No (within noise) |
| D. Traits from a second small generation (temperature 0.3) with the first pass as context | 51, 53, 55 /60 | Fixed Ash Wyrm, Aquater, Brakka like A, but the elven ranger got worse (the second pass would not translate) and it costs one more generation | No (A does the same in code) |

## The combined version and its measured steps

| Step | Original 12 | All 15 |
|---|---|---|
| A + B's race grounding + occupation rule | 59/60 | 73/75 |
| + German race word (final) | 59/60 | 74/75 |

The changes, all in `GeneratorRPG` (prompt, instructions, `@Generable` guides and input formatting
are unchanged from `develop`):

1. **Trait cleanup** (`CharacterSummaryGeneration.cleanedTrait`, from A): a parenthesis at the end
   goes, closed or cut off ("Speer (WB" → "Speer"); leading numbers go ("18 Geschicklichkeit" →
   "Geschicklichkeit") unless a unit follows ("60 ft cone").
2. **Traits checked against the sheet** (`CharacterSummaryGeneration.traits(_:in:sheetInOtherLanguage:)`,
   from A), using the "- name: value" lines of the sheet text:
   - a trait with a number or more than three words that is a piece of one value becomes that
     entry's name ("60 ft cone" → "Breath Weapon"), or goes when the name is no trait;
   - a new word built on a one-word entry name becomes that name ("Schießfähigkeit" → "Schiessen");
   - an ordinary weapon (in the value of a Weapon/Waffe entry, or an entry with a weapon bonus "WB")
     goes when another trait remains, unless the portrait shows it;
   - when the sheet is clearly in another language (`AdventureInputLanguage.differingLanguage` at
     0.9 confidence; it gained a `confidence` parameter, default unchanged for adventures), a trait
     made only of sheet words is untranslated and goes.
   Measured alone: 51 → 56/60, then 57/60 with the untranslated rule.
3. **Race grounded in the sheet** (`verifiedRace`, `CharacterTermGlossary.isRaceInText`, from B): a
   race that is not Human and is written neither on the sheet nor in the portrait (also with a short
   ending, "goblinoid", or as the glossary term of a German race word) becomes Human. Skipped when the
   sheet is in another language, where the race can be a translation. Fixed Anaja in every run of B
   and of both final evals.
4. **Occupation that only repeats the race** (`isRaceRepeated`, new in the combination): "Huge dragon"
   or "Dragon" for a dragon counts as no occupation, and the class in the name or portrait tags is
   used instead. A, B and D each saw this guess once ("Huge dragon", "Dragon", "Bear").
5. **German race word** (`CharacterTermGlossary.germanRace`, new in the combination): in German
   output, a common race the sheet names in German keeps the sheet's word ("Gnom", not "Gnome").
   Found by the new Gnom Jägerin fixture (1/5 in final eval 1, 0/5 after).

## New fixtures

`CharacterSummaryFixture.patterns` (in `CharacterSummaryRealFixtures.swift`) repeats each real failure
pattern with other words, so a rule that only learned the first examples' words is caught:

| Fixture | Pattern | Final evals |
|---|---|---|
| Veilspinner (English monster) | long ability texts with distances, dice, DC and a recharge; no role, so no occupation | 5/5, 5/5 |
| Gnom Jägerin (German stat block) | gear as items with a weapon/armor bonus in parentheses ("Kurzbogen (WB+2)"), race and class only in the name | 4/5, 5/5 |
| Sister Odile (English) | no race on the sheet, the class only in the portrait tags, a weapon with a long name | 5/5, 5/5 |

## Unit tests and builds

- New and changed unit tests in `CharacterSummaryRulesTests`: trait cleanup and the sheet rules
  (from A), race grounding and `isRaceInText` (from B), occupation repeating the race, German race
  word. The world-race cases of "A race on the sheet … stays" now put the race on the sheet, since a
  race the sheet never names becomes Human.
- Full iOS unit plan `MasterRPG` (15 targets, 4380 tests): all pass. The first run found three
  expectations that assumed the English race word in German output ("Elf" for "Elfe"); the German
  race word rule (step 5) changes that on purpose, so those cases moved to the German race word test
  with English-output counterparts, and `GeneratorRPGTests` (330 tests) passed on the rerun.
- macOS: the unit test targets cannot run on macOS in this project (every test target depends on
  the iOS `MasterRPG` app; `MasterMac`, `GeneratorRPG` and `CharacterRPG` schemes have no test
  action, and there is no "Designed for iPad" destination). The `MasterMac` build of the changed
  code succeeds.

## Remaining failures

- **Simulator inference failures:** dwarf run 1 failed in every eval of this session with
  `SensitiveContentAnalysisML error 15` ("Simulator is not supported"). It is the first model call
  of each run, so it is the simulator's safety check warming up, not the fixture.
- **Not seen in the final evals but seen in agent runs:** a valid trait the fixture does not list
  (Ärztin "Hoher Konstitutionswert", A v2) and the race taken from a portrait tag or item
  ("Seeteufel", "Schuppen" for Aquater, C v3). The race grounding keeps a race written in the
  portrait tags, so "Seeteufel" would pass it; the eval would catch it.

## Suggestions not tried

- **Weapons shown only by dice** ("Scimitar: +4 to hit, 1d6+2") are not detected as weapons by the
  trait rules; detecting "to hit" or dice would also drop natural attacks ("Bite"), so it needs a
  list of natural attack words or a check that the entry is in a weapons group.
- **Race word from the character's name before a portrait tag:** for "Aquater Kämpfer" the name says
  the race; a code rule could prefer a name word over a portrait tag when the model takes the tag.
- **Group headings from C** helped Aquater without the trait rules; with A's rules Aquater is 5/5
  already, so they were left out to keep the input unchanged. Worth measuring again on new long
  grouped sheets.
- **Remove "(Fjordzwerg, Kaiter)" from the instructions:** the race grounding now catches the copy,
  but B showed that rewording the instructions shifts other fixtures, so it was not changed alone.
  It could be measured as a single-sentence change.
- **Computed values:** formula values reach the model unevaluated ("KÖR+HÄ+10"); evaluating them in
  `CharacterSheetText` would let "the clearly highest value" work on real grouped sheets.
- **Second trait generation (D)** if real sheets show traits A's rules cannot clean: its translation
  problem would need the untranslated-word rule on the second pass's output too.

## How to run

```bash
TEST_RUNNER_CHARACTER_SUMMARY_EVAL=1 xcodebuild test -workspace MasterRPG.xcworkspace \
  -scheme MasterRPG -testPlan MasterRPG \
  -destination 'platform=iOS Simulator,id=<iPhone 18 Pro id>' \
  -only-testing:GeneratorRPGTests/CharacterSummaryEvaluationTests
```

Add `TEST_RUNNER_CHARACTER_SUMMARY_EVAL_SHOW_ALL=1` to print passing samples too. One eval (15
fixtures × 5 runs) takes about 250 s after the build.
