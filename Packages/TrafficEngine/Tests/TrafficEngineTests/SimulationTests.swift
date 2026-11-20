import Testing
@testable import TrafficEngine

@Suite("Simulation")
struct SimulationTests {
    @Test("Alone on a straight road, a car accelerates up to the 50 km/h limit and keeps it")
    func reachesSpeedLimit() throws {
        var network = RoadNetwork()
        try network.addPath((0...25).map { GridPoint($0, 0) })
        let start = try #require(network.lane(from: GridPoint(0, 0), to: GridPoint(1, 0)))
        let simulation = Simulation(network: network, config: SimulationConfig(timeStep: 0.1), seed: 1)
        let car = simulation.addVehicle(onLane: start, position: 0, speed: 0)
        simulation.advance(by: 10)
        let early = try #require(simulation.vehicle(car))
        #expect(early.speed > 8 && early.speed < 11)
        simulation.advance(by: 30)
        let late = try #require(simulation.vehicle(car))
        #expect(abs(late.speed - RoadKind.street.speedLimit) < 0.2)
    }

    @Test("Trips wait at their origin until there is room, then all reach their destination")
    func tripsWaitForRoom() {
        let crossroads = Scenarios.crossroads()
        let simulation = Simulation(network: crossroads.network, config: SimulationConfig(timeStep: 0.1), seed: 1)
        for _ in 0..<10 {
            simulation.requestTrip(from: crossroads.west, to: crossroads.east)
        }
        simulation.advance(by: 5)
        #expect(simulation.vehicleCount >= 1 && simulation.vehicleCount < 10)
        #expect(simulation.pendingTrips(at: crossroads.west) > 0)
        simulation.advance(by: 200)
        #expect(simulation.statistics.arrivals == 10)
        #expect(simulation.vehicleCount == 0)
        #expect(simulation.statistics.meanTravelTime > 30)
        #expect(simulation.statistics.safetyInterventions == 0)
    }

    @Test("Same network, same demand, same seed: exactly the same traffic")
    func determinism() {
        func run(seed: UInt64) -> SimulationSnapshot {
            let town = Scenarios.town()
            let config = SimulationConfig(accelerationNoise: 0.3)
            let simulation = Simulation(network: town.network, config: config, seed: seed)
            Scenarios.addTownDemand(simulation, town: town, vehiclesPerHourPerHome: 240)
            simulation.advance(by: 120)
            return simulation.snapshot()
        }
        let first = run(seed: 42)
        let second = run(seed: 42)
        let other = run(seed: 43)
        #expect(!first.vehicles.isEmpty)
        #expect(first.vehicles == second.vehicles)
        #expect(first.statistics == second.statistics)
        #expect(first.vehicles != other.vehicles)
    }

    @Test("The snapshot draws cars on the right-hand side of the road")
    func snapshotDrivesOnTheRight() throws {
        var network = RoadNetwork()
        try network.addPath((0...4).map { GridPoint($0, 0) })
        let eastbound = try #require(network.lane(from: GridPoint(1, 0), to: GridPoint(2, 0)))
        let westbound = try #require(network.lane(from: GridPoint(3, 0), to: GridPoint(2, 0)))
        let simulation = Simulation(network: network, seed: 1)
        simulation.addVehicle(onLane: eastbound, position: 25, speed: 5)
        simulation.addVehicle(onLane: westbound, position: 25, speed: 5)
        let snapshot = simulation.snapshot()
        #expect(snapshot.vehicles.count == 2)
        let roadY = RoadNetwork.worldPosition(of: GridPoint(0, 0)).y
        let east = try #require(snapshot.vehicles.first { abs($0.heading) < 0.1 })
        let west = try #require(snapshot.vehicles.first { abs(abs($0.heading) - Double.pi) < 0.1 })
        // With y pointing down, the right-hand side of an eastbound car is below the road axis.
        #expect(east.y > roadY)
        #expect(west.y < roadY)
        #expect(abs(east.x - 100) < 1e-9)
    }

    @Test("A busy town runs without collisions and delivers its drivers")
    func busyTown() {
        let town = Scenarios.town()
        let config = SimulationConfig(timeStep: 0.1, accelerationNoise: 0.2)
        let simulation = Simulation(network: town.network, config: config, seed: 5)
        Scenarios.addTownDemand(simulation, town: town, vehiclesPerHourPerHome: 300)
        simulation.advance(by: 600)
        #expect(simulation.statistics.arrivals > 100)
        #expect(simulation.statistics.safetyInterventions == 0)
    }
}
