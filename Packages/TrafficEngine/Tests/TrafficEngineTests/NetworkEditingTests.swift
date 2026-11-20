import Testing
@testable import TrafficEngine

/// The player edits the road network while the traffic runs.
@Suite("Network editing")
struct NetworkEditingTests {
    func straightRoad(to end: Int) throws -> RoadNetwork {
        var network = RoadNetwork()
        try network.addPath((0...end).map { GridPoint($0, 0) })
        return network
    }

    @Test("Removing a road deactivates its two lanes without renumbering the others")
    func removeRoadKeepsIdentifiers() throws {
        var network = try straightRoad(to: 3)
        let last = try #require(network.lane(from: GridPoint(2, 0), to: GridPoint(3, 0)))
        let removed = try network.removeRoad(from: GridPoint(1, 0), to: GridPoint(2, 0))
        #expect(removed.count == 2)
        #expect(network.lanes.count == 6)
        #expect(network.lanes.filter(\.isActive).count == 4)
        #expect(network.lane(from: GridPoint(2, 0), to: GridPoint(3, 0)) == last)
        #expect(network.lane(from: GridPoint(1, 0), to: GridPoint(2, 0)) == nil)
        #expect(network.roadSegments == [RoadSegment(GridPoint(0, 0), GridPoint(1, 0)), RoadSegment(GridPoint(2, 0), GridPoint(3, 0))])
        #expect(network.degree(at: GridPoint(1, 0)) == 1)
        let missing = networkError { _ = try network.removeRoad(from: GridPoint(1, 0), to: GridPoint(2, 0)) }
        #expect(missing == .noSuchRoad(GridPoint(1, 0), GridPoint(2, 0)))
        // Building it again gives two new lanes.
        try network.addRoad(from: GridPoint(2, 0), to: GridPoint(1, 0))
        #expect(network.lanes.count == 8)
        #expect(network.roadSegments.count == 3)
    }

    @Test("A trip waits while its destination is cut off, and leaves as soon as a road reaches it")
    func roadBuiltWhileRunning() throws {
        var network = try straightRoad(to: 4)
        let origin = network.node(at: GridPoint(0, 0))
        let destination = network.node(at: GridPoint(8, 0))
        let simulation = Simulation(network: network, config: SimulationConfig(timeStep: 0.1), seed: 1)
        simulation.requestTrip(from: origin, to: destination)
        simulation.advance(by: 10)
        #expect(simulation.vehicleCount == 0)
        #expect(simulation.pendingTripCount == 1)
        #expect(simulation.plannedPath(from: origin, to: destination).isEmpty)

        for x in 4..<8 {
            try simulation.addRoad(from: GridPoint(x, 0), to: GridPoint(x + 1, 0))
        }
        #expect(simulation.plannedPath(from: origin, to: destination).count == 9)
        simulation.advance(by: 90)
        #expect(simulation.statistics.arrivals == 1)
        #expect(simulation.statistics.safetyInterventions == 0)
    }

    @Test("Removing the road under a car sends it home; it leaves again once the road is rebuilt")
    func removeRoadUnderCar() throws {
        var network = try straightRoad(to: 8)
        let origin = network.node(at: GridPoint(0, 0))
        let destination = network.node(at: GridPoint(8, 0))
        let simulation = Simulation(network: network, config: SimulationConfig(timeStep: 0.1), seed: 1)
        simulation.requestTrip(from: origin, to: destination)
        simulation.advance(by: 15)
        let car = try #require(simulation.vehicles.first)
        let lane = simulation.network[lane: car.lane]
        let a = simulation.network[node: lane.from].point
        let b = simulation.network[node: lane.to].point

        try simulation.removeRoad(from: a, to: b)
        #expect(simulation.vehicleCount == 0)
        #expect(simulation.pendingTripCount == 1)
        #expect(simulation.statistics.vehiclesSentHome == 1)

        try simulation.addRoad(from: a, to: b)
        simulation.advance(by: 90)
        #expect(simulation.statistics.arrivals == 1)
        #expect(simulation.statistics.safetyInterventions == 0)
    }

    @Test("A driver whose road ahead is removed turns back and takes the other way")
    func detourAfterRemoval() throws {
        let scenario = Scenarios.twoRoutes()
        let simulation = Simulation(network: scenario.network, config: SimulationConfig(timeStep: 0.1), seed: 1)
        simulation.requestTrip(from: scenario.origin, to: scenario.destination)
        simulation.advance(by: 6)
        let car = try #require(simulation.vehicles.first)
        let firstLane = try #require(scenario.network.lane(from: GridPoint(0, 0), to: GridPoint(1, 0)))
        #expect(car.lane == firstLane)

        try simulation.removeRoad(from: GridPoint(3, 0), to: GridPoint(4, 0))
        #expect(simulation.vehicleCount == 1)
        simulation.advance(by: 200)
        #expect(simulation.statistics.arrivals == 1)
        #expect(simulation.statistics.vehiclesSentHome == 0)
        #expect(simulation.statistics.safetyInterventions == 0)
    }

