// @copyright André Trettin

import Foundation
import simd

/// Puts furniture into the rooms of a generated floor: beds along the walls of a bedroom, a table with chairs in a dining room,
/// pews in a nave. Pure and seeded like the layout, but with a random of its own, so the rooms do not depend on it.
///
/// A room is cut into squares of half a meter. The squares in front of a door stay free, a piece never takes more than a third of
/// the room, and none is put down that would cut the room in two: one can walk from every door to every other free square.
enum MapGeneratorFurnisher {
    /// How many pieces of a side of a room's square a half meter makes up.
    private static let divisions = 3
    private static let subMeters = MapGeneratorBuilder.cellMeters / Float(divisions)
    /// What each piece is smaller than the squares it takes, in meters, so that two neighbours do not touch.
    private static let margin: Float = 0.06
    /// A room is never filled more than this.
    private static let maximumCoverage = 0.35

    private struct Sub: Hashable, Comparable {
        var x: Int
        var y: Int

        static func < (lhs: Sub, rhs: Sub) -> Bool { (lhs.y, lhs.x) < (rhs.y, rhs.x) }
    }

    /// Where a piece stands.
    enum Mode {
        /// With its back to a wall.
        case wall
        /// Away from the walls, with room to walk around it.
        case center
        /// In rows across the room, with an aisle down the middle.
        case rows
        /// Next to a table that was put down.
        case aroundTable
        /// Lying on the floor in the middle of the room, under whatever stands there: takes no room away.
        case carpet

        /// Tables and rows first, chairs around them next, the walls last.
        var priority: Int {
            switch self {
            case .carpet: -1
            case .center, .rows: 0
            case .aroundTable: 1
            case .wall: 2
            }
        }
    }

    struct Item {
        var kind: MapFurnitureKind
        var count: ClosedRange<Int>
        /// The squares it takes, across and front to back, before it is turned.
        var width: Int
        var depth: Int
        var mode: Mode
        /// Whether it is tall enough to cover a window.
        var isTall = false
    }

    /// A piece that is down, in squares: its top left square and the size after the turn.
    private struct Block {
        var origin: Sub
        var width: Int
        var height: Int
        var rotation: Int
    }

    /// The furniture of every room of a floor, in meters. `offset` moves the floor to its place in the plan.
    static func furnish(
        floor: MapGeneratorFloor, story: Int, offset: SIMD2<Float>, settings: MapGeneratorSettings,
        ceilings: [Double], random: inout MapGeneratorRandom, kindsByArea: inout [UUID: [MapFurnitureKind]]
    ) -> [RoomScanPlan.Furniture] {
        // A cave has no straight walls to stand against.
        guard !floor.isCave else { return [] }
        var result: [RoomScanPlan.Furniture] = []
        for (index, area) in floor.areas.enumerated() {
            guard let kind = area.kind, !kind.profile.traits.contains(.stairs), !kind.profile.traits.contains(.wet) else { continue }
            var room = Set<Sub>()
            for cell in area.cells {
                for dy in 0..<divisions {
                    for dx in 0..<divisions {
                        room.insert(Sub(x: cell.x * divisions + dx, y: cell.y * divisions + dy))
                    }
                }
            }
            let ceiling = index < ceilings.count ? ceilings[index] : 2.6
            // `nil` for a kind of room that holds nothing.
            guard let placed = furnish(
                kind: kind, room: room, doorFronts: doorFronts(of: area, in: floor), windows: windowSquares(of: area, in: floor),
                ceiling: ceiling, story: story, offset: offset, settings: settings, random: &random
            ) else { continue }
            kindsByArea[area.id] = placed.map(\.kind)
            result += placed
        }
        return result
    }

    /// The furniture of one room of `kind` made of the squares `room`; `nil` for a kind of room that holds nothing.
    private static func furnish(
        kind: MapGeneratorKind, room: Set<Sub>, doorFronts: Set<Sub>, windows: Set<Sub>, ceiling: Double, story: Int,
        offset: SIMD2<Float>, settings: MapGeneratorSettings, random: inout MapGeneratorRandom
    ) -> [RoomScanPlan.Furniture]? {
        var items = settings.period == .fantasy
            ? withExtras(recipe(for: kind, squares: room.count, random: &random), for: kind)
            : periodRecipe(for: kind, period: settings.period, squares: room.count, random: &random)
        guard !items.isEmpty else { return nil }
        // First, so that they find their place before the walls are full.
        items = lights(for: kind, period: settings.period) + items
        var state = RoomState(room: room, doorFronts: doorFronts, windows: windows)
        var placed: [(item: Item, block: Block)] = []
        var tables: [Block] = []
        // The big pieces first, then what stands around the tables, then what stands against the walls.
        for item in items.sorted(by: { $0.mode.priority < $1.mode.priority }) {
            let wanted = random.int(item.count)
            guard wanted > 0 else { continue }
            var blocks: [Block] = []
            if item.mode == .carpet {
                blocks = putCarpet(item, state: state).map { [$0] } ?? []
            } else if item.mode == .aroundTable {
                blocks = putAroundTables(item, tables: tables, wanted: wanted, state: &state, random: &random)
            } else {
                // Every row of pews of one room is on the same rhythm, with an empty row between.
                let parity = item.mode == .rows ? random.int(0...1) : 0
                for _ in 0..<wanted {
                    guard let block = putDown(item, rowParity: parity, state: &state, random: &random) else { break }
                    blocks.append(block)
                }
            }
            for block in blocks {
                placed.append((item, block))
                if item.kind.isTable { tables.append(block) }
            }
        }
        // The materials have a random of their own, taken from the place and the room, so they never move a piece.
        let corner = (room.map(\.y).min() ?? 0) &* 1009 &+ (room.map(\.x).min() ?? 0)
        var materialRandom = MapGeneratorRandom(
            seed: settings.seed ^ 0x6D2B_79F5_A4C1_03E9 ^ UInt64(bitPattern: Int64(corner)) ^ (UInt64(bitPattern: Int64(story)) << 40)
        )
        let materials = MapGeneratorFurnitureMaterials(settings: settings, random: &materialRandom)
        // Whether anyone lit the room, with a random of its own as well.
        var lightRandom = MapGeneratorRandom(
            seed: settings.seed ^ 0x2545_F491_4F6C_DD1D ^ UInt64(bitPattern: Int64(corner)) ^ (UInt64(bitPattern: Int64(story)) << 40)
        )
        let isLit = lightRandom.chance(litShare(of: kind, condition: settings.condition))
        return placed.map { item, block in
            var made = furniture(
                of: item, block: block, story: story, offset: offset, ceiling: ceiling, settings: settings, random: &random,
                materials: materials, materialRandom: &materialRandom
            )
            made.isLit = isLit && item.kind.lightMeters != nil
            return made
        }
    }

