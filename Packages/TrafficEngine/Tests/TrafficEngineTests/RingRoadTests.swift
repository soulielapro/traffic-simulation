import Testing
@testable import TrafficEngine

/// The ring road of 2 km (11 x 11 cells), with straight-road behaviour (no slowing at the
/// corners), reproduces the textbook phenomena of traffic flow.
@Suite("Ring road")
struct RingRoadTests {
    struct Measure {
        /// Vehicles per hour passing a point, averaged over the loop.
        let flow: Double
        let minimumSpeed: Double
        let maximumSpeed: Double
        let speedSpread: Double
        let interventions: Int
    }

    /// Runs the ring with `count` vehicles: `warmUp` seconds to settle, then measures the flow
    /// over `duration` seconds.
    func run(count: Int, warmUp: Double = 300, duration: Double = 200) -> Measure {
        let ring = Scenarios.ringRoad()
        let config = SimulationConfig(timeStep: 0.1, cornerSlowdown: false)
        let simulation = Simulation(network: ring.network, config: config, seed: 1)
        Scenarios.populate(simulation, ring: ring, count: count)
        simulation.advance(by: warmUp)
        let before = ring.loop.reduce(0) { $0 + simulation.exits(fromLane: $1) }
        simulation.advance(by: duration)
        let after = ring.loop.reduce(0) { $0 + simulation.exits(fromLane: $1) }
        let flow = Double(after - before) / Double(ring.loop.count) / duration * 3600

        let speeds = simulation.vehicles.map(\.speed)
        let mean = speeds.reduce(0.0, +) / Double(speeds.count)
        let variance = speeds.reduce(0.0) { $0 + ($1 - mean) * ($1 - mean) } / Double(speeds.count)
        return Measure(
            flow: flow,
            minimumSpeed: speeds.min() ?? 0,
            maximumSpeed: speeds.max() ?? 0,
            speedSpread: variance.squareRoot(),
            interventions: simulation.statistics.safetyInterventions
        )
    }

    @Test("Light traffic (20 vehicles/km) flows smoothly, close to the speed limit")
    func freeFlow() {
        let measure = run(count: 40)
        #expect(measure.minimumSpeed > 12.5)
        #expect(measure.speedSpread < 0.5)
        #expect(measure.interventions == 0)
    }

    @Test("Dense traffic (70 vehicles/km) breaks into a stop-and-go wave without any obstacle")
    func phantomJam() {
        let measure = run(count: 140)
        // Some drivers are stopped in the wave while others drive at a good speed ahead of it.
        #expect(measure.minimumSpeed < 1)
        #expect(measure.maximumSpeed > 6)
        #expect(measure.speedSpread > 2)
        #expect(measure.interventions == 0)
    }

    @Test("Flow rises with density up to about 1,700 vehicles/h, then falls (fundamental diagram)")
    func fundamentalDiagram() {
        let light = run(count: 40)
        let critical = run(count: 100)
        let jammed = run(count: 220)
        #expect(critical.flow > light.flow * 1.5)
        #expect(critical.flow > jammed.flow * 1.6)
        #expect(critical.flow > 1500 && critical.flow < 2100)
        #expect(jammed.interventions == 0)
    }
}
