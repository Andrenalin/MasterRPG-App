// @copyright André Trettin

import CoreGraphics
import Foundation

// The open ground: parks, the graveyard, the market square, fields, orchards, animal pens, gardens, windmills and trees.
extension MapSettlementBuilder {
    // MARK: - Choosing ground

    /// Sets the ground of the crowded quarter and of the parks aside, before the lanes are laid around them.
    mutating func chooseQuarters() {
        if settings.hasSlumQuarter {
            let radius: Double = switch settings.size {
            case .small: 42
            case .medium: 55
            case .large: 66
            case .huge: 78
            }
            if let ground = quarter(radius: radius * meter, at: 0.55...0.8, corners: 14, offRoads: false) {
                slum = ground
                result.areas.append(MapSettlement.Area(kind: .slum, outline: ground))
            }
        }
        guard settings.hasParks else { return }
        let cityParks = switch settings.size {
        case .small: 1
        case .medium: 2
        case .large: 3
        case .huge: 4
        }
        let count = isCity ? cityParks : 1
        for _ in 0..<count {
            let radius = random.double(isCity ? 24...36 : 13...18) * meter
            guard let ground = quarter(radius: radius, at: 0.25...0.95, corners: 14, offRoads: true) else { continue }
            parks.append(ground)
        }
    }

    /// An irregular round piece of dry ground, clear of the market square, other quarters and, with `offRoads`, the roads.
    private mutating func quarter(radius: Double, at distance: ClosedRange<Double>, corners: Int, offRoads: Bool) -> [CGPoint]? {
        for attempt in 0..<300 {
            // Smaller when the large one finds no room.
            let size = radius * (attempt < 150 ? 1 : 0.75)
            let angle = random.double(0...(2 * .pi))
            let share = random.double(distance) * edge(angle)
            let point = CGPoint(x: center.x + cos(angle) * radiusX * share, y: center.y + sin(angle) * radiusY * share)
            guard isOnCanvas(point, margin: size * 1.1),
                  hypot(point.x - center.x, point.y - center.y) > squareRadius * 1.3 + size + 8 * meter,
                  !isWet(point, margin: size * 1.15),
                  !offRoads || !roads.covers(point, margin: size + 2 * meter) else { continue }
            let apart = (parks + (slum.isEmpty ? [] : [slum])).allSatisfy { other in
                let middle = MapSettlementGeometry.centroid(other)
                let reach = other.reduce(0) { max($0, hypot($1.x - middle.x, $1.y - middle.y)) }
                return hypot(point.x - middle.x, point.y - middle.y) > size * 1.2 + reach + 6 * meter
            }
            guard apart else { continue }
            let outline = MapSettlementGeometry.blob(
                center: point, radiusX: size, radiusY: size * random.double(0.75...1), corners: corners, wobble: 0.22, random: &random
            )
            return MapSettlementGeometry.smoothed(outline, closed: true)
        }
        return nil
    }

    // MARK: - Parks

