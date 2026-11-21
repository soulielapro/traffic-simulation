import Foundation

/// Index of a node (a grid cell where roads meet) in `RoadNetwork.nodes`.
public struct NodeID: Hashable, Sendable, Comparable, CustomStringConvertible {
    public let rawValue: Int

    public init(_ rawValue: Int) {
        self.rawValue = rawValue
    }

    public static func < (lhs: NodeID, rhs: NodeID) -> Bool { lhs.rawValue < rhs.rawValue }
    public var description: String { "node \(rawValue)" }
}

/// Index of a lane (one direction of a road between two neighbouring nodes) in
/// `RoadNetwork.lanes`.
public struct LaneID: Hashable, Sendable, Comparable, CustomStringConvertible {
    public let rawValue: Int

    public init(_ rawValue: Int) {
        self.rawValue = rawValue
    }

    public static func < (lhs: LaneID, rhs: LaneID) -> Bool { lhs.rawValue < rhs.rawValue }
    public var description: String { "lane \(rawValue)" }
}

/// The type of road, which sets its speed limit.
public enum RoadKind: String, Sendable, CaseIterable, Codable {
    /// Town street, 50 km/h.
    case street
    /// Motorway, 90 km/h.
    case motorway

    /// Speed limit in metres per second.
    public var speedLimit: Double {
        switch self {
        case .street: return 50.0 / 3.6
        case .motorway: return 90.0 / 3.6
        }
    }
}

/// How the player wants a junction to be managed.
public enum JunctionControl: String, Sendable, CaseIterable, Codable {
    /// Priority rules (yield, first come first served) as soon as three roads or more meet.
    case automatic
    case trafficLight
    case roundabout
}

/// How a node actually behaves in the simulation, from its control and its number of roads.
public enum EffectiveControl: Sendable, Equatable {
    /// One or two roads: a dead end or a simple bend, no conflict between flows.
    case none
    case priority
    case trafficLight
    case roundabout
}

/// A grid cell where roads meet.
public struct Node: Sendable {
    public let id: NodeID
    public let point: GridPoint
    public internal(set) var outgoing: [LaneID]
    public internal(set) var incoming: [LaneID]
    public internal(set) var control: JunctionControl
}

/// One direction of a road between two neighbouring nodes. Each road has two lanes, one per
/// direction; traffic drives on the right.
public struct Lane: Sendable {
    public let id: LaneID
    public let from: NodeID
    public let to: NodeID
    /// Length in metres.
    public let length: Double
    public let kind: RoadKind
    /// The lane of the same road in the other direction.
    public let reverse: LaneID
    /// False once the road has been removed. Lane identifiers are never reused, so that the
    /// simulation can keep its per-lane arrays while the player edits the network.
    public internal(set) var isActive = true

    public var speedLimit: Double { kind.speedLimit }
}

/// A road between two neighbouring cells, without direction: `a` is always the smaller cell
/// (see `GridPoint.<`), so that the same road always gives the same value.
public struct RoadSegment: Hashable, Sendable, Codable, CustomStringConvertible {
    public let a: GridPoint
    public let b: GridPoint

    public init(_ first: GridPoint, _ second: GridPoint) {
        a = min(first, second)
        b = max(first, second)
    }

    public var isDiagonal: Bool { a.x != b.x && a.y != b.y }
    /// True for a long link between cells that are not neighbours (a motorway, see
    /// `RoadNetwork.addLink`).
    public var isLink: Bool { !a.isAdjacent(to: b) }
    public var description: String { "\(a)-\(b)" }
}

public enum RoadNetworkError: Error, Equatable, Sendable {
    /// Roads link neighbouring cells only (straight or diagonal).
    case notAdjacent(GridPoint, GridPoint)
    case outsideMap(GridPoint)
    /// Water or mountain: needs a bridge or a tunnel, not available yet.
    case blockedTerrain(GridPoint)
    case roadAlreadyExists(GridPoint, GridPoint)
    /// Two diagonal roads would cross in the middle of four cells, without a junction.
    case crossesDiagonalRoad(GridPoint, GridPoint)
    case noSuchRoad(GridPoint, GridPoint)
}

/// The road graph: nodes on grid cells, linked by two-lane roads.
public struct RoadNetwork: Sendable {
    /// Size of a grid cell in metres: a straight road between two neighbouring cells is 50 m long.
    public static let cellSize: Double = 50

    public let map: GridMap?
    public private(set) var nodes: [Node] = []
    public private(set) var lanes: [Lane] = []
    private var nodeIndex: [GridPoint: NodeID] = [:]
    private var laneIndex: [LaneKey: LaneID] = [:]

    private struct LaneKey: Hashable {
        let from: GridPoint
        let to: GridPoint
    }