    // MARK: - A room of any shape

    /// The furniture of one room of any shape: `outline` is the floor in meters, `doors` and `windows` are the line each takes
    /// along a wall, also in meters. The pieces stand in the same frame; they stand square to its axes. A shape no square fits
    /// in gets none.
    static func furnish(
        kind: MapGeneratorKind, outline: [SIMD2<Float>], doors: [(SIMD2<Float>, SIMD2<Float>)], windows: [(SIMD2<Float>, SIMD2<Float>)],
        ceiling: Double, settings: MapGeneratorSettings, random: inout MapGeneratorRandom
    ) -> [RoomScanPlan.Furniture] {
        guard outline.count >= 3 else { return [] }
        let low = outline.reduce(outline[0]) { pointwiseMin($0, $1) }
        let high = outline.reduce(outline[0]) { pointwiseMax($0, $1) }
        let columns = Int(((high.x - low.x) / subMeters).rounded(.up))
        let rows = Int(((high.y - low.y) / subMeters).rounded(.up))
        guard columns > 0, rows > 0 else { return [] }
        func center(of square: Sub) -> SIMD2<Float> {
            low + SIMD2(Float(square.x) + 0.5, Float(square.y) + 0.5) * subMeters
        }
        // Only squares that are whole inside the room count: all four corners must be in it.
        let reach = subMeters / 2 - 0.01
        let corners = [SIMD2<Float>(-reach, -reach), SIMD2(reach, -reach), SIMD2(reach, reach), SIMD2(-reach, reach)]
        var room = Set<Sub>()
        for y in 0..<rows {
            for x in 0..<columns {
                let middle = center(of: Sub(x: x, y: y))
                if corners.allSatisfy({ RoomScanGeometry.contains(outline, point: middle + $0) }) { room.insert(Sub(x: x, y: y)) }
            }
        }
        func squares(near lines: [(SIMD2<Float>, SIMD2<Float>)], within distance: Float) -> Set<Sub> {
            Set(room.filter { square in
                lines.contains { RoomScanGeometry.distance(from: center(of: square), toSegment: $0.0, $0.1) <= distance }
            })
        }
        return furnish(
            kind: kind, room: room,
            // The squares in front of a door, a meter deep.
            doorFronts: squares(near: doors, within: 0.8),
            windows: squares(near: windows, within: 0.5),
            ceiling: ceiling, story: 0, offset: low, settings: settings, random: &random
        ) ?? []
    }

    // MARK: - What a room holds

