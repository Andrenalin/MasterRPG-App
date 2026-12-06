# New Adventure from PDF — phases

Menu entry "New Adventure from PDF…" in the "+" menu of the Adventure list, the same entry point as
"New Character from PDF…" (`NewItemSourceAction`). The user picks a PDF of the library. There is no
reference Adventure. Nothing is saved until the end; Cancel leaves nothing behind. Like the Character
import, the pipeline is plain code (no model) up to the point a phase says otherwise.

## Phase 1 — text as title and content

The result is an Adventure whose entries are `AdventureEntryModel(name: title, content: text)`.

| Task | What | State |
| --- | --- | --- |
| 1.1 | Read the text of the PDF, clean it, put it in reading order, validate it | done (`GeneratorRPG/BasicAI/AdventurePdfImport`) |
| 1.2 | Text that is not text (title pictures, vector outlines, stat blocks): find the place, read it with Vision OCR | done |
| 1.3 | Entry point, progress sheet, save as Adventure, "Go to Adventure" alert | done in code, not yet tried in the simulator |
| 1.4 | Evaluation: ground truth per PDF (titles, first words of each section), pass threshold | done (`Tests/GeneratorRPGTests/AdventurePdfImport/Evaluation`) |

### 1.2 What reads the text that is no text

`AdventureImageText` (GeneratorRPG). PDFKit sees neither a title set as a picture nor one drawn as outlines,
so the page is read as it is shown:

1. A page is read when it has picture lines (where the picture titles are) or when its rendering has ink
   (0.4 % of the page, `AdventureImageText.minimumInkShare`) outside the lines and pictures the text layer knows.
   Pages of plain text are skipped: Gammaslayers (234 pages) takes 65 s, of that about 0.4 s for each page read.
2. `PdfPageImage.render` (1800 px) and `PdfTextRecognizer.lines` (Vision, accurate: the fast level misses
   section titles).
3. A line is a candidate when the text layer has no line in its place (35 % overlap). The heights of the lines the
   layer has give the body height as Vision measures it.
4. A candidate is a title when it has at least 4 letters (so not "KÖR:", "EP:", "10"), at most 12 words, no capital
   inside a word ("wiRd": garbled), confidence 0.5, is not in the lowest 4 % of the page (footer), and is 1.1 times
   the body height in capitals or 1.6 times in mixed case.
   A mixed-case title has at most 6 words and no colon or semicolon inside (Vision joins neighbouring lines of a stat
   block into one tall "line" that would otherwise pass as a title).
5. A title becomes a bold line of at least 1.25 times the body size, so the assembler makes a heading of it, and the
   picture that held it is no picture title any more (`AdventureTextReport.imageTitleCount`, `pictureTitleCount`).

6. Every other candidate with readable text becomes a line of body text (`AdventureTextReport.imageTextLineCount`):
   confidence 0.5 and two letters or digits (a lone digit needs 0.8), not in the footer band, and not a line the page's
   own text has already (letters-only comparison, 6 letters or more). Stat blocks and tables drawn as outlines are in
   the text now, in reading order with the rest; Vision reads small type with mistakes ("Karm deres machen").

Shared with the Character import: `PdfPageImage` and `PdfTextRecognizer` in `GeneratorRPG/BasicAI/Providers/PdfPageOcr.swift`
(public). `CharacterSheetGeometryReader` uses them for scanned sheets. They are not in the PDF module because that
module already imports GeneratorRPG (the readers there are GeneratorRPG's), so GeneratorRPG could not use them.

Measured: Der verlassene Magierturm 10 picture titles → all read; Der Turm des Sturmrufers 16–18 titles; Valen
Coladris 28 → 104 sections (its headings are pictures: "2 - NEFRACHTEMPEL" …).

Limits: Vision misreads some letters and numerals ("3U", "4T", "UU" for 34, 41, 44; "MAFENVIERTEL" for HAFEN…;
"DAGHGESCHOSS"). Numbers in a numbered list can be repaired by their order (phase 2). The first OCR in a process takes 30 to 50 s
for Vision to prepare its model; after that 0.3 to 0.5 s a page. Small stat block type is read with many mistakes; the
columns of a stat block are read as lines in column order, so the label and its value may be far apart.

### 1.3 What the entry point does

- `AdventureFromPdfPresentationModifier` (Adventure list) adds "New Adventure from PDF…" to the "+" menu
  (`NewItemSourceAction`), shows the PDF picker, the progress sheet (Cancel saves nothing) and the result alert.
- `AdventurePdfImportModel` runs the steps: `PdfRootModel.adventureContent(for:)` (PDF module: name and
  `AdventurePdfText.read`), then `AdventureRootModel.saveImportedAdventure`.
- The Adventure is named like the PDF; each section is an `AdventureEntryModel(name: title, content: text)`. A section
  without a title (text before the first title, or a title 1.2 could not read) is named "Page N".
- Not saved, error alert: no sections, a scan (`noTextLayer`), a broken font encoding (`garbledEncoding`).
  Saved, with the alert saying the text may be incomplete or in the wrong order: `lostText`, `brokenFlow`.
- Test fixtures: the two `.gmz` adventures in `Resources/RPGResourcesDebug/Resources/AbenteuerPDFextractor` are
  tracked with Git LFS and are for the adventure tests only (not copied to `TestPdfs`).

### 1.1 What the reader does

1. `AdventurePdfPageReader` — lines of each page with place, font size and weight (PDFKit). Lines PDFKit
   joined across a column gutter are split again; a title set in a large font at the start of a text line
   ("EINLEITUNG Findet ein Akolyth…") becomes a title line and a text line.
2. `AdventureTextCleaner` — pictures (U+FFFC), soft hyphens, ligature glyphs, odd spaces, symbol-font
   characters, letter-spaced titles, dot leaders; words broken at the end of a line are joined
   (`Werk-`/`bänken` → `Werkbänken`, `Fallen-`/`Schriftrolle` keeps its hyphen).
3. `AdventureReadingOrder` — XY cut: a page falls into columns and bands along its widest empty strips;
   pictures count as obstacles, a header with a narrow margin only cuts when columns fall apart below it.
4. `AdventureTextAssembler` — page numbers and repeated headers/footers are left out (and counted), paragraphs
   and titles are built per column, a paragraph cut by a column or page break is joined again.
5. `AdventureTextSections` — title plus the paragraphs below it; two titles in a row become "A – B".
6. `AdventureTextValidator` — `AdventureTextReport`:
   - `lostText`: letters of PDFKit's page text that no line has (per letter, so extra letters cannot hide a
     loss), and letters lost between lines and sections.
   - `noTextLayer` (page: informational, document: most pages → scan, needs OCR), `garbledEncoding`
     (symbol-font / U+FFFD share), `brokenFlow` (running-text paragraphs that stop in mid-sentence before a
     new sentence), `fragmentedWords`, `languageUnclear`, `pictureTitles`, `orderDiffersFromPdf` (hint only).
   - `isUsable` = none of `noTextLayer`, `garbledEncoding`, `lostText`, `brokenFlow`.

