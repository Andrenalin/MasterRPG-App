# New Table from PDF

Menu entry "New Table from PDF…" in the "+" menu of the Table list, next to the Adventure and Character
entries (`NewItemSourceAction`, `TableFromPdfPresentationModifier`). The user picks a PDF of the library;
nothing is saved until the end, Cancel leaves nothing behind.

## What it does

It finds **dice tables** in the PDF (a column of rolls `1`, `2-3`, … with the results to its right) and makes a
`TableModel` of each: `tableType = .dice`, entries named by their rolls, `diceId` = a Dice item of the table's die
(found by its notation, else made). It finds **lists** too (no die: a name and a text for each entry) and makes
`tableType = .list` tables of them. Several tables go in a folder named like the PDF; a lone table is not put in
a folder. The description of a table has its header, its page, and what to check.

## After the save: bookmarks and "Extract Information"

Once the tables are saved (`TablePdfImportModel.run`):

1. **Bookmarks** (only "New Table from PDF"): the source PDF gets a bookmark for each table (name and page, in page order)
   through `PdfRootModel.addBookmarks`, which uses the batch's `PdfBookmarkMerge` (same name and page is not added twice).
2. **Extract Information** (every import from a PDF, see below): `ImportedSummaryExtractor` (GeneratorRPG) runs the
   analyzer of the module on each new item **in the language of the PDF** (`PdfDocumentLanguage`: `NLLanguageRecognizer` over the
   first pages, one of `OutputLanguage.supported`, else the app's language). It fills the name only when empty, **replaces
   the description** with the generated one + a note where the item comes from in the language of the document
   (`ImportedSourceNote`: "Von Seite 4 aus Regelwerk." / "From page 4 of Rulebook."; no page: "From Rulebook.") + the lines that
   tell what to check (tables), and **replaces the tags**. Without Apple Intelligence the text analysis does nothing; an item
   the model fails on keeps what the import wrote. Photos are analyzed from the picture (OS 27; Private Cloud Compute only with
   the stored consent).
3. The progress sheet shows the step ("Describing the tables", n of m). Cancel there ends the import with what is saved.

Which imports run it, and on what: Table from PDF (the tables), New Map from PDF (maps + their background Photos), Monsters &
NPCs from PDF (Characters + portraits), New Character from PDF (the Character + portrait; note without a page), New Adventure
from PDF (all Photos, Tables, Maps, Characters and the Adventure; Photos first because the text of a Map or Character has its
photo's description). Items: `ImportedSummaryExtractor.Item`, one `summaryExtractor` per module root. The language travels in the
`Pdf*Content.language` of the read step.

## From the adventure import

`New Adventure from PDF` hands the pages of the sections that its text reader labelled as tables to
`TablePdfImport.readAll(_:pageNumbers:adventureText:)` (the adventure text is given, so it is not read again). The
tables are saved with `TableRootModel.importPdfTables` and linked from the entry of their section
(`AdventureRootModel.saveImportedAdventure`). A table in a section that is not labelled as a table is not made.

## Tables over pages

A dice table that goes on over a page (first roll right after the last roll before, same column within 40 pt) is one
table, also when the second part prints the heading again (same die, same header or title). A line of a paragraph over
a table (starts in lower case, or ends with `.`, `,`, `;`) is no title. Small capitals that the PDF gives as a mix of
cases (`ZufaLLsEreignisse`) are written as a name (`Zufallsereignisse`).

## Lists (`TablePdfRuledGridFinder`, `TablePdfEntryFinder`)

- **Ruled grids** (the price tables of the equipment chapter, the modifier tables): the page's drawn rules give the
  rows and the columns, a column of rules next to another with rules at the same heights is one table. The
  first column names the entry, the other cells make its text, each with the header of its column
  (`PA: +2, Besonderes: Laufen -0,5m, K, Preis: 10GM`). A header bar in the middle starts another list. A first
  column of rolls is left to the dice finder; rules around fewer than four rows without a header bar are no table.
  Footnotes (lines under the grid that start with `*`) go in the description. A page with a grid that has a cell
  without text is read again with Vision.
- **Entries in the running text** (talents, spells, potions, magic items): an entry starts with a heading set 1.5
  times larger than the body text, a bold line by itself, or a bold word at the start of a line (`Heiltrank (10GM)`,
  the price stays in the text). The page is cut into columns with `AdventureReadingOrder`; the entries of one list
  follow each other over columns and pages under the title (the nearest larger heading). Rules that keep chapters
  of prose out: a bold word that starts four or more lines of the book is a label (`Preis:`), not a name; a
  list of headings needs its names in alphabetical order (85 %) or as definitions (`Stärke (ST):`); a list needs six
  entries, unique names, text for 70 % of them. A catalogue interrupted by a page of another layout is joined again
  when the names go on.

- **Front matter is no list:** credits, licence and contents (`Impressum`, `Creative Commons`, a list whose entries are
  roles like `Autoren`, `Lektorat`, `Layout`) belong to the adventure text (`TablePdfListValidator.isFrontMatter`).
- **Creatures are no lists:** a list whose entries are stat blocks (at least half of the entries have four or more labels such
  as `KÖR: 8 AGI: 7`) is dropped (`TablePdfListValidator.isStatBlockList`), and a page with two or more stat blocks of the
  adventure reader is a creature page: it makes no list at all (the abilities all dragons share, the kinds of creature). The
  creatures are Characters: the adventure import reads them with `AdventureStatBlockReader` (see
  `Adventure_From_PDF_Plan.md`, Phase 4). Dice tables are not filtered by this.
- **Maps and stat blocks are no lists:** after the finders, the adventure reader (`AdventurePdfText.read` on the text
  layer, then `classified()`) labels the text. The places of the sections it labels as the key of a map (a level
  title and at least one more section: the rooms) or as a stat block are taken away from the list finders: grids
  inside them are dropped, and their words are not read as entries. A single title that sounds like a level
  (the spell "Ebenentor") is no map. Without Vision, on purpose (a picture title only cuts a map in two); this
  costs a text-layer read of the pages up to the last one asked for. Dice tables are not filtered.

Measured on the DS4 core book: 130 spells, 99+29 talents, 36 potions, the 8 equipment price lists of pages 88-89
(rows lost by the text layer are read from the picture), armour (12) and weapons (28), about 77 lists in all.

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

## Measured (Dungeonslayers 4, 172 pages, `Tests/PdfExtractionTests/Fixtures/TablePDFExtractor`)

33 dice tables in the whole book (about 26 s with the lists), among them the loot tables A, B, C, D, M, R, E, EA, EB…EB5, ET,
ET1, EZ, X, Z1…Z4, G, the potions (5W20, 38 rows) and the weapon tables WF, WN1, WN2. The hand-made reference
`TablesRefrences.gmz` has 168 tables; most of the others are **list tables** (Talente, Zauber, Monster,
Ausrüstung: a name and a text, no die) and tables of the adventures.

## Not done

- Lists: the monsters (stat blocks with pictures for the values) are found only where their name is a heading and
  the text reads in order; lists of the text with no bold or heading style (a comma list under a title) are not found;
  an entry list's last entry may take the text that follows the list. The `classified()` table segments of the
  Adventure text are not used.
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