    private static func recipe(for kind: MapGeneratorKind, squares: Int, random: inout MapGeneratorRandom) -> [Item] {
        func bed(_ count: ClosedRange<Int>) -> Item { Item(kind: .bed, count: count, width: 2, depth: 4, mode: .wall) }
        func doubleBed() -> Item { Item(kind: .doubleBed, count: 1...1, width: 3, depth: 4, mode: .wall) }
        func canopyBed() -> Item { Item(kind: .canopyBed, count: 1...1, width: 3, depth: 4, mode: .wall, isTall: true) }
        func childBed(_ count: ClosedRange<Int>) -> Item { Item(kind: .childBed, count: count, width: 2, depth: 3, mode: .wall) }
        func cradle(_ count: ClosedRange<Int>) -> Item { Item(kind: .cradle, count: count, width: 1, depth: 2, mode: .wall) }
        /// A bed for one that the random chooses from `kinds`; the same size for all of them.
        func sleeper(_ count: ClosedRange<Int>, _ kinds: [MapFurnitureKind]) -> Item {
            let chosen = random.pick(kinds) ?? .bed
            return Item(kind: chosen, count: chosen == .bunkBed ? max(1, count.lowerBound / 2)...max(1, count.upperBound / 2) : count, width: 2, depth: 4, mode: .wall, isTall: chosen == .bunkBed)
        }
        /// One bed that the random chooses from `kinds`; a double or canopy bed is wider.
        func bedChoice(_ kinds: [MapFurnitureKind]) -> Item {
            switch random.pick(kinds) ?? .bed {
            case .doubleBed: doubleBed()
            case .canopyBed: canopyBed()
            case let other: Item(kind: other, count: 1...1, width: 2, depth: 4, mode: .wall)
            }
        }
        func chest(_ count: ClosedRange<Int>) -> Item {
            // Most are plain chests, some are a small box or a big one.
            switch random.pick([MapFurnitureKind.chest, .chest, .coffer, .largeChest]) ?? .chest {
            case .coffer: Item(kind: .coffer, count: count, width: 1, depth: 1, mode: .wall)
            case .largeChest: Item(kind: .largeChest, count: count, width: 3, depth: 1, mode: .wall)
            default: Item(kind: .chest, count: count, width: 2, depth: 1, mode: .wall)
            }
        }
        func largeChest(_ count: ClosedRange<Int>) -> Item { Item(kind: .largeChest, count: count, width: 3, depth: 1, mode: .wall) }
        func crate(_ count: ClosedRange<Int>) -> Item { Item(kind: .crate, count: count, width: 1, depth: 1, mode: .wall) }
        func keg(_ count: ClosedRange<Int>) -> Item { Item(kind: .keg, count: count, width: 1, depth: 1, mode: .wall) }
        func largeBarrel(_ count: ClosedRange<Int>) -> Item { Item(kind: .largeBarrel, count: count, width: 2, depth: 2, mode: .wall) }
        func stools(_ count: ClosedRange<Int>) -> Item { Item(kind: .stool, count: count, width: 1, depth: 1, mode: .aroundTable) }
        func armchair(_ count: ClosedRange<Int>) -> Item { Item(kind: .armchair, count: count, width: 2, depth: 2, mode: .wall) }
        func smallTable(_ count: ClosedRange<Int>) -> Item { Item(kind: .smallTable, count: count, width: 2, depth: 2, mode: .wall) }
        func longTable(width: Int = 6) -> Item { Item(kind: .longTable, count: 1...1, width: width, depth: 2, mode: .center) }
        func desk(_ count: ClosedRange<Int>) -> Item { Item(kind: .desk, count: count, width: 3, depth: 2, mode: .wall) }
        func wardrobe(_ count: ClosedRange<Int>) -> Item { Item(kind: .wardrobe, count: count, width: 2, depth: 1, mode: .wall, isTall: true) }
        func dresser(_ count: ClosedRange<Int>) -> Item { Item(kind: .dresser, count: count, width: 2, depth: 1, mode: .wall) }
        /// A wardrobe, a dresser or a plain cupboard for a room to sleep or live in.
        func bedroomCupboard(_ count: ClosedRange<Int>) -> Item {
            switch random.pick([MapFurnitureKind.cupboard, .wardrobe, .dresser]) ?? .cupboard {
            case .wardrobe: wardrobe(count)
            case .dresser: dresser(count)
            default: Item(kind: .cupboard, count: count, width: 2, depth: 1, mode: .wall, isTall: true)
            }
        }
        func weaponRack(_ count: ClosedRange<Int>) -> Item { Item(kind: .weaponRack, count: count, width: 3, depth: 1, mode: .wall, isTall: true) }
        func bookcase(_ count: ClosedRange<Int>) -> Item { Item(kind: .bookcase, count: count, width: 2, depth: 1, mode: .wall, isTall: true) }
        func counter(_ count: ClosedRange<Int>) -> Item { Item(kind: .counter, count: count, width: 4, depth: 1, mode: .wall, isTall: true) }
        func barrel(_ count: ClosedRange<Int>) -> Item { Item(kind: .barrel, count: count, width: 1, depth: 1, mode: .wall) }
        func table(_ count: ClosedRange<Int>, width: Int = 3, depth: Int = 2) -> Item { Item(kind: .table, count: count, width: width, depth: depth, mode: .center) }
        func workbench(_ count: ClosedRange<Int>) -> Item { Item(kind: .workbench, count: count, width: 3, depth: 2, mode: .wall) }
        func roundTable(_ count: ClosedRange<Int>) -> Item {
            // Now and then a small one.
            Item(kind: random.chance(0.3) ? .smallRoundTable : .roundTable, count: count, width: 2, depth: 2, mode: .center)
        }
        func chairs(_ count: ClosedRange<Int>) -> Item { Item(kind: .chair, count: count, width: 1, depth: 1, mode: .aroundTable) }
        func benches(_ count: ClosedRange<Int>) -> Item { Item(kind: .bench, count: count, width: 3, depth: 1, mode: .aroundTable) }
        func wallBench(_ count: ClosedRange<Int>) -> Item { Item(kind: .bench, count: count, width: 3, depth: 1, mode: .wall) }
        func pews(_ count: ClosedRange<Int>) -> Item { Item(kind: .bench, count: count, width: 3, depth: 1, mode: .rows) }
        func altar() -> Item { Item(kind: .altar, count: 1...1, width: 3, depth: 2, mode: .wall) }
        func sarcophagus(_ count: ClosedRange<Int>, mode: Mode) -> Item { Item(kind: .sarcophagus, count: count, width: 2, depth: 4, mode: mode) }
        func carpet(width: Int = 5, depth: Int = 4) -> Item {
            // Mostly a rectangular carpet; now and then a round one or the hide of an animal.
            switch random.int(0...9) {
            case 0, 1: return Item(kind: .roundCarpet, count: 1...1, width: min(width, depth), depth: min(width, depth), mode: .carpet)
            case 2: return Item(kind: .furRug, count: 1...1, width: max(2, width / 2 + 1), depth: max(2, depth / 2 + 1), mode: .carpet)
            default: return Item(kind: .carpet, count: 1...1, width: width, depth: depth, mode: .carpet)
            }
        }
        func runner(width: Int, depth: Int = 2) -> Item { Item(kind: .runner, count: 1...1, width: width, depth: depth, mode: .carpet) }
        func cupboard(_ count: ClosedRange<Int>) -> Item { Item(kind: .cupboard, count: count, width: 2, depth: 1, mode: .wall, isTall: true) }
        func shelf(_ count: ClosedRange<Int>) -> Item {
            // A shelf on the floor or a board on the wall.
            let hangs = random.chance(0.4)
            return Item(kind: hangs ? .wallShelf : .shelf, count: count, width: 2, depth: 1, mode: .wall, isTall: true)
        }
        func fireplace() -> Item { Item(kind: .fireplace, count: 1...1, width: 3, depth: 2, mode: .wall, isTall: true) }
        func stove() -> Item { Item(kind: .stove, count: 1...1, width: 2, depth: 2, mode: .wall) }
        func cauldron() -> Item { Item(kind: .cauldron, count: 1...1, width: 2, depth: 2, mode: .center) }
        func washstand(_ count: ClosedRange<Int>) -> Item { Item(kind: .washstand, count: count, width: 1, depth: 1, mode: .wall) }
        func toilet(_ count: ClosedRange<Int>) -> Item { Item(kind: .toilet, count: count, width: 1, depth: 1, mode: .wall) }
        func bathtub(_ count: ClosedRange<Int>) -> Item { Item(kind: .bathtub, count: count, width: 4, depth: 2, mode: .wall) }
        func beds(_ kinds: [MapFurnitureKind] = [.bed]) -> Item { sleeper(max(2, squares / 18)...max(2, squares / 14), kinds) }

        switch kind {
        case .commonRoom: return [table(2...3, width: 5), benches(4...8), stools(0...3), counter(1...1), barrel(0...1), keg(1...2), fireplace(), shelf(0...1)]
        case .kitchen: return [table(1...1), stools(0...2), counter(1...2), barrel(1...2), crate(0...1), chest(0...1), stove(), cupboard(1...2), shelf(0...1)]
        case .pantry: return [barrel(1...3), keg(0...2), crate(1...2), chest(1...2), shelf(1...3), cupboard(0...1)]
        case .cellar: return [barrel(2...4), largeBarrel(0...1), keg(0...2), crate(0...2), chest(1...2)]
        case .storeroom: return [chest(2...3), crate(1...3), barrel(2...4), shelf(0...2)]
        case .guestRoom: return [carpet(width: 4, depth: 3), random.chance(0.4) ? doubleBed() : bed(1...2), chest(1...1), bedroomCupboard(0...1)]
        case .bedroom: return [carpet(width: 4, depth: 3), bedChoice([.bed, .bed, .doubleBed]), childBed(0...1), cradle(0...1), chest(1...1), bedroomCupboard(0...1)]
        case .masterBedroom: return [carpet(), bedChoice([.canopyBed, .doubleBed]), chest(1...2), bookcase(1...1), table(1...1), chairs(1...2), armchair(0...1), wardrobe(1...1), dresser(0...1), fireplace()]
        case .livingRoom: return [carpet(), roundTable(1...1), chairs(2...3), armchair(1...2), smallTable(0...1), bookcase(1...2), wallBench(0...1), fireplace()]
        case .diningRoom: return [carpet(width: 7, depth: 4), random.chance(0.4) ? longTable() : table(1...1, width: 5), chairs(6...8), counter(1...1), cupboard(1...1), dresser(0...1)]
        case .study: return [carpet(width: 4, depth: 3), random.chance(0.5) ? desk(1...1) : table(1...1), chairs(1...1), armchair(0...1), bookcase(2...3), chest(0...1), shelf(0...1)]
        case .washroom: return [bathtub(1...1), washstand(1...2), toilet(1...2), barrel(0...1)]
        case .stable: return [chest(0...1), crate(0...2), barrel(1...2)]
        case .workshop: return [workbench(2...2), chest(1...1), barrel(1...1), shelf(1...2)]
        case .shopFloor: return [counter(1...1), shelf(2...3), cupboard(0...1), barrel(1...2), chest(1...1)]
        case .backRoom: return [table(1...1), chairs(1...2), chest(2...3), barrel(1...2)]
        case .countingRoom: return [table(1...1), chairs(2...2), chest(2...2), bookcase(1...1)]
        case .servantsQuarters: return [beds([.bed, .strawSack]), chest(1...1), bedroomCupboard(1...1)]
        case .nave: return [pews(6...10)]
        case .sanctuary: return [carpet(width: 5, depth: 3), altar()]
        case .sacristy: return [chest(2...2), bookcase(1...1), workbench(1...1), cupboard(1...2)]
        case .chapel: return [altar(), pews(2...4)]
        case .acolyteCell: return [sleeper(1...1, [.bed, .strawSack]), chest(0...1)]
        case .reliquary: return [altar(), chest(1...2)]
        case .refectory: return [table(2...3, width: 5), benches(4...8), fireplace()]
        case .readingHall: return [carpet(width: 6, depth: 4), table(2...3, width: 4), chairs(4...6), bookcase(3...5)]
        case .archive: return [bookcase(4...6), table(1...1), chairs(1...2)]
        case .scriptorium: return [table(2...3), chairs(2...4), bookcase(2...3)]
        case .gatehouse: return [table(1...1), chairs(2...2), chest(1...1)]
        case .guardRoom: return [table(1...1), chairs(1...2), stools(0...2), weaponRack(0...1), chest(1...1), sleeper(0...1, [.bed, .strawSack])]
        case .barracks: return [beds([.bed, .bunkBed, .bunkBed]), weaponRack(0...2), chest(1...2)]
        case .armory: return [weaponRack(2...3), shelf(1...3), chest(1...2), barrel(1...1)]
        case .greatHall: return [carpet(width: 8, depth: 5), table(2...2, width: 6), benches(4...8), Item(kind: .throne, count: 1...1, width: 2, depth: 2, mode: .wall), fireplace()]
        case .prisonCell: return [sleeper(1...1, [.strawSack, .strawSack, .bed]), barrel(0...1)]
        case .jailerOffice: return [table(1...1), chairs(1...2), chest(1...1), bookcase(1...1)]
        case .interrogationRoom: return [table(1...1), chairs(2...2), chest(1...1)]
        case .warRoom: return [carpet(width: 6, depth: 4), table(1...1, width: 4), chairs(4...6), bookcase(1...1)]
        case .treasury: return [chest(2...4), largeChest(1...2)]
        case .vault: return [chest(2...3), largeChest(1...2)]
        case .hoard: return [chest(2...3), largeChest(1...2)]
        case .officerQuarters: return [carpet(width: 4, depth: 3), bedChoice([.bed, .doubleBed]), chest(1...1), desk(1...1), chairs(1...1), bedroomCupboard(0...1)]
        case .antechamber: return [wallBench(1...2), chest(0...1)]
        case .burialChamber: return [sarcophagus(1...3, mode: .wall)]
        case .sarcophagusChamber: return [sarcophagus(1...1, mode: .center)]
        case .embalmingRoom: return [workbench(2...2), barrel(1...1), chest(0...1)]
        case .minerQuarters: return [beds([.strawSack, .hammock]), chest(1...1)]
        case .oreChamber: return [barrel(0...1), chest(0...1)]
        case .toolStore: return [bookcase(2...2), crate(0...2), barrel(1...2), chest(1...1)]
        case .smugglersStash: return [chest(2...4), crate(1...3), barrel(1...3), keg(0...2)]
        case .laboratory: return [workbench(2...2), bookcase(2...2), chest(1...1), barrel(1...2), cauldron()]
        case .leaderChamber: return [carpet(width: 5, depth: 3), Item(kind: .throne, count: 1...1, width: 2, depth: 2, mode: .wall), table(1...1), chairs(2...2), bedChoice([.bed, .doubleBed, .canopyBed]), chest(2...2)]
        case .lookout: return [chest(1...1)]
        case .terrace: return [roundTable(1...2), chairs(3...5)]
        case .shrineChamber: return [altar()]
        case .chamber: return [chest(0...1)]
        case .sealedChamber: return [chest(1...3), sarcophagus(0...1, mode: .wall), barrel(0...1)]
        default: return []
        }
    }

