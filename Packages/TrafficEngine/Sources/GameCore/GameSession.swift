import Foundation
import TrafficEngine

/// Settings of a game. The defaults are the normal game; tests change some of them.
public struct GameRules: Sendable, Equatable {
    /// Simulated seconds in a game day.
    public var dayLength: Double
    /// Road tiles at the start, and given every new day (until the weekly rewards arrive).
    public var startingStock: Int
    public var dailyStock: Int
    /// Cars of each house: a house can serve that many demands at once.
    public var carsPerHouse: Int
    /// Demands ("pins") that appear at a destination per minute, per house of its colour, on
    /// the first day; the rate grows by `demandGrowthPerDay` every day.
    public var pinsPerMinutePerHouse: Double
    public var demandGrowthPerDay: Double
    /// From this many demands not yet served, a destination overflows and its countdown runs.
    public var overflowPins: Int
    /// Seconds a destination may overflow before the game is lost.
    public var overflowDelay: Double
    /// Seconds a car stays at a destination before driving home.
    public var parkingTime: Double
    /// False to keep only the buildings given at the start (tests).
    public var spawnsBuildings: Bool
    /// Seconds between two new houses (on average).
    public var houseInterval: Double
    /// Days at the start of which a new colour appears (a destination and two houses).
    public var newColorDays: [Int]

    public init(
        dayLength: Double = 120,
        startingStock: Int = 30,
        dailyStock: Int = 10,
        carsPerHouse: Int = 2,
        pinsPerMinutePerHouse: Double = 0.6,
        demandGrowthPerDay: Double = 0.12,
        overflowPins: Int = 8,
        overflowDelay: Double = 60,
        parkingTime: Double = 4,
        spawnsBuildings: Bool = true,
        houseInterval: Double = 45,
        newColorDays: [Int] = [2, 4, 7]
    ) {
        self.dayLength = dayLength
        self.startingStock = startingStock
        self.dailyStock = dailyStock
        self.carsPerHouse = carsPerHouse
        self.pinsPerMinutePerHouse = pinsPerMinutePerHouse
        self.demandGrowthPerDay = demandGrowthPerDay
        self.overflowPins = overflowPins
        self.overflowDelay = overflowDelay
        self.parkingTime = parkingTime
        self.spawnsBuildings = spawnsBuildings
        self.houseInterval = houseInterval
        self.newColorDays = newColorDays
    }
}

/// State of a destination, for the screen.
public struct DestinationStatus: Sendable, Equatable {
    public let destination: Destination
    /// Demands not yet served (waiting for a car, or with a car on its way).
    public let pins: Int
    /// How far the overflow countdown has run, from 0 to 1; nil when it is not running.
    public let overflowProgress: Double?
}

/// State of a house, for the screen.
public struct HouseStatus: Sendable, Equatable {
    public let house: House
    /// Cars out (driving, parked at a destination, or driving back).
    public let carsAway: Int
    /// Trips waiting to leave (no room yet, or no road).
    public let waitingTrips: Int
}

public enum GamePhase: Sendable, Equatable {
    case playing
    /// The game is lost: a destination overflowed for too long.
    case over
}

/// A game in progress: the map and its buildings, the traffic simulation on the roads the
/// player has built, the stock of road tiles, the demands and the score.
///
/// Destinations ask for visits ("pins"). For each pin, a car leaves the nearest house of the
/// same colour that has a car at home and a road to the destination; it parks, then drives back
/// home. A served pin scores one point. When too many pins wait at a destination for too long,
/// the game is over.
public final class GameSession {
    public let rules: GameRules
    public let simulation: Simulation
    public private(set) var map: GameMap
    public private(set) var stock: Int
    public private(set) var score = 0
    public private(set) var phase = GamePhase.playing
    /// Segments built since the start (used to trigger feedback on screen).
    public private(set) var builtSegments = 0

    private var random: SeededGenerator
    private var houseStates: [HouseState] = []
    private var destinationStates: [DestinationState] = []
    private var returns: [(time: Double, from: NodeID, to: NodeID)] = []
    private var colorByNode: [Int: BuildingColor] = [:]
    private var lastDay = 1
    private var nextHouseTime: Double
    private var startedColors = 0

    private struct HouseState {
        let house: House
        let node: NodeID
        var carsAway = 0
    }

    private struct DestinationState {
        let destination: Destination
        let node: NodeID
        /// Pins without a car yet.
        var unassigned = 0
        /// Pins with a car on its way.
        var enRoute = 0
        var nextPinTime: Double
        var overflowSince: Double?
    }

