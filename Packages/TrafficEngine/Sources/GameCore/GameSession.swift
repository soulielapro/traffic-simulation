import Foundation
import TrafficEngine

/// Equipment the player owns and has not used yet.
public struct Inventory: Sendable, Equatable, Codable {
    public var roundabouts: Int
    public var trafficLights: Int
    public var bridges: Int
    public var tunnels: Int
    /// Motorway tiles: one per motorway segment on land.
    public var motorwayTiles: Int

    public init(roundabouts: Int = 0, trafficLights: Int = 0, bridges: Int = 0, tunnels: Int = 0, motorwayTiles: Int = 0) {
        self.roundabouts = roundabouts
        self.trafficLights = trafficLights
        self.bridges = bridges
        self.tunnels = tunnels
        self.motorwayTiles = motorwayTiles
    }
}

/// A reward offered at the start of a new week.
public enum Reward: Sendable, Equatable, Hashable {
    case roadTiles(Int)
    case roundabouts(Int)
    case trafficLights(Int)
    case bridges(Int)
    case tunnels(Int)
    case motorway(Int)

    /// Every reward that can be offered, in a fixed order.
    public static let pool: [Reward] = [
        .roundabouts(1), .trafficLights(2), .bridges(2), .tunnels(1), .motorway(8), .roadTiles(15),
    ]
}

/// Settings of a game. The defaults are the normal game; tests change some of them.
public struct GameRules: Sendable, Equatable, Codable {
    /// Simulated seconds in a game day.
    public var dayLength: Double
    /// Road tiles at the start, given every new day, and given at the start of every week.
    public var startingStock: Int
    public var dailyStock: Int
    public var weeklyStock: Int
    /// Equipment at the start.
    public var startingInventory: Inventory
    /// Cars of each house: a house can serve that many demands at once.
    public var carsPerHouse: Int
    /// Demands ("pins") that appear at a destination per minute, per house of its colour that
    /// has a road to it, on the first day; the rate grows by `demandGrowthPerDay` every day.
    /// Houses not yet connected do not add demand, so a house the player cannot reach in time
    /// does not make the game harder.
    public var pinsPerMinutePerHouse: Double
    /// Houses counted for the demand even when fewer are connected (at most the houses of the
    /// colour): a destination asks for visits from the start.
    public var minimumDemandHouses: Int
    /// Growth of the demand per house, each day (0.04: +4 % a day)...
    public var demandGrowthPerDay: Double
    /// ...up to this factor (1.5: +50 %, reached on day 13 with the defaults). Bounded so that
    /// two cars per house can keep up when the roads are short and fluid: the game is then lost
    /// to traffic jams, not to arithmetic.
    public var maximumDemandGrowth: Double
    /// From this many demands still waiting for a car, a destination overflows and its
    /// countdown runs. Demands with a car on its way do not count.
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
        startingStock: Int = 35,
        dailyStock: Int = 6,
        weeklyStock: Int = 20,
        startingInventory: Inventory = Inventory(roundabouts: 1, bridges: 1),
        carsPerHouse: Int = 2,
        pinsPerMinutePerHouse: Double = 0.6,
        minimumDemandHouses: Int = 2,
        demandGrowthPerDay: Double = 0.04,
        maximumDemandGrowth: Double = 1.5,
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
        self.weeklyStock = weeklyStock
        self.startingInventory = startingInventory
        self.carsPerHouse = carsPerHouse
        self.pinsPerMinutePerHouse = pinsPerMinutePerHouse
        self.minimumDemandHouses = minimumDemandHouses
        self.demandGrowthPerDay = demandGrowthPerDay
        self.maximumDemandGrowth = maximumDemandGrowth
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
    /// Demands waiting for a car (they count towards the overflow).
    public let waiting: Int
    /// Demands with a car on its way.
    public let onTheWay: Int
    /// Demands not yet served: waiting, or with a car on its way.
    public var pins: Int { waiting + onTheWay }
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
    /// A new week has started: the game waits for the player to pick a reward.
    case choosingReward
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
    public private(set) var inventory: Inventory
    /// The two rewards offered while `phase` is `.choosingReward`.
    public private(set) var offeredRewards: [Reward] = []
    /// Bridges and tunnels built, to draw them and to erase each one as a whole.
    public private(set) var crossings: [Crossing] = []
    public private(set) var score = 0
    public private(set) var phase = GamePhase.playing
    /// Segments built since the start (used to trigger feedback on screen).
    public private(set) var builtSegments = 0
    /// Simulation steps played since the start (pauses do not count).
    public private(set) var stepCount = 0
    /// Everything needed to rebuild this game exactly: the seed, the rules and the player's
    /// actions with the step at which each happened (see `GameRecord`).
    public private(set) var record: GameRecord
    private var replayIndex = 0