    // MARK: - The room's squares

    /// What is down so far in one room, and what has to stay free.
    private struct RoomState {
        var room: Set<Sub>
        /// The squares in front of the doors of the room: a meter deep.
        var doorFronts: Set<Sub>
        /// The squares along the windows.
        var windows: Set<Sub>
        var occupied: Set<Sub> = []

        init(room: Set<Sub>, doorFronts: Set<Sub>, windows: Set<Sub>) {
            self.room = room
            self.doorFronts = doorFronts
            self.windows = windows
        }

        var coverageLimit: Int { Int(Double(room.count) * MapGeneratorFurnisher.maximumCoverage) }

        func isFree(_ square: Sub) -> Bool {
            room.contains(square) && !occupied.contains(square) && !doorFronts.contains(square)
        }

        /// Whether one can still walk from every door to every free square, with `extra` taken as well.
        func staysOpen(taking extra: Set<Sub>) -> Bool {
            let walkable = room.subtracting(occupied).subtracting(extra)
            let starts = doorFronts.intersection(walkable)
            guard let start = starts.min() else { return true }
            var seen: Set<Sub> = [start]
            var queue = [start]
            var head = 0
            while head < queue.count {
                let current = queue[head]
                head += 1
                // The four neighbours, written out: an array of tuples made here for every square is slow, and with many rooms
                // generated at once the runtime's type cache becomes the bottleneck.
                let right = Sub(x: current.x + 1, y: current.y)
                let left = Sub(x: current.x - 1, y: current.y)
                let below = Sub(x: current.x, y: current.y + 1)
                let above = Sub(x: current.x, y: current.y - 1)
                if walkable.contains(right), seen.insert(right).inserted { queue.append(right) }
                if walkable.contains(left), seen.insert(left).inserted { queue.append(left) }
                if walkable.contains(below), seen.insert(below).inserted { queue.append(below) }
                if walkable.contains(above), seen.insert(above).inserted { queue.append(above) }
            }
            return starts.isSubset(of: seen) && seen.count * 100 >= walkable.count * 85
        }
    }

