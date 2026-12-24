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

## Third round (2026-12-24): organic old towns, water, more buildings

User's request: in fantasy and old towns roads never form square structures; they bend, are small, with slums. More
building types, bent rivers, windmills, parks, trees, harbors, lighthouse; an option to remove "grid and numbers on
houses".

User's decisions: two wizard switches, one for the number disks and one for the dark outlines and ridge lines (the rooms
stay). Fantasy offers organic layouts only; the planned grid stays for Modern and Future.

- Code: the builder is split into `+Water`, `+Streets`, `+Buildings` and `+Outskirts`; new places are built in
  `MapSettlementLandmarks+Trades.swift`.
- Layouts: Grown and Winding, Tangled Alleys, One Long Road, Rings (bent and broken in fantasy, clean later), Planned Grid
  (Modern and Future; a fantasy place asked for it gets the winding one). Roads carry their curve from step to step, lanes
  run into each other, old streets change their width, and the town's edge and wall are irregular.
- Water: a meandering river of varying width with a bridge at every crossing and landing stages; a coast with quay, harbor
  road, piers, boats, ships, cranes, goods and a breakwater with the lighthouse.
- Ground: slum quarter (cities, switch), parks with paths, ponds, flowers, benches and a pavilion (switch), graveyard by the
  temple or church, orchards, sheep and cattle pens (villages), vegetable gardens, avenues, willows and woods.
- Mills: watermill with its wheel on a river, windmills among the fields (with "Fields Around"), wind turbines later.
- 19 new places with title, offline names and texts in English, German and Thai; more house shapes per period. A park and a
  graveyard are rooms without a building.
- "Numbers on Buildings" off also leaves the number out of the room names.
- Stored terrain: `MapTerrainBuilding.shape` (key `k`, optional: sails, rotor, wheel, boat). Older versions draw a plain
  block. No Core Data or CloudKit change.
- Fantasy places now have 30 % more buildings than before, and every size has more important places.
- A Debug build of the layout takes about 0.06 s for a medium village, 0.7 s for a medium city and 1.7 s for a huge one.

Verified in the iPad Pro 11-inch simulator: wizard, switches, layout menu, saving with the on-device writer and with no AI,
the 3D table with sails, lighthouse, ship, boats and crane.

## Limits

- On the 3D table the numbers of the places lie on the ground under their buildings; only the market square's shows.
- The on-device writer left about half of a city's places (10) with the table texts in one run.
- Buildings are part of the terrain: the map editor cannot move, add or remove them.
- Room names and texts are written once. The picture of a village or city shows numbers (unless switched off), a
  landscape shows names.
- Piers, lanes, ponds and paths are part of the picture; only piers and the breakwater are raised a little on the table.
- Settlements of a landscape are medieval fantasy: the landscape wizard has no time period. Their houses on the
  landscape are still the small untextured ones.

## Not verified

- Private Cloud Compute writing, a large city on a real device (speed and frame rate on the table), a game with players,
  macOS/visionOS/tvOS UI, the German and Thai interface on screen.
