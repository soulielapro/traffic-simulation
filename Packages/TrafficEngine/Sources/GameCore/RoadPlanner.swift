import Foundation
import TrafficEngine

/// Cells crossed by the finger.
public enum CellPath {
    /// Cells from `a` to `b`, both included, each one a neighbour of the previous one (straight
    /// or diagonal): fills the gaps when the finger moves faster than one cell per frame.
    public static func between(_ a: GridPoint, _ b: GridPoint) -> [GridPoint] {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let steps = max(abs(dx), abs(dy))
        guard steps > 0 else { return [a] }
        var cells: [GridPoint] = [a]
        for step in 1...steps {
            let t = Double(step) / Double(steps)
            let x = a.x + Int((Double(dx) * t).rounded())
            let y = a.y + Int((Double(dy) * t).rounded())
            let cell = GridPoint(x, y)
            if cell != cells[cells.count - 1] { cells.append(cell) }
        }
        return cells
    }
}

/// Why a road cannot be built further.
public enum BlockReason: Sendable, Equatable, Codable {
    case outsideMap
    /// Water or mountain, and no bridge or tunnel left to cross it.
    case terrain
    /// A house or a destination already has its road.
    case building
    /// It would cross a diagonal road between four cells.
    case crossing
    /// No road tile left.
    case noStock
    /// A bridge must go straight; a bridge or a tunnel crosses one kind of obstacle only, and a
    /// tunnel never comes back to a cell it went through.
    case crookedCrossing
    /// A bridge or a tunnel is limited in length (`RoadPlanner.maxBridgeCells` or
    /// `maxTunnelCells` cells).
    case crossingTooLong
    /// The stroke ended over water or inside a mountain.
    case unfinishedCrossing
    /// A motorway joins two cells `Motorway.minimumCells` to `Motorway.maximumCells` apart.
    case motorwayLength
    /// There is already a motorway between these two cells.
    case alreadyBuilt
}

/// A bridge or a tunnel: segments over water (in a straight line) or through a mountain (they
/// may turn), between two land cells. It uses one bridge or tunnel from the inventory, and no
/// road tile.
public struct Crossing: Sendable, Equatable, Codable {
    public enum Kind: Sendable, Equatable, Codable {
        case bridge
        case tunnel
    }

    public let kind: Kind
    public let segments: [RoadSegment]

    public init(kind: Kind, segments: [RoadSegment]) {
        self.kind = kind
        self.segments = segments
    }
}

/// What a finger stroke would build: the new road segments, in order, up to the first one that
/// cannot be built.
public struct RoadPlan: Sendable, Equatable, Codable {
    /// Segments to build, crossings included; existing roads crossed by the stroke are not
    /// repeated (they are free).
    public let segments: [RoadSegment]
    /// Bridges and tunnels among `segments`.
    public let crossings: [Crossing]
    /// Street or motorway: the kind of every new segment.
    public let kind: RoadKind
    /// The first segment that cannot be built, where the plan stops.
    public let blocked: RoadSegment?
    public let reason: BlockReason?

    public static let empty = RoadPlan(segments: [], crossings: [], kind: .street, blocked: nil, reason: nil)

    public init(segments: [RoadSegment], crossings: [Crossing], kind: RoadKind, blocked: RoadSegment?, reason: BlockReason?) {
        self.segments = segments
        self.crossings = crossings
        self.kind = kind
        self.blocked = blocked
        self.reason = reason
    }

    /// Road tiles used (street or motorway tiles, depending on `kind`): one per segment on land,
    /// straight or diagonal. Bridges and tunnels use no tile.
    public var cost: Int {
        segments.count - crossings.reduce(0) { $0 + $1.segments.count }
    }

    public var bridgesUsed: Int { crossings.filter { $0.kind == .bridge }.count }
    public var tunnelsUsed: Int { crossings.filter { $0.kind == .tunnel }.count }
}

public enum RoadPlanner {
    /// Longest bridge, in water cells: long enough to cross a bay.
    public static let maxBridgeCells = 7
    /// Longest tunnel, in mountain cells.
    public static let maxTunnelCells = 8

