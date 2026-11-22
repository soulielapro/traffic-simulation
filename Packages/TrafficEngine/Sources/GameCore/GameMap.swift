import Foundation
import TrafficEngine

/// Colour of a building. Drivers from a house only go to destinations of the same colour.
public enum BuildingColor: Int, CaseIterable, Sendable {
    case blue
    case orange
    case pink
    case green
    case purple
    case teal
}

/// The kind of landscape of a map, drawn from its seed.
public enum MapKind: String, CaseIterable, Sendable {
    /// A river from one edge to the other, sometimes a lake.
    case river
    /// The sea along one side, with an irregular coast.
    case coast
    /// The sea along one side and a deep bay cutting into the land.
    case bay
    /// Three lakes, no river.
    case lakes
}

/// A house: drivers leave from it. Only one road can reach it (its driveway).
public struct House: Sendable, Equatable {
    public let point: GridPoint
    public let color: BuildingColor

    public init(point: GridPoint, color: BuildingColor) {
        self.point = point
        self.color = color
    }
}

/// A destination (workplace, shop): drivers of its colour go there. In a game it stands on a
/// lot of 2 x 2 cells, a building and its car park; one road reaches it, at its entrance.
public struct Destination: Sendable, Equatable {
    /// The entrance: the cell the road reaches, where the cars park (the destination's node).
    public let point: GridPoint
    public let color: BuildingColor
    /// Top-left cell of the lot.
    public let corner: GridPoint
    /// Side of the lot, in cells: 2 in a game, 1 for the small destinations of some tests.
    public let size: Int

    /// A destination on a single cell.
    public init(point: GridPoint, color: BuildingColor) {
        self.point = point
        self.color = color
        self.corner = point
        self.size = 1
    }

    /// A destination on a lot of 2 x 2 cells whose top-left cell is `corner`; `entrance` is one
    /// of its four cells.
    public init(corner: GridPoint, entrance: GridPoint, color: BuildingColor) {
        self.corner = corner
        self.size = 2
        self.point = entrance
        self.color = color
    }

    /// True when the cell is part of the lot.
    public func covers(_ cell: GridPoint) -> Bool {
        cell.x >= corner.x && cell.y >= corner.y && cell.x < corner.x + size && cell.y < corner.y + size
    }

    /// The cells of the lot, row by row.
    public var cells: [GridPoint] {
        var result: [GridPoint] = []
        for y in corner.y..<(corner.y + size) {
            for x in corner.x..<(corner.x + size) {
                result.append(GridPoint(x, y))
            }
        }
        return result
    }

    /// Moves from a cell to the nearest cell of the lot, straight or diagonal (0 on the lot).
    public func distance(to cell: GridPoint) -> Int {
        let dx = max(corner.x - cell.x, 0, cell.x - (corner.x + size - 1))
        let dy = max(corner.y - cell.y, 0, cell.y - (corner.y + size - 1))
        return max(dx, dy)
    }

    /// Moves between the nearest cells of two lots (1 when they touch).
    public func distance(to other: Destination) -> Int {
        let dx = max(corner.x - (other.corner.x + other.size - 1), 0, other.corner.x - (corner.x + size - 1))
        let dy = max(corner.y - (other.corner.y + other.size - 1), 0, other.corner.y - (corner.y + size - 1))
        return max(dx, dy)
    }
}

/// A rectangle of cells, edges included.
public struct CellRect: Sendable, Equatable, Codable {
    public let minX: Int
    public let minY: Int
    public let maxX: Int
    public let maxY: Int

    public init(minX: Int, minY: Int, maxX: Int, maxY: Int) {
        self.minX = minX
        self.minY = minY
        self.maxX = maxX
        self.maxY = maxY
    }