    private static func doorFronts(of area: MapGeneratorArea, in floor: MapGeneratorFloor) -> Set<Sub> {
        var result = Set<Sub>()
        for cell in area.cells {
            for side in MapGeneratorSide.allCases {
                let edge = MapGeneratorEdge(cell: cell, side: side)
                guard floor.doors[edge] != nil || floor.entranceEdge == edge else { continue }
                // Three squares along the door, two deep.
                for along in 0..<divisions {
                    for depth in 0..<2 {
                        result.insert(square(of: cell, side: side, along: along, depth: depth))
                    }
                }
            }
        }
        return result
    }

    private static func windowSquares(of area: MapGeneratorArea, in floor: MapGeneratorFloor) -> Set<Sub> {
        var result = Set<Sub>()
        for cell in area.cells {
            for side in MapGeneratorSide.allCases where floor.windows.contains(MapGeneratorEdge(cell: cell, side: side)) {
                for along in 0..<divisions {
                    result.insert(square(of: cell, side: side, along: along, depth: 0))
                }
            }
        }
        return result
    }

    /// The square of `cell` that lies `depth` squares in from its edge on `side`, `along` squares from the edge's start.
    private static func square(of cell: MapGeneratorCell, side: MapGeneratorSide, along: Int, depth: Int) -> Sub {
        let baseX = cell.x * divisions
        let baseY = cell.y * divisions
        switch side {
        case .north: return Sub(x: baseX + along, y: baseY + depth)
        case .south: return Sub(x: baseX + along, y: baseY + divisions - 1 - depth)
        case .west: return Sub(x: baseX + depth, y: baseY + along)
        case .east: return Sub(x: baseX + divisions - 1 - depth, y: baseY + along)
        }
    }

