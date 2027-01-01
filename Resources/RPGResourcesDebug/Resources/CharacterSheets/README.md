# Real character sheets for the import evaluation

PDFs and photos of character sheets (Git LFS) with their ground truth. They are in the
`RPGResourcesDebug` bundle, so the evaluations in `GeneratorRPGTests/CharacterPdfImport` find
them on CI too. The import reads a sheet without a model, in five phases: key-value pairs,
groups, order, table links, dice.

Per sheet, `<name>.pairs.json` next to it is the expected pairs (label, value, table) of
phase 1. `character-sheets-groups.json` holds the expected group of every label (phase 2); the
order of phase 3 is checked against the order of the pairs file. A sheet that cannot be read
(handwriting, photo, a rune font) is marked `unsupported` in its pairs file.

Sheets in this folder:

- `Mardos-Krieger`, `Gassner-Späher`, `Kait-Späher`, `Närrländer-Schwarzmagier`, `Zarsar-Heiler`:
  Dungeonslayers fillable forms (AcroForm). The labels are in the text layer, the values only in
  the form fields, whose names are opaque (`NumericField2[0]`).
- `Brogolosch Lvl 8`, `Lysander_Leonidas`, `Odil Sohn des Thorins`: Dungeonslayers, flattened,
  with a text layer whose reading order is scrambled.
- `Dr. Richard Assmann`, `Marianne Hertz`, `Patre Bernhard`, `Wolfram von Richthofen`: Call of
  Cthulhu, flat text with scrambled order; "Gespielt von" is empty on all of them.
- `Growl Char Sheet`: a photographed, handwritten English sheet with a garbage OCR text layer.
- `scan_20260818_103101_1024.jpg`: a handwritten English sheet, photo only.
- `Trantor`: ERPS, page 16 of the FantasyERPS rules. A word processor's sheet with ruled tables and
  no form fields, read cell by cell (`CharacterSheetGridReader`).

The ground truth was read from the rendered sheets, not from the sheets' owners. The handwritten
ones (`Growl`, the JPG) are the least certain: check them against the originals.

Run (`TEST_RUNNER_CHARACTER_PDF_IMPORT_EVAL=1`, plan configuration "Character PDF Import"):

- `CharacterSheetPairsEvaluationTests`: phase 1, at least 95% of the pairs found, at most 5% extra.
- The grouping and ordering evaluations in the same file: at least 95% right.

Other knob: `..._EVAL_DIRECTORY` (another folder). `TEST_RUNNER_CHARACTER_PDF_PAIRS_DUMP=<directory>`
writes what is read as `<name>.pairs.json`, the start for the ground truth of a new sheet.