    /// A rectangle of `width` x `height` cells in the middle of a map of
    /// `mapWidth` x `mapHeight` cells (at most the whole map).
    public init(width: Int, height: Int, centredIn mapWidth: Int, _ mapHeight: Int) {
        let w = min(max(width, 1), mapWidth)
        let h = min(max(height, 1), mapHeight)
        let left = (mapWidth - w) / 2
        let top = (mapHeight - h) / 2
        self.init(minX: left, minY: top, maxX: left + w - 1, maxY: top + h - 1)
    }

    public var width: Int { maxX - minX + 1 }
    public var height: Int { maxY - minY + 1 }

    public func contains(_ point: GridPoint) -> Bool {
        point.x >= minX && point.y >= minY && point.x <= maxX && point.y <= maxY
    }
}

/// The map of a game: terrain, river, buildings, and the area open to building.
public struct GameMap: Sendable, Equatable {
    public let terrain: GridMap
    public let houses: [House]
    public let destinations: [Destination]
    /// Cells of the river, from one edge of the map to the other, in order (empty without a
    /// river). They are also water in `terrain`; the order is for drawing.
    public let river: [GridPoint]
    /// Where buildings appear and roads can be built. A game starts in the middle of the map
    /// and opens more of it every week.
    public let playArea: CellRect
    /// The kind of landscape.
    public let kind: MapKind

    /// - Parameter playArea: the whole map when nil.
    public init(
        terrain: GridMap,
        houses: [House],
        destinations: [Destination],
        river: [GridPoint] = [],
        playArea: CellRect? = nil,
        kind: MapKind = .river
    ) {
        self.terrain = terrain
        self.houses = houses
        self.destinations = destinations
        self.river = river
        self.playArea = playArea ?? CellRect(minX: 0, minY: 0, maxX: terrain.width - 1, maxY: terrain.height - 1)
        self.kind = kind
    }

    public var width: Int { terrain.width }
    public var height: Int { terrain.height }

    /// True when the cell holds a house or belongs to the lot of a destination.
    public func isBuilding(_ point: GridPoint) -> Bool {
        houses.contains { $0.point == point } || destinations.contains { $0.covers(point) }
    }

    /// True for a cell of a destination lot other than its entrance: no road can touch it.
    public func isClosedLotCell(_ point: GridPoint) -> Bool {
        destinations.contains { $0.covers(point) && $0.point != point }
    }

    /// Every cell of a given terrain, row by row (for drawing).
    public func cells(of kind: Terrain) -> [GridPoint] {
        var result: [GridPoint] = []
        for y in 0..<height {
            for x in 0..<width where terrain[GridPoint(x, y)] == kind {
                result.append(GridPoint(x, y))
            }
        }
        return result
    }

    /// Returns the map with one more house.
    public func adding(_ house: House) -> GameMap {
        GameMap(terrain: terrain, houses: houses + [house], destinations: destinations, river: river, playArea: playArea, kind: kind)
    }

    /// Returns the map with one more destination.
    public func adding(_ destination: Destination) -> GameMap {
        GameMap(terrain: terrain, houses: houses, destinations: destinations + [destination], river: river, playArea: playArea, kind: kind)
    }

    /// Returns the map with another area open to building.
    public func with(playArea area: CellRect) -> GameMap {
        GameMap(terrain: terrain, houses: houses, destinations: destinations, river: river, playArea: area, kind: kind)
    }

    /// Number of land cells around a cell (0 to 8).
    func landAround(_ point: GridPoint) -> Int {
        var count = 0
        for dy in -1...1 {
            for dx in -1...1 where dx != 0 || dy != 0 {
                let neighbour = GridPoint(point.x + dx, point.y + dy)
                if terrain.contains(neighbour) && terrain[neighbour] == .land { count += 1 }
            }
        }
        return count
    }

    // MARK: - Generation

    /// A random map with a few buildings already placed (tests): river, lake, mountains, then
    /// destinations and houses. The same seed always gives the same map.
    public static func generate(
        seed: UInt64,
        width: Int = 20,
        height: Int = 14,
        colors: Int = 2,
        housesPerColor: Int = 3
    ) -> GameMap {
        var random = SeededGenerator(seed: seed)
        let empty = generateTerrain(random: &random, width: width, height: height)
        return placeBuildings(on: empty, random: &random, colors: colors, housesPerColor: housesPerColor)
    }

