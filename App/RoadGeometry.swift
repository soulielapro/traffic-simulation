import SwiftUI
import GameCore
import TrafficEngine

/// Shapes of the roads, in metres, and where to draw each car on them.
///
/// The simulation drives on straight lanes between cell centres. On screen, a simple bend (a
/// cell with two streets that do not go straight on) is rounded: both streets stop short of
/// the centre and a curve joins them. Cars follow the same curve, so they stay on the road.
/// Motorways are Bézier curves (see `Motorway`); their cars follow the curve too. Junctions
/// (three roads or more), dead ends and building driveways keep their straight lines.
///
/// `@unchecked Sendable`: an immutable value once built, so that the canvas can capture it
/// whatever the concurrency rules of `Path`.
struct RoadGeometry: @unchecked Sendable {
    /// A rounded bend: a quadratic curve from `start` to `end`, its control point at the centre
    /// of the cell, `trim` metres from the centre on each street.
    struct Bend {
        let start: CGPoint
        let control: CGPoint
        let end: CGPoint
        let trim: Double

        func point(at u: Double) -> (point: CGPoint, heading: Double) {
            let v = 1 - u
            let x = v * v * Double(start.x) + 2 * v * u * Double(control.x) + u * u * Double(end.x)
            let y = v * v * Double(start.y) + 2 * v * u * Double(control.y) + u * u * Double(end.y)
            let dx = 2 * v * (Double(control.x) - Double(start.x)) + 2 * u * (Double(end.x) - Double(control.x))
            let dy = 2 * v * (Double(control.y) - Double(start.y)) + 2 * u * (Double(end.y) - Double(control.y))
            return (CGPoint(x: x, y: y), atan2(dy, dx))
        }
    }

    /// How a lane is drawn.
    struct LaneShape {
        let from: CGPoint
        let to: CGPoint
        let length: Double
        let isActive: Bool
        /// The curve at the end of the lane (entered at its start), if the lane ends in a bend.
        let endBend: Bend?
        /// The curve at the start of the lane (left at its end), if the lane starts in a bend.
        let startBend: Bend?
        /// The motorway this lane belongs to, and whether it runs from its end `a` to `b`.
        let motorway: Motorway?
        let alongMotorway: Bool
    }

    /// Road centre lines, in metres, grouped by style.
    let streets: Path
    let bridges: Path
    let tunnels: Path
    let motorways: Path
    /// Tunnel entrances, on the land side of each end, in metres.
    let portals: [CGPoint]
    /// Ends of the motorways (their interchanges), in metres.
    let motorwayEnds: [CGPoint]
    /// Middle of each motorway and its number (1 for the first one built), in metres.
    let motorwayLabels: [(point: CGPoint, number: Int)]
    /// Dead ends of streets (not at a building): a turning circle is drawn there, in metres.
    let deadEnds: [CGPoint]
    /// Street segments (not motorways), to hide the trees under them.
    let streetSegments: [RoadSegment]
    let lanes: [LaneShape]

    static let empty = RoadGeometry(
        streets: Path(), bridges: Path(), tunnels: Path(), motorways: Path(), portals: [], motorwayEnds: [],
        motorwayLabels: [], deadEnds: [], streetSegments: [], lanes: []
    )

    private init(
        streets: Path, bridges: Path, tunnels: Path, motorways: Path, portals: [CGPoint], motorwayEnds: [CGPoint],
        motorwayLabels: [(point: CGPoint, number: Int)], deadEnds: [CGPoint], streetSegments: [RoadSegment], lanes: [LaneShape]
    ) {
        self.streets = streets
        self.bridges = bridges
        self.tunnels = tunnels
        self.motorways = motorways
        self.portals = portals
        self.motorwayEnds = motorwayEnds
        self.motorwayLabels = motorwayLabels
        self.deadEnds = deadEnds
        self.streetSegments = streetSegments
        self.lanes = lanes
    }

    static func centre(_ cell: GridPoint) -> CGPoint {
        let world = RoadNetwork.worldPosition(of: cell)
        return CGPoint(x: world.x, y: world.y)
    }