    // MARK: - Putting pieces down

    private static func squares(of block: Block) -> [Sub] {
        (block.origin.y..<(block.origin.y + block.height)).flatMap { y in
            (block.origin.x..<(block.origin.x + block.width)).map { x in Sub(x: x, y: y) }
        }
    }

    /// Whether every square of `block` is free. Looks square by square without making a list: every position of every piece of every
    /// room is tried, so this is where the generator spends its time.
    private static func isFree(_ block: Block, in state: RoomState) -> Bool {
        // Plain counting loops: a `for` over a range goes through the generic collection code in an unoptimized build, which asks
        // the runtime for type metadata under one lock, so tests that generate many places at once wait on each other.
        var y = block.origin.y
        while y < block.origin.y + block.height {
            var x = block.origin.x
            while x < block.origin.x + block.width {
                if !state.isFree(Sub(x: x, y: y)) { return false }
                x += 1
            }
            y += 1
        }
        return true
    }

    private static func size(of item: Item, rotation: Int) -> (width: Int, height: Int) {
        rotation % 2 == 0 ? (item.width, item.depth) : (item.depth, item.width)
    }

    /// The squares behind a piece: the wall it stands against. A piece turned by `rotation` has its back at the top (0), the
    /// right (1), the bottom (2) or the left (3).
    private static func backSquares(of block: Block) -> [Sub] {
        let minX = block.origin.x
        let minY = block.origin.y
        switch block.rotation % 4 {
        case 0: return (0..<block.width).map { Sub(x: minX + $0, y: minY - 1) }
        case 1: return (0..<block.height).map { Sub(x: minX + block.width, y: minY + $0) }
        case 2: return (0..<block.width).map { Sub(x: minX + $0, y: minY + block.height) }
        default: return (0..<block.height).map { Sub(x: minX - 1, y: minY + $0) }
        }
    }

    private static func ring(of block: Block) -> [Sub] {
        var result: [Sub] = []
        for y in (block.origin.y - 1)...(block.origin.y + block.height) {
            for x in (block.origin.x - 1)...(block.origin.x + block.width) {
                let isInside = x >= block.origin.x && x < block.origin.x + block.width && y >= block.origin.y && y < block.origin.y + block.height
                if !isInside { result.append(Sub(x: x, y: y)) }
            }
        }
        return result
    }

    /// Every place a piece fits, in the order of the room from top left to bottom right.
    private static func candidates(for item: Item, state: RoomState, rowParity: Int = 0) -> [Block] {
        guard let minX = state.room.map(\.x).min(), let maxX = state.room.map(\.x).max(),
              let minY = state.room.map(\.y).min(), let maxY = state.room.map(\.y).max() else { return [] }
        let middle = (minX + maxX) / 2
        var result: [Block] = []
        // Rows of pews all face one way.
        let rotations = item.mode == .rows ? [0] : [0, 1, 2, 3]
        for rotation in rotations {
            let (width, height) = size(of: item, rotation: rotation)
            guard width <= maxX - minX + 1, height <= maxY - minY + 1 else { continue }
            for y in minY...(maxY - height + 1) {
                for x in minX...(maxX - width + 1) {
                    let block = Block(origin: Sub(x: x, y: y), width: width, height: height, rotation: rotation)
                    guard isFree(block, in: state) else { continue }
                    switch item.mode {
                    case .wall:
                        guard backSquares(of: block).allSatisfy({ !state.room.contains($0) }) else { continue }
                        if item.isTall, !state.windows.isDisjoint(with: squares(of: block)) { continue }
                    case .center:
                        guard ring(of: block).allSatisfy({ state.room.contains($0) && !state.occupied.contains($0) }) else { continue }
                    case .rows:
                        // A meter from the walls at the top and bottom, and an aisle down the middle.
                        guard (y - minY) % 2 == rowParity, y - minY >= 2, maxY - (y + height - 1) >= 2,
                              !(x...(x + width - 1)).contains(middle) else { continue }
                    case .aroundTable, .carpet:
                        continue
                    }
                    result.append(block)
                }
            }
        }
        return result
    }

    private static func take(_ block: Block, state: inout RoomState) -> Bool {
        let covered = Set(squares(of: block))
        guard state.occupied.count + covered.count <= state.coverageLimit, state.staysOpen(taking: covered) else { return false }
        state.occupied.formUnion(covered)
        return true
    }