    /// A random map without buildings: the game places them as days go by.
    public static func generateTerrain(seed: UInt64, width: Int = 32, height: Int = 22) -> GameMap {
        var random = SeededGenerator(seed: seed)
        return generateTerrain(random: &random, width: width, height: height)
    }

    static func generateTerrain(random: inout SeededGenerator, width: Int, height: Int) -> GameMap {
        precondition(width >= 10 && height >= 8, "the map needs at least 10 x 8 cells")
        let kind = MapKind.allCases[random.index(below: MapKind.allCases.count)]
        // The sea goes along a long side.
        func longSide() -> Int { width >= height ? random.index(below: 2) : 2 + random.index(below: 2) }
        var result = GameMap(terrain: GridMap(width: width, height: height), houses: [], destinations: [], kind: kind)
        // A few tries, until the area where the game starts is mostly land.
        for _ in 0..<20 {
            var terrain = GridMap(width: width, height: height)
            var river: [GridPoint] = []
            var hills = 1
            switch kind {
            case .river:
                river = makeRiver(random: &random, width: width, height: height)
                for cell in river {
                    terrain[cell] = .water
                }
                if random.nextUnit() < 0.6 { addLake(to: &terrain, random: &random) }
            case .coast:
                let side = longSide()
                addSea(to: &terrain, side: side, depth: 3...5, random: &random)
                if random.nextUnit() < 0.5 { addLake(to: &terrain, random: &random) }
                hills = 2
            case .bay:
                let side = longSide()
                addSea(to: &terrain, side: side, depth: 2...3, random: &random)
                addBay(to: &terrain, side: side, random: &random)
            case .lakes:
                for _ in 0..<3 {
                    addLake(to: &terrain, random: &random, radius: 1.2, width: 1.0)
                }
                hills = 2
            }
            // Hills: large green heights, crossed by tunnels; and small ranges.
            for _ in 0..<hills {
                addHill(to: &terrain, size: 12 + random.index(below: 17), random: &random)
            }
            for _ in 0..<max(1, width * height / 600) {
                addHill(to: &terrain, size: 3 + random.index(below: 3), random: &random)
            }
            result = GameMap(terrain: terrain, houses: [], destinations: [], river: river, kind: kind)
            let start = CellRect(width: 20, height: 14, centredIn: width, height)
            var land = 0
            for y in start.minY...start.maxY {
                for x in start.minX...start.maxX where terrain[GridPoint(x, y)] == .land {
                    land += 1
                }
            }
            if Double(land) >= 0.62 * Double(start.width * start.height) { break }
        }
        return result
    }

    /// A lake: an ellipse with an irregular shore, away from the edges.
    static func addLake(to terrain: inout GridMap, random: inout SeededGenerator, radius: Double = 1.4, width extra: Double = 1.1) {
        let width = terrain.width
        let height = terrain.height
        let lakeX = 3 + random.index(below: width - 6)
        let lakeY = 2 + random.index(below: height - 4)
        let radiusX = radius + random.nextUnit() * 1.4
        let radiusY = extra + random.nextUnit() * 1.1
        for y in 1..<(height - 1) {
            for x in 1..<(width - 1) {
                let dx = Double(x - lakeX) / radiusX
                let dy = Double(y - lakeY) / radiusY
                let shore = 1 + (random.nextUnit() - 0.5) * 0.5
                if dx * dx + dy * dy <= shore {
                    terrain[GridPoint(x, y)] = .water
                }
            }
        }
    }