    /// - Parameters:
    ///   - map: the terrain, and the buildings present at the start (none for a normal game:
    ///     they appear as days go by when `rules.spawnsBuildings` is true).
    public init(map: GameMap, rules: GameRules = GameRules(), seed: UInt64 = 1) {
        self.rules = rules
        self.map = GameMap(terrain: map.terrain, houses: [], destinations: [])
        self.stock = rules.startingStock
        self.random = SeededGenerator(seed: seed ^ 0x5EED_0F_6A3E)
        self.nextHouseTime = rules.houseInterval

        let config = SimulationConfig(accelerationNoise: 0.2)
        simulation = Simulation(network: RoadNetwork(map: map.terrain), config: config, seed: seed)

        for destination in map.destinations {
            addDestination(destination)
        }
        for house in map.houses {
            addHouse(house)
        }
        startedColors = Set(map.destinations.map(\.color)).count
        if rules.spawnsBuildings && startedColors == 0 {
            startNewColor()
        }
    }

    // MARK: - Time

    public var time: Double { simulation.time }
    /// Current day, from 1.
    public var day: Int { Int(time / rules.dayLength) + 1 }
    /// Week (from 1) and day of the week (1 to 7).
    public var week: Int { (day - 1) / 7 + 1 }
    public var dayOfWeek: Int { (day - 1) % 7 + 1 }

    /// Advances the game by one simulation step. Does nothing once the game is over.
    public func step() {
        guard phase == .playing else { return }
        simulation.step()
        update()
    }

    public func advance(by seconds: Double) {
        let steps = Int((seconds / simulation.config.timeStep).rounded())
        guard steps > 0 else { return }
        for _ in 0..<steps where phase == .playing {
            step()
        }
    }

    // MARK: - Building roads

    /// What a stroke along these cells would build.
    public func plan(cells: [GridPoint]) -> RoadPlan {
        RoadPlanner.plan(cells: cells, map: map, network: simulation.network, stock: stock)
    }

    /// Builds the segments of a plan; returns how many were built.
    @discardableResult
    public func build(_ plan: RoadPlan) -> Int {
        guard phase == .playing else { return 0 }
        var count = 0
        for segment in plan.segments where stock > 0 {
            do {
                try simulation.addRoad(from: segment.a, to: segment.b)
                stock -= 1
                count += 1
            } catch {
                break
            }
        }
        builtSegments += count
        return count
    }

    /// Erases a road segment and gives its tile back.
    @discardableResult
    public func erase(_ segment: RoadSegment) -> Bool {
        guard phase == .playing else { return false }
        do {
            try simulation.removeRoad(from: segment.a, to: segment.b)
            stock += 1
            return true
        } catch {
            return false
        }
    }

    // MARK: - Reading the state

    public var houseNodes: [NodeID] { houseStates.map(\.node) }
    public var destinationNodes: [NodeID] { destinationStates.map(\.node) }

    /// Colour of the destination at a node index (for the colour of the cars going there).
    public func color(ofDestinationNode index: Int) -> BuildingColor? {
        colorByNode[index]
    }

    public var destinationStatuses: [DestinationStatus] {
        destinationStates.map { (state: DestinationState) -> DestinationStatus in
            var progress: Double?
            if let since = state.overflowSince {
                progress = min(1, (time - since) / max(rules.overflowDelay, 0.001))
            }
            return DestinationStatus(destination: state.destination, pins: state.unassigned + state.enRoute, overflowProgress: progress)
        }
    }

    public var houseStatuses: [HouseStatus] {
        houseStates.map { (state: HouseState) -> HouseStatus in
            HouseStatus(house: state.house, carsAway: state.carsAway, waitingTrips: simulation.pendingTrips(at: state.node))
        }
    }

    // MARK: - Game rules

    private func update() {
        handleArrivals()
        startReturns()
        if rules.spawnsBuildings {
            spawnBuildings()
        }
        if day > lastDay {
            stock += rules.dailyStock * (day - lastDay)
            lastDay = day
        }
        createPins()
        dispatchCars()
        checkOverflow()
    }

    private func handleArrivals() {
        for arrival in simulation.takeArrivals() {
            guard let origin = arrival.origin else { continue }
            if let index = destinationStates.firstIndex(where: { $0.node == arrival.destination }),
               houseStates.contains(where: { $0.node == origin }) {
                // A car reached the destination: the pin is served; it drives home after parking.
                if destinationStates[index].enRoute > 0 {
                    destinationStates[index].enRoute -= 1
                }
                score += 1
                returns.append((time + rules.parkingTime, arrival.destination, origin))
            } else if let index = houseStates.firstIndex(where: { $0.node == arrival.destination }) {
                // A car is back home.
                houseStates[index].carsAway = max(0, houseStates[index].carsAway - 1)
            }
        }
    }