    /// Paths, a pond, flower beds, benches and old trees; the first park is a place of its own.
    mutating func furnishParks() {
        for (number, park) in parks.enumerated() {
            result.areas.append(MapSettlement.Area(kind: .park, outline: park))
            let middle = MapSettlementGeometry.centroid(park)
            let radius = park.reduce(0) { $0 + hypot($1.x - middle.x, $1.y - middle.y) } / Double(park.count)
            let turn = random.double(0...(2 * .pi))
            func spot(_ angle: Double, _ share: Double) -> CGPoint {
                CGPoint(x: middle.x + cos(turn + angle) * radius * share, y: middle.y + sin(turn + angle) * radius * share)
            }
            // Two winding paths across.
            for (start, bend, end) in [(0.0, 1.8, 3.3), (1.5, 0.2, 4.6)] {
                let from = spot(start, 1.05)
                let over = spot(bend, 0.42)
                let to = spot(end, 1.05)
                result.paths.append((0...16).map { step in
                    let t = Double(step) / 16
                    let a = (1 - t) * (1 - t)
                    let b = 2 * (1 - t) * t
                    return CGPoint(x: from.x * a + over.x * b + to.x * t * t, y: from.y * a + over.y * b + to.y * t * t)
                })
            }
            let pondMiddle = spot(5.4, 0.42)
            let pond = MapSettlementGeometry.blob(
                center: pondMiddle, radiusX: radius * 0.34, radiusY: radius * 0.24, corners: 14, wobble: 0.3, random: &random
            )
            let water = MapSettlementGeometry.smoothed(pond, closed: true)
            result.areas.append(MapSettlement.Area(kind: .pond, outline: water))
            for _ in 0..<3 {
                let bed = spot(random.double(0...(2 * .pi)), random.double(0.35...0.7))
                guard !MapSettlementGeometry.contains(water, bed) else { continue }
                result.areas.append(MapSettlement.Area(
                    kind: .flowers,
                    outline: MapSettlementGeometry.blob(center: bed, radiusX: 3 * meter, radiusY: 2.2 * meter, corners: 9, wobble: 0.3, random: &random)
                ))
            }
            for path in result.paths.suffix(2) {
                for at in [4, 12] {
                    let point = path[at]
                    let next = path[at + 1]
                    let flow = atan2(next.y - point.y, next.x - point.x)
                    let beside = CGPoint(x: point.x - sin(flow) * 2 * meter, y: point.y + cos(flow) * 2 * meter)
                    guard !MapSettlementGeometry.contains(water, beside) else { continue }
                    result.props.append(MapSettlementPart(
                        box: box(at: beside, width: 2, depth: 0.7, angle: flow), height: 0.55, wall: .darkWood, top: .lightWood
                    ))
                }
            }
            // A pavilion, a fountain or a statue where the paths meet.
            let heart = spot(2.4, 0.2)
            if !MapSettlementGeometry.contains(water, heart) {
                var feature = lot(box(at: heart, width: 7, depth: 7, angle: turn))
                switch (number % 3, settings.period) {
                case (0, .fantasy):
                    feature.round(0, 0, 5.4, height: 0.4, wall: .stone, top: .paving)
                    for index in 0..<6 {
                        let angle = Double(index) * .pi / 3
                        feature.round(cos(angle) * 2.3, sin(angle) * 2.3, 0.3, height: 2.8, base: 0.4, wall: .lightWood, top: .lightWood)
                    }
                    feature.round(0, 0, 5.8, height: 0.2, rise: 2, roof: .spire, base: 3.2, wall: .lightWood, top: .shingles)
                case (0, _):
                    feature.fountain(wall: settings.period == .future ? .hull : .stone, column: settings.period == .future ? .screen : .marble)
                default:
                    feature.statue()
                }
                result.props += feature.parts
            }
            // Old trees around the edge and here and there.
            for index in park.indices where index.isMultiple(of: 2) {
                let point = park[index]
                let inward = CGPoint(x: point.x + (middle.x - point.x) * 0.1, y: point.y + (middle.y - point.y) * 0.1)
                plantTree(at: inward, radius: random.double(2...3.2), isConifer: random.chance(0.15), clear: [water])
            }
            for _ in 0..<Int(radius / meter) {
                let point = spot(random.double(0...(2 * .pi)), random.double(0.25...0.9))
                plantTree(at: point, radius: random.double(1.6...3), isConifer: random.chance(0.2), clear: [water])
            }
            if number == 0 {
                spots.append(Spot(kind: .park, outline: park, building: nil))
            }
        }
    }

    // MARK: - Graveyard