    /// The cell `along` cells along a side and `inward` cells from it (side 0 top, 1 bottom,
    /// 2 left, 3 right), and the length of that side.
    static func sideCell(_ side: Int, along: Int, inward: Int, width: Int, height: Int) -> GridPoint {
        switch side {
        case 0: return GridPoint(along, inward)
        case 1: return GridPoint(along, height - 1 - inward)
        case 2: return GridPoint(inward, along)
        default: return GridPoint(width - 1 - inward, along)
        }
    }

    /// The sea along a side, its depth wandering by one cell at a time within `depth`.
    static func addSea(to terrain: inout GridMap, side: Int, depth range: ClosedRange<Int>, random: inout SeededGenerator) {
        let width = terrain.width
        let height = terrain.height
        let length = side < 2 ? width : height
        var depth = range.lowerBound + random.index(below: range.count)
        for along in 0..<length {
            for inward in 0..<depth {
                terrain[sideCell(side, along: along, inward: inward, width: width, height: height)] = .water
            }
            let step = random.index(below: 3) - 1
            depth = min(range.upperBound, max(range.lowerBound, depth + step))
        }
    }

    /// A deep bay from a side: half an ellipse, 4 to 8 cells wide, reaching 40 to 50 % of the
    /// way across the map, in the middle third of the side.
    static func addBay(to terrain: inout GridMap, side: Int, random: inout SeededGenerator) {
        let width = terrain.width
        let height = terrain.height
        let length = side < 2 ? width : height
        let across = side < 2 ? height : width
        let centre = length / 3 + random.index(below: max(1, length / 3))
        let halfWidth = 2.2 + random.nextUnit() * 1.6
        let reach = Double(across) * (0.38 + random.nextUnit() * 0.12)
        for along in 0..<length {
            for inward in 0..<across {
                let da = Double(along - centre) / halfWidth
                let dd = Double(inward) / reach
                let shore = 1 + (random.nextUnit() - 0.5) * 0.35
                if da * da + dd * dd <= shore {
                    terrain[sideCell(side, along: along, inward: inward, width: width, height: height)] = .water
                }
            }
        }
    }

    /// A hill: about `size` cells of mountain grown at random from a land cell away from the
    /// water, a cell from the edges.
    static func addHill(to terrain: inout GridMap, size: Int, random: inout SeededGenerator) {
        let width = terrain.width
        let height = terrain.height
        var start: GridPoint?
        for _ in 0..<200 {
            let candidate = GridPoint(2 + random.index(below: width - 4), 2 + random.index(below: height - 4))
            var nearWater = false
            for dy in -2...2 {
                for dx in -2...2 {
                    let point = GridPoint(candidate.x + dx, candidate.y + dy)
                    if terrain.contains(point) && terrain[point] == .water { nearWater = true }
                }
            }
            if terrain[candidate] == .land && !nearWater {
                start = candidate
                break
            }
        }
        guard let first = start else { return }
        var cells = [first]
        terrain[first] = .mountain
        var tries = 0
        while cells.count < size && tries < size * 30 {
            tries += 1
            let base = cells[random.index(below: cells.count)]
            let step = [(1, 0), (-1, 0), (0, 1), (0, -1)][random.index(below: 4)]
            let next = GridPoint(base.x + step.0, base.y + step.1)
            guard next.x >= 1, next.y >= 1, next.x < width - 1, next.y < height - 1, terrain[next] == .land else { continue }
            terrain[next] = .mountain
            cells.append(next)
        }
    }

