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
public enum BlockReason: Sendable, Equatable {
    case outsideMap
    /// Water or mountain (bridges and tunnels come later).
    case terrain
    /// A house or a destination already has its road.
    case building
    /// It would cross a diagonal road between four cells.
    case crossing
    /// No road tile left.
    case noStock
}

/// What a finger stroke would build: the new road segments, in order, up to the first one that
/// cannot be built.
public struct RoadPlan: Sendable, Equatable {
    /// Segments to build; existing roads crossed by the stroke are not repeated (they are free).
    public let segments: [RoadSegment]
    /// The first segment that cannot be built, where the plan stops.
    public let blocked: RoadSegment?
    public let reason: BlockReason?

    public static let empty = RoadPlan(segments: [], blocked: nil, reason: nil)

    public init(segments: [RoadSegment], blocked: RoadSegment?, reason: BlockReason?) {
        self.segments = segments
        self.blocked = blocked
        self.reason = reason
    }

    /// Road tiles used: one per segment, straight or diagonal.
    public var cost: Int { segments.count }
}

public enum RoadPlanner {
    /// Plans the roads along consecutive cells of a stroke.
    public static func plan(cells: [GridPoint], map: GameMap, network: RoadNetwork, stock: Int) -> RoadPlan {
        var segments: [RoadSegment] = []
        var planned = Set<RoadSegment>()
        var plannedDegree: [GridPoint: Int] = [:]

        func block(_ segment: RoadSegment, _ reason: BlockReason) -> RoadPlan {
            RoadPlan(segments: segments, blocked: segment, reason: reason)
        }

        guard cells.count >= 2 else { return .empty }
        for index in 1..<cells.count {
            let from = cells[index - 1]
            let to = cells[index]
            guard from != to, from.isAdjacent(to: to) else { continue }
            let segment = RoadSegment(from, to)
            if network.hasRoad(segment) || planned.contains(segment) { continue }

            for point in [from, to] {
                guard map.terrain.contains(point) else { return block(segment, .outsideMap) }
                guard map.terrain[point] == .land else { return block(segment, .terrain) }
                if map.isBuilding(point) && network.degree(at: point) + plannedDegree[point, default: 0] >= 1 {
                    return block(segment, .building)
                }
            }
            if segment.isDiagonal {
                let other = RoadSegment(GridPoint(segment.a.x, segment.b.y), GridPoint(segment.b.x, segment.a.y))
                if network.hasRoad(other) || planned.contains(other) {
                    return block(segment, .crossing)
                }
            }
            guard segments.count < stock else { return block(segment, .noStock) }

            segments.append(segment)
            planned.insert(segment)
            plannedDegree[from, default: 0] += 1
            plannedDegree[to, default: 0] += 1
        }
        return RoadPlan(segments: segments, blocked: nil, reason: nil)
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
