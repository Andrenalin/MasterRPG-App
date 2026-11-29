# PDF tag extraction eval report

Suite: `GeneratorRPGTests/PdfTagEvaluationTests` (`TEST_RUNNER_PDF_TAG_EVAL=1`), on-device
model in the iPhone 18 Pro simulator (iOS 27.2), 5 runs per fixture, a fixture passes with
≥4/5 runs. How to run it, and the history of the work, are in `Docu/PDF_TAG_EVAL_STATE.md`.

## Result

| | Runs passed | Fixtures passed |
|---|---|---|
| Baseline (`develop` 0790fdaeb, 15 fixtures) | 56/75 = **74.7%** | 11/15 |
| Final, same 15 fixtures | 69/75 = **92.0%** | 13/15 |
| Final, with the 4 new fixtures | 87/95 = 91.6% | 16/19 |

Goal of this round: ≥90% on the original suite, reached in two evals in a row (68/75, then
69/75). The first goal of 95% (72/75) was not reached. No fixture that passed at baseline
fails now; the two failing fixtures (Gothic horror, Wurzelnest) are explained below.

**Noise:** with an unchanged prompt the result moves by about ±3 runs between evals, so a
difference of one fixture or two or three runs is not a measured effect.

## Changes and their measured effect

Hypotheses A–D each ran alone in their own worktree against the baseline (56/75). The later
rows build on each other.

| Change | Eval | Effect |
|---|---|---|
| A, input cleanup: `PdfAnalysisTextCleaner` strips U+FFFC, soft hyphens and zero-width characters, drops lines without a letter (number grids), collapses whitespace and dot leaders, rejoins line-break hyphens, skips imprint/credits/license pages | 54/75 alone | Botho (character sheet) 2→5/5, Gammaslayers 4→5/5. The dip below baseline came from 3 guardrail errors on a generated fixture whose input was byte-identical to the baseline |
| B, file name and PDF metadata in the prompt | 51/75 alone | **Not kept.** The bundled PDFs have almost no metadata, so it was only the file name, which pulled tags toward the name (Caera Krautwerk 5→2/5, Botho lost "Horror") |
| C, rules in code: `GeneratedTagRules.cleaned(_:title:)` drops title repeats, generic tags (EN/DE) and banned-word tags | 56/75 alone | No net change, but the title-repeat and generic-tag violations are gone for good |
| D, `category` enum, `documentKind` and `genre` fields before the free tags | 58/75 alone | The kind tag became reliable ("Gasthaus" every run) |
| A + C + D, with a fixed fallback word per output language when the model's kind word is unusable | 62/75 | Feinschmecker inn 0→5/5, Caera and Gammaslayers steady at 5/5 |
| Kind word generated **before** the category; a kind word taken from the title is replaced | 68/75 | Science fiction rulebook 0→5/5 (was "Adventure"/"protocol"), Botho 3→5/5 (was "Abenteuer"). Generating the category first had biased the model toward "adventure" |
| `AnalyzerRunner.run(…, retriesGuardrailOnce: true)` for the PDF analysis | 69/75 | Within noise. The retry ran twice, and both second attempts were rejected again |

Also changed: the eval report prints the raw title, kind, category and genre of every run,
so a wrong tag can be traced to the field it came from (report only; evaluator, fixtures and
thresholds unchanged).

## Remaining failures (final eval, original suite: 6 runs)

- **Gothic horror investigation, 3/5: guardrail errors** ("Content policy prevented
  analysis"). Not caused by the tag changes: the same errors hit runs whose input and prompt
  were identical to the baseline, and the baseline eval had none. A retry with a fresh session
  was rejected again, so in a failing run the rejection is stable. The fixture describes
  missing children, a cult and madness, which is what the guardrail reacts to.
- **Angriff auf das Wurzelnest, 1/5.** Two problems:
  - The model's own kind word is sometimes a place or an odd word from the text
    ("Knochenbau", "Anleitung", earlier "Kultanlage"). `kindTag` accepts any noun the model
    writes that is not generic, the title or the genre.
  - The rat cult (expected: rats/cult/bones) loses to the kobolds who attack it, because the
    kobolds dominate the extracted text. The adventure's title is set as an image, so the text
    starts with broken header lines ("AnGRIFF AUF DAS", "EIN DS ABENTEUER VON „ “").

New fixture with failures: **Gourmet inn description, 3/5.** The free tags go to names
(Marrowby, Pell Thistlewick, griffon) and the food concept is dropped, the same pattern the
real Feinschmecker PDF had before the kind field took one slot.

## New fixtures

Generated (original text, no copyrighted PDFs), one per failure pattern found:

| Fixture | Pattern | First result |
|---|---|---|
| German character sheet (Branna Eisenfaust) | field labels and number grids, short biography | 5/5 |
| Gourmet inn description (The Gilded Ladle) | inn plus menu: both concepts needed | 3/5 |
| German rulebook after imprint pages (Sternenstaub) | two long imprint/license pages before the rules | 5/5 |
| German adventure with a one-word title (Krähenfels) | tempts a title-repeat tag | 5/5 |

## Unit tests

New suites: `PdfAnalysisTextCleanerTests`, `PdfSummaryTagsTests`, `AnalyzerRunnerRetryTests`,
plus title/generic/banned filtering in `GeneratedTagRulesTests`. Test runs: see the summary
in `Docu/PDF_TAG_EVAL_STATE.md` (macOS runs need a temporary scheme, also described there).

## Suggestions not tried

1. **Check the kind word against the category.** Accept the model's word only when it shares
   a stem with the category's name or a short per-language list of kind nouns
   (Stadtbeschreibung ✓, Gasthausbeschreibung ✓, Knochenbau ✗, Anleitung ✗, Paket ✗,
   citymap ✗); otherwise use the category word. It would fix most remaining kind errors, but
   the list needs care for languages other than English and German.
2. **A `mainSubject` field** before the free tags ("what the document is mainly about, as a
   concrete noun"), so the inn's food or the rat cult get a reserved slot instead of losing
   to names.
3. **Report guardrail errors separately** from tag failures in `PdfTagEvaluationTests`, and
   run 10 instead of 5 runs per fixture for decisions near the noise level.
4. **Trim the `sections` output** for long PDFs; asking for 7 tag candidates already pushed
   the Brigands PDF over the context size, so every added field costs context.
5. **The file name as a hint for the kind only** (B helped the kind but hurt content tags),
   for example only when the page text is short.
6. **Private Cloud Compute** for the PDF analysis once the entitlement is granted
   (see the AI eval memory), which would also bypass the on-device guardrail behavior.