    /// The cells of a river, one cell wide, from one edge of the map to the opposite one: straight
    /// stretches of 3 to 7 cells and right-angle bends of 1 to 3 cells, staying near the middle
    /// so that it crosses the area where the game starts. Most rivers run along the longer side.
    static func makeRiver(random: inout SeededGenerator, width: Int, height: Int) -> [GridPoint] {
        let alongWidth = width >= height ? random.nextUnit() < 0.7 : random.nextUnit() < 0.3
        let length = alongWidth ? width : height
        let across = alongWidth ? height : width
        let middle = across / 2
        let spread = max(1, across / 4)
        var side = middle - 2 + random.index(below: 5)
        var cells: [GridPoint] = []
        func add(_ along: Int, _ sideways: Int) {
            cells.append(alongWidth ? GridPoint(along, sideways) : GridPoint(sideways, along))
        }
        var along = 0
        while along < length {
            let run = 3 + random.index(below: 5)
            var stepped = 0
            while stepped < run && along < length {
                add(along, side)
                along += 1
                stepped += 1
            }
            guard along < length else { break }
            // A bend: a right angle, 1 to 3 cells sideways, then on in the same direction.
            var direction = random.nextUnit() < 0.5 ? -1 : 1
            if side <= middle - spread { direction = 1 }
            if side >= middle + spread { direction = -1 }
            let shift = 1 + random.index(below: 3)
            for _ in 0..<shift {
                let next = side + direction
                guard next >= 2 && next <= across - 3 else { break }
                side = next
                add(along - 1, side)
            }
        }
        return cells
    }

    static func placeBuildings(on map: GameMap, random: inout SeededGenerator, colors: Int, housesPerColor: Int) -> GameMap {
        let colorCount = max(1, min(colors, BuildingColor.allCases.count))
        let network = RoadNetwork()
        var result = map
        for index in 0..<colorCount {
            let color = BuildingColor.allCases[index]
            if let destination = result.spotForDestination(color: color, network: network, avoid: [], random: &random) {
                result = result.adding(destination)
            }
        }
        for _ in 0..<housesPerColor {
            for index in 0..<colorCount {
                let color = BuildingColor.allCases[index]
                if let point = result.spotForHouse(color: color, network: network, avoid: [], neighbourhoodSize: 6, random: &random) {
                    result = result.adding(House(point: point, color: color))
                }
            }
        }
        return result
    }

    // MARK: - Places for new buildings during a game

    /// A lot of 2 x 2 free cells for a new destination, inside the play area and one cell from
    /// its edges, a cell away from the houses and two from the other lots, with an entrance that
    /// a road can reach from the rest of the map (`canBeReached`), without shutting in a house
    /// nearby. Every possible lot is scored: far from the other destinations (5 cells
    /// or more), at a fair distance from the houses of its colour, with some randomness. Nil when
    /// no lot is left.
    /// - Parameter avoid: cells that must stay free (under a motorway).
    func spotForDestination(color: BuildingColor, network: RoadNetwork, avoid: Set<GridPoint>, random: inout SeededGenerator) -> Destination? {
        let area = playArea
        guard area.width >= 4, area.height >= 4 else { return nil }
        let ownHouses = houses.filter { $0.color == color }.map(\.point)
        let occupied = buildingCells()
        var best: Destination?
        var bestScore = Double.infinity
        for y in (area.minY + 1)...(area.maxY - 2) {
            for x in (area.minX + 1)...(area.maxX - 2) {
                let corner = GridPoint(x, y)
                let lot = [corner, GridPoint(x + 1, y), GridPoint(x, y + 1), GridPoint(x + 1, y + 1)]
                guard lot.allSatisfy({ isFree($0, network: network) && !avoid.contains($0) }) else { continue }
                let probe = Destination(corner: corner, entrance: corner, color: color)
                guard houses.allSatisfy({ probe.distance(to: $0.point) >= 2 }),
                      destinations.allSatisfy({ probe.distance(to: $0) >= 3 }) else { continue }
                guard let entrance = entrance(of: lot, network: network, avoid: avoid, random: &random) else { continue }
                // A road can reach the entrance, and the houses nearby that have no road yet
                // can still be reached.
                let lotCells = Set(lot)
                guard canBeReached(entrance, blocked: lotCells, occupied: occupied, network: network, diagonally: true),
                      houses.allSatisfy({ house in
                          probe.distance(to: house.point) > 4 || network.degree(at: house.point) > 0
                              || canBeReached(house.point, blocked: lotCells, occupied: occupied, network: network)
                      }) else { continue }
                let destination = Destination(corner: corner, entrance: entrance, color: color)
                var score = random.nextUnit() * 3
                if destinations.contains(where: { destination.distance(to: $0) < 5 }) { score += 6 }
                if let nearest = ownHouses.map({ destination.distance(to: $0) }).min() {
                    score += abs(Double(nearest) - 6) * 0.5
                }
                if score < bestScore {
                    bestScore = score
                    best = destination
                }
            }
        }
        return best
    }

