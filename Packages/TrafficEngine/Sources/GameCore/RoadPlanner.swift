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
    /// A bridge or a tunnel must go straight, over one kind of obstacle only.
    case crookedCrossing
    /// A bridge or a tunnel is limited in length (`RoadPlanner.maxCrossingCells` cells).
    case crossingTooLong
    /// The stroke ended over water or inside a mountain.
    case unfinishedCrossing
}

/// A bridge or a tunnel: straight segments over water or through a mountain, between two land
/// cells. It uses one bridge or tunnel from the inventory, and no road tile.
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
    /// Longest bridge or tunnel, in water or mountain cells.
    public static let maxCrossingCells = 4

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
                guard map.terrain.contains(point) else {
                    return result(blocked: runSegments.first ?? segment, reason: .outsideMap)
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
                continue
            }
            guard runKind == crossingKind,
                  direction.dx == runDirection.dx, direction.dy == runDirection.dy,
                  fromTerrain == obstacle || fromTerrain == .land else {
                return result(blocked: runSegments.first ?? segment, reason: .crookedCrossing)
            }
            runSegments.append(segment)
            if toTerrain != .land {
                runCells += 1
                guard runCells <= maxCrossingCells else {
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
        }
        if let first = runSegments.first {
            return result(blocked: first, reason: .unfinishedCrossing)
        }
        return result(blocked: nil, reason: nil)
    }

    /// The road closest to a point (in metres), if one passes within `radius` metres.
    public static func segment(near x: Double, _ y: Double, in network: RoadNetwork, radius: Double) -> RoadSegment? {
        var best: RoadSegment?
        var bestDistance = radius
        for segment in network.roadSegments {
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