    /// Plans the roads along consecutive cells of a stroke.
    /// - Parameters:
    ///   - stock: tiles available for `kind` (street tiles, or motorway tiles).
    ///   - bridges, tunnels: crossings available in the inventory.
    public static func plan(
        cells: [GridPoint],
        map: GameMap,
        network: RoadNetwork,
        stock: Int,
        kind: RoadKind = .street,
        bridges: Int = 0,
        tunnels: Int = 0
    ) -> RoadPlan {
        var segments: [RoadSegment] = []
        var crossings: [Crossing] = []
        var planned = Set<RoadSegment>()
        var plannedDegree: [GridPoint: Int] = [:]
        var tilesUsed = 0
        var bridgesLeft = bridges
        var tunnelsLeft = tunnels

        // The bridge or tunnel being drawn: kept apart until it reaches land again.
        var runKind: Crossing.Kind?
        var runSegments: [RoadSegment] = []
        var runDirection = (dx: 0, dy: 0)
        var runCells = 0
        var runVisited = Set<GridPoint>()

        func result(blocked: RoadSegment?, reason: BlockReason?) -> RoadPlan {
            RoadPlan(segments: segments, crossings: crossings, kind: kind, blocked: blocked, reason: reason)
        }

        guard cells.count >= 2 else { return .empty }
        for index in 1..<cells.count {
            let from = cells[index - 1]
            let to = cells[index]
            guard from != to, from.isAdjacent(to: to) else { continue }
            let segment = RoadSegment(from, to)
            if network.hasRoad(segment) || planned.contains(segment) {
                // An existing road in the middle of a bridge or tunnel being drawn breaks it.
                if let first = runSegments.first { return result(blocked: first, reason: .crookedCrossing) }
                continue
            }

            for point in [from, to] {
                guard map.terrain.contains(point), map.playArea.contains(point) else {
                    return result(blocked: runSegments.first ?? segment, reason: .outsideMap)
                }
                // Only the entrance of a destination lot takes a road, and only one.
                if map.isClosedLotCell(point) {
                    return result(blocked: runSegments.first ?? segment, reason: .building)
                }
                if map.isBuilding(point) && network.degree(at: point) + plannedDegree[point, default: 0] >= 1 {
                    return result(blocked: segment, reason: .building)
                }
            }
            if segment.isDiagonal {
                let other = RoadSegment(GridPoint(segment.a.x, segment.b.y), GridPoint(segment.b.x, segment.a.y))
                if network.hasRoad(other) || planned.contains(other) {
                    return result(blocked: runSegments.first ?? segment, reason: .crossing)
                }
            }

            let fromTerrain = map.terrain[from]
            let toTerrain = map.terrain[to]
            if fromTerrain == .land && toTerrain == .land {
                // A diagonal between two cells of water or mountain would slip across a river.
                if segment.isDiagonal {
                    let corner1 = map.terrain[GridPoint(segment.a.x, segment.b.y)]
                    let corner2 = map.terrain[GridPoint(segment.b.x, segment.a.y)]
                    if corner1 != .land && corner2 != .land {
                        return result(blocked: runSegments.first ?? segment, reason: .terrain)
                    }
                }
                guard tilesUsed < stock else { return result(blocked: segment, reason: .noStock) }
                tilesUsed += 1
                segments.append(segment)
                planned.insert(segment)
                plannedDegree[from, default: 0] += 1
                plannedDegree[to, default: 0] += 1
                continue
            }

            // Over water or through a mountain: part of a bridge or a tunnel.
            let obstacle = toTerrain != .land ? toTerrain : fromTerrain
            let crossingKind: Crossing.Kind = obstacle == .water ? .bridge : .tunnel
            let direction = (dx: to.x - from.x, dy: to.y - from.y)
            if runKind == nil {
                guard fromTerrain == .land else { return result(blocked: segment, reason: .terrain) }
                let available = crossingKind == .bridge ? bridgesLeft : tunnelsLeft
                guard available > 0 else { return result(blocked: segment, reason: .terrain) }
                runKind = crossingKind
                runSegments = [segment]
                runDirection = direction
                runCells = 1
                runVisited = [from, to]
                continue
            }
            // A bridge goes straight; a tunnel may turn inside the mountain, without looping.
            let straightOn = direction.dx == runDirection.dx && direction.dy == runDirection.dy
            guard runKind == crossingKind,
                  straightOn || crossingKind == .tunnel,
                  !runVisited.contains(to),
                  fromTerrain == obstacle || fromTerrain == .land else {
                return result(blocked: runSegments.first ?? segment, reason: .crookedCrossing)
            }
            runSegments.append(segment)
            runVisited.insert(to)
            if toTerrain != .land {
                runCells += 1
                let longest = crossingKind == .bridge ? maxBridgeCells : maxTunnelCells
                guard runCells <= longest else {
                    return result(blocked: runSegments.first ?? segment, reason: .crossingTooLong)
                }
                continue
            }
            // Back on land: the crossing is complete.
            let done = Crossing(kind: crossingKind, segments: runSegments)
            crossings.append(done)
            for part in runSegments {
                segments.append(part)
                planned.insert(part)
                plannedDegree[part.a, default: 0] += 1
                plannedDegree[part.b, default: 0] += 1
            }
            if crossingKind == .bridge { bridgesLeft -= 1 } else { tunnelsLeft -= 1 }
            runKind = nil
            runSegments = []
            runCells = 0
            runVisited = []
        }
        if let first = runSegments.first {
            return result(blocked: first, reason: .unfinishedCrossing)
        }
        return result(blocked: nil, reason: nil)
    }

