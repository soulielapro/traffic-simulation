import Foundation

/// Ready-made networks, used by the unit tests and by the test bench of the app.
public enum Scenarios {
    /// A one-way loop around a rectangle of cells: the classic "ring road" experiment
    /// (Sugiyama, 2008), where a stop-and-go wave appears without any obstacle.
    public struct RingRoad: Sendable {
        public let network: RoadNetwork
        /// Lanes of the loop, clockwise, in driving order.
        public let loop: [LaneID]
        /// Length of the loop in metres.
        public let length: Double
    }

    public static func ringRoad(width: Int = 11, height: Int = 11) -> RingRoad {
        precondition(width >= 3 && height >= 3, "the ring needs at least 3 x 3 cells")
        var points: [GridPoint] = []
        for x in 0..<width { points.append(GridPoint(x, 0)) }
        for y in 1..<height { points.append(GridPoint(width - 1, y)) }
        for x in stride(from: width - 2, through: 0, by: -1) { points.append(GridPoint(x, height - 1)) }
        for y in stride(from: height - 2, through: 1, by: -1) { points.append(GridPoint(0, y)) }
        points.append(points[0])

        var network = RoadNetwork()
        // The points are distinct neighbours, so building cannot fail.
        try? network.addPath(points)
        var loop: [LaneID] = []
        for index in 1..<points.count {
            if let lane = network.lane(from: points[index - 1], to: points[index]) {
                loop.append(lane)
            }
        }
        let length = loop.reduce(0.0) { $0 + network[lane: $1].length }
        return RingRoad(network: network, loop: loop, length: length)
    }

    /// Places `count` vehicles evenly around the ring, at 10 m/s, without destination. When
    /// `perturbed` is true, the first one starts at 2 m/s: the small disturbance that a real
    /// driver would cause.
    public static func populate(_ simulation: Simulation, ring: RingRoad, count: Int, perturbed: Bool = true) {
        guard count > 0 else { return }
        let spacing = ring.length / Double(count)
        for index in 0..<count {
            let distance = Double(index) * spacing
            var start = 0.0
            for lane in ring.loop {
                let length = ring.network[lane: lane].length
                if distance < start + length {
                    let speed = (perturbed && index == 0) ? 2.0 : 10.0
                    simulation.addVehicle(onLane: lane, position: distance - start, speed: speed)
                    break
                }
                start += length
            }
        }
    }

    /// A crossroads: four straight arms of `armLength` cells meeting at one junction.
    public struct Crossroads: Sendable {
        public let network: RoadNetwork
        public let center: NodeID
        /// Dead ends at the end of each arm: west, east, north, south.
        public let west: NodeID
        public let east: NodeID
        public let north: NodeID
        public let south: NodeID
    }

    public static func crossroads(armLength: Int = 4, control: JunctionControl = .automatic) -> Crossroads {
        let center = GridPoint(armLength, armLength)
        var network = RoadNetwork()
        let ends = [
            GridPoint(0, armLength),
            GridPoint(2 * armLength, armLength),
            GridPoint(armLength, 0),
            GridPoint(armLength, 2 * armLength),
        ]
        for end in ends {
            var points: [GridPoint] = []
            var current = end
            while current != center {
                points.append(current)
                current = GridPoint(current.x + (center.x - current.x).signum(), current.y + (center.y - current.y).signum())
            }
            points.append(center)
            try? network.addPath(points)
        }
        network.setControl(control, at: center)
        let built = network
        func id(_ point: GridPoint) -> NodeID { built.nodeID(at: point) ?? NodeID(0) }
        return Crossroads(
            network: built,
            center: id(center),
            west: id(ends[0]),
            east: id(ends[1]),
            north: id(ends[2]),
            south: id(ends[3])
        )
    }

    /// Adds the standard crossroads demand: from each arm, half of the drivers go straight on
    /// and half turn right.
    public static func addCrossroadsDemand(_ simulation: Simulation, crossroads c: Crossroads, vehiclesPerHourPerArm rate: Double) {
        simulation.addDemand(Demand(origin: c.west, destinations: [c.east, c.south], vehiclesPerHour: rate))
        simulation.addDemand(Demand(origin: c.east, destinations: [c.west, c.north], vehiclesPerHour: rate))
        simulation.addDemand(Demand(origin: c.north, destinations: [c.south, c.west], vehiclesPerHour: rate))
        simulation.addDemand(Demand(origin: c.south, destinations: [c.north, c.east], vehiclesPerHour: rate))
    }

