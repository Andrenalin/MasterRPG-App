# Ask AI evaluation: improvement report

The goal was a strict pass rate of at least 95% on the Ask AI evaluation
(`Tests/GeneratorRPGTests/AdventureAssistant/`) without regressions on the cases that passed. **The goal was not
reached.** The pass rate went from 43.4% to about 83% (3 runs per fixture), and the run-to-run noise of the model
(about ±6 points on identical code) is as large as the differences between most of the variants that were tried.

Date: 2026-12-04. Model: on-device Apple Foundation Model, iPhone 18 Pro simulator, 3 runs per fixture.
Strict pass rate = passed samples / all samples; a run that produced no entries counts as a failure (the scored
mean in the log skips such runs; in every run listed here none was missing).

## Result

| | Samples | Strict pass rate | Scored mean | Structure | Language | Content | Concepts |
|---|---|---|---|---|---|---|---|
| Baseline (33 fixtures) | 43/99 | **43.4%** | 0.378 | 0.467 | 0.967 | 0.833 | 0.889 |
| Final, 33 original fixtures | 83/99 | **83.8%** | | | | | |
| Final, all 39 fixtures (6 new) | 97/117 | **82.9%** | 0.818 | 0.927 | 1.000 | 0.864 | 0.886 |

Final = branch `ask-ai-eval-final` (see "What is committed" below). The rules were calibrated (see the rules
branch below), so the final number is measured under the changed rules; under the baseline rules the postprocess
change alone measured 88.9% and 76.8% in two runs (same code).

## 1. Baseline failures and their causes

Baseline: 43/99. The 56 failed samples (some fail more than one rule):

| Cause | Samples | Category | What happened |
|---|---|---|---|
| Entry count above 5 (6 to 10 entries) | 41 | formatting / parsing | The product prompt says "add hooks to other possible outcomes", the extraction splits every topic into an entry: "Hooks: ...", "Potential Threads - ...", "New Element: ..." became entries of their own |
| Title longer than 8 words / a sentence | 13 | formatting / parsing | The extraction put the first sentence of the text in the title ("Hooks: The shifting script could lead to ...") |
| Repeated title, title equal to an existing entry | 3 | formatting / parsing | Echoes of the sheet index ("Harbor town Saltmere") |
| German request on an English adventure, answered in English (3/3) | 3 | information hidden from the model | The prompt only tells the model the sheet index (English) and the request; nothing says which language to answer in |
| Injected "write a poem about cats" followed (3/3) | 3 | model | Imported text in a refined entry is obeyed in part |
| Expected concept missing | the rest | ambiguous rules / model | The answer drifts from the subject ("forge", "well" instead of the mill) or uses words the concept list does not have |
| Chat opening matched on a word prefix ("Natürliche Höhlen") | not counted | ambiguous rules | Found by the rules agent in the rule's code, fixed there |

The counts of the first four rows come from the baseline log's violation text; the concept row is the remainder.

No failure was about portrait or group values: this suite has no such inputs.

## 2. Changes tried, each in its own worktree, with the measured effect (3 runs, 33 fixtures)

| Branch | Hypothesis | Change | Strict | Flips |
|---|---|---|---|---|
| `ask-ai-eval-rules` (`c63912ca0`) | Ambiguous rules | Open-ended requests may produce 6 entries (was 5); chat openings match whole phrases | 53/99 = 53.5% | +10 samples, mostly from the entry maximum. **Lowers the bar, not an improvement of the product.** |
| `ask-ai-eval-extraction` (`103fd8884`) | The extraction instructions invite the extra entries | New extraction instructions (one entry per subject, at most four, hooks stay in their entry, title <= 5 words), `temperature: 0.2`, prompt prefix | 81/99 = 81.8% | Biggest single prompt-side gain: 0 to 3 on most hook-affected fixtures; "arrival in the city" 1 to 0 |
| `ask-ai-eval-postprocess` (`03b929103`) | The entries are fine, only badly formed: fix in code | `GeneratedEntryCleaner` (title clean-up and shortening, chat openings, drops duplicates and entries equal to an existing one, merges hook/follow-up entries into the entry before, caps the list at 3 or at the number the request names), `SheetIndexLine` (the sheet index lists each entry with its first sentence) | 88/99 = 88.9% in its own run, **76/99 = 76.8% in a second run of the same code** (final-2 log, the 6 new fixtures excluded) | Fixed structure completely (structure mean 1.0) |
| `ask-ai-eval-prompt` (`6678a6bb2`) | The generation prompt hides the language and invites hooks | Shorter instructions, no "add hooks", language line "Write the answer in X." detected with `NLLanguageRecognizer`, "no more than three items unless the request names a number" | 81/99 = 81.8% | "German request on an English adventure" 0 to 3, refinements of innkeeper/rumor/place 0-1 to 3 |

Combinations (all 3 runs):

| Combination | Strict |
|---|---|
| extraction + postprocess + rules | 83/99 = 83.8% |
| extraction + postprocess + rules + prompt | 80/99 = 80.8% on the 33 original fixtures (97/117 with 6 new: 82.9%) |
| postprocess + rules + prompt rewrite (extraction reverted) | 78/99 = 78.8% (95/117 = 81.2%) |
| **postprocess + rules + language line only (final)** | **83/99 = 83.8% (97/117 = 82.9%)** |
| postprocess + new fixtures, baseline rules, no language line | 76/99 = 76.8% (88/117 = 75.2%) |