    /// A walled graveyard with stones, crosses, a crypt and yews, beside the temple or church when there is room.
    mutating func layGraveyard() {
        guard settings.period != .future,
              let church = spots.first(where: { [.temple, .church, .chapel, .monastery].contains($0.kind) })?.building else { return }
        let holy = result.buildings[church].box
        let width = isCity ? 30.0 : 22.0
        let depth = isCity ? 23.0 : 17.0
        var found: MapSettlementBox?
        for away in [3.0, 10, 20] where found == nil {
            for side in [(1.0, 0.0), (-1.0, 0.0), (0.0, 1.0)] where found == nil {
                let across = side.0 * (holy.width / 2 + width / 2 * meter + away * meter)
                let back = side.1 * (holy.depth / 2 + depth / 2 * meter + away * meter)
                let middle = CGPoint(
                    x: holy.center.x + holy.along.dx * across + holy.across.dx * back,
                    y: holy.center.y + holy.along.dy * across + holy.across.dy * back
                )
                let site = box(at: middle, width: width, depth: depth, angle: holy.angle)
                if isFree(site, outside: true, gap: meter) { found = site }
            }
        }
        // Outside the town otherwise, smaller when there is no room for a large one.
        if found == nil { found = openSite(width: width, depth: depth, around: 1.15) }
        if found == nil { found = openSite(width: width * 0.7, depth: depth * 0.7, around: 1.2) }
        guard let site = found else { return }
        index.insert(site)
        result.areas.append(MapSettlement.Area(kind: .graveyard, outline: site.corners))
        var yard = lot(site)
        let w = yard.width
        let d = yard.depth
        for side in [-1.0, 1.0] {
            yard.add(side * w / 2, 0, 0.5, d, height: 1, wall: .stone, top: .paving)
            // The wall in front leaves the gate open.
            yard.add(side * (w / 4 + 0.9), -d / 2, w / 2 - 1.8, 0.5, height: 1, wall: .stone, top: .paving)
            yard.add(side * 1.8, -d / 2, 0.7, 0.7, height: 2, rise: 0.4, roof: .spire, wall: .stone, top: .slate)
        }
        yard.add(0, d / 2, w, 0.5, height: 1, wall: .stone, top: .paving)
        let stone: MapSettlementMaterial = isOld ? .stone : .marble
        for y in stride(from: -d / 2 + 3, through: d / 2 - 2.6, by: 3.2) {
            for x in stride(from: -w / 2 + 2, through: w / 2 - 2, by: 2.5) where abs(x) > 1.7 && random.chance(0.8) {
                // The crypt stands in the far corner.
                if x > w / 2 - 6.5, y > d / 2 - 7 { continue }
                yard.grave(
                    x + random.double(-0.2...0.2), y + random.double(-0.2...0.2), isCross: random.chance(isOld ? 0.35 : 0.2),
                    height: random.double(0.7...1.15), material: random.chance(0.15) ? .darkWood : stone
                )
            }
        }
        yard.add(w / 2 - 3.2, d / 2 - 3.6, 3.6, 4.4, height: 2.4, rise: 1.4, roof: .gable, turned: false, wall: .stone, top: .slate)
        result.props += yard.parts
        func inside(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(
                x: site.center.x + (site.along.dx * x + site.across.dx * y) * meter,
                y: site.center.y + (site.along.dy * x + site.across.dy * y) * meter
            )
        }
        result.paths.append([inside(0, -d / 2 - 1), inside(0.4, -d / 6), inside(-0.3, d / 6), inside(0, d / 2 - 2)])
        for (x, y) in [(-w / 2 + 2, d / 2 - 2), (-w / 2 + 2, -d / 2 + 2), (w / 2 - 2, -d / 2 + 2)] {
            appendTree(at: inside(x, y), radius: 1.6, isConifer: true)
        }
        spots.append(Spot(kind: .graveyard, outline: site.corners, building: nil))
    }

    // MARK: - Market square

    /// The well of an old market square with its stalls and in a city a statue, a fountain in later times; a well of its own
    /// without a square.
    mutating func furnishSquare() {
        let hasSquare = !result.square.isEmpty
        // Beside the middle, where the number of the square sits.
        let place = hasSquare
            ? CGPoint(x: center.x + squareRadius * 0.45, y: center.y + squareRadius * 0.22)
            : center
        var fixture = lot(box(at: place, width: 5, depth: 5, angle: 0))
        switch settings.period {
        case .fantasy: fixture.well()
        case .modern: fixture.fountain(wall: .stone, column: .marble)
        case .future: fixture.fountain(wall: .hull, column: .screen)
        }
        if !hasSquare {
            // Only where nothing stands and no street runs.
            guard isOld, isFree(fixture.lot) else { return }
            index.insert(fixture.lot)
        }
        result.props += fixture.parts
        guard hasSquare else { return }
        if isCity {
            let spot = CGPoint(x: center.x - squareRadius * 0.15, y: center.y - squareRadius * 0.45)
            var monument = lot(box(at: spot, width: 4, depth: 4, angle: 0))
            monument.statue()
            result.props += monument.parts
        }
        guard isOld else { return }
        let cloths: [MapSettlementMaterial] = [.red, .blue, .green, .gold, .cloth]
        let count = isCity ? 12 : 5
        for stall in 0..<count {
            // On the left half of the square and along its lower side, away from the well and the number.
            let angle = .pi * 0.32 + Double(stall) / Double(count) * .pi * 1.3
            let share = stall.isMultiple(of: 2) || !isCity ? 0.66 : 0.46
            let point = CGPoint(
                x: center.x + cos(angle) * squareRadius * share, y: center.y + sin(angle) * squareRadius * share * 0.86
            )
            var booth = lot(box(at: point, width: 3, depth: 3, angle: angle + .pi / 2 + random.double(-0.3...0.3)))
            booth.stall(cloth: cloths[random.int(0...(cloths.count - 1))])
            result.props += booth.parts
        }
    }

