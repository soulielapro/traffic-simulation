import Testing
@testable import TrafficEngine

@Suite("Routing")
struct RoutingTests {
    @Test("Drivers take the shortest route, and avoid it once road works slow it down")
    func incidentReroute() throws {
        let scenario = Scenarios.twoRoutes()
        let network = scenario.network
        let simulation = Simulation(network: network, config: SimulationConfig(timeStep: 0.1), seed: 1)

        let before = simulation.plannedPath(from: scenario.origin, to: scenario.destination)
        #expect(before == (0...6).map { GridPoint($0, 0) })

        // Road works: 1 m/s on one lane of the short route. Routing notices at its next update.
        simulation.setSpeedLimit(1, onLane: scenario.shortRouteLane)
        simulation.advance(by: 3)
        let after = simulation.plannedPath(from: scenario.origin, to: scenario.destination)
        #expect(after.contains(GridPoint(3, 2)))
        #expect(!after.contains(GridPoint(3, 0)))
        #expect(after.last == GridPoint(6, 0))

        // A driver who leaves now goes up the left side.
        simulation.requestTrip(from: scenario.origin, to: scenario.destination)
        simulation.advance(by: 8)
        let driver = try #require(simulation.vehicles.first)
        let upLeft = try #require(network.lane(from: GridPoint(0, 0), to: GridPoint(0, 1)))
        #expect(driver.lane == upLeft)

        // Once the works are over, the short route is back.
        simulation.setSpeedLimit(nil, onLane: scenario.shortRouteLane)
        simulation.advance(by: 3)
        #expect(simulation.plannedPath(from: scenario.origin, to: scenario.destination) == before)
    }

    @Test("A closed road is avoided while another route exists")
    func closedRoad() {
        let scenario = Scenarios.twoRoutes()
        let simulation = Simulation(network: scenario.network, config: SimulationConfig(timeStep: 0.1), seed: 1)
        simulation.setSpeedLimit(0, onLane: scenario.shortRouteLane)
        simulation.advance(by: 3)
        let path = simulation.plannedPath(from: scenario.origin, to: scenario.destination)
        #expect(path.contains(GridPoint(0, 2)))
        #expect(path.last == GridPoint(6, 0))
    }

    @Test("When the short route gets congested, part of the traffic spreads onto the long one")
    func congestionSpreadsTraffic() throws {
        var network = Scenarios.twoRoutes().network
        // A side street with heavy traffic joins the short route at a priority junction.
        try network.addPath([GridPoint(3, -3), GridPoint(3, -2), GridPoint(3, -1), GridPoint(3, 0)])
        let origin = try #require(network.nodeID(at: GridPoint(0, 0)))
        let destination = try #require(network.nodeID(at: GridPoint(6, 0)))
        let sideStreet = try #require(network.nodeID(at: GridPoint(3, -3)))

        let simulation = Simulation(network: network, config: SimulationConfig(timeStep: 0.1), seed: 2)
        simulation.addDemand(Demand(origin: origin, destinations: [destination], vehiclesPerHour: 800))
        simulation.addDemand(Demand(origin: sideStreet, destinations: [destination], vehiclesPerHour: 700))

        var onLongRoute = Set<VehicleID>()
        var onShortRoute = Set<VehicleID>()
        for _ in 0..<600 {
            simulation.advance(by: 1)
            for vehicle in simulation.vehicles {
                let lane = network[lane: vehicle.lane]
                let a = network[node: lane.from].point
                let b = network[node: lane.to].point
                if a.y == 2 || b.y == 2 {
                    onLongRoute.insert(vehicle.id)
                } else if a.y == 0 && b.y == 0 && a.x < 3 && b.x < 3 {
                    onShortRoute.insert(vehicle.id)
                }
            }
        }
        #expect(onLongRoute.count >= 10)
        #expect(onShortRoute.count >= 10)
        #expect(simulation.statistics.arrivals > 120)
        #expect(simulation.statistics.safetyInterventions == 0)
    }
}
