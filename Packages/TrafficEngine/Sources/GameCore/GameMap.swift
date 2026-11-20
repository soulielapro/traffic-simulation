import Foundation
import TrafficEngine

/// Colour of a building. Drivers from a house only go to destinations of the same colour.
public enum BuildingColor: Int, CaseIterable, Sendable {
    case blue
    case orange
    case pink
    case green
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

/// A destination (workplace, shop): drivers of its colour go there. One road reaches it.
public struct Destination: Sendable, Equatable {
    public let point: GridPoint
    public let color: BuildingColor

    public init(point: GridPoint, color: BuildingColor) {
        self.point = point
        self.color = color
    }
}

/// The map of a game: terrain and buildings.
public struct GameMap: Sendable, Equatable {
    public let terrain: GridMap
    public let houses: [House]
    public let destinations: [Destination]

    public init(terrain: GridMap, houses: [House], destinations: [Destination]) {
        self.terrain = terrain
        self.houses = houses
        self.destinations = destinations
    }

    public var width: Int { terrain.width }
    public var height: Int { terrain.height }

    /// True when the cell holds a house or a destination.
    public func isBuilding(_ point: GridPoint) -> Bool {
        houses.contains { $0.point == point } || destinations.contains { $0.point == point }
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
        GameMap(terrain: terrain, houses: houses + [house], destinations: destinations)
    }