    /// - Parameter map: when given, roads must stay inside the map and on land.
    public init(map: GridMap? = nil) {
        self.map = map
    }

    // MARK: Building

    /// Returns the node of a cell, creating it when needed.
    @discardableResult
    public mutating func node(at point: GridPoint) -> NodeID {
        if let existing = nodeIndex[point] { return existing }
        let id = NodeID(nodes.count)
        nodes.append(Node(id: id, point: point, outgoing: [], incoming: [], control: .automatic))
        nodeIndex[point] = id
        return id
    }

    /// Adds a two-lane road between two neighbouring cells.
    public mutating func addRoad(from a: GridPoint, to b: GridPoint, kind: RoadKind = .street) throws {
        guard a.isAdjacent(to: b) else { throw RoadNetworkError.notAdjacent(a, b) }
        if let map {
            for point in [a, b] {
                guard map.contains(point) else { throw RoadNetworkError.outsideMap(point) }
                guard map[point] == .land else { throw RoadNetworkError.blockedTerrain(point) }
            }
        }
        guard laneIndex[LaneKey(from: a, to: b)] == nil else {
            throw RoadNetworkError.roadAlreadyExists(a, b)
        }
        if a.x != b.x && a.y != b.y {
            // The other diagonal of the same 2 x 2 square.
            let c = GridPoint(a.x, b.y)
            let d = GridPoint(b.x, a.y)
            if laneIndex[LaneKey(from: c, to: d)] != nil {
                throw RoadNetworkError.crossesDiagonalRoad(min(c, d), max(c, d))
            }
        }

        appendRoad(from: a, to: b, length: a.distance(to: b) * Self.cellSize, kind: kind)
    }

    /// Adds a long two-lane road between two cells that need not be neighbours: a raised
    /// motorway that passes over everything between its two ends and meets other roads only
    /// there. `length` is its real length in metres (a curved link is longer than the straight
    /// line between its ends, which is the least it can be). The terrain is not checked between
    /// the ends.
    public mutating func addLink(from a: GridPoint, to b: GridPoint, length: Double, kind: RoadKind = .motorway) throws {
        guard a != b else { throw RoadNetworkError.notAdjacent(a, b) }
        if let map {
            for point in [a, b] {
                guard map.contains(point) else { throw RoadNetworkError.outsideMap(point) }
                guard map[point] == .land else { throw RoadNetworkError.blockedTerrain(point) }
            }
        }
        guard laneIndex[LaneKey(from: a, to: b)] == nil else {
            throw RoadNetworkError.roadAlreadyExists(a, b)
        }
        appendRoad(from: a, to: b, length: max(length, a.distance(to: b) * Self.cellSize), kind: kind)
    }

    /// The two lanes of a new road, after the checks.
    private mutating func appendRoad(from a: GridPoint, to b: GridPoint, length: Double, kind: RoadKind) {
        let nodeA = node(at: a)
        let nodeB = node(at: b)
        let forward = LaneID(lanes.count)
        let backward = LaneID(lanes.count + 1)
        lanes.append(Lane(id: forward, from: nodeA, to: nodeB, length: length, kind: kind, reverse: backward))
        lanes.append(Lane(id: backward, from: nodeB, to: nodeA, length: length, kind: kind, reverse: forward))
        laneIndex[LaneKey(from: a, to: b)] = forward
        laneIndex[LaneKey(from: b, to: a)] = backward
        nodes[nodeA.rawValue].outgoing.append(forward)
        nodes[nodeB.rawValue].incoming.append(forward)
        nodes[nodeB.rawValue].outgoing.append(backward)
        nodes[nodeA.rawValue].incoming.append(backward)
    }

    /// Adds a road along consecutive cells.
    public mutating func addPath(_ points: [GridPoint], kind: RoadKind = .street) throws {
        guard points.count >= 2 else { return }
        for index in 1..<points.count {
            try addRoad(from: points[index - 1], to: points[index], kind: kind)
        }
    }

    /// Removes the road between two cells. Its two lanes stay in `lanes`, marked inactive, and
    /// leave the lists of their nodes. Returns the identifiers of the two removed lanes.
    @discardableResult
    public mutating func removeRoad(from a: GridPoint, to b: GridPoint) throws -> [LaneID] {
        guard let forward = laneIndex[LaneKey(from: a, to: b)],
              let backward = laneIndex[LaneKey(from: b, to: a)] else {
            throw RoadNetworkError.noSuchRoad(a, b)
        }
        laneIndex[LaneKey(from: a, to: b)] = nil
        laneIndex[LaneKey(from: b, to: a)] = nil
        for lane in [forward, backward] {
            lanes[lane.rawValue].isActive = false
            let from = lanes[lane.rawValue].from.rawValue
            let to = lanes[lane.rawValue].to.rawValue
            nodes[from].outgoing.removeAll { $0 == lane }
            nodes[to].incoming.removeAll { $0 == lane }
        }
        return [forward, backward]
    }