    /// - Parameter buildings: cells of the houses and of the destination entrances (a street
    ///   that ends there is a driveway, not a dead end).
    init(network: RoadNetwork, crossings: [Crossing], motorways motorwayList: [Motorway], terrain: GridMap, buildings: Set<GridPoint>) {
        let cell = RoadNetwork.cellSize
        var bridgeSegments = Set<RoadSegment>()
        var tunnelSegments = Set<RoadSegment>()
        for crossing in crossings {
            for segment in crossing.segments {
                if crossing.kind == .bridge { bridgeSegments.insert(segment) } else { tunnelSegments.insert(segment) }
            }
        }
        let segments = network.roadSegments
        let streetSegments = segments.filter { !$0.isLink }

        // Neighbouring cells reached by a street from each cell, in the order the streets were
        // built (motorways are left out: a cell with a motorway end is never rounded).
        var arms: [GridPoint: [GridPoint]] = [:]
        for segment in streetSegments {
            arms[segment.a, default: []].append(segment.b)
            arms[segment.b, default: []].append(segment.a)
        }

        // Rounded bends: two streets, no motorway, not straight on.
        var bends: [GridPoint: Bend] = [:]
        for (point, ends) in arms where ends.count == 2 && network.degree(at: point) == 2 {
            let d1 = (ends[0].x - point.x, ends[0].y - point.y)
            let d2 = (ends[1].x - point.x, ends[1].y - point.y)
            // Straight on: the two directions are opposite.
            if d1.0 == -d2.0 && d1.1 == -d2.1 { continue }
            let dot = Double(d1.0 * d2.0 + d1.1 * d2.1)
            let norms = (Double(d1.0 * d1.0 + d1.1 * d1.1) * Double(d2.0 * d2.0 + d2.1 * d2.1)).squareRoot()
            // Angle between the two streets: 45° for a hairpin, 90° for a turn, 135° for a gentle bend.
            let between = acos(min(1, max(-1, dot / norms))) * 180 / Double.pi
            let trim = (between < 60 ? 0.38 : 0.5) * cell
            let c = Self.centre(point)
            func along(_ d: (Int, Int)) -> CGPoint {
                let length = (Double(d.0 * d.0 + d.1 * d.1)).squareRoot()
                return CGPoint(x: Double(c.x) + Double(d.0) / length * trim, y: Double(c.y) + Double(d.1) / length * trim)
            }
            bends[point] = Bend(start: along(d1), control: c, end: along(d2), trim: trim)
        }

        /// Where a street drawn from `point` towards `other` starts: short of the centre in a bend.
        func endpoint(_ point: GridPoint, towards other: GridPoint) -> CGPoint {
            let c = Self.centre(point)
            guard let bend = bends[point] else { return c }
            let dx = Double(other.x - point.x)
            let dy = Double(other.y - point.y)
            let length = (dx * dx + dy * dy).squareRoot()
            return CGPoint(x: Double(c.x) + dx / length * bend.trim, y: Double(c.y) + dy / length * bend.trim)
        }

        var streets = Path()
        var bridges = Path()
        var tunnels = Path()
        var portals: [CGPoint] = []
        for segment in streetSegments {
            let a = endpoint(segment.a, towards: segment.b)
            let b = endpoint(segment.b, towards: segment.a)
            if bridgeSegments.contains(segment) {
                bridges.move(to: a)
                bridges.addLine(to: b)
            } else if tunnelSegments.contains(segment) {
                tunnels.move(to: a)
                tunnels.addLine(to: b)
                for (end, other) in [(segment.a, segment.b), (segment.b, segment.a)]
                where terrain.contains(end) && terrain[end] == .land {
                    let c = Self.centre(end)
                    let o = Self.centre(other)
                    portals.append(CGPoint(x: Double(c.x) + (Double(o.x) - Double(c.x)) * 0.35, y: Double(c.y) + (Double(o.y) - Double(c.y)) * 0.35))
                }
            } else {
                streets.move(to: a)
                streets.addLine(to: b)
            }
        }
        for point in bends.keys.sorted() {
            guard let bend = bends[point] else { continue }
            // Inside a hill, a turning tunnel stays a tunnel.
            let ends = arms[point] ?? []
            let inTunnel = ends.count == 2 && ends.allSatisfy { tunnelSegments.contains(RoadSegment(point, $0)) }
            if inTunnel {
                tunnels.move(to: bend.start)
                tunnels.addQuadCurve(to: bend.end, control: bend.control)
            } else {
                streets.move(to: bend.start)
                streets.addQuadCurve(to: bend.end, control: bend.control)
            }
        }

        // Dead ends: one street, no motorway, no building, on land.
        var deadEnds: [CGPoint] = []
        for point in arms.keys.sorted() where arms[point]?.count == 1 && network.degree(at: point) == 1
            && !buildings.contains(point) && terrain.contains(point) && terrain[point] == .land {
            deadEnds.append(Self.centre(point))
        }

        var motorways = Path()
        var motorwayEnds: [CGPoint] = []
        var motorwayBySegment: [RoadSegment: Motorway] = [:]
        var motorwayLabels: [(point: CGPoint, number: Int)] = []
        for (index, motorway) in motorwayList.enumerated() {
            let middle = motorway.point(at: 0.5)
            motorwayLabels.append((point: CGPoint(x: middle.x, y: middle.y), number: index + 1))
            let (p0, p1, p2) = motorway.controlPoints
            motorways.move(to: CGPoint(x: p0.x, y: p0.y))
            motorways.addQuadCurve(to: CGPoint(x: p2.x, y: p2.y), control: CGPoint(x: p1.x, y: p1.y))
            motorwayEnds.append(CGPoint(x: p0.x, y: p0.y))
            motorwayEnds.append(CGPoint(x: p2.x, y: p2.y))
            motorwayBySegment[motorway.segment] = motorway
        }

        // Lanes: the bend at each end, reversed when the lane enters it from the other street.
        var lanes: [LaneShape] = []
        lanes.reserveCapacity(network.lanes.count)
        for lane in network.lanes {
            let fromCell = network[node: lane.from].point
            let toCell = network[node: lane.to].point
            let motorway = motorwayBySegment[RoadSegment(fromCell, toCell)]
            var endBend: Bend?
            var startBend: Bend?
            if motorway == nil {
                if let bend = bends[toCell] {
                    // Entering the bend from this lane's side.
                    let entry = endpoint(toCell, towards: fromCell)
                    endBend = Self.distance(bend.start, entry) < 0.01 ? bend : Bend(start: bend.end, control: bend.control, end: bend.start, trim: bend.trim)
                }
                if let bend = bends[fromCell] {
                    // Leaving the bend on this lane's side.
                    let exit = endpoint(fromCell, towards: toCell)
                    startBend = Self.distance(bend.end, exit) < 0.01 ? bend : Bend(start: bend.end, control: bend.control, end: bend.start, trim: bend.trim)
                }
            }
            lanes.append(LaneShape(
                from: Self.centre(fromCell),
                to: Self.centre(toCell),
                length: lane.length,
                isActive: lane.isActive,
                endBend: endBend,
                startBend: startBend,
                motorway: motorway,
                alongMotorway: motorway.map { $0.a == fromCell } ?? true
            ))
        }

        self.init(
            streets: streets, bridges: bridges, tunnels: tunnels, motorways: motorways, portals: portals,
            motorwayEnds: motorwayEnds, motorwayLabels: motorwayLabels, deadEnds: deadEnds,
            streetSegments: streetSegments, lanes: lanes
        )
    }

