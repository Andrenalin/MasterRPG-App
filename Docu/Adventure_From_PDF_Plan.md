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

1. Every page is read: it is the second pass after the text layer (user decision, December 2026). The earlier ink
   check (read a page only when it had picture lines or ink outside the layer) missed text on pictures and some
   outlines. It costs about 0.4 s a page: Gammaslayers (234 pages) takes about 95 s more than before.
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
7. Regions: every picture and drawn box of 1.5 % to 70 % of the page is read again on its own at 4.3 px/pt (at most
   3000 px), and its lines replace the whole-page lines in that region: stat blocks drawn as pictures are read almost
   without mistakes. Vision reads the cells of a table one by one ("KÖR:", "5"): the fragments that are no picture
   labels are put into rows by `PdfLayerLines` like the words of the text layer.
8. A word Vision read apart ("LUFTE LEMENTARDIENER") is joined when together it is a word of the text layer (6 letters
   or more) and one part is not.

The iOS simulator's Vision reads worse than macOS's and (likely) a device's: small type and spaced capitals are
garbled there. The truth scores of the tests run on the simulator, so they understate the reader.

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
- Test fixtures: the `.gmz` adventures in `Tests/PdfExtractionTests/Fixtures/AbenteuerPDFextractor` are
  tracked with Git LFS and are for the adventure tests only (not copied to `TestPdfs`). They are resources of the
  `PdfExtractionTests` target, see "Test target" below.

### 1.1 What the reader does