    /// The cell of a lot that a road can reach most easily: the one with the most free cells
    /// around it outside the lot (at least three), with some randomness.
    private func entrance(of lot: [GridPoint], network: RoadNetwork, avoid: Set<GridPoint>, random: inout SeededGenerator) -> GridPoint? {
        var best: GridPoint?
        var bestScore = -1.0
        for cell in lot {
            var open = 0
            for dy in -1...1 {
                for dx in -1...1 where dx != 0 || dy != 0 {
                    let neighbour = GridPoint(cell.x + dx, cell.y + dy)
                    guard !lot.contains(neighbour), playArea.contains(neighbour), !avoid.contains(neighbour) else { continue }
                    if terrain[neighbour] == .land && !isBuilding(neighbour) { open += 1 }
                }
            }
            let score = Double(open) + random.nextUnit() * 0.9
            if open >= 3 && score > bestScore {
                bestScore = score
                best = cell
            }
        }
        return best
    }

    /// A free cell for a new house of a colour. Houses grow in neighbourhoods: three times out
    /// of four a house joins a neighbourhood of its colour that has fewer than
    /// `neighbourhoodSize` houses, next to one of them and preferably in line, so that a single
    /// street can serve the row; otherwise it starts a new neighbourhood 3 to 7 cells from a
    /// destination of its colour, away from the other houses. Neighbourhoods of different
    /// colours keep a cell between them and end up mixed over the map, so that their roads
    /// cross. Nil when the map is too crowded.
    /// - Parameter avoid: cells that must stay free (under a motorway).
    func spotForHouse(
        color: BuildingColor,
        network: RoadNetwork,
        avoid: Set<GridPoint>,
        neighbourhoodSize: Int,
        random: inout SeededGenerator
    ) -> GridPoint? {
        let own = houses.filter { $0.color == color }.map(\.point).sorted()
        let neighbourhoods = Self.neighbourhoods(of: own)
        let growable = neighbourhoods.filter { $0.count < max(neighbourhoodSize, 1) }
        let joins = random.nextUnit() < 0.75
        if joins, let spot = spotJoining(growable, color: color, network: network, avoid: avoid, random: &random) {
            return spot
        }
        if let spot = spotStartingNeighbourhood(color: color, network: network, avoid: avoid, random: &random) {
            return spot
        }
        if let spot = spotJoining(neighbourhoods, color: color, network: network, avoid: avoid, random: &random) {
            return spot
        }
        // Anywhere in the play area.
        let area = playArea
        let occupied = buildingCells()
        for _ in 0..<600 {
            let candidate = GridPoint(area.minX + random.index(below: area.width), area.minY + random.index(below: area.height))
            if fitsHouse(candidate, color: color, network: network, avoid: avoid, occupied: occupied) { return candidate }
        }
        return nil
    }