    private var random: SeededGenerator
    private var houseStates: [HouseState] = []
    private var destinationStates: [DestinationState] = []
    private var returns: [(time: Double, from: NodeID, to: NodeID)] = []
    private var colorByNode: [Int: BuildingColor] = [:]
    private var lastDay = 1
    private var rewardedWeek = 1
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
        self.inventory = rules.startingInventory
        self.random = SeededGenerator(seed: seed ^ 0x5EED_0F_6A3E)
        self.nextHouseTime = rules.houseInterval
        self.record = GameRecord(seed: seed, rules: rules)

        // The network does not check the terrain itself: bridges and tunnels are allowed by the
        // road planner, which knows the inventory.
        let config = SimulationConfig(accelerationNoise: 0.2)
        simulation = Simulation(network: RoadNetwork(), config: config, seed: seed)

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
        stepCount += 1
        record.steps = stepCount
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

    /// What a stroke along these cells would build, as a street or a motorway.
    public func plan(cells: [GridPoint], kind: RoadKind = .street) -> RoadPlan {
        RoadPlanner.plan(
            cells: cells,
            map: map,
            network: simulation.network,
            stock: kind == .motorway ? inventory.motorwayTiles : stock,
            kind: kind,
            bridges: inventory.bridges,
            tunnels: inventory.tunnels
        )
    }

    /// Builds the segments of a plan; returns how many were built.
    @discardableResult
    public func build(_ plan: RoadPlan) -> Int {
        guard phase == .playing else { return 0 }
        var crossingOf: [RoadSegment: Int] = [:]
        for (index, crossing) in plan.crossings.enumerated() {
            for segment in crossing.segments {
                crossingOf[segment] = index
            }
        }
        var count = 0
        var builtCrossings = Set<Int>()
        for segment in plan.segments {
            let crossingIndex = crossingOf[segment]
            if let crossingIndex, !builtCrossings.contains(crossingIndex) {
                // A bridge or tunnel is paid once, before its first segment.
                let kind = plan.crossings[crossingIndex].kind
                if kind == .bridge {
                    guard inventory.bridges > 0 else { break }
                    inventory.bridges -= 1
                } else {
                    guard inventory.tunnels > 0 else { break }
                    inventory.tunnels -= 1
                }
                builtCrossings.insert(crossingIndex)
                crossings.append(plan.crossings[crossingIndex])
            } else if crossingIndex == nil {
                if plan.kind == .motorway {
                    guard inventory.motorwayTiles > 0 else { break }
                } else {
                    guard stock > 0 else { break }
                }
            }
            do {
                try simulation.addRoad(from: segment.a, to: segment.b, kind: plan.kind)
            } catch {
                break
            }
            if crossingIndex == nil {
                if plan.kind == .motorway { inventory.motorwayTiles -= 1 } else { stock -= 1 }
            }
            count += 1
        }
        builtSegments += count
        if count > 0 {
            record.actions.append(RecordedAction(step: stepCount, action: .build(plan)))
        }
        return count
    }