1. `AdventurePdfPageReader` — lines of each page with place, font size and weight. The words come from the shared
   reader `PdfLayerReader` (`GeneratorRPG/BasicAI/Providers/PdfLayerText.swift`), which the Character and Table
   imports use too: every word is placed through a selection of its own range (`characterBounds(at:)` drifts out of
   step with `page.string` on damaged PDFs), a word on two lines keeps its second part (`selectionsByLine`).
   `PdfLayerLines` builds the lines: rows by baseline and size, cut at a column gutter only where the gap is a white
   channel in the rows above and below (or between two drawn boxes, `PdfLayerBoxes`), so stat block grids stay rows;
   a title set in a large font at the start of a text line ("EINLEITUNG Findet ein Akolyth…") becomes a title line
   and a text line. Also in the shared reader:
   - a token whose font size jumps (a name in 20 pt and the class beside it in 8 pt with no space: "Balthus
     EichblattNekromant 14") is split at the jump; a final letter set large ("Gold" + "e") is joined back;
   - display words that touch (gap under 0.05 em: "D" "RACHE" "N" with a large initial and final letter) are one word;
   - a word box much higher than its type (3×) is the box of another line and is cut to its type's height;
   - words set upright at the edge of the page (chapter tabs) are one line of their own;
   - in a drawn box, two rows whose cells run over both lines ("Hellebarde (WB+2), Lang-" over "bogen (WB+2)") are one
     row cell by cell, when the parting joins a cut word or closes a bracket.
   - the number of a list entry stays with its text, though the numbers stand in a column of their own ("1 Piraten?");
   - upright lines are marked (`isUpright`) and left out like running headers.
1b. `AdventurePictureLabels` — sparse text on a picture of 1.5 % to 70 % of the page (at most 5 words a line, and at
   most 20 % of the picture's area — 35 % in type 1.8 times the body's — or at most 5 words in all) leaves the text and
   becomes `AdventureText.labels`: room numbers and level names of a map ("EBENE 1"), logos, for the Map import. Three
   lines with field names ("KÖR:", "AGI: 8") make a stat block, no labels. Its letters count as dropped, not lost.
   `AdventurePictureAssignment.map(shownBy:)` gives two maps on one page their own level by the room numbers on them.
2. `AdventureTextCleaner` — pictures (U+FFFC), soft hyphens, ligature glyphs, odd spaces, symbol-font
   characters, letter-spaced titles, dot leaders; words broken at the end of a line are joined
   (`Werk-`/`bänken` → `Werkbänken`, `Fallen-`/`Schriftrolle` keeps its hyphen).
3. `AdventureReadingOrder` — XY cut: a page falls into columns and bands along its widest empty strips;
   pictures count as obstacles, a header with a narrow margin only cuts when columns fall apart below it. When nothing
   cuts (a map under two columns beside a third that runs past it), the text is cut without the pictures and each
   picture goes with the part it overlaps most. A picture in the lowest 7 % of the page (a footer logo) is no obstacle.
   A line with a large initial comes after the smaller line beside the initial.
4. `AdventureTextAssembler` — page numbers and repeated headers/footers are left out (and counted), paragraphs
   and titles are built per column, a paragraph cut by a column or page break is joined again. A row of values
   ("KÖR: 5 AGI:", "21 13 6") is no heading however large or bold.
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
- **Hyphens missing from the text layer** (Wurzelnest: "Kul tes", "unterir dische"): solved by the shared reader,
  `page.string` has the word whole and its selection's second line is kept with it.
- Title art on a cover: the title lines of Wurzelnest and Drachenfeste come out in another order than the page shows
  them (a few words per cover, see the page truth scores).
- Map numbers drawn small or in a decorative type (Asche der Drachen) are not read by Vision, also not in a region.
- Stat blocks, tables and number grids are read as running text, line by line.
- A PDF without a text layer (scan) is reported, not read: OCR of whole pages is not part of phase 1.

## Phase 2 — sort the text into kinds

Decided with the user (2026-12-07): **labels only**, **blocks inside sections**, **rules in code** (no model), a map
is the **room-by-room text of one level**. `AdventureText.classified()` gives `AdventureClassification`: every
paragraph of the sections in exactly one `AdventureTextSegment` of the kind adventure, character, table or map
(name, confidence, evidence, section range), plus the map groups. Nothing is created yet.

| Task | What | State |
| --- | --- | --- |
| 2.1 | Stat blocks (`AdventureStatBlockRules`): a run of label/value paragraphs with at least 4 different labels (KÖR, AGI, Bewaffnung, Beute: …), also when the reading order cut it across a section, or a numeric heading | done |
| 2.2 | Tables (`AdventureTableRules`): ranges with a colon, rows that start with a range or number (a die or "Tabelle" named), numbers 1, 2, 3 … counting up inside one paragraph | done |
| 2.3 | Maps (`AdventureMapRules`): level titles (Erdgeschoss, Etage, Stock, Keller, Deck …), room keys ("1. Eingang", "A1 Haupthöhle", "9+10."), grouped per level or per area | done |
| 2.4 | Tests on the fixtures (`AdventureClassificationTests`) | done |

Results (iOS simulator): Sturmrufer 2 characters and 5 maps; Magierturm 2 characters, 5 maps; Wurzelnest 1 character
(Lebende Wurzel, the Kobolds are in the core rulebook); Asche none, 1 map of its 12 rooms; Sternenmeer 16 characters, 8 tables, 8
maps (three decks and the areas A to D); Barcamar 25 characters, 12 tables.

Rules that the fixtures forced: one label in a sentence ("(SW: 8)") is no stat line, a stat line starts with a label or a
value; a run goes on into a section with no title or a numeric one ("15 18" is the values of a stat block read as a
heading); titles of more than 6 words are no level (cover, map labels), "Durchgang zu Ebene 2" is no level; room numbers
read twice (a misread) do not start a new map, only a number back to 1 or 2 or another letter does; the rooms of one area
("A2 … A13") go on past sections that are none of them; rooms with a plain number go on past at most 2 such sections
when the next number follows (a heading inside the key: "3 - Haupthalle", "Blutechsen-Quartiere", "4 - Fressplatte"); a
title joined from a heading without text and a room ("Blutechsen-Quartiere – 4 - Fressplatte") is that room, named by
its room part; a title of more than 8 words (joined contents headings) is no name.

Known limits: a creature section that Phase 1 cut (a title Vision missed) loses its name; map groups follow the
sections, so a level whose title Vision missed is a part of the one before; "1 – …, 2 – …" room lists in one paragraph are
read as a table (confidence 0.6); stat blocks of other systems need their labels in `AdventureStatBlockRules`.

## Phase 2b — structure (open)

Chapters and rooms as nested entries, boxed read-aloud text and sidebars as their own entries.

## Phase 3 — pictures (done)

Every picture of the PDF becomes a Photo item; the Adventure links the pictures of the story.

1. `PdfPageImageFinder` (GeneratorRPG, general PDF code): every image of every page, also in nested forms, with the
   place it is drawn at (CGPDFScanner over `q Q cm Do`, own matrix stack, form `Matrix`). Pixels: the original JPEG
   bytes when the image is a plain RGB/gray JPEG, otherwise the placed region drawn from the page at the size of
   the image's pixels (handles Indexed, DeviceN, ICC, CMYK, masks). Not touched: `PdfEmbeddedImageExtractor`
   (the portrait search of the Character import).
2. `AdventureImageSelection` (pure): a picture has ≥120 px and ≥48 pt on its short side and an aspect ≤6; not
   the background (≥80 % of the page under ≥3 text blocks), not an image that comes on ≥3 pages or ≥3 times on one
   page (two image objects with the same bytes are one picture: layout programs write a logo once per page), not a
   detail drawn inside a larger picture (a compass); each picture once, in reading order; at most 150.
3. `AdventurePictureAssignment` (pure): the section is the one with the text closest to the picture on its page
   (`AdventureTextSection.regions` keep page and bounds of every block). Name: the caption (a short line under or
   over the picture, ≤8 words, no digits or colon, ≥8 letters), else the last heading of the section; creature
   portrait = creature name, map = level name. Use: `.adventure`, `.character(segment:)`, `.map(map:)` from the
   Phase 2 labels. Then `AdventurePdfPictures.named` puts "<PDF name> – " in front and a number behind a name that
   comes again.
4. `AdventureRootModel.saveImportedAdventure` makes the Photos with the shared `PhotoRootModel.addPhoto` (the
   Character import uses it for its portrait, too) and ends the entry of a section with a line of links
   (`LinkBuilder.markdown`, joined by " · ") for the pictures with use `.adventure`. Creature and map pictures
   are Photos but not linked; the later phase attaches them to the Characters and Maps it makes. Photos are
   made at save only, so cancelling leaves nothing.

Progress: `AdventurePdfProgress` (step + pages/pictures done) is told to an `AdventurePdfProgressHandler` (main
actor) by `AdventurePdfText.read`, `AdventurePdfPictures.read` and the save, after every page or picture. The steps
weigh 5 % text layer, 60 % text in pictures (Vision), 5 % finding pictures, 20 % extracting, 10 % saving (a guess
from the fixtures; Vision dominates). The progress sheet shows a bar with the step name and "3 of 12 pages".

Results on the fixtures: Asche 4, Sturmrufer 11, Magierturm 10, Wurzelnest 3, Sternenmeer 25, Barcamar 136 (a
magazine; many of its pictures are stat block cards drawn as pictures).

Known limits: the section of a picture at the end of a section can be the next one (nearest text wins); a picture
whose title is part of a merged heading list is named after the last heading; stat block cards drawn as pictures
and decoration cut into distinct slices stay in (the user chose "all pictures with content"); a PDF with more
than 150 pictures loses the later ones; JPEG 2000 and masked images are redrawn from the page, so a
neighbour's text can show if it lies on top.

## Phase 4 — items and links (tables done, rest open)

**Link-only entries (2026-12-11, user: "If a map is identified the adventure should not keep the room description … only 1
entry title map name and content is the map link. The same for tables. … Character blocks also only a link"):** what an
import made out of the text is no text of the Adventure any more (`AdventureRootModel.importedEntries`, planner in
`AdventureRootModel+PdfEntries.swift`; `AdventurePdfPiece` says what an import made and which sections / segments it took).
- **Map:** all sections of the level (`AdventureClassification.maps[…].sectionIndices`) are ONE entry, title = the Map's name,
  content = the link to the Map. The links of what those sections held (story pictures, creatures, tables) follow it in the
  same line. No link to single rooms any more.
- **Table, Character:** the paragraphs of the `.table` segments of the table's section / of the stat block's segment are
  left out (`AdventureClassification.paragraphSegments`, `paragraphs(ofSection:in:)`); each Table and Character has an entry
  after its section's story, title = its name, content = the link. The story of the section stays (user decision). A table the
  classification did not put in a section with table segments keeps the text and still gets its entry.
- **Mention (user decision):** a Map or Table whose name (whole, or the last part of "PDF – Level", ≥ 4 letters) the entry
  right before it mentions has no entry: its link is appended to that entry. Characters always have their own entry.
- Links of a section's pictures end its entry; with no entry of the section left they go to the entry that took its place.

**Tables (done):** the pages of the sections that phase 2 labelled as tables go to the table reader
(`TablePdfImport.readAll(_:pageNumbers:adventureText:)`, see `Table_From_PDF.md`), with the adventure text so that map
keys and stat blocks stay out. The dice tables and lists it finds are saved like "New Table from PDF" does (folder named
like the PDF, Dice items found or made), and the entry of the section they stand in ends with a line of links to them
(after the picture links; since 2026-12-11 an entry of its own, see "Link-only entries"). A table that is not in a labelled section is not made; the
progress has its own step "Reading the tables".

**Characters (done, short version):** each `character` segment of phase 2 (a stat block) is read by
`AdventureStatBlockReader` into a Character. This is the small version of "New Character from PDF" for the stat blocks of
monsters and persons: a label starts an entry and its value runs to the next label (`KÖR: 8` is a number entry, `Talente:
Parade I` a text entry, `Bewaffnung Panzerung …` one entry "Bewaffnung / Panzerung", `Beute: BW: 1A:5` text; a short label
such as EP takes one value). A line "Name: text" after the numbers is an ability entry. Text no label took (a description)
becomes the Character's description; a label named twice (two creatures cut together by the columns) keeps its first value
and the rest goes to the description. The name is the title of the section (small capitals written as a name), else
"Creature on page N". The picture with use `.character(segment:)` is the portrait (no separate Photo). Several Characters
go in a folder named like the PDF (`CharacterRootModel.importStatBlocks`); the entry of the section links to its Character
(module `value`). Measured: Barcamar 32 stat blocks, Sternenmeer 16. Full character sheets inside an adventure (pre-generated
heroes with a sheet page) still go through "New Character from PDF" only. Maps and dice formulas are still open.

**Monsters & NPCs from PDF (done, 2026-12-08):** the same reader as a standalone extractor, like "New Map from PDF".
Decided with the user: a **separate entry** "New Monsters & NPCs from PDF…" in the Character list's "…" menu (the sheet
import stays), **rules only** (no model), the **whole PDF**. `PdfCreatureContent` (PdfRPG) holds the creatures
(`AdventureCharacter`), their portraits and the portraits' picture indices; `PdfRootModel.creatureContent(for:)` reads the
text, labels it and extracts only the `.character` pictures. `PdfAdventureContent.creatures` is built by the same init, and
`saveImportedAdventure` passes it to `CharacterRootModel.importPdfCreatures` (by segment index, for the links). The Character
module saves with `saveImportedCreatures` (folder named like the PDF, "Creature on page N" for an unnamed one, progress per
Character); `CreaturePdfImportModel` + `CreaturesFromPdfPresentationModifier` are the choose → progress → alert flow. A stat
block needs at least 2 number values: the headings of a blank character sheet ("STÄRKE / + ST ( LP)") are no creature
(found in the simulator on the Gassner-Späher sheet). Tests: `CreaturePdfImportTests` (model, save, Sturmrufer end-to-end).
Verified in the iPhone simulator: menu entry, PDF picker, progress, "no stat blocks" alert; the success path with a real
adventure PDF only by tests (no such PDF in the simulator data).

**Photo folder (2026-12-08):** the Photos a PDF import makes go into a Photo folder named like the PDF, like its
Characters, Maps and Tables (`PhotoRootModel.fileImportedPhotos`; a lone Photo stays at the top, the fallback name is
"Photos from PDF"). The Adventure files all its Photos in one folder: the story pictures, the Map backgrounds
(`MapPdfImportedMap.photoId`) and the portraits (`CharacterPdfImportedCreature.photoId`); `importPdfMaps` and
`importPdfCreatures` leave filing to it (`filesPhotos: false`). "New Map from PDF" and "New Monsters & NPCs from PDF" file
their own Photos the same way. "New Character from PDF" makes one portrait and is unchanged.

**Maps (done):** `AdventureMapReader` (GeneratorRPG) turns each map group of phase 2 that has a picture with use `.map(map:)`
into an `AdventureMap`: name = the picture's name ("<PDF> – <level>"), background = the largest picture of the level, rooms =
the sections whose title is a room key (or the paragraphs of the level section that start with a key; the name is the key plus
the words up to the first stop, max 6), description = the level text before the first room. A level without a picture is no
map (its rooms stay Adventure text). This is the one reader for "New Map from PDF" (`PdfRootModel.mapContent`, the Map list's
"…" menu, `MapRootModel.saveImportedMaps`: Photo + `resetImageSize` + hex grid like a quick map, folder named like the PDF when
there are several, rooms as entries without a place) and for the Adventure (`PdfAdventureContent.maps`, saved by
`MapRootModel.importPdfMaps`; the picture is not saved as a Photo of the Adventure; the level is one link-only entry of the Adventure, module `map`
(see "Link-only entries"). End-to-end test from the PDF item:
`PdfImportRunTests.drachenfesteMaps` (2 Maps, 15 + 7 rooms, each Map linked from one entry, no room entry left). The standalone run extracts the pictures of maps only (`AdventurePdfPictures.read(including:)`).
Measured (text layer): Sternenmeer 5 of 8 level groups have a picture, Asche 1 of 1; a map drawn as vectors has no picture and
is not made. Rooms get no pins: placing them needs the number found on the picture (open).

The labelled text becomes Characters (stat block → sheet, portrait = the picture with use `.character`), Tables
(rows → table entries), Maps (key → places, the picture with use `.map`), dice formulas in the text → Dice, links
between sections (room numbers, "siehe …").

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

### 1.4b Hand-made adventures as reference

The `.gmz` fixtures in `Tests/PdfExtractionTests/Fixtures/AbenteuerPDFextractor` (Git LFS) are exports of the app: the
PDF plus the Adventures somebody made from it by hand. `AdventureGmzFixture` (tests) reads the frame (module header,
items; PDFs are the files of module token 11, Adventures the items of token 4) and `AdventureReferenceCheck` asks whether
the first and the last 60 letters of each hand-made entry with running text (150 letters or more, links and markdown
removed) are in the text read (n-gram index, at most 10 % of the letters different; a second start window after
letter 120, as an entry may begin with a line written by hand). The hand-made Adventure is curated (chapters merged or
left out, texts rewritten), so only recall is measured.

| PDF | entries with text | both ends found |
| --- | --- | --- |
| Der Turm des Sturmrufer | 3 | 3 |
| Der verlassene Magierturm | 2 | 2 |
| Asche der Drachen | 1 | 1 |
| Angriff auf das Wurzelnest | 4 | 1 (+1 start only): page 1 mixes its columns |

Halle von Barcamar (97 MB) and Schrecken des Sternenmeers (63 MB) are read as long books (usable, 315 and 224 sections,
84 and 70 pages): the chapters of the hand-made Barcamar Adventures come from the second PDF of that export, and
Sternenmeer's entries are links to maps and tables. The second Barcamar PDF and "Der Kult des Snarrk'Izz" (sourcebooks with
edge tabs, drop caps and story boxes; `brokenFlow`) are out of scope.

Found with it: a title set in giant letters (text lines 175 pt high, 2 pt above the columns) was no band for the reading
order, so a page with a map under two columns fell back to top-to-bottom order and interleaved the columns (Asche der
Drachen). `AdventureReadingOrder.isBand` now counts tall lines (2 lines or more) like pictures: together they must reach
across 70 % of the region.

### 1.4c Completeness: all text, in any order

Phase 1 is done when all the text of the PDF is in the result; order and grouping are phase 2. Two measures that do not
depend on order:

- **Coverage of the hand-made entries** (`AdventureReferenceCheck.coverage`): the share of an entry's letters that lie in a
  10-letter run the text has too, wherever it is. Sturm, Magier and Wurzelnest 100 %, Asche 98.6 % (no gap of 25
  letters or more). Wurzelnest's low end-to-end recall above was the order only: its text is all there. Test threshold 95 %.
- **Vision against the text** (`AdventureCompletenessTests`): every page of every fixture is read by Vision with none of
  the reader's own filters (no ink check). A line is lost when the text layer has no line at that place (otherwise it is
  in the text as the layer reads it, however Vision misreads it) and the text has no such letters either. Vision's
  confidence 0.3 (its mark for "no text") and the web address of the footer are not counted. Result on 6 PDFs, 284 pages:
  **0 lines lost.**

