# New Table from PDF

Menu entry "New Table from PDF…" in the "+" menu of the Table list, next to the Adventure and Character
entries (`NewItemSourceAction`, `TableFromPdfPresentationModifier`). The user picks a PDF of the library;
nothing is saved until the end, Cancel leaves nothing behind.

## What it does

It finds **dice tables** in the PDF (a column of rolls `1`, `2-3`, … with the results to its right) and makes a
`TableModel` of each: `tableType = .dice`, entries named by their rolls, `diceId` = a Dice item of the table's die
(found by its notation, else made). Several tables go in a folder named like the PDF; a lone table is not put in
a folder. The description of a table has its header, its page, and what to check.

## Pipeline (`GeneratorRPG/BasicAI/TablePdfImport`)

1. `TablePdfWordReader`: the words of a page with their places (PDFKit selections). A text layer that lies
   (inflated or too tall boxes) is repaired. Drawn borders (`CharacterSheetDrawingReader.shapes`) give the right edge.
2. `TablePdfGridFinder`: roll columns (numbers aligned vertically, counting up, nothing else under the column
   between two rolls), die and header over the column, title over the header, rows by anchor lines, a missing
   roll put back where the row stands (`repaired`). A page with tables is read again with Vision for the
   cells the text layer lost (hybrid: PDFKit words + OCR lines that no word covers).
3. `TablePdfValidator`: joins what a column or a page cut (next roll, no own die/header, table not complete),
   orders the rows, checks against the die (`W20` = 1…20, `5W20` = 5…100): gaps, overlaps, rolls outside the die,
   empty results. A table without a die is taken for a die only when it covers 1…N of an ordinary die with
   at least five short rows (a numbered list of paragraphs is not a table). Names are written like names
   (`BEUTETABELLE A` → `Beutetabelle A`).
4. `PdfRootModel.tableContent(for:)` (PdfRPG) → `TableRootModel.saveImportedTables` (TableRPG).

## Measured (Dungeonslayers 4, 172 pages, `Resources/RPGResourcesDebug/Resources/TablePDFExtractor`)

33 dice tables in the whole book (about 25 s), among them the loot tables A, B, C, D, M, R, E, EA, EB…EB5, ET,
ET1, EZ, X, Z1…Z4, G, the potions (5W20, 38 rows) and the weapon tables WF, WN1, WN2. The hand-made reference
`TablesRefrences.gmz` has 168 tables; most of the others are **list tables** (Talente, Zauber, Monster,
Ausrüstung: a name and a text, no die) and tables of the adventures.

## Not done

- List tables (headings with descriptions, grid tables without rolls): the adventure text flow does not hold grids,
  and there is no roll column to find them by. The `classified()` table segments of the Adventure text are not used.
- Tables whose text layer lost a whole cell and where Vision gives nothing back: the empty cell is reported
  (`emptyResult`); a cell that sits in the wrong row cannot be told. Table D of DS4 on the iOS simulator is such a case.
- The tables of the Barcamar and Sternenmeer adventures were not compared with the reference.
- Pages with two tables stacked in one column are handled; tables rotated on the page are not.
- Dice creation uses the notation of `DiceExpression`; a die with a modifier is not read from a header.

## Tests

`Tests/GeneratorRPGTests/TablePdfImport` (validator, roll keys, grid finder on synthetic words, evaluation on
DS4 pages 158-163) and `Tests/TableRPGTests/TablePdfImportTests` (model flow, save: folder, dice reuse, names, warnings).
Not tried on a device; in the iPhone simulator the menu entry, picker, progress and the failure alert were
checked (`Table from PDF` of the app's own manual: no tables, alert).