    /// Plans a motorway from the cell where the stroke started to the cell under the finger,
    /// bulging sideways by `bend` cells (see `Motorway`).
    /// - Parameter available: motorways left in the inventory.
    public static func planMotorway(
        from start: GridPoint,
        to end: GridPoint,
        bend: Double,
        map: GameMap,
        network: RoadNetwork,
        available: Int
    ) -> MotorwayPlan {
        let motorway = Motorway(from: start, to: end, bend: bend)
        func result(_ reason: BlockReason?) -> MotorwayPlan {
            MotorwayPlan(motorway: motorway, reason: reason)
        }
        for point in [start, end] {
            guard map.terrain.contains(point), map.playArea.contains(point) else { return result(.outsideMap) }
            guard map.terrain[point] == .land else { return result(.terrain) }
            guard !map.isBuilding(point) else { return result(.building) }
        }
        let span = start.distance(to: end)
        guard span >= Motorway.minimumCells && span <= Motorway.maximumCells else { return result(.motorwayLength) }
        guard !network.hasRoad(motorway.segment) else { return result(.alreadyBuilt) }
        guard available > 0 else { return result(.noStock) }
        return result(nil)
    }

    /// The street closest to a point (in metres), if one passes within `radius` metres.
    /// Motorways are not streets: see `GameSession.road(near:_:radius:)`.
    public static func segment(near x: Double, _ y: Double, in network: RoadNetwork, radius: Double) -> RoadSegment? {
        var best: RoadSegment?
        var bestDistance = radius
        for segment in network.roadSegments where !segment.isLink {
            let a = RoadNetwork.worldPosition(of: segment.a)
            let b = RoadNetwork.worldPosition(of: segment.b)
            let distance = distanceToSegment(x, y, a.x, a.y, b.x, b.y)
            if distance <= bestDistance {
                bestDistance = distance
                best = segment
            }
        }
        return best
    }

    static func distanceToSegment(_ px: Double, _ py: Double, _ ax: Double, _ ay: Double, _ bx: Double, _ by: Double) -> Double {
        let vx = bx - ax
        let vy = by - ay
        let lengthSquared = vx * vx + vy * vy
        guard lengthSquared > 0 else { return ((px - ax) * (px - ax) + (py - ay) * (py - ay)).squareRoot() }
        let t = max(0, min(1, ((px - ax) * vx + (py - ay) * vy) / lengthSquared))
        let cx = ax + t * vx
        let cy = ay + t * vy
        return ((px - cx) * (px - cx) + (py - cy) * (py - cy)).squareRoot()
    }
}
