# Time periods: Medieval Fantasy, Modern, Future

More furniture, and places, rooms and stories in three periods.

## Decisions (user, 2026-12-24)

- Every period has its own places, rooms, furniture, textures and texts.
  - Modern: apartment, office, bar, hospital, police station, warehouse, bunker.
  - Future: colony habitat, research lab, cantina, space station, starship, asteroid mine.
- The map editor places furniture by hand, from a catalog grouped by period (Draw menu -> Furniture).
- The Adventure generator (and so Solo Game) follows the period too.
- Look: textured boxes and cylinders as before, plus new textures. No emissive materials, one texture per piece.

## Design

- `MapPeriod` (fantasy, modern, future). A purpose belongs to exactly one period; `MapGeneratorSettings.period` is computed
  from the purpose, so nothing new is stored and there is no Core Data / CloudKit change.
- `MapFurnitureKind` raw values are appended (47+), never renumbered. Older app versions draw an unknown kind as one box.
- Textures (`MapGeneratorFloorTexture`) are appended, never renumbered.
- Rooms that exist in several periods (kitchen, bedroom ...) keep their kind; name, blurb, furniture and inventory follow
  the period.

## Steps

1. [x] Furniture model: new kinds, geometry, sizes, names, catalog category and periods
2. [x] Textures
3. [x] Map generator: purposes, room kinds, recipes, furnisher, texts, writer, Generate Map and Generate Room UI
4. [x] Editor: place furniture by hand
5. [x] Adventure generator
6. [x] German and Thai strings, tests, builds on all platforms

## Where things are

- Furniture: `MapFurniture.swift` (kinds up to the ladder), `MapFurnitureSpec.swift` (every later kind in one place),
  `MapFurnitureCatalog.swift` (periods, categories). A new piece is a case, a spec, a period and a category.
- Generator: `MapGenerator{Kind,Furnisher,Texts}+Periods.swift`, `MapGeneratorTextureBrush+Modern.swift`.
- Editor: `MapEditController+Furniture.swift`, `MapFurnitureViews.swift`.

## Limits

- A piece placed or moved by hand does not change the map's picture: the 2D map shows the picture, the 3D table the pieces.
- The room scan places no furniture of the new periods.
- One texture per piece.

## Not verified

- macOS, visionOS and tvOS UI (they build). VoiceOver on the furniture handles. Generate Room in the UI. A whole
  generated Adventure from the outline on.