    /// Puts one piece down at a place chosen by the random; `nil` when it fits nowhere.
    private static func putDown(_ item: Item, rowParity: Int, state: inout RoomState, random: inout MapGeneratorRandom) -> Block? {
        var options = candidates(for: item, state: state, rowParity: rowParity)
        if item.mode == .center, let minX = state.room.map(\.x).min(), let maxX = state.room.map(\.x).max(),
           let minY = state.room.map(\.y).min(), let maxY = state.room.map(\.y).max() {
            // A table stands near the middle of the room.
            let centerX = Double(minX + maxX) / 2
            let centerY = Double(minY + maxY) / 2
            func distance(_ block: Block) -> Double {
                let x = Double(block.origin.x) + Double(block.width) / 2 - centerX
                let y = Double(block.origin.y) + Double(block.height) / 2 - centerY
                return x * x + y * y
            }
            options.sort { distance($0) < distance($1) }
            options = Array(options.prefix(6))
        }
        if item.mode == .rows {
            // Pews go to the row that has the fewest so far, the rows spread over the room.
            func used(_ block: Block) -> Int {
                (block.origin.y..<(block.origin.y + block.height)).reduce(0) { total, y in total + state.occupied.count { $0.y == y } }
            }
            // Within a row they start at the aisle and go out to the walls.
            let middle = Double((state.room.map(\.x).min() ?? 0) + (state.room.map(\.x).max() ?? 0)) / 2
            func key(_ block: Block) -> (Int, Double, Int) {
                (used(block), abs(Double(block.origin.x) + Double(block.width) / 2 - middle), block.origin.y)
            }
            options.sort { key($0) < key($1) }
        }
        // Pews take the first place of that order; everything else goes where the random says.
        var attempts = 0
        while !options.isEmpty, attempts < 8 {
            attempts += 1
            let index = item.mode == .rows ? 0 : random.int(0...(options.count - 1))
            let block = options.remove(at: index)
            if take(block, state: &state) { return block }
        }
        return nil
    }

    /// The carpet lies at the middle of the room, as large as the room allows up to its size, and takes no squares: tables and
    /// chairs stand on it.
    private static func putCarpet(_ item: Item, state: RoomState) -> Block? {
        guard let minX = state.room.map(\.x).min(), let maxX = state.room.map(\.x).max(),
              let minY = state.room.map(\.y).min(), let maxY = state.room.map(\.y).max() else { return nil }
        let centerX = Double(minX + maxX) / 2
        let centerY = Double(minY + maxY) / 2
        var best: (block: Block, distance: Double)?
        for rotation in [0, 1] {
            let (width, height) = size(of: item, rotation: rotation)
            guard width <= maxX - minX - 1, height <= maxY - minY - 1 else { continue }
            for y in minY...(maxY - height + 1) {
                for x in minX...(maxX - width + 1) {
                    let block = Block(origin: Sub(x: x, y: y), width: width, height: height, rotation: rotation)
                    guard squares(of: block).allSatisfy({ state.room.contains($0) && !state.doorFronts.contains($0) }) else { continue }
                    let dx = Double(x) + Double(width) / 2 - centerX
                    let dy = Double(y) + Double(height) / 2 - centerY
                    let distance = dx * dx + dy * dy
                    if best == nil || distance < best!.distance { best = (block, distance) }
                }
            }
        }
        return best?.block
    }

    /// Chairs or benches next to the tables, spread over their sides.
    private static func putAroundTables(_ item: Item, tables: [Block], wanted: Int, state: inout RoomState, random: inout MapGeneratorRandom) -> [Block] {
        var options: [Block] = []
        for table in tables {
            let minX = table.origin.x
            let minY = table.origin.y
            // The side a piece sits on decides its turn: its back is away from the table.
            for rotation in 0..<4 {
                let (width, height) = size(of: item, rotation: rotation)
                switch rotation {
                case 0:
                    for x in stride(from: minX, through: minX + table.width - width, by: width) { options.append(Block(origin: Sub(x: x, y: minY - height), width: width, height: height, rotation: 0)) }
                case 2:
                    for x in stride(from: minX, through: minX + table.width - width, by: width) { options.append(Block(origin: Sub(x: x, y: minY + table.height), width: width, height: height, rotation: 2)) }
                case 1:
                    for y in stride(from: minY, through: minY + table.height - height, by: height) { options.append(Block(origin: Sub(x: minX + table.width, y: y), width: width, height: height, rotation: 1)) }
                default:
                    for y in stride(from: minY, through: minY + table.height - height, by: height) { options.append(Block(origin: Sub(x: minX - width, y: y), width: width, height: height, rotation: 3)) }
                }
            }
        }
        // A chair at the end of a table is as good as one at its side: shuffle.
        var shuffled: [Block] = []
        while !options.isEmpty { shuffled.append(options.remove(at: random.int(0...(options.count - 1)))) }
        var result: [Block] = []
        for block in shuffled where result.count < wanted {
            guard squares(of: block).allSatisfy(state.isFree), take(block, state: &state) else { continue }
            result.append(block)
        }
        return result
    }

    // MARK: - The finished piece

    private static func furniture(
        of item: Item, block: Block, story: Int, offset: SIMD2<Float>, ceiling: Double,
        settings: MapGeneratorSettings, random: inout MapGeneratorRandom,
        materials: MapGeneratorFurnitureMaterials, materialRandom: inout MapGeneratorRandom
    ) -> RoomScanPlan.Furniture {
        let center = SIMD2<Float>(Float(block.origin.x) + Float(block.width) / 2, Float(block.origin.y) + Float(block.height) / 2) * subMeters + offset
        let id = random.uuid()
        // It never stands higher than the room lets it.
        let height = item.kind.isFlat ? Float(item.kind.nominalSize.height) : max(0.3, min(Float(item.kind.nominalSize.height), Float(ceiling) - 0.3))
        return RoomScanPlan.Furniture(
            id: id,
            kind: item.kind,
            story: story,
            center: center,
            width: Float(item.width) * subMeters - margin,
            depth: Float(item.depth) * subMeters - margin,
            angle: Float(block.rotation) * .pi / 2,
            height: height,
            texture: MapGeneratorFloorTexture.furnitureTexture(of: item.kind, settings: settings, materials: materials, random: &materialRandom)
        )
    }
}