    /// Two routes between the same points: a short straight one, a long one around
    /// (y grows downwards, as on screen).
    ///
    ///     (0,0) ── ── ── ── ── ── (6,0)
    ///       │                       │
    ///     (0,2) ── ── ── ── ── ── (6,2)
    public struct TwoRoutes: Sendable {
        public let network: RoadNetwork
        public let origin: NodeID
        public let destination: NodeID
        /// A lane in the middle of the short route.
        public let shortRouteLane: LaneID
    }

    public static func twoRoutes() -> TwoRoutes {
        var network = RoadNetwork()
        try? network.addPath((0...6).map { GridPoint($0, 0) })
        try? network.addPath([GridPoint(0, 0), GridPoint(0, 1), GridPoint(0, 2)])
        try? network.addPath((0...6).map { GridPoint($0, 2) })
        try? network.addPath([GridPoint(6, 2), GridPoint(6, 1), GridPoint(6, 0)])
        let built = network
        return TwoRoutes(
            network: built,
            origin: built.nodeID(at: GridPoint(0, 0)) ?? NodeID(0),
            destination: built.nodeID(at: GridPoint(6, 0)) ?? NodeID(0),
            shortRouteLane: built.lane(from: GridPoint(3, 0), to: GridPoint(4, 0)) ?? LaneID(0)
        )
    }

    /// A small town for the test bench: a grid of streets with a roundabout and a traffic light,
    /// homes on dead ends at the top and on the left, workplaces at the bottom and on the right.
    public struct Town: Sendable {
        public let network: RoadNetwork
        public let homes: [NodeID]
        public let workplaces: [NodeID]
    }

    public static func town() -> Town {
        var network = RoadNetwork()
        let columns = [1, 5, 9, 13]
        let rows = [1, 5, 9]
        for y in rows {
            try? network.addPath((1...13).map { GridPoint($0, y) })
        }
        for x in columns {
            for y in 1..<9 {
                try? network.addRoad(from: GridPoint(x, y), to: GridPoint(x, y + 1))
            }
        }
        // A diagonal shortcut, to show bends and give an alternative route.
        try? network.addPath([GridPoint(5, 5), GridPoint(6, 6), GridPoint(7, 7), GridPoint(8, 8), GridPoint(9, 9)])

        let homeSpurs: [(GridPoint, GridPoint)] = [
            (GridPoint(3, 1), GridPoint(3, 0)),
            (GridPoint(7, 1), GridPoint(7, 0)),
            (GridPoint(11, 1), GridPoint(11, 0)),
            (GridPoint(1, 3), GridPoint(0, 3)),
            (GridPoint(1, 7), GridPoint(0, 7)),
        ]
        let workSpurs: [(GridPoint, GridPoint)] = [
            (GridPoint(3, 9), GridPoint(3, 10)),
            (GridPoint(11, 9), GridPoint(11, 10)),
            (GridPoint(13, 3), GridPoint(14, 3)),
            (GridPoint(13, 7), GridPoint(14, 7)),
        ]
        for (street, end) in homeSpurs + workSpurs {
            try? network.addRoad(from: street, to: end)
        }
        network.setControl(.roundabout, at: GridPoint(5, 5))
        network.setControl(.trafficLight, at: GridPoint(9, 5))
        network.setControl(.trafficLight, at: GridPoint(9, 9))

        let built = network
        return Town(
            network: built,
            homes: homeSpurs.compactMap { built.nodeID(at: $0.1) },
            workplaces: workSpurs.compactMap { built.nodeID(at: $0.1) }
        )
    }

    /// Every home sends drivers to every workplace at the given rate.
    public static func addTownDemand(_ simulation: Simulation, town: Town, vehiclesPerHourPerHome rate: Double) {
        for home in town.homes {
            simulation.addDemand(Demand(origin: home, destinations: town.workplaces, vehiclesPerHour: rate))
        }
    }
}