    // MARK: - Outskirts

    mutating func layOutskirts() {
        if settings.hasFields {
            layWindmills()
            if !isCity, settings.period != .future { layPens() }
            layFields()
            if settings.period != .future { layOrchards() }
        }
        layGardens()
    }

    /// More mills stand in the fields: windmills in old times, wind turbines later.
    private mutating func layWindmills() {
        let count = isCity ? 2 : (settings.size == .large || settings.size == .huge ? 1 : 0)
        if isOld {
            for _ in 0..<count {
                guard let site = openSite(width: 17, depth: 17, around: 1.3) else { continue }
                index.insert(site)
                var mill = lot(site)
                MapSettlementPlaceKind.windmill.build(on: &mill, period: settings.period, random: &random)
                result.buildings.append(MapSettlement.Building(box: site, parts: mill.parts, placeNumber: nil))
            }
            return
        }
        for _ in 0..<(count + 1) {
            guard let site = openSite(width: 14, depth: 14, around: 1.35) else { continue }
            index.insert(site)
            var turbine = lot(site)
            turbine.round(0, 0, 1.6, height: 22, wall: .white, top: .white)
            turbine.add(0, -0.4, 1.8, 3, height: 1.6, base: 22, wall: .white, top: .white)
            turbine.sails(0, -2.1, span: 20, hub: 22.8, shape: .rotor, wall: .white, top: .white)
            result.props += turbine.parts
        }
    }

    /// Fenced paddocks with sheep or cattle by a village.
    private mutating func layPens() {
        let wanted = settings.size == .small ? 2 : 3
        var placed = 0
        for _ in 0..<300 where placed < wanted {
            let point = CGPoint(x: random.double(0...result.canvas.width), y: random.double(0...result.canvas.height))
            let distance = reach(point)
            guard distance > 0.85, distance < 1.35 else { continue }
            let site = box(at: point, width: random.double(13...20), depth: random.double(10...14), angle: random.double(-0.6...0.6))
            guard isFree(site, outside: true, gap: 2 * meter) else { continue }
            index.insert(site)
            placed += 1
            result.areas.append(MapSettlement.Area(kind: .pen, outline: site.corners))
            var pen = lot(site)
            let w = pen.width / 2
            let d = pen.depth / 2
            pen.fence(from: (-w, d), to: (w, d))
            pen.fence(from: (-w, -d), to: (-w, d))
            pen.fence(from: (w, -d), to: (w, d))
            pen.fence(from: (-w, -d), to: (w - 3, -d))
            let isSheep = random.chance(0.6)
            for _ in 0..<random.int(5...9) {
                let x = random.double((-w + 1.5)...(w - 1.5))
                let y = random.double((-d + 1.5)...(d - 1.5))
                let turn = random.double(0...(2 * .pi))
                let coat: MapSettlementMaterial = isSheep ? .wool : .cattle
                pen.add(x, y, isSheep ? 1.3 : 2, isSheep ? 0.9 : 1, height: isSheep ? 0.7 : 1, base: 0.35, isRound: true, skew: turn, wall: coat, top: coat)
                let head = isSheep ? 0.8 : 1.15
                pen.add(x + cos(turn) * head, y + sin(turn) * head, 0.5, 0.5, height: 0.45, base: 0.8, isRound: true, wall: .darkWood, top: .darkWood)
            }
            result.props += pen.parts
        }
    }