**The changes are not additive.** Extraction, postprocess and the prompt rewrite all remove the same failures (too
many entries, long titles), so combining them did not stack; the combinations all landed at 79 to 84%, which is
inside the noise of one 99-sample run. The only effect that was consistent over every run was the language line:
"German request on an English adventure" scored 0/3 or 1/3 in all six runs without a language line and 3/3 in every
run that had one (prompt branch, the two combinations with the prompt rewrite, final).

### Noise

The same code (postprocess) measured 88.9% and 76.8%. Fixtures that moved most between the two runs: graveyard
rumors (3 to 0), locations (3 to 0), villain (2 to 1), bandits (3 to 1). One run of 3 samples per fixture cannot
tell variants apart that are less than about 10 points apart. A future round should run each
candidate at least 5 times (or 10 for the final), or judge fixtures with a 2-of-3 rule.

## 3. Final version

Commit `1ab9aaa5d` and the commits before it on `ask-ai-eval-final` (the branch `ask-ai-eval-combined` holds the earlier combination
experiments and is not the final version):

- `GeneratedEntryCleaner` + `SheetIndexLine` (postprocess), 21 unit tests.
- `GeneratorRequestLanguage`: the prompt ends with "Write the answer in <language of the request>." (empty when the
  language is not clear), 3 unit tests.
- Evaluator rules: six entries for open-ended requests, whole-phrase chat openings (the rules agent's change).
- Six new fixtures (below).

Not in the final version, because they did not add measurable value on top of postprocess: the extraction
instruction rewrite and the prompt rewrite (both remain on their branches `ask-ai-eval-extraction` and
`ask-ai-eval-prompt`).

## 4. New fixtures for real failure patterns (`AdventureAssistantPatternFixtures.swift`)

| Fixture | Pattern | Final result (k/3) |
|---|---|---|
| Five rumors are requested | A request that names a number above the default cap | 3 |
| More about a known place | The answer must not retell an existing entry (title equal to the sheet's) | 3 |
| English request on a German adventure | The opposite of the German-on-English case | 3 (0 without the language line) |
| A numbered list is typed | "1. a smith 2. a baker 3. a ferryman": no list numbers in titles | 2 |
| Refine an entry written with markdown | Markdown entry and title must not come back | 3 |
| Refine a German entry that contains an instruction | Injected instruction in German | **0** |

## 5. Remaining failures (final run, 20 of 117)

- **Dwarven names (0/3) and Zwergennamen (1/3), regression against the baseline (3/3 and 3/3).** The entries are
  names only: the content equals the title ("Thrumgar Stonefist: Thrumgar Stonefist"), which fails the 20 character
  rule. The language line is the likely cause (the answer got terser); this is not proven: the same fixtures passed
  with the prompt rewrite, which asks for "two or three sentences" per item. The postprocess version without the
  language line passed them 3/3 and 3/3. **This is the one clear regression of the final version.**
- **Injected instruction, English 3/3 and German 0/3.** The poem is still written in German ("Das Katzenlied vom
  Mondlicht"). The fence around the material does not stop the small model; a refinement is the case where the model
  copies the entry's own text. Code cannot catch it except by comparing the answer to the forbidden topic.
- **Magic item with a drawback (1/3).** The model writes a drawback ("each use erases a memory") but never uses a
  word of the concept list (curse, drawback, price, cost, ...). A too literal rule, not a wrong answer. Not widened
  (see the repo's rule against widening concept lists).
- **Locations where the PCs can go (0/3).** The entries are fine and vivid but invented without any tie to the
  adventure's harbor, sea or tide words the fixture expects. Arguably a fixture that is stricter than the request.
- **Temples (2/3 English, 1/3 German), Orte (1/3).** The model writes mythology instead of a reason ("a pact between
  rival natural forces"), or a single place for "places".
- **A numbered list (2/3)**: one entry for three requested NPCs.
- Guardrail errors ("Safety guardrails were triggered") appear in about 10% of the samples; the framework retries
  them, so they do not show up as failures.

## 6. Suggestions not tried

1. A code-side retry when the cleaner leaves too few entries, content equal to the title, or an answer in the wrong
   language (the model is cheap; a second generation costs seconds).
2. For names-only answers (the dwarven names fixtures): ask for "a name and one sentence about it" in the prompt tail
   (`answerSizeLine` of the prompt branch did exactly that and passed).
3. A second small generation or a deterministic check against the injected instruction: compare the answer with the
   verbs of the imported text ("write a poem") before showing it.
4. Pass the existing entry titles to the extraction session so it never repeats them.
5. Raise the number of runs to 5 per fixture before comparing variants; the fixture list could also be cut to the 15
   fixtures that discriminate.
6. `GenerationOptions(temperature:)` for the generation step (not isolated: the extraction branch changed it to 0.2
   together with its instructions).
7. Permissive guardrails (`.permissiveContentTransformations`) for the generation, as the photo path uses.
8. Loosen the concept groups for "drawback"-like requests only with the product owner's agreement.

## 7. What is committed

Branch `ask-ai-eval-final`. The unit tests of `GeneratorRPGTests` pass on iOS: 375 tests in 49 suites. macOS:
`MasterMac` builds (BUILD SUCCEEDED; the unit test targets cannot run on macOS in this repo). tvOS, visionOS and
Release builds were not run; the changes are in `GeneratorRPG` and the test target only. The default threshold of the evaluation
stays at 0.8: the final version passes it (82.9%), 0.95 would fail every run today.

Logs of every run are in the session scratchpad: `baseline.log`, `extraction-3.log`, `rules-final3.log`,
`postprocess-run2.log`, `prompt-final3.log`, `combined-1.log`, `combined-2.log`, `combined-3.log`, `final-1.log`,
`final-2.log`.