    /// Returns the map with one more destination.
    public func adding(_ destination: Destination) -> GameMap {
        GameMap(terrain: terrain, houses: houses, destinations: destinations + [destination])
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

    /// A random map: a lake, a small mountain range, then destinations and houses on free land.
    /// The same seed always gives the same map.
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
    public static func generateTerrain(seed: UInt64, width: Int = 20, height: Int = 14) -> GameMap {
        var random = SeededGenerator(seed: seed)
        return generateTerrain(random: &random, width: width, height: height)
    }

    static func generateTerrain(random: inout SeededGenerator, width: Int, height: Int) -> GameMap {
        precondition(width >= 10 && height >= 8, "the map needs at least 10 x 8 cells")
        var terrain = GridMap(width: width, height: height)

        func isBorder(_ point: GridPoint) -> Bool {
            point.x == 0 || point.y == 0 || point.x == width - 1 || point.y == height - 1
        }

        // A lake: an ellipse with a slightly irregular shore, away from the edges.
        let lakeX = 3 + random.index(below: width - 6)
        let lakeY = 2 + random.index(below: height - 4)
        let radiusX = 1.6 + random.nextUnit() * 1.6
        let radiusY = 1.2 + random.nextUnit() * 1.2
        for y in 0..<height {
            for x in 0..<width {
                let point = GridPoint(x, y)
                guard !isBorder(point) else { continue }
                let dx = Double(x - lakeX) / radiusX
                let dy = Double(y - lakeY) / radiusY
                let shore = 1 + (random.nextUnit() - 0.5) * 0.5
                if dx * dx + dy * dy <= shore {
                    terrain[point] = .water
                }
            }
        }

        // Mountains: a random walk of a few cells, away from the lake.
        var mountainStart = GridPoint(1, 1)
        for _ in 0..<200 {
            let candidate = GridPoint(1 + random.index(below: width - 2), 1 + random.index(below: height - 2))
            if terrain[candidate] == .land && candidate.distance(to: GridPoint(lakeX, lakeY)) > 5 {
                mountainStart = candidate
                break
            }
        }
        var walker = mountainStart
        let mountainLength = 4 + random.index(below: 4)
        for _ in 0..<mountainLength {
            if terrain[walker] == .land && !isBorder(walker) {
                terrain[walker] = .mountain
            }
            let step = [(1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (-1, 1)][random.index(below: 6)]
            let next = GridPoint(walker.x + step.0, walker.y + step.1)
            if terrain.contains(next) { walker = next }
        }
        return GameMap(terrain: terrain, houses: [], destinations: [])
    }

    static func placeBuildings(on map: GameMap, random: inout SeededGenerator, colors: Int, housesPerColor: Int) -> GameMap {
        let colorCount = max(1, min(colors, BuildingColor.allCases.count))
        let terrain = map.terrain
        let width = map.width
        let height = map.height
        func landAround(_ point: GridPoint) -> Int { map.landAround(point) }

        // Destinations: on open land, far from each other.
        var destinations: [Destination] = []
        for index in 0..<colorCount {
            let color = BuildingColor.allCases[index]
            var placed: GridPoint?
            var fallback: GridPoint?
            for attempt in 0..<600 {
                let candidate = GridPoint(1 + random.index(below: width - 2), 1 + random.index(below: height - 2))
                guard terrain[candidate] == .land, landAround(candidate) == 8,
                      !destinations.contains(where: { $0.point == candidate }) else { continue }
                if fallback == nil { fallback = candidate }
                let spacing = attempt < 400 ? 6.0 : 4.0
                if destinations.allSatisfy({ $0.point.distance(to: candidate) >= spacing }) {
                    placed = candidate
                    break
                }
            }
            if let point = placed ?? fallback {
                destinations.append(Destination(point: point, color: color))
            }
        }

        // Houses: spread out, not too close to the destinations, with free land next to them.
        var houses: [House] = []
        for index in 0..<(colorCount * housesPerColor) {
            let color = BuildingColor.allCases[index % colorCount]
            for attempt in 0..<600 {
                let candidate = GridPoint(1 + random.index(below: width - 2), 1 + random.index(below: height - 2))
                guard terrain[candidate] == .land, landAround(candidate) >= 3 else { continue }
                let houseSpacing = attempt < 400 ? 2.0 : 1.5
                guard destinations.allSatisfy({ $0.point.distance(to: candidate) >= 3 }),
                      houses.allSatisfy({ $0.point.distance(to: candidate) >= houseSpacing }) else { continue }
                houses.append(House(point: candidate, color: color))
                break
            }
        }

        return GameMap(terrain: terrain, houses: houses, destinations: destinations)
    }

    // MARK: - Places for new buildings during a game

    /// A free cell for a new destination: open land all around, no road on it, away from the
    /// other buildings. Nil when the map is too crowded.
    func spotForDestination(network: RoadNetwork, random: inout SeededGenerator) -> GridPoint? {
        var fallback: GridPoint?
        for attempt in 0..<600 {
            let candidate = GridPoint(1 + random.index(below: width - 2), 1 + random.index(below: height - 2))
            guard isFree(candidate, network: network), landAround(candidate) == 8 else { continue }
            guard houses.allSatisfy({ $0.point.distance(to: candidate) >= 2 }) else { continue }
            if fallback == nil { fallback = candidate }
            let spacing = attempt < 400 ? 6.0 : 4.0
            if destinations.allSatisfy({ $0.point.distance(to: candidate) >= spacing }) {
                return candidate
            }
        }
        return fallback
    }

    /// A free cell for a new house, preferably 3 to 8 cells from `anchor` (a destination of its
    /// colour), with free land next to it. Nil when the map is too crowded.
    func spotForHouse(near anchor: GridPoint?, network: RoadNetwork, random: inout SeededGenerator) -> GridPoint? {
        for attempt in 0..<600 {
            let candidate: GridPoint
            if let anchor, attempt < 400 {
                candidate = GridPoint(anchor.x - 8 + random.index(below: 17), anchor.y - 8 + random.index(below: 17))
                let distance = candidate.distance(to: anchor)
                guard distance >= 3, distance <= 8 else { continue }
            } else {
                candidate = GridPoint(1 + random.index(below: width - 2), 1 + random.index(below: height - 2))
            }
            guard candidate.x >= 1, candidate.y >= 1, candidate.x <= width - 2, candidate.y <= height - 2 else { continue }
            guard isFree(candidate, network: network), landAround(candidate) >= 3 else { continue }
            guard destinations.allSatisfy({ $0.point.distance(to: candidate) >= 2.5 }),
                  houses.allSatisfy({ $0.point.distance(to: candidate) >= 1.5 }) else { continue }
            return candidate
        }
        return nil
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