Measured on 13 PDFs (11 test PDFs, the two adventures of `AbenteuerPDFextractor`): all usable, recall 100% on
every page with text, 234 pages in 4.7 s.

### Known limits of 1.1

- **Titles that are no text** (pictures, outlines): solved by 1.2.
- **Hyphens missing from the text layer** (Wurzelnest: "Kul tes", "unterir dische"). The word is cut in two,
  nothing in the text tells it from two words. Needs a dictionary or the model.
- Title art on a cover (Wurzelnest) comes out as one long garbled title.
- Stat blocks, tables and number grids are read as running text, line by line.
- A PDF without a text layer (scan) is reported, not read: OCR of whole pages is not part of phase 1.

## Phase 2 — structure

Group the flat sections: chapters and rooms (numbering such as "5. Die Waffenkammer", "Erdgeschoss –
Empfang"), boxed read-aloud text and sidebars as their own entries, stat blocks apart from the story.

## Phase 3 — links

Monsters and NPCs with a stat block → Characters, dice formulas in the text → Dice, table-like content →
Tables, links between sections (room numbers, "siehe …").

## Phase 4 — pictures

Maps and illustrations of the pages as Photo items (the embedded image extractor already exists), attached to
the section they belong to.

## Phase 5 — model

Description, tags and summaries with the on-device model (like the existing PDF summary), after the structure
is known.


### 1.4 The evaluation set

`Tests/GeneratorRPGTests/AdventurePdfImport/Evaluation`: `AdventureGroundTruth` (what a person reads off the rendered
pages: the sections in order with page and first words, phrases of stat blocks, sentences of the text), `AdventureEvaluator`
(the measure, with its own tests) and `AdventureEvaluationTests` (real PDFs, thresholds).

Measures: title recall (word by word, a misread letter allowed by word length; titles that follow each other are one
section), order, page, content start, stat block phrases, junk share (titles that match nothing), title noise (extra words
in a matched title: the cover's credits), sentence recall (exact for text, 15 % of the letters for image text).

Ground truth was written from the rendered pages of: Der Turm des Sturmrufer (all 4 pages), Der verlassene Magierturm
(all 4), Angriff auf das Wurzelnest (pages 1 and 2). Values on the iOS simulator (Vision differs a little between
systems, so thresholds sit below):

| PDF | titles | order | content start | junk | sentences | image sentences |
| --- | --- | --- | --- | --- | --- | --- |
| Sturmrufer | 93 % | 100 % | 100 % | 13 % | 100 % | 50 % |
| Magierturm | 83 % | 100 % | 100 % | 10 % | 100 % | 50 % |
| Wurzelnest | 100 % | 93 % | 79 % | 7 % | 50 % | – |

Faults the set shows (open):
- Vision misses or cuts titles ("Erste Etage", "Dritter Stock", "GASTEC" for Gästequartiere): such a section is joined to
  the one before, or has no title ("Page N").
- Run-in titles ("EINLEITUNG Findet ein Akolyth …", Wurzelnest) join the title before them, and a column that starts under
  a heading is read late ("Das Wurzelnest"); page 1 of Wurzelnest has text of two columns mixed.
- Cover art gives junk titles ("DUNGEON", "EIN 4-SEITEN-DUNGEON") and a long cover title; map labels ("5. STOCK",
  "DAS WURZELNEST EBENE 1 – …") become titles.
- A stat block between two parts of a text splits the text: the part after it lands in the stat block's section.
