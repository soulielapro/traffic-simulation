import Testing
@testable import TrafficEngine

@Suite("Junctions")
struct JunctionTests {
    struct Outcome {
        let arrivals: Int
        let vehicles: Int
        /// Stopped vehicles on lanes that do not touch the junction: the queue has spilled back.
        let stoppedFarFromJunction: Int
        let pending: Int
        let interventions: Int
    }

    func runCrossroads(_ control: JunctionControl, vehiclesPerHourPerArm rate: Double, duration: Double = 600) -> Outcome {
        let crossroads = Scenarios.crossroads(control: control)
        let simulation = Simulation(network: crossroads.network, config: SimulationConfig(timeStep: 0.1), seed: 3)
        Scenarios.addCrossroadsDemand(simulation, crossroads: crossroads, vehiclesPerHourPerArm: rate)
        simulation.advance(by: duration)
        let network = crossroads.network
        let far = simulation.vehicles.filter { vehicle in
            let lane = network[lane: vehicle.lane]
            return vehicle.speed < 1 && lane.to != crossroads.center && lane.from != crossroads.center
        }.count
        return Outcome(
            arrivals: simulation.statistics.arrivals,
            vehicles: simulation.vehicleCount,
            stoppedFarFromJunction: far,
            pending: simulation.pendingTripCount,
            interventions: simulation.statistics.safetyInterventions
        )
    }

    @Test("Light traffic gets through every kind of junction without queues", arguments: JunctionControl.allCases)
    func lightTraffic(control: JunctionControl) {
        let outcome = runCrossroads(control, vehiclesPerHourPerArm: 150)
        // 4 arms x 150 vehicles/h x 10 min = 100 trips, minus those still on their way.
        #expect(outcome.arrivals >= 85)
        #expect(outcome.vehicles <= 10)
        #expect(outcome.pending == 0)
        #expect(outcome.interventions == 0)
    }

    @Test("A saturated priority junction caps the flow and the queue spills back up the arms")
    func prioritySaturation() {
        let outcome = runCrossroads(.automatic, vehiclesPerHourPerArm: 600)
        // Demand is 2,400 vehicles/h; one vehicle every 2 s is at most 1,800 vehicles/h.
        let throughput = Double(outcome.arrivals) / 600 * 3600
        #expect(throughput < 1900)
        #expect(outcome.stoppedFarFromJunction >= 10)
        #expect(outcome.interventions == 0)
    }

    @Test("Under the same heavy demand, a roundabout carries more traffic and keeps queues short")
    func roundaboutBeatsPriority() {
        let priority = runCrossroads(.automatic, vehiclesPerHourPerArm: 600)
        let roundabout = runCrossroads(.roundabout, vehiclesPerHourPerArm: 600)
        #expect(Double(roundabout.arrivals) > Double(priority.arrivals) * 1.2)
        #expect(roundabout.stoppedFarFromJunction * 3 < priority.stoppedFarFromJunction)
        #expect(roundabout.interventions == 0)
    }

    @Test("A car stops at a red light and goes through only on green")
    func redLight() throws {
        let crossroads = Scenarios.crossroads(control: .trafficLight)
        let network = crossroads.network
        let simulation = Simulation(network: network, config: SimulationConfig(timeStep: 0.1), seed: 1)
        let approach = try #require(network.lane(from: GridPoint(3, 4), to: GridPoint(4, 4)))
        let exit = try #require(network.lane(from: GridPoint(4, 4), to: GridPoint(5, 4)))

        // Wait for the start of a red period of this approach (21 s of red then).
        var waited = 0
        while !simulation.isGreen(approach) && waited < 1000 {
            simulation.step()
            waited += 1
        }
        while simulation.isGreen(approach) && waited < 2000 {
            simulation.step()
            waited += 1
        }
        #expect(!simulation.isGreen(approach))
        let car = simulation.addVehicle(onLane: approach, position: 10, speed: 8, destination: crossroads.east)

        var crossedOnRed = false
        var stoppedAtLine = false
        var crossed = false
        for _ in 0..<400 {
            let greenBefore = simulation.isGreen(approach)
            simulation.step()
            guard let state = simulation.vehicle(car) else { break }
            if state.lane == approach && state.speed < 0.05 && state.position > 45 { stoppedAtLine = true }
            if state.lane == exit && !crossed {
                crossed = true
                if !greenBefore && !simulation.isGreen(approach) { crossedOnRed = true }
            }
        }
        #expect(stoppedAtLine)
        #expect(crossed)
        #expect(!crossedOnRed)
        #expect(simulation.statistics.safetyInterventions == 0)
    }

    @Test("Drivers do not enter a junction when the exit road is full: the others keep going")
    func doNotBlockTheJunction() throws {
        let crossroads = Scenarios.crossroads(control: .automatic)
        let network = crossroads.network
        let simulation = Simulation(network: network, config: SimulationConfig(timeStep: 0.1), seed: 1)
        func lane(_ a: GridPoint, _ b: GridPoint) throws -> LaneID {
            try #require(network.lane(from: a, to: b))
        }
        // Road works close the north arm; a queue of stopped cars fills it up to the junction.
        let closed = try lane(GridPoint(4, 2), GridPoint(4, 1))
        simulation.setSpeedLimit(0, onLane: closed)
        for (a, b) in [(GridPoint(4, 2), GridPoint(4, 1)), (GridPoint(4, 3), GridPoint(4, 2)), (GridPoint(4, 4), GridPoint(4, 3))] {
            let queueLane = try lane(a, b)
            var position = 49.0
            while position > 0 {
                simulation.addVehicle(onLane: queueLane, position: position, speed: 0)
                position -= 6.6
            }
        }
        let westStart = try lane(GridPoint(1, 4), GridPoint(2, 4))
        let eastStart = try lane(GridPoint(7, 4), GridPoint(6, 4))
        let westApproach = try lane(GridPoint(3, 4), GridPoint(4, 4))
        let westToNorth = simulation.addVehicle(onLane: westStart, position: 10, speed: 8, destination: crossroads.north)
        let eastToWest = simulation.addVehicle(onLane: eastStart, position: 10, speed: 8, destination: crossroads.west)
        simulation.advance(by: 60)

        let waiting = try #require(simulation.vehicle(westToNorth))
        #expect(waiting.lane == westApproach)
        #expect(waiting.speed < 0.1)
        #expect(waiting.position > 45)
        #expect(!waiting.hasRightOfWay)
        #expect(simulation.vehicle(eastToWest) == nil)
        #expect(simulation.statistics.arrivals == 1)
        #expect(simulation.statistics.safetyInterventions == 0)
    }
}