    private mutating func layFields() {
        let wanted = isCity ? 16 : 13
        var placed = 0
        for _ in 0..<700 where placed < wanted {
            let point = CGPoint(x: random.double(0...result.canvas.width), y: random.double(0...result.canvas.height))
            let field = box(at: point, width: random.double(22...45), depth: random.double(14...30), angle: random.double(-0.6...0.6))
            // Outside the built ground and the wall.
            guard field.corners.allSatisfy({ isOnCanvas($0) && !isBuilt($0, share: settings.hasWall ? 1.16 : 1.02) && !isWet($0, margin: 3 * meter) }),
                  !water.crosses(field, margin: 3 * meter), !index.overlaps(field.grown(by: 2 * meter)), !roads.crosses(field)
            else { continue }
            index.insert(field)
            result.fields.append(field)
            placed += 1
            // Haystacks at the edge of some.
            guard isOld, random.chance(0.45) else { continue }
            var stacks = lot(field)
            for number in 0..<random.int(1...3) {
                stacks.round(
                    -stacks.width / 2 + 2.5 + Double(number) * 3.4, stacks.depth / 2 - 2.5, random.double(2...3), height: 1.1,
                    rise: 1.7, roof: .dome, wall: .thatch, top: .thatch
                )
            }
            result.props += stacks.parts
        }
    }

    /// Fruit trees set in rows that are not quite straight.
    private mutating func layOrchards() {
        let wanted = isCity ? 3 : 2
        var placed = 0
        for _ in 0..<400 where placed < wanted {
            let point = CGPoint(x: random.double(0...result.canvas.width), y: random.double(0...result.canvas.height))
            let distance = reach(point)
            guard distance > 0.95, distance < 1.6 else { continue }
            let site = box(at: point, width: random.double(24...40), depth: random.double(18...28), angle: random.double(-0.7...0.7))
            guard isFree(site, outside: true, gap: 2 * meter) else { continue }
            index.insert(site)
            placed += 1
            result.areas.append(MapSettlement.Area(kind: .orchard, outline: site.corners))
            for y in stride(from: -site.depth / 2 + 3 * meter, through: site.depth / 2 - 2 * meter, by: 6 * meter) {
                for x in stride(from: -site.width / 2 + 3 * meter, through: site.width / 2 - 2 * meter, by: 6 * meter) {
                    let jitter = (random.double(-0.9...0.9) * meter, random.double(-0.9...0.9) * meter)
                    appendTree(
                        at: CGPoint(
                            x: site.center.x + site.along.dx * (x + jitter.0) + site.across.dx * (y + jitter.1),
                            y: site.center.y + site.along.dy * (x + jitter.0) + site.across.dy * (y + jitter.1)
                        ),
                        radius: random.double(1.5...2.1), isConifer: false
                    )
                }
            }
        }
    }

    /// Vegetable beds and a fruit tree behind the houses that have the room.
    private mutating func layGardens() {
        guard settings.hasParks, settings.period != .future else { return }
        let share = isCity ? 0.3 : 0.55
        for building in result.buildings where building.placeNumber == nil && !MapSettlementGeometry.contains(slum, building.box.center) {
            guard random.chance(share) else { continue }
            let house = building.box
            let depth = random.double(4...7) * meter
            let away = house.depth / 2 + depth / 2 + 0.6 * meter
            let garden = MapSettlementBox(
                center: CGPoint(x: house.center.x + house.across.dx * away, y: house.center.y + house.across.dy * away),
                width: house.width * random.double(0.8...1.15), depth: depth, angle: house.angle + random.double(-0.1...0.1)
            )
            guard isFree(garden, outside: true, gap: 0.1 * meter) else { continue }
            index.insert(garden)
            result.areas.append(MapSettlement.Area(kind: .garden, outline: garden.corners))
            if random.chance(0.6) {
                let corner = garden.width * 0.34 * (random.chance(0.5) ? 1 : -1)
                appendTree(
                    at: CGPoint(x: garden.center.x + garden.along.dx * corner, y: garden.center.y + garden.along.dy * corner),
                    radius: random.double(1.2...2), isConifer: false
                )
            }
        }
    }

    // MARK: - Trees