    private func startReturns() {
        guard !returns.isEmpty else { return }
        var remaining: [(time: Double, from: NodeID, to: NodeID)] = []
        for trip in returns {
            if trip.time <= time {
                simulation.requestTrip(from: trip.from, to: trip.to)
            } else {
                remaining.append(trip)
            }
        }
        returns = remaining
    }

    private func createPins() {
        let growth = 1 + rules.demandGrowthPerDay * Double(day - 1)
        for index in destinationStates.indices {
            let color = destinationStates[index].destination.color
            let houses = houseStates.filter { $0.house.color == color }.count
            guard houses > 0 else {
                destinationStates[index].nextPinTime = time + 10
                continue
            }
            guard time >= destinationStates[index].nextPinTime else { continue }
            destinationStates[index].unassigned += 1
            let perMinute = rules.pinsPerMinutePerHouse * Double(houses) * growth
            let interval = 60 / max(perMinute, 0.001)
            destinationStates[index].nextPinTime = time + interval * (0.7 + 0.6 * random.nextUnit())
        }
    }

    /// Sends a car for each pin that has none yet: from the nearest house of the colour with a
    /// car at home and a road to the destination.
    private func dispatchCars() {
        for index in destinationStates.indices where destinationStates[index].unassigned > 0 {
            let target = destinationStates[index]
            while destinationStates[index].unassigned > 0 {
                var best: Int?
                var bestDistance = Double.infinity
                for (houseIndex, state) in houseStates.enumerated()
                where state.house.color == target.destination.color && state.carsAway < rules.carsPerHouse {
                    let distance = state.house.point.distance(to: target.destination.point)
                    guard distance < bestDistance, simulation.canReach(from: state.node, to: target.node) else { continue }
                    best = houseIndex
                    bestDistance = distance
                }
                guard let houseIndex = best else { break }
                houseStates[houseIndex].carsAway += 1
                destinationStates[index].unassigned -= 1
                destinationStates[index].enRoute += 1
                simulation.requestTrip(from: houseStates[houseIndex].node, to: target.node)
            }
        }
    }

    private func checkOverflow() {
        for index in destinationStates.indices {
            let pins = destinationStates[index].unassigned + destinationStates[index].enRoute
            if pins >= rules.overflowPins {
                if destinationStates[index].overflowSince == nil {
                    destinationStates[index].overflowSince = time
                }
                if let since = destinationStates[index].overflowSince, time - since >= rules.overflowDelay {
                    phase = .over
                }
            } else {
                destinationStates[index].overflowSince = nil
            }
        }
    }

    // MARK: - New buildings

    private func spawnBuildings() {
        // A new colour at the start of some days.
        let colorsDue = 1 + rules.newColorDays.filter { day >= $0 }.count
        while startedColors < min(colorsDue, BuildingColor.allCases.count) {
            startNewColor()
        }
        // A new house every so often, for the colour that has the fewest.
        if time >= nextHouseTime {
            nextHouseTime = time + rules.houseInterval * (0.75 + 0.5 * random.nextUnit())
            let colors = Array(Set(destinationStates.map(\.destination.color))).sorted { $0.rawValue < $1.rawValue }
            guard !colors.isEmpty else { return }
            var chosen = colors[0]
            var fewest = Int.max
            for color in colors {
                let count = houseStates.filter { $0.house.color == color }.count
                if count < fewest {
                    fewest = count
                    chosen = color
                }
            }
            spawnHouse(color: chosen)
        }
    }

    private func startNewColor() {
        guard startedColors < BuildingColor.allCases.count else { return }
        let color = BuildingColor.allCases[startedColors]
        startedColors += 1
        guard let point = map.spotForDestination(network: simulation.network, random: &random) else { return }
        addDestination(Destination(point: point, color: color))
        spawnHouse(color: color)
        spawnHouse(color: color)
    }

    private func spawnHouse(color: BuildingColor) {
        let anchor = destinationStates.first { $0.destination.color == color }?.destination.point
        guard let point = map.spotForHouse(near: anchor, network: simulation.network, random: &random) else { return }
        addHouse(House(point: point, color: color))
    }

    private func addDestination(_ destination: Destination) {
        map = map.adding(destination)
        let node = simulation.node(at: destination.point)
        colorByNode[node.rawValue] = destination.color
        // The first demand comes after a short grace period.
        destinationStates.append(DestinationState(destination: destination, node: node, nextPinTime: time + 20))
    }

    private func addHouse(_ house: House) {
        map = map.adding(house)
        houseStates.append(HouseState(house: house, node: simulation.node(at: house.point)))
    }
}