    /// Next to a house of one of the neighbourhoods: straight neighbours only, in line with the
    /// row when possible, along an existing road when possible.
    private func spotJoining(
        _ neighbourhoods: [[GridPoint]],
        color: BuildingColor,
        network: RoadNetwork,
        avoid: Set<GridPoint>,
        random: inout SeededGenerator
    ) -> GridPoint? {
        var best: GridPoint?
        var bestScore = Double.infinity
        var seen = Set<GridPoint>()
        let occupied = buildingCells()
        for group in neighbourhoods {
            let members = Set(group)
            for house in group {
                for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                    let candidate = GridPoint(house.x + dx, house.y + dy)
                    guard !seen.contains(candidate) else { continue }
                    seen.insert(candidate)
                    guard fitsHouse(candidate, color: color, network: network, avoid: avoid, occupied: occupied) else { continue }
                    var score = random.nextUnit()
                    // In line: the house on the other side continues the row.
                    if members.contains(GridPoint(house.x - dx, house.y - dy)) { score -= 1 }
                    var touching = 0
                    for (ex, ey) in [(1, 0), (-1, 0), (0, 1), (0, -1)] where members.contains(GridPoint(candidate.x + ex, candidate.y + ey)) {
                        touching += 1
                    }
                    // Next to two houses of the group: back to back rows, a dense block.
                    if touching > 1 { score -= 0.3 }
                    if touchesRoad(candidate, network: network) { score -= 0.4 }
                    if score < bestScore {
                        bestScore = score
                        best = candidate
                    }
                }
            }
        }
        return best
    }

    /// A free cell 3 to 7 cells from a destination of the colour (anywhere when it has none),
    /// at least 3 cells from every house, preferably about 6 cells from the destination.
    private func spotStartingNeighbourhood(
        color: BuildingColor,
        network: RoadNetwork,
        avoid: Set<GridPoint>,
        random: inout SeededGenerator
    ) -> GridPoint? {
        let anchors = destinations.filter { $0.color == color }
        let area = playArea
        let occupied = buildingCells()
        var best: GridPoint?
        var bestScore = Double.infinity
        for y in area.minY...area.maxY {
            for x in area.minX...area.maxX {
                let candidate = GridPoint(x, y)
                var distance = 6
                if !anchors.isEmpty {
                    distance = anchors.map { $0.distance(to: candidate) }.min() ?? 6
                    // Not further: the cars must come back home fast enough to serve the
                    // demand (2 to 3 minutes for a round trip at most, see the balance notes).
                    guard distance >= 3 && distance <= 7 else { continue }
                }
                guard houses.allSatisfy({ $0.point.chebyshevDistance(to: candidate) >= 3 }),
                      fitsHouse(candidate, color: color, network: network, avoid: avoid, occupied: occupied) else { continue }
                let score = abs(Double(distance) - 6) * 0.3 + random.nextUnit() * 1.5
                if score < bestScore {
                    bestScore = score
                    best = candidate
                }
            }
        }
        return best
    }

    /// A cell where a house of this colour can stand: free land in the play area, a cell away
    /// from destinations and from houses of other colours, reachable by a road from the rest of
    /// the map through one of its four sides (`canBeReached`: a free side shut in a pocket does
    /// not count), and leaving every house nearby that has no road yet reachable too. Houses
    /// can stand back to back in blocks two deep, never three (the middle row would have no
    /// free side).
    /// - Parameter occupied: the cells of all the buildings (`buildingCells()`), when the caller
    ///   tries many cells in a row.
    func fitsHouse(
        _ candidate: GridPoint,
        color: BuildingColor,
        network: RoadNetwork,
        avoid: Set<GridPoint>,
        occupied: Set<GridPoint>? = nil
    ) -> Bool {
        guard playArea.contains(candidate), isFree(candidate, network: network), !avoid.contains(candidate),
              landAround(candidate) >= 3 else { return false }
        guard destinations.allSatisfy({ $0.distance(to: candidate) >= 2 }) else { return false }
        for house in houses where house.point.chebyshevDistance(to: candidate) <= 1 && house.color != color {
            return false
        }
        let occupied = occupied ?? buildingCells()
        let blocked: Set<GridPoint> = [candidate]
        guard canBeReached(candidate, blocked: blocked, occupied: occupied, network: network) else { return false }
        // The houses around it that have no road yet must still be reachable.
        for house in houses where house.point.chebyshevDistance(to: candidate) <= 2 && network.degree(at: house.point) == 0 {
            if !canBeReached(house.point, blocked: blocked, occupied: occupied, network: network) { return false }
        }
        return true
    }

    /// The cells of all the houses and destination lots.
    func buildingCells() -> Set<GridPoint> {
        var cells = Set(houses.map(\.point))
        for destination in destinations {
            cells.formUnion(destination.cells)
        }
        return cells
    }

    /// Free cells a building needs around it before a road can surely reach it from elsewhere.
    static let minimumRoom = 12

    /// True when a road can reach `cell` from the rest of the map: from a free cell on one of
    /// its four sides (on any side, diagonals too, with `diagonally`), at least `minimumRoom`
    /// free cells or an existing road can be reached, moving straight or diagonally, without
    /// crossing a building (nor the `blocked` cells, buildings about to be placed), water, a
    /// hill or the edge of the play area. A free side shut in a small pocket does not count:
    /// a road there would lead nowhere. Water and hills are not crossed, so the answer does
    /// not depend on the bridges or tunnels in stock. A street can pass under a motorway.
    func canBeReached(
        _ cell: GridPoint,
        blocked: Set<GridPoint>,
        occupied: Set<GridPoint>,
        network: RoadNetwork,
        diagonally: Bool = false
    ) -> Bool {
        func open(_ point: GridPoint) -> Bool {
            playArea.contains(point) && terrain[point] == .land && !occupied.contains(point) && !blocked.contains(point)
        }
        let straight = [(1, 0), (-1, 0), (0, 1), (0, -1)]
        let all = straight + [(1, 1), (1, -1), (-1, 1), (-1, -1)]
        var queue: [GridPoint] = []
        var seen = Set<GridPoint>()
        for (dx, dy) in diagonally ? all : straight {
            let side = GridPoint(cell.x + dx, cell.y + dy)
            if open(side) && !seen.contains(side) {
                seen.insert(side)
                queue.append(side)
            }
        }
        var head = 0
        while head < queue.count {
            let current = queue[head]
            head += 1
            if network.degree(at: current) > 0 || seen.count >= Self.minimumRoom { return true }
            for (dx, dy) in all {
                let next = GridPoint(current.x + dx, current.y + dy)
                if open(next) && !seen.contains(next) {
                    seen.insert(next)
                    queue.append(next)
                }
            }
        }
        return false
    }

    /// True when a road passes through a cell next to `cell`.
    private func touchesRoad(_ cell: GridPoint, network: RoadNetwork) -> Bool {
        for dy in -1...1 {
            for dx in -1...1 where dx != 0 || dy != 0 {
                if network.degree(at: GridPoint(cell.x + dx, cell.y + dy)) > 0 { return true }
            }
        }
        return false
    }

    /// Groups of houses that touch each other (straight or diagonal), from sorted cells: each
    /// group in the order it was explored, groups in the order of their first cell.
    static func neighbourhoods(of cells: [GridPoint]) -> [[GridPoint]] {
        let all = Set(cells)
        var seen = Set<GridPoint>()
        var groups: [[GridPoint]] = []
        for start in cells where !seen.contains(start) {
            var group = [start]
            seen.insert(start)
            var head = 0
            while head < group.count {
                let current = group[head]
                head += 1
                for dy in -1...1 {
                    for dx in -1...1 where dx != 0 || dy != 0 {
                        let next = GridPoint(current.x + dx, current.y + dy)
                        if all.contains(next) && !seen.contains(next) {
                            seen.insert(next)
                            group.append(next)
                        }
                    }
                }
            }
            groups.append(group)
        }
        return groups
    }

    /// Land, no building, and no road through the cell.
    func isFree(_ point: GridPoint, network: RoadNetwork) -> Bool {
        terrain.contains(point) && terrain[point] == .land && !isBuilding(point) && network.degree(at: point) == 0
    }
}

extension SeededGenerator {
    /// Uniform integer in 0..<bound (0 when bound is not positive).
    mutating func index(below bound: Int) -> Int {
        guard bound > 0 else { return 0 }
        return min(bound - 1, Int(nextUnit() * Double(bound)))
    }
}
