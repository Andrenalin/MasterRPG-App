# Real character sheets for the import evaluation

PDFs and photos of character sheets (Git LFS) with their ground truth. They are in the
`RPGResourcesDebug` bundle, so `CharacterSheetTextEvaluationTests` and
`CharacterSheetImportEvaluationTests` (GeneratorRPGTests) find them on CI too.

Per sheet, `<name>.expected.json` next to it:

```json
{
  "language": "German",
  "expected": { "Name": "Brakka Ironfist", "Rasse": ["Zwerg", "Dwarf"], "Stärke": 17 },
  "ignore": ["Aura"],
  "template": { "sections": [ { "entries": [ { "name": "Name" } ] } ] }
}
```

- `expected` lists only the entries the sheet gives a value for. Any other template entry has to
  stay empty: a value there counts as invented. Leave out `Name` when the sheet has no name.
- A value is a string, a number or a list of accepted spellings.
- `ignore` lists entries that are not scored, because the sheet's value cannot be read with
  certainty (handwriting, a rune font).
- `template` is optional; without it `character-sheets-template.json` of this folder is used (the reference
  character's entries, `kind` is `text`, `number`, `decimal` or `selection`).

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

The ground truth was read from the rendered sheets, not from the sheets' owners. The handwritten
ones (`Growl`, the JPG) are the least certain: check them against the originals.

Start from a draft for a new sheet: run with `TEST_RUNNER_CHARACTER_PDF_IMPORT_EVAL_DRAFT=1`.
Sheets without `.expected.json` get `<name>.expected.draft.json` (what the import read: delete
the wrong values, add the missing ones, rename to `.expected.json`) and `<name>.text.txt` (the
text the import started from).

Run (`TEST_RUNNER_CHARACTER_PDF_IMPORT_EVAL=1`, plan configuration "Character PDF Import"):

- `CharacterSheetTextEvaluationTests`: no model; are the expected values in the text?
- `CharacterSheetImportEvaluationTests`: the model; right, wrong, missing and invented values per
  kind of sheet (form, flat, scan, photo).

Other knobs: `..._EVAL_DIRECTORY` (another folder), `..._EVAL_SHEET_RUNS` (default 1),
`..._EVAL_MAX_ERROR_RATE` (default 0.05), `..._EVAL_MIN_TEXT_RECALL` (default 0.8).
