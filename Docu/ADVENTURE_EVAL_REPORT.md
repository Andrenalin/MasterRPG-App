# Adventure summary eval report

Suite: `GeneratorRPGTests/AdventureSummaryEvaluationTests` (`TEST_RUNNER_ADVENTURE_SUMMARY_EVAL=1`),
which runs `AdventureSummaryAnalyzer` with the on-device model in the iPhone 18 Pro simulator
(iOS 27.2). Every number here is from **5 runs per fixture** (`TEST_RUNNER_MODULE_SUMMARY_EVAL_RUNS=5`;
the default is 3). A run passes when the title, description and tags break no rule, the tags start
with the level band, the character count and the expected type, and the expected concept groups are
found. (`Docu/EVAL_REPORT.md` is the PDF tag report, `Docu/TABLE_EVAL_REPORT.md` the table report.)

## Result

| | Original 5 fixtures | With the 3 new fixtures |
|---|---|---|
| Baseline (`develop` fe41141de) | 17/24 = **70.8%** (1 simulator inference failure) | – |
| Final, eval 1 | 24/25 = **96%** | 39/40 = 97.5% |
| Final, eval 2 | 24/25 = **96%** | 39/40 = 97.5% |

- **Goal:** at least 95% with no regressions. Both final evals reach 96% on the original fixtures
  (48/50 together) and 97.5% with the new ones (78/80).
- **Per fixture (both final evals):** lighthouse 10/10, heist 10/10, Rabenstein 10/10 (baseline
  2/5), mine 9/10 (baseline 1/5), caravan 9/10.
- **No regressions:** the fixtures that passed in the 5-run baseline (lighthouse, heist, caravan)
  passed 29 of 30 final runs; the one miss is a caravan run with exactly the tags of a failure the
  3-run baseline also showed (see "Remaining failures").
- **Format rules:** title, description and tag rules are at 100% in both final evals.

**Noise.** The same unchanged prompt scored 12/15 (3 runs) and 17/24 (5 runs) on the same day, and
hypothesis runs on fixtures whose prompt was byte-identical to the baseline flipped single runs
(lighthouse typed as Rescue, Rabenstein as Dungeon). A difference of 1–2 runs in one eval is not a
measured effect; the kept changes were each measured in at least two evals.

## Baseline failures and their causes

| Cause | Fixture | Failing runs | Example |
|---|---|---|---|
| Information hidden from the model: it is never told the text is German, so it copies German compounds into English output and takes them for names | Eingestürzte Mine (German entries → English) | 4/5 | Title "Bergleute Eisenbart" (forbidden term); tags "Rescue, Silbermine, Felsenwurm" miss the underground and monster groups |
| Noise in the input: the party sentence ("Für 3 bis 5 Helden der Stufen 5 bis 8.") | Fluch von Rabenstein (German) | 3/5 | Type "Dungeon" instead of investigation with tags "Dungeon, Moor, Gräfin"; once a 4-sentence summary over 400 characters |

- **Ambiguous rules / tag order:** with level, count and type in front only 2 content tags survive.
  The 3-run baseline had one caravan run with "river crossing, snow mountains", but the 5-run
  baseline had none; hypothesis B showed the order is not what fails (see below).
- **Formatting / parsing:** no baseline failure came from parsing. The level and count tags were
  right in every run.
- **Missing context:** the portrait and group values of the character analyzer do not exist for
  adventures; the missing context here was the input language.

## Hypotheses (one agent each, own worktree)

Each agent could change only the prompt, the rules or the input formatting of the adventure
analyzer and ran the full suite (5 runs, 25 samples) up to three times.

| Hypothesis | Best result | Effect | Kept |
|---|---|---|---|
| A. Language context: detect the input language (`NLLanguageRecognizer`), tell the model when it differs from the output language | 21/25, 20/25, 18/24 | Mine 1/5 → 13/15; prompt byte-identical for same-language text | Yes |
| B. Tag slot priority: main subject and threat first | 17/25 (v3) | None. v1 (extra `subject`/`opponent` fields) ran away to the 8192-token limit; v2 (order in instructions and prompt) flipped the type of lighthouse and Rabenstein to Rescue in 10/10 runs | No |
| C. Input formatting: drop party sentences, number the scenes | 21/25, 20/25, 20/25 | Rabenstein 2/5 → 15/15. An ablation without numbering (20/25, Rabenstein 5/5) showed the dropped party sentences carry the whole gain | Yes, without numbering |
| D. Second generation: content tags written from the first pass's summary | 20/25 (v3) | Mine 1/5 → 3/5, Rabenstein 2/5 → 3/5. It cannot translate what the summary already kept ("Silbermine", "Felsenwurm"); writing the title too (v2) produced sentence titles | No (see below) |