    private static func distance(_ p: CGPoint, _ q: CGPoint) -> Double {
        let dx = Double(p.x) - Double(q.x)
        let dy = Double(p.y) - Double(q.y)
        return (dx * dx + dy * dy).squareRoot()
    }

    /// Where a car is on the centre line of its road, in metres, and which way it faces.
    func place(lane index: Int, position: Double) -> (point: CGPoint, heading: Double)? {
        guard lanes.indices.contains(index) else { return nil }
        let lane = lanes[index]
        let length = max(lane.length, 0.001)
        if let motorway = lane.motorway {
            let t = min(max(position / length, 0), 1)
            if lane.alongMotorway {
                let p = motorway.point(at: t)
                return (CGPoint(x: p.x, y: p.y), motorway.heading(at: t))
            }
            let p = motorway.point(at: 1 - t)
            return (CGPoint(x: p.x, y: p.y), motorway.heading(at: 1 - t) + Double.pi)
        }
        if let bend = lane.endBend, position > length - bend.trim {
            let u = (position - (length - bend.trim)) / (2 * bend.trim)
            return bend.point(at: min(max(u, 0), 0.5))
        }
        if let bend = lane.startBend, position < bend.trim {
            let u = 0.5 + position / (2 * bend.trim)
            return bend.point(at: min(max(u, 0.5), 1))
        }
        let t = min(max(position / length, 0), 1)
        let x = Double(lane.from.x) + (Double(lane.to.x) - Double(lane.from.x)) * t
        let y = Double(lane.from.y) + (Double(lane.to.y) - Double(lane.from.y)) * t
        return (CGPoint(x: x, y: y), atan2(Double(lane.to.y) - Double(lane.from.y), Double(lane.to.x) - Double(lane.from.x)))
    }

    /// The centre line of a lane, in metres, as a few points (more along a curve).
    func polyline(lane index: Int) -> [CGPoint] {
        guard lanes.indices.contains(index) else { return [] }
        let lane = lanes[index]
        let steps = lane.motorway != nil || lane.startBend != nil || lane.endBend != nil ? 12 : 1
        return (0...steps).compactMap { step in
            place(lane: index, position: lane.length * Double(step) / Double(steps))?.point
        }
    }
}
