# Village and city generator, place rooms on landscapes

## Decisions (user, 2026-12-24)

- Village and city maps have no hex grid. Important buildings are rooms; landscapes get rooms for villages and towns.
- These rooms start shown to the players (the hex fog of a landscape still covers them).
- The model writes what a building is (name, host, the host's people, what it offers). The host is text in the room only:
  no Characters are made.
- On the 3D table the buildings stand up as blocks with roofs.
- Wizard options: size, output language, No AI / On-Device / Private Cloud Compute, time period, picture look,
  street layout, features (wall, river or coast, market square, fields).

## Design

- `MapRPG/Generator/Settlement/`: settings, seeded geometry (builder), important places, offline texts, picture,
  wizard model and view. Saved as category `.map`, no fill, no hex grid.
- Buildings are `MapTerrain.buildings`, a new optional key inside the stored terrain: no Core Data or CloudKit change,
  older versions ignore it. The table merges them by colour like the landscape's scenery.
- `GeneratorRPG/.../MapPlaceWriter.swift` names the places with the chosen model; without one the words come from tables
  in the output language.

## Steps

1. [x] Terrain buildings and the table
2. [x] Settlement geometry and places
3. [x] Picture
4. [x] Writer and offline texts
5. [x] Wizard, save, menu
6. [x] Landscape places
7. [x] Strings, tests, builds, simulator

## Buildings (second round)

- A building is a lot with several blocks (`MapSettlementPart`): wings, sheds, turrets, columns. `MapSettlementHouses.swift`
  has the shapes of houses per period (one to three floors, more in modern and future cities, small stables);
  `MapSettlementLandmarks.swift` the important places, among them temple, church, chapel, manor, villa, fortress,
  watchtower and wizard's tower. Old market squares have a well and stalls, later ones a fountain.
- Roofs are flat, gable, hip, pointed, dome or lean-to. `MapTerrainBuilding` stores the roof, a raised base, a round
  footprint, window rows and the textures.
- New textures: roof tiles, slate, thatch, wood shingles, corrugated metal, roofing felt, plaster, timber frame. They
  are textures of the app, so walls and furniture of the map editor can wear them too.
- The painted picture shows the roof textures; parchment and plan keep plain colours. The table wears wall and roof
  textures and draws windows and doors.
- Types that are underground (crypt, mine, sewer, lair, bunker, caverns) and places in space (station, ship, asteroid
  mine) are not built.

## Limits

- On the 3D table the numbers of the places lie on the ground under their buildings; only the market square's shows.
- Buildings are part of the terrain: the map editor cannot move, add or remove them.
- Room names and texts are written once. The picture of a village or city shows numbers, a landscape shows names.
- Settlements of a landscape are medieval fantasy: the landscape wizard has no time period. Their houses on the
  landscape are still the small untextured ones.

## Not verified

- Private Cloud Compute writing, a large city on a real device (speed), a game with players, macOS/visionOS/tvOS UI.