    private mutating func appendTree(at point: CGPoint, radius: Double, isConifer: Bool) {
        guard result.trees.count < MapTerrain.maximumScenery, isOnCanvas(point, margin: radius * meter) else { return }
        result.trees.append(MapSettlement.Tree(center: point, radius: radius * meter, isConifer: isConifer))
    }

    /// A tree where there is room for it: dry, off the roads, the buildings, the wall and the ground in `clear`.
    private mutating func plantTree(at point: CGPoint, radius: Double, isConifer: Bool, clear: [[CGPoint]] = []) {
        let size = radius * meter
        let crown = box(at: point, width: radius * 1.6, depth: radius * 1.6, angle: 0)
        guard !isWet(point, margin: result.sea.isEmpty ? size : size + 6 * meter),
              !roads.covers(point, margin: size * 0.5),
              !index.overlaps(crown),
              !result.walls.contains(where: { $0.overlaps(crown) }), !result.towers.contains(where: { $0.overlaps(crown) }),
              result.square.isEmpty || !MapSettlementGeometry.contains(result.square, point),
              !clear.contains(where: { MapSettlementGeometry.contains($0, point) }) else { return }
        appendTree(at: point, radius: radius, isConifer: isConifer)
    }

    /// Avenues along the roads out of town, willows by the river, woods at the edges and trees between the houses.
    mutating func plant() {
        let isFuture = settings.period == .future
        let apart = parks + (slum.isEmpty ? [] : [slum])
        for street in result.streets where street.isMain && !isFuture {
            var since = 0.0
            for (from, to) in zip(street.points, street.points.dropFirst()) {
                since += hypot(to.x - from.x, to.y - from.y)
                guard since >= 11 * meter, !isBuilt(to, share: 1.15) else { continue }
                since = 0
                let flow = atan2(to.y - from.y, to.x - from.x)
                let away = street.width / 2 + 3 * meter
                for side in [-1.0, 1.0] where random.chance(0.7) {
                    plantTree(
                        at: CGPoint(x: to.x - sin(flow) * away * side, y: to.y + cos(flow) * away * side),
                        radius: random.double(1.8...2.4), isConifer: false, clear: apart
                    )
                }
            }
        }
        for (at, (from, to)) in zip(result.river, result.river.dropFirst()).enumerated() where !isFuture {
            let flow = atan2(to.y - from.y, to.x - from.x)
            let away = result.riverWidths[at] / 2 + random.double(2.5...5) * meter
            for side in [-1.0, 1.0] where random.chance(0.3) {
                plantTree(
                    at: CGPoint(x: from.x - sin(flow) * away * side, y: from.y + cos(flow) * away * side),
                    radius: random.double(1.6...2.8), isConifer: false, clear: apart
                )
            }
        }
        var woods = isFuture ? 0 : (isCity ? 12 : 10)
        for _ in 0..<200 where woods > 0 {
            let point = CGPoint(x: random.double(0...result.canvas.width), y: random.double(0...result.canvas.height))
            guard reach(point) > 1.4 else { continue }
            woods -= 1
            let size = random.double(14...32) * meter
            let isDark = random.chance(0.4)
            for _ in 0..<Int(size / meter * 2.2) {
                let angle = random.double(0...(2 * .pi))
                let share = random.double(0...1).squareRoot()
                plantTree(
                    at: CGPoint(x: point.x + cos(angle) * size * share, y: point.y + sin(angle) * size * share * 0.75),
                    radius: random.double(1.6...3), isConifer: isDark != random.chance(0.15), clear: apart
                )
            }
        }
        // Ships and domes have few trees; a village stands among more of them than a city.
        let wanted = isFuture ? 45 : (isCity ? 330 : 240)
        var planted = 0
        for _ in 0..<(wanted * 5) where planted < wanted {
            let point = CGPoint(x: random.double(0...result.canvas.width), y: random.double(0...result.canvas.height))
            // Most trees grow outside, some in the yards between the houses.
            guard !isBuilt(point) || random.chance(0.35) else { continue }
            let before = result.trees.count
            plantTree(at: point, radius: random.double(1.4...2.8), isConifer: random.chance(0.3), clear: apart)
            planted += result.trees.count - before
        }
    }
}