    public mutating func setControl(_ control: JunctionControl, at point: GridPoint) {
        guard let id = nodeIndex[point] else { return }
        nodes[id.rawValue].control = control
    }

    // MARK: Queries

    public func nodeID(at point: GridPoint) -> NodeID? {
        nodeIndex[point]
    }

    public func lane(from a: GridPoint, to b: GridPoint) -> LaneID? {
        laneIndex[LaneKey(from: a, to: b)]
    }

    /// Kind of the road on a segment, nil when there is no road.
    public func kind(of segment: RoadSegment) -> RoadKind? {
        guard let lane = laneIndex[LaneKey(from: segment.a, to: segment.b)] else { return nil }
        return lanes[lane.rawValue].kind
    }

    /// How the player chose to manage the junction at a cell (nil when the cell has no node).
    public func control(at point: GridPoint) -> JunctionControl? {
        guard let id = nodeIndex[point] else { return nil }
        return nodes[id.rawValue].control
    }

    public func hasRoad(_ segment: RoadSegment) -> Bool {
        laneIndex[LaneKey(from: segment.a, to: segment.b)] != nil
    }

    /// Every road of the network, once each, in the order they were built.
    public var roadSegments: [RoadSegment] {
        lanes.compactMap { lane in
            guard lane.isActive, lane.id.rawValue < lane.reverse.rawValue else { return nil }
            return RoadSegment(nodes[lane.from.rawValue].point, nodes[lane.to.rawValue].point)
        }
    }

    /// Number of roads at a cell (0 when the cell has no node).
    public func degree(at point: GridPoint) -> Int {
        guard let id = nodeIndex[point] else { return 0 }
        return nodes[id.rawValue].outgoing.count
    }

    public subscript(node id: NodeID) -> Node { nodes[id.rawValue] }
    public subscript(lane id: LaneID) -> Lane { lanes[id.rawValue] }

    /// Number of roads that meet at a node.
    public func degree(of node: NodeID) -> Int {
        nodes[node.rawValue].outgoing.count
    }

    public func effectiveControl(of node: NodeID) -> EffectiveControl {
        let current = nodes[node.rawValue]
        guard current.outgoing.count >= 3 else { return .none }
        switch current.control {
        case .automatic: return .priority
        case .trafficLight: return .trafficLight
        case .roundabout: return .roundabout
        }
    }

    /// Direction of a lane in grid units: (1, 0) for a lane going right, (1, 1) for a diagonal.
    public func direction(of lane: LaneID) -> (dx: Int, dy: Int) {
        let current = lanes[lane.rawValue]
        let a = nodes[current.from.rawValue].point
        let b = nodes[current.to.rawValue].point
        return (b.x - a.x, b.y - a.y)
    }

    /// True when a lane runs mostly left-right (the "horizontal" phase of a traffic light).
    public func isHorizontal(_ lane: LaneID) -> Bool {
        let d = direction(of: lane)
        return abs(d.dx) >= abs(d.dy)
    }

    /// Angle in degrees between the directions of two consecutive lanes: 0 straight on,
    /// 45 for a gentle bend, 90 for a turn, 180 for a U-turn.
    public func turnAngle(from lane: LaneID, to next: LaneID) -> Double {
        let a = direction(of: lane)
        let b = direction(of: next)
        let dot = Double(a.dx * b.dx + a.dy * b.dy)
        let norms = (Double(a.dx * a.dx + a.dy * a.dy) * Double(b.dx * b.dx + b.dy * b.dy)).squareRoot()
        guard norms > 0 else { return 0 }
        let cosine = min(1, max(-1, dot / norms))
        return acos(cosine) * 180 / Double.pi
    }

    /// Centre of a cell in metres, in the same orientation as the grid (y downwards).
    public static func worldPosition(of point: GridPoint) -> (x: Double, y: Double) {
        ((Double(point.x) + 0.5) * cellSize, (Double(point.y) + 0.5) * cellSize)
    }

    /// The smallest rectangle of cells that holds every node with at least one road.
    public var bounds: (minX: Int, minY: Int, maxX: Int, maxY: Int)? {
        let connected = nodes.filter { !$0.outgoing.isEmpty }
        guard let first = connected.first?.point else { return nil }
        var result = (minX: first.x, minY: first.y, maxX: first.x, maxY: first.y)
        for node in connected {
            result.minX = min(result.minX, node.point.x)
            result.minY = min(result.minY, node.point.y)
            result.maxX = max(result.maxX, node.point.x)
            result.maxY = max(result.maxY, node.point.y)
        }
        return result
    }
}