/// What the furniture of one room is made of: the wood most of its pieces share, so a room looks of one piece, and the stone and
/// the metal of its fireplace, its altar or its pots. A piece keeps to these most of the time and departs from them now and then.
struct MapGeneratorFurnitureMaterials: Sendable {
    var wood: MapGeneratorFloorTexture
    var stone: MapGeneratorFloorTexture

    /// Every wood a piece may be made of, from light to dark.
    static let woods: [MapGeneratorFloorTexture] = [.lightWood, .planks, .parquet, .darkWood]

    /// Whether the place is one of fine furniture: dark wood and polished stone.
    static func isFine(_ settings: MapGeneratorSettings) -> Bool {
        settings.purpose == .manor || settings.purpose == .library || settings.purpose == .temple
    }

    init(settings: MapGeneratorSettings, random: inout MapGeneratorRandom) {
        let fine = Self.isFine(settings)
        let woods: [(MapGeneratorFloorTexture, Double)] = fine
            ? [(.darkWood, 3), (.parquet, 2), (.planks, 1)]
            : [(.planks, 3), (.lightWood, 2), (.darkWood, 1)]
        wood = Self.pick(woods, random: &random)
        let stones: [(MapGeneratorFloorTexture, Double)] = fine
            ? [(.marble, 3), (.flagstones, 1)]
            : [(.stoneBlocks, 2), (.flagstones, 2), (.marble, 1)]
        stone = Self.pick(stones, random: &random)
    }

    /// One of the options, by weight.
    static func pick(_ options: [(MapGeneratorFloorTexture, Double)], random: inout MapGeneratorRandom) -> MapGeneratorFloorTexture {
        let index = random.weightedIndex(options.map(\.1)) ?? 0
        return options[index].0
    }

    /// The wood of a piece: the room's wood, or now and then another one.
    func wood(random: inout MapGeneratorRandom) -> MapGeneratorFloorTexture {
        random.chance(0.2) ? (random.pick(Self.woods) ?? wood) : wood
    }
}

extension MapGeneratorFloorTexture {
    /// What a piece of furniture is made of. A room has one wood and one stone (`materials`), and a piece takes them most of the
    /// time: wood for beds, tables, chairs and cases, stone for what stands in a temple or holds the dead, iron or copper for pots
    /// and stoves. Now and then a piece is made of something else that fits it, an iron-bound chest or a table of another wood.
    static func furnitureTexture(
        of kind: MapFurnitureKind, settings: MapGeneratorSettings, materials: MapGeneratorFurnitureMaterials, random: inout MapGeneratorRandom
    ) -> MapGeneratorFloorTexture {
        let fine = MapGeneratorFurnitureMaterials.isFine(settings)
        if settings.period != .fantasy {
            return MapGeneratorFurnitureMaterials.periodTexture(of: kind, isFuture: settings.period == .future, wood: materials.wood)
        }
        switch kind {
        case .anvil, .cage, .brazier, .grindstone:
            return kind == .grindstone ? .stoneBlocks : .ironPlate
        case .forge, .well, .statue, .pillar:
            return materials.stone
        case .candelabrum:
            return .copper
        case .hayBale:
            return .sand
        case .altar, .sarcophagus:
            return random.chance(0.25) ? MapGeneratorFurnitureMaterials.pick([(.marble, 2), (.stoneBlocks, 1), (.flagstones, 1)], random: &random) : materials.stone
        case .carpet, .roundCarpet, .runner, .furRug, .hammock:
            return .carpet
        case .strawSack:
            return .sand
        case .fireplace:
            return MapGeneratorFurnitureMaterials.pick(fine ? [(.stoneBlocks, 2), (.marble, 2), (.brick, 1)] : [(.stoneBlocks, 3), (.brick, 2), (.flagstones, 1)], random: &random)
        case .stove:
            return MapGeneratorFurnitureMaterials.pick([(.ironPlate, 3), (.steel, 1), (.brick, 1)], random: &random)
        case .cauldron:
            return MapGeneratorFurnitureMaterials.pick([(.ironPlate, 3), (.copper, 2), (.steel, 1)], random: &random)
        case .washstand:
            return MapGeneratorFurnitureMaterials.pick([(.marble, 2), (.tiles, 2), (.flagstones, 1)], random: &random)
        case .toilet:
            return MapGeneratorFurnitureMaterials.pick([(.marble, 2), (.tiles, 2), (.flagstones, 1)], random: &random)
        case .bathtub:
            return MapGeneratorFurnitureMaterials.pick([(.marble, 2), (.copper, 2), (.tiles, 1)], random: &random)
        case .chest, .coffer, .largeChest:
            // An iron-bound chest is as common as a wooden one in a plain place.
            return random.chance(fine ? 0.15 : 0.25) ? .ironPlate : materials.wood(random: &random)
        case .crate:
            return MapGeneratorFurnitureMaterials.pick([(.planks, 3), (.lightWood, 2)], random: &random)
        case .barrel, .keg, .largeBarrel:
            return MapGeneratorFurnitureMaterials.pick([(.planks, 2), (.lightWood, 2), (.darkWood, 1)], random: &random)
        case .throne:
            return MapGeneratorFurnitureMaterials.pick(fine ? [(.marble, 2), (.darkWood, 2), (.parquet, 1)] : [(.darkWood, 2), (.parquet, 1), (.lightWood, 1)], random: &random)
        case .counter:
            return fine && random.chance(0.25) ? materials.stone : materials.wood(random: &random)
        case .cradle, .childBed:
            return random.chance(0.6) ? .lightWood : materials.wood(random: &random)
        case .weaponRack, .workbench:
            return random.chance(0.7) ? .planks : materials.wood(random: &random)
        default:
            return materials.wood(random: &random)
        }
    }
}
