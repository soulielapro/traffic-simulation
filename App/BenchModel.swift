import Foundation
import Observation
import TrafficEngine

/// The three experiments of the test bench.
enum BenchScenario: String, CaseIterable, Identifiable {
    case ring
    case crossroads
    case town

    var id: String { rawValue }

    var title: String {
        switch self {
        case .ring: return "Anneau"
        case .crossroads: return "Carrefour"
        case .town: return "Petite ville"
        }
    }

    var explanation: String {
        switch self {
        case .ring:
            return "Des voitures tournent sur une boucle de 2 km, sans aucun obstacle. Au-delà d'environ 120 voitures (60 par km), un léger freinage s'amplifie en vague d'arrêts qui remonte la file : c'est le bouchon fantôme. Couleur : vitesse, du rouge (arrêt) au vert."
        case .crossroads:
            return "Quatre routes se croisent. Augmente la demande et compare les trois types de carrefour : la priorité sature vers 1 600 véhicules/h et la file remonte les branches, le giratoire écoule plus, les feux imposent des arrêts même à faible trafic."
        case .town:
            return "Des maisons (en haut et à gauche) envoient des conducteurs vers des lieux de travail (en bas et à droite). Les itinéraires s'adaptent aux bouchons, avec un giratoire, deux feux et un raccourci en diagonale."
        }
    }
}

/// Junction types offered on the crossroads, with their French names.
enum CrossroadsControl: String, CaseIterable, Identifiable {
    case priority
    case trafficLight
    case roundabout

    var id: String { rawValue }

    var title: String {
        switch self {
        case .priority: return "Priorité"
        case .trafficLight: return "Feux"
        case .roundabout: return "Giratoire"
        }
    }

    var engineValue: JunctionControl {
        switch self {
        case .priority: return .automatic
        case .trafficLight: return .trafficLight
        case .roundabout: return .roundabout
        }
    }
}

/// Runs the simulation of the selected experiment and publishes a snapshot for every frame.
@MainActor
@Observable
final class BenchModel {
    var scenario: BenchScenario = .ring
    /// Ring: number of vehicles on the 2 km loop.
    var ringVehicleCount: Double = 140
    /// Imperfect drivers (small random accelerations).
    var driverNoise = true
    var crossroadsControl: CrossroadsControl = .priority
    /// Crossroads: vehicles per hour arriving on each arm.
    var crossroadsDemand: Double = 300
    /// Town: vehicles per hour leaving each home.
    var townDemand: Double = 300
    var isRunning = true
    /// Simulated seconds per real second.
    var speed: Double = 2

    private(set) var snapshot: SimulationSnapshot?
    private(set) var geometry = NetworkGeometry.empty

    @ObservationIgnored private var simulation: Simulation?
    @ObservationIgnored private var accumulator: Double = 0
    /// Demands are added at a base rate of 100 vehicles/h and scaled by the slider.
    private static let baseRate: Double = 100

    init() {
        rebuild()
    }

    /// Starts the selected experiment again from the beginning, with the current settings.
    func rebuild() {
        let noise = driverNoise ? 0.3 : 0
        let newSimulation: Simulation
        switch scenario {
        case .ring:
            let ring = Scenarios.ringRoad()
            let config = SimulationConfig(accelerationNoise: noise, cornerSlowdown: false)
            newSimulation = Simulation(network: ring.network, config: config, seed: 1)
            Scenarios.populate(newSimulation, ring: ring, count: Int(ringVehicleCount.rounded()))
        case .crossroads:
            let crossroads = Scenarios.crossroads(armLength: 4, control: crossroadsControl.engineValue)
            newSimulation = Simulation(network: crossroads.network, config: SimulationConfig(accelerationNoise: noise), seed: 1)
            Scenarios.addCrossroadsDemand(newSimulation, crossroads: crossroads, vehiclesPerHourPerArm: Self.baseRate)
        case .town:
            let town = Scenarios.town()
            newSimulation = Simulation(network: town.network, config: SimulationConfig(accelerationNoise: noise), seed: 1)
            Scenarios.addTownDemand(newSimulation, town: town, vehiclesPerHourPerHome: Self.baseRate)
        }
        simulation = newSimulation
        accumulator = 0
        geometry = NetworkGeometry(network: newSimulation.network)
        applyDemand()
        snapshot = newSimulation.snapshot()
    }

    /// Applies the demand slider to the running simulation, without restarting it.
    func applyDemand() {
        guard let simulation else { return }
        switch scenario {
        case .ring: simulation.demandMultiplier = 0
        case .crossroads: simulation.demandMultiplier = crossroadsDemand / Self.baseRate
        case .town: simulation.demandMultiplier = townDemand / Self.baseRate
        }
    }

    /// Animation loop: advances the simulation by the elapsed real time times the speed, in the
    /// engine's fixed steps, about 30 times per second (the step is 1/30 s), 4 times a second
    /// while paused. Ends when the view disappears.
    func run() async {
        let clock = ContinuousClock()
        var last = clock.now
        while !Task.isCancelled {
            try? await Task.sleep(for: isRunning ? .milliseconds(33) : .milliseconds(250))
            let now = clock.now
            let elapsed = now - last
            last = now
            guard isRunning, let simulation else { continue }
            let components = elapsed.components
            let seconds = Double(components.seconds) + Double(components.attoseconds) / 1e18
            // A frame that took long (app in the background) does not trigger a burst of steps.
            accumulator += min(seconds, 0.1) * speed
            let timeStep = simulation.config.timeStep
            var steps = 0
            while accumulator >= timeStep && steps < 60 {
                simulation.step()
                accumulator -= timeStep
                steps += 1
            }
            if steps == 60 { accumulator = 0 }
            if steps > 0 {
                snapshot = simulation.snapshot()
            }
        }
    }

    /// Advances by one second of simulated time (button when paused).
    func stepOnce() {
        guard let simulation else { return }
        simulation.advance(by: 1)
        snapshot = simulation.snapshot()
    }

    /// Colours by speed for the ring, by destination elsewhere.
    var colorsBySpeed: Bool { scenario == .ring }

    var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "Version \(version) (\(build))"
    }
}