    @Test("A car cut off from its destination goes back home")
    func cutOffCarGoesHome() throws {
        var network = try straightRoad(to: 8)
        let origin = network.node(at: GridPoint(0, 0))
        let destination = network.node(at: GridPoint(8, 0))
        let simulation = Simulation(network: network, config: SimulationConfig(timeStep: 0.1), seed: 1)
        simulation.requestTrip(from: origin, to: destination)
        simulation.advance(by: 10)
        #expect(simulation.vehicleCount == 1)
        try simulation.removeRoad(from: GridPoint(6, 0), to: GridPoint(7, 0))
        #expect(simulation.vehicleCount == 0)
        #expect(simulation.pendingTripCount == 1)
        #expect(simulation.statistics.vehiclesSentHome == 1)
    }

    @Test("A junction built while cars drive through causes no collision")
    func junctionBuiltUnderTraffic() throws {
        var network = try straightRoad(to: 10)
        let origin = network.node(at: GridPoint(0, 0))
        let destination = network.node(at: GridPoint(10, 0))
        let simulation = Simulation(network: network, config: SimulationConfig(timeStep: 0.1), seed: 1)
        simulation.addDemand(Demand(origin: origin, destinations: [destination], vehiclesPerHour: 600))
        simulation.advance(by: 40)
        try simulation.addRoad(from: GridPoint(5, 0), to: GridPoint(5, 1))
        let junction = try #require(simulation.network.nodeID(at: GridPoint(5, 0)))
        #expect(simulation.network.effectiveControl(of: junction) == .priority)
        simulation.advance(by: 120)
        #expect(simulation.statistics.arrivals > 10)
        #expect(simulation.statistics.safetyInterventions == 0)
    }

    @Test("A house only keeps a few trips waiting when it has no road")
    func pendingCap() throws {
        var network = try straightRoad(to: 2)
        let house = network.node(at: GridPoint(0, 5))
        let destination = network.node(at: GridPoint(2, 0))
        let config = SimulationConfig(timeStep: 0.1, maxPendingTripsPerOrigin: 3)
        let simulation = Simulation(network: network, config: config, seed: 1)
        simulation.addDemand(Demand(origin: house, destinations: [destination], vehiclesPerHour: 3600))
        simulation.advance(by: 30)
        #expect(simulation.pendingTrips(at: house) == 3)
        #expect(simulation.vehicleCount == 0)
    }
}

@Suite("Trip events")
struct TripEventTests {
    @Test("Each arrival is reported once, with its origin and destination")
    func arrivalsAreReported() throws {
        var network = RoadNetwork()
        try network.addPath((0...4).map { GridPoint($0, 0) })
        let origin = network.node(at: GridPoint(0, 0))
        let destination = network.node(at: GridPoint(4, 0))
        let simulation = Simulation(network: network, config: SimulationConfig(timeStep: 0.1), seed: 1)
        simulation.requestTrip(from: origin, to: destination)
        simulation.advance(by: 60)
        let arrivals = simulation.takeArrivals()
        #expect(arrivals.count == 1)
        #expect(arrivals.first?.origin == origin)
        #expect(arrivals.first?.destination == destination)
        #expect(simulation.takeArrivals().isEmpty)
    }

    @Test("A building's node can be added while running, and reachability follows the roads")
    func nodesAndReachability() throws {
        var network = RoadNetwork()
        try network.addPath((0...2).map { GridPoint($0, 0) })
        let origin = network.node(at: GridPoint(0, 0))
        let simulation = Simulation(network: network, config: SimulationConfig(timeStep: 0.1), seed: 1)
        simulation.advance(by: 1)
        let building = simulation.node(at: GridPoint(4, 0))
        #expect(simulation.node(at: GridPoint(4, 0)) == building)
        #expect(!simulation.canReach(from: origin, to: building))
        try simulation.addRoad(from: GridPoint(2, 0), to: GridPoint(3, 0))
        try simulation.addRoad(from: GridPoint(3, 0), to: GridPoint(4, 0))
        #expect(simulation.canReach(from: origin, to: building))
        simulation.advance(by: 5)
        #expect(simulation.statistics.safetyInterventions == 0)
    }
}