What the audit found and fixed: `AdventureImageText.isText` left out everything in the lowest 4 % of the page, which is
real text on a cover (Barcamar: "… Diskursregeln • Wüstenencounter und -zufallsbegegnungen", "Ein Dankeschön und bis
nächstes Mal!"). A line of words there (3 words, 12 characters) is text now; page numbers and web addresses ("www",
"http") stay out. The audit before that showed 284 lines "missing", nearly all Vision misreads of text the layer has
("EINLETTUNG"), which is why the position check is part of the rule.

Left out on purpose: the repeated web address of the footer, page numbers and running headers.

## Test target

The tests that read the real PDF fixtures take minutes (Vision on every page), so they are a test target of their own,
`PdfExtractionTests` (2026-12-08), and not in the `MasterRPG` / `MasterRPGAndSnapshot` plans that CI runs. Run them with
the `MasterPdfExtraction` plan (also part of `MasterAll`):

```bash
xcodebuild test -workspace MasterRPG.xcworkspace -scheme MasterRPG -testPlan MasterPdfExtraction -destination 'platform=iOS Simulator,name=iPhone 18 Pro'
```

- `Fixtures/`: `AbenteuerPDFextractor` and `TablePDFExtractor` (Git LFS), resources of the test bundle, not of
  RPGResourcesDebug. `PdfExtractionFixtures.swift` finds them (`ResourcesDebug.adventurePdfFixtureUrl`,
  `adventurePdfTruthUrl`, `tablePdfFixtureUrl`, an extension in the test target).
- `AdventurePdf/`: page truth, completeness, text kinds, pictures, hand-made references, evaluation set, titles, maps
  and stat blocks of the fixtures. `TablePdf/`: the Dungeonslayers 4 dice tables and lists.
- `Import/PdfImportRunTests`: the whole runs from the PDF item to the saved items (rule book, Drachenfeste, Sturmrufer).
- The fast tests of the readers (synthetic pages and words) stay in GeneratorRPGTests, the import models in
  AdventureRPGTests, CharacterRPGTests and MapRPGTests, so CI still checks the logic.