    /// Erases a road segment and gives its tile back. Erasing part of a bridge or a tunnel
    /// erases all of it and gives the bridge or tunnel back.
    @discardableResult
    public func erase(_ segment: RoadSegment) -> Bool {
        guard phase == .playing, let kind = simulation.network.kind(of: segment) else { return false }
        if let index = crossings.firstIndex(where: { $0.segments.contains(segment) }) {
            let crossing = crossings.remove(at: index)
            for part in crossing.segments {
                try? simulation.removeRoad(from: part.a, to: part.b)
            }
            if crossing.kind == .bridge { inventory.bridges += 1 } else { inventory.tunnels += 1 }
            record.actions.append(RecordedAction(step: stepCount, action: .erase(segment)))
            return true
        }
        do {
            try simulation.removeRoad(from: segment.a, to: segment.b)
        } catch {
            return false
        }
        if kind == .motorway { inventory.motorwayTiles += 1 } else { stock += 1 }
        record.actions.append(RecordedAction(step: stepCount, action: .erase(segment)))
        return true
    }

    // MARK: - Junction equipment

    /// The control of the junction at a cell; nil when the cell is not a junction (fewer than
    /// three roads).
    public func junctionControl(at point: GridPoint) -> JunctionControl? {
        guard simulation.network.degree(at: point) >= 3 else { return nil }
        return simulation.network.control(at: point) ?? .automatic
    }

    /// Puts a roundabout or traffic lights on a junction (taken from the inventory), or back to
    /// priority rules (`.automatic`, which gives the equipment back). Returns false when not
    /// possible.
    @discardableResult
    public func equip(_ control: JunctionControl, at point: GridPoint) -> Bool {
        guard phase == .playing, let current = junctionControl(at: point), current != control else { return false }
        switch control {
        case .roundabout:
            guard inventory.roundabouts > 0 else { return false }
            inventory.roundabouts -= 1
        case .trafficLight:
            guard inventory.trafficLights > 0 else { return false }
            inventory.trafficLights -= 1
        case .automatic:
            break
        }
        switch current {
        case .roundabout: inventory.roundabouts += 1
        case .trafficLight: inventory.trafficLights += 1
        case .automatic: break
        }
        simulation.setControl(control, at: point)
        record.actions.append(RecordedAction(step: stepCount, action: .equip(control, point)))
        return true
    }

    // MARK: - Weekly rewards

    /// Takes one of the offered rewards and resumes the game.
    public func chooseReward(_ index: Int) {
        guard phase == .choosingReward, offeredRewards.indices.contains(index) else { return }
        switch offeredRewards[index] {
        case .roadTiles(let count): stock += count
        case .roundabouts(let count): inventory.roundabouts += count
        case .trafficLights(let count): inventory.trafficLights += count
        case .bridges(let count): inventory.bridges += count
        case .tunnels(let count): inventory.tunnels += count
        case .motorway(let count): inventory.motorwayTiles += count
        }
        offeredRewards = []
        phase = .playing
        record.actions.append(RecordedAction(step: stepCount, action: .chooseReward(index)))
    }

    // MARK: - Replay

    /// Plays a recorded game again, up to step `target` (at most `record.steps`): the same
    /// seed, rules and actions at the same steps give exactly the same game. Call it on a new
    /// session made with the record's seed and rules, in several calls if needed (each one
    /// carries on where the previous one stopped). The session records the actions again as
    /// it replays them, so its own record ends up equal to the one replayed.
    public func replay(_ source: GameRecord, upTo target: Int) {
        let end = min(target, source.steps)
        while true {
            while replayIndex < source.actions.count && source.actions[replayIndex].step <= stepCount {
                apply(source.actions[replayIndex].action)
                replayIndex += 1
            }
            guard stepCount < end else { break }
            let before = stepCount
            step()
            // Paused (waiting for a reward that the record does not hold, or lost): stop.
            if stepCount == before { break }
        }
    }