B and D overlap (both reorder the content tags); D's gains were within noise and are covered by A+C.

## Combination and its measured steps

| Step | Original 5 | All 8 |
|---|---|---|
| C (party sentences dropped, original line format) + A (language hint) | 23/25 | – |
| + tag translation pass, tags alone | 23/25 | 35/40 |
| + tag translation pass with the summary as context (final) | 24/25, 24/25 | 39/40, 39/40 |

1. **Party sentences dropped** (`AdventurePromptText`): sentences of at most 12 words in which
   `AdventurePartyFacts` finds a level or a character count are left out of the text the model sees,
   and a scene that held nothing else goes with them. Party facts are still read from the whole
   original text, so the level and count tags are unchanged. The scene lines keep the formatter's
   `- name: content` format; numbering them measured no effect.
2. **Language hint** (`AdventureInputLanguage.differingLanguage`, `instruction`, `promptNote`): when
   the recognizer is at least 60% sure the text is in another language than the output, the
   instructions and the prompt say so and require compound nouns to be translated. Markdown link
   targets are ignored, they made an English text look partly French.
3. **Tag translation pass** (`AdventureInputLanguage.translatedTags`): only for text in another
   language, a second small greedy generation translates the content tags. Even with the hint the
   main generation kept "Silbermine" and "Felsenwurm" as tags. Translated alone, single words took
   the wrong sense ("Traps" → "Fangen", "Mummy" → "Mama" in the English → German fixture, 2/5 runs
   failed); with the summary in the prompt as context both fixtures pass. The untranslated tags are
   kept when the pass fails or returns another number of tags. Same-language text never runs it.

## New fixtures

Added to `ModuleSummaryFixture.adventures` for the patterns found:

| Fixture | Pattern | Final evals |
|---|---|---|
| Bestie von Wolfsgrund (German entries → English) | German compounds ("Silberkugeln", "Fallgrube"); party sentence at the end of the opening scene instead of a notes scene | 10/10 |
| Tomb of Azrahel (English entries → German) | The language hint and the tag translation in the other direction | 10/10 |
| Silent abbey (English) | An investigation whose last scenes are catacombs (the Rabenstein "Dungeon" pattern); party sentence inside the finale scene | 10/10 |

## Remaining failures

| Fixture | Failing runs | Tags | Best explanation |
|---|---|---|---|
| Eingestürzte Mine | 1/10 | "Rescue, cave, miner" | The translation now works, but the model picked generic words; neither the rock worm nor the dwarves made the 2 content slots. |
| Salt road caravan | 1/10 | "Travel, River crossing, Snow mountains" | Same-language text: only its notes scene ("A 1st-level adventure for a party of four.") left the prompt, no language hint or translation runs. The model tags the journey's scenery instead of the caravan and the bandits; the 3-run baseline showed the identical tags. |

## Unit tests and builds

- `GeneratorRPGTests`: 315 tests pass, including new `AdventurePromptTextTests` and the language and
  translation helpers in `AdventureSummaryRulesTests`.
- Full iOS unit plan `MasterRPG` (15 targets, 3757 tests): all pass.
- macOS: the unit test targets cannot run on macOS in this project. Every test target depends on the
  iOS `MasterRPG` app, whose `DiceRollerWidgetExtension` does not build for macOS ("Unable to resolve
  module dependency: 'CoreRPG'"); this is unrelated to this change. The macOS app (`MasterMac`), tvOS
  and visionOS builds succeed.

## Suggestions not tried

- **Caravan scenery tags:** a code-side preference for content tags that name a creature, person or
  group over landscape words, or the second tag generation of hypothesis D restricted to the main
  threat, could fix the remaining caravan miss. B showed that wording changes in the main prompt
  shift the type, so this belongs in a separate small generation or in code.
- **Party sentence parser:** `AdventurePartyFacts` does not read "characters of 5th level" (only
  "5th-level"), found while writing the Azrahel fixture. A real adventure with that wording loses its
  level tag and keeps the sentence in the model's text.
- **Same-language compounds:** a German adventure with German output can still keep a place name as
  a tag where a kind of place is meant; the translation pass does not run there.
- **Temperature:** the table analyzer runs at 0.3. The adventure main generation still samples at
  the default temperature; the type flips (Rescue, Dungeon) on unchanged prompts suggest it might
  help, untested here.
- **Private Cloud Compute:** not available to the test host, untested.
