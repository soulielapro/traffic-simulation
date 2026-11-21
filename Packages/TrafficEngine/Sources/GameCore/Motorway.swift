import Foundation
import TrafficEngine

/// A motorway: a raised road between two cells, straight or gently curved, that passes over
/// everything in between (water, streets, fields) and meets the streets only at its two ends.
/// Its shape is a quadratic Bézier curve; the simulation knows it as one long two-lane link of
/// the same length.
public struct Motorway: Sendable, Equatable, Hashable, Codable {
    /// Shortest and longest distance between the two ends, in cells.
    public static let minimumCells = 3.0
    public static let maximumCells = 10.0
    /// Largest sideways bulge, as a fraction of the distance between the two ends.
    public static let maximumBend = 0.25

    /// The two ends, `a` < `b` as in `RoadSegment`.
    public let a: GridPoint
    public let b: GridPoint
    /// Sideways bulge at the middle of the curve, in cells, towards (dy, -dx) where (dx, dy)
    /// goes from `a` to `b`. 0 for a straight motorway. Rounded to tenths of a cell.
    public let bend: Double

    /// - Parameter bend: bulge in cells, towards (dy, -dx) for the direction (dx, dy) from
    ///   `start` to `end`; limited to `maximumBend` times the distance between the ends.
    public init(from start: GridPoint, to end: GridPoint, bend: Double = 0) {
        let flipped = end < start
        a = flipped ? end : start
        b = flipped ? start : end
        let limit = start.distance(to: end) * Self.maximumBend
        let clamped = min(max(bend, -limit), limit)
        let rounded = (clamped * 10).rounded() / 10
        self.bend = flipped ? -rounded : rounded
    }

    /// The road between the two ends, as the network knows it.
    public var segment: RoadSegment { RoadSegment(a, b) }

    /// Distance between the two ends, in cells.
    public var span: Double { a.distance(to: b) }

    /// Start, control point and end of the Bézier curve, in metres.
    public var controlPoints: (start: (x: Double, y: Double), control: (x: Double, y: Double), end: (x: Double, y: Double)) {
        let start = RoadNetwork.worldPosition(of: a)
        let end = RoadNetwork.worldPosition(of: b)
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = max((dx * dx + dy * dy).squareRoot(), 0.001)
        // The middle of a quadratic Bézier curve is halfway between the chord and the control
        // point: the control point is twice as far out as the bulge.
        let offset = 2 * bend * RoadNetwork.cellSize
        let control = ((start.x + end.x) / 2 + dy / length * offset, (start.y + end.y) / 2 - dx / length * offset)
        return (start, control, end)
    }

    /// Point of the curve at `t` (0 at `a`, 1 at `b`), in metres.
    public func point(at t: Double) -> (x: Double, y: Double) {
        let (p0, p1, p2) = controlPoints
        let u = 1 - t
        return (u * u * p0.x + 2 * u * t * p1.x + t * t * p2.x, u * u * p0.y + 2 * u * t * p1.y + t * t * p2.y)
    }

    /// Direction of the curve at `t`, in radians (0 towards +x, π/2 towards +y).
    public func heading(at t: Double) -> Double {
        let (p0, p1, p2) = controlPoints
        let dx = 2 * (1 - t) * (p1.x - p0.x) + 2 * t * (p2.x - p1.x)
        let dy = 2 * (1 - t) * (p1.y - p0.y) + 2 * t * (p2.y - p1.y)
        return atan2(dy, dx)
    }

    /// Points along the curve, in metres, `count` + 1 of them from `a` to `b`.
    public func samples(_ count: Int = 24) -> [(x: Double, y: Double)] {
        let steps = max(count, 1)
        return (0...steps).map { point(at: Double($0) / Double(steps)) }
    }

    /// Length of the curve in metres.
    public var length: Double {
        let points = samples(48)
        var total = 0.0
        for index in 1..<points.count {
            let dx = points[index].x - points[index - 1].x
            let dy = points[index].y - points[index - 1].y
            total += (dx * dx + dy * dy).squareRoot()
        }
        return total
    }

    /// Shortest distance from a point (in metres) to the curve.
    public func distance(toX x: Double, y: Double) -> Double {
        let points = samples(32)
        var best = Double.infinity
        for index in 1..<points.count {
            let p = points[index - 1]
            let q = points[index]
            best = min(best, RoadPlanner.distanceToSegment(x, y, p.x, p.y, q.x, q.y))
        }
        return best
    }

    /// Cells whose centre lies under the motorway, apart from its two ends: no building may
    /// appear there.
    public var coveredCells: [GridPoint] {
        let (p0, p1, p2) = controlPoints
        let cell = RoadNetwork.cellSize
        let minX = Int((min(p0.x, p1.x, p2.x) / cell).rounded(.down)) - 1
        let maxX = Int((max(p0.x, p1.x, p2.x) / cell).rounded(.down)) + 1
        let minY = Int((min(p0.y, p1.y, p2.y) / cell).rounded(.down)) - 1
        let maxY = Int((max(p0.y, p1.y, p2.y) / cell).rounded(.down)) + 1
        var cells: [GridPoint] = []
        for y in minY...maxY {
            for x in minX...maxX {
                let point = GridPoint(x, y)
                guard point != a, point != b else { continue }
                let centre = RoadNetwork.worldPosition(of: point)
                if distance(toX: centre.x, y: centre.y) < 0.55 * cell {
                    cells.append(point)
                }
            }
        }
        return cells
    }
}

/// What a motorway stroke would build.
public struct MotorwayPlan: Sendable, Equatable {
    /// The motorway along the stroke, drawn while the finger moves, even when it cannot be built.
    public let motorway: Motorway
    /// Why it cannot be built; nil when it can.
    public let reason: BlockReason?

    public var isBuildable: Bool { reason == nil }

    public init(motorway: Motorway, reason: BlockReason?) {
        self.motorway = motorway
        self.reason = reason
    }
}