    private func apply(_ action: PlayerAction) {
        switch action {
        case .build(let plan): build(plan)
        case .erase(let segment): erase(segment)
        case .equip(let control, let point): equip(control, at: point)
        case .chooseReward(let index): chooseReward(index)
        }
    }

    private func offerRewards() {
        var pool = Reward.pool
        var offer: [Reward] = []
        while offer.count < 2 && !pool.isEmpty {
            offer.append(pool.remove(at: random.index(below: pool.count)))
        }
        offeredRewards = offer
        stock += rules.weeklyStock
        phase = .choosingReward
    }

    // MARK: - Reading the state

    public var houseNodes: [NodeID] { houseStates.map(\.node) }
    public var destinationNodes: [NodeID] { destinationStates.map(\.node) }

    /// Colour of the destination at a node index (for the colour of the cars going there).
    public func color(ofDestinationNode index: Int) -> BuildingColor? {
        colorByNode[index]
    }

    /// Colour of the building at a node, destination or house: the colour of the cars driving
    /// to it (a car keeps its colour on its way back home). Nil for a node without a building.
    public func color(ofBuildingNode index: Int) -> BuildingColor? {
        if let color = colorByNode[index] { return color }
        return houseStates.first { $0.node.rawValue == index }?.house.color
    }

    public var destinationStatuses: [DestinationStatus] {
        destinationStates.map { (state: DestinationState) -> DestinationStatus in
            var progress: Double?
            if let since = state.overflowSince {
                progress = min(1, (time - since) / max(rules.overflowDelay, 0.001))
            }
            return DestinationStatus(destination: state.destination, waiting: state.unassigned, onTheWay: state.enRoute, overflowProgress: progress)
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
        if phase == .playing && week > rewardedWeek {
            rewardedWeek = week
            offerRewards()
        }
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
        let growth = min(1 + rules.demandGrowthPerDay * Double(day - 1), max(rules.maximumDemandGrowth, 1))
        for index in destinationStates.indices {
            let color = destinationStates[index].destination.color
            let houses = houseStates.filter { $0.house.color == color }.count
            guard houses > 0 else {
                destinationStates[index].nextPinTime = time + 10
                continue
            }
            guard time >= destinationStates[index].nextPinTime else { continue }
            destinationStates[index].unassigned += 1
            let node = destinationStates[index].node
            let connected = houseStates.filter { $0.house.color == color && simulation.canReach(from: $0.node, to: node) }.count
            let counted = max(connected, min(houses, rules.minimumDemandHouses))
            let perMinute = rules.pinsPerMinutePerHouse * Double(counted) * growth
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
            // Only the demands still waiting for a car: a car on its way is the demand being
            // served. A destination overflows when cars do not leave fast enough (houses too
            // few or too far, or cars stuck in traffic and not back home).
            if destinationStates[index].unassigned >= rules.overflowPins {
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
        let targets = anchor.map { roadCells(connectedTo: $0) } ?? []
        guard let point = map.spotForHouse(near: anchor, joining: targets, network: simulation.network, random: &random) else { return }
        addHouse(House(point: point, color: color))
    }

    /// The cells a new road can join to reach `point`: the cells of the roads connected to it,
    /// or the point itself while it has no road. Sorted, so that the game stays reproducible.
    private func roadCells(connectedTo point: GridPoint) -> [GridPoint] {
        let segments = simulation.network.roadSegments
        var neighbours: [GridPoint: [GridPoint]] = [:]
        for segment in segments {
            neighbours[segment.a, default: []].append(segment.b)
            neighbours[segment.b, default: []].append(segment.a)
        }
        var seen: Set<GridPoint> = [point]
        var queue = [point]
        var head = 0
        while head < queue.count {
            let current = queue[head]
            head += 1
            for next in neighbours[current] ?? [] where !seen.contains(next) {
                seen.insert(next)
                queue.append(next)
            }
        }
        return queue.sorted()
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
