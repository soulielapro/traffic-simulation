import Foundation
import TrafficEngine

/// Equipment the player owns and has not used yet.
public struct Inventory: Sendable, Equatable, Codable {
    public var roundabouts: Int
    public var trafficLights: Int
    public var bridges: Int
    public var tunnels: Int
    /// Raised motorways, each one between two cells (see `Motorway`).
    public var motorways: Int

    public init(roundabouts: Int = 0, trafficLights: Int = 0, bridges: Int = 0, tunnels: Int = 0, motorways: Int = 0) {
        self.roundabouts = roundabouts
        self.trafficLights = trafficLights
        self.bridges = bridges
        self.tunnels = tunnels
        self.motorways = motorways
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
        .roundabouts(1), .trafficLights(2), .bridges(2), .tunnels(1), .motorway(1), .roadTiles(15),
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
    /// Growth of the demand per house, each day (0.03: +3 % a day)...
    public var demandGrowthPerDay: Double
    /// ...up to this factor (1.5: +50 %, reached on day 18 with the defaults). With 0.3 demand
    /// a minute, 3 cars per house and houses 3 to 7 cells from their destination (round trips
    /// of 2 to 4 minutes on fluid roads), the cars keep up: the game is lost to traffic jams,
    /// not to arithmetic (see "Équilibrage (0.7.5)" in the handover notes).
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
    /// Most houses in a neighbourhood: beyond, a new neighbourhood starts.
    public var neighbourhoodSize: Int
    /// A colour gets one more destination on this day, then every `extraDestinationInterval`
    /// days (0: never): the colour with the most houses per destination.
    public var firstExtraDestinationDay: Int
    public var extraDestinationInterval: Int
    /// Size in cells of the area open to building at the start (in the middle of the map), and
    /// how much wider and taller it gets every week, up to the whole map.
    public var startingAreaWidth: Int
    public var startingAreaHeight: Int
    public var areaGrowthPerWeek: Int
    /// A motorway is among the rewards offered at least once in this many weeks.
    public var motorwayEvery: Int

    public init(
        dayLength: Double = 120,
        startingStock: Int = 35,
        dailyStock: Int = 8,
        weeklyStock: Int = 20,
        startingInventory: Inventory = Inventory(roundabouts: 1, bridges: 2),
        carsPerHouse: Int = 3,
        pinsPerMinutePerHouse: Double = 0.3,
        minimumDemandHouses: Int = 2,
        demandGrowthPerDay: Double = 0.03,
        maximumDemandGrowth: Double = 1.5,
        overflowPins: Int = 8,
        overflowDelay: Double = 60,
        parkingTime: Double = 4,
        spawnsBuildings: Bool = true,
        houseInterval: Double = 45,
        newColorDays: [Int] = [2, 5, 9, 15, 22],
        neighbourhoodSize: Int = 6,
        firstExtraDestinationDay: Int = 8,
        extraDestinationInterval: Int = 6,
        startingAreaWidth: Int = 20,
        startingAreaHeight: Int = 14,
        areaGrowthPerWeek: Int = 2,
        motorwayEvery: Int = 3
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
        self.neighbourhoodSize = neighbourhoodSize
        self.firstExtraDestinationDay = firstExtraDestinationDay
        self.extraDestinationInterval = extraDestinationInterval
        self.startingAreaWidth = startingAreaWidth
        self.startingAreaHeight = startingAreaHeight
        self.areaGrowthPerWeek = areaGrowthPerWeek
        self.motorwayEvery = motorwayEvery
    }

    /// The area open to building during a week, in the middle of a map of the given size.
    public func playArea(week: Int, mapWidth: Int, mapHeight: Int) -> CellRect {
        let growth = max(0, week - 1) * max(0, areaGrowthPerWeek)
        return CellRect(width: startingAreaWidth + growth, height: startingAreaHeight + growth, centredIn: mapWidth, mapHeight)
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
    /// Cars parked in its car park (they drive home after `GameRules.parkingTime`).
    public let parked: Int
}

/// State of a house, for the screen.
public struct HouseStatus: Sendable, Equatable {
    public let house: House
    /// Cars out (driving, parked at a destination, or driving back).
    public let carsAway: Int
    /// Trips waiting to leave (no room yet, or no road).
    public let waitingTrips: Int
    /// Cars at home, ready to leave (parked in front of the house).
    public let carsAtHome: Int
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
/// The game starts in the middle of the map; every week opens more of it. Colours arrive over
/// the days, each with a destination; colours with many houses get more destinations later.
/// Houses grow in neighbourhoods, often away from their destinations and mixed with the other
/// colours.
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
    /// Motorways built.
    public private(set) var motorways: [Motorway] = []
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
    private var extraDestinations = 0
    /// Weekly rewards offered in a row without a motorway.
    private var roundsWithoutMotorway = 0
    /// When a new colour or an extra destination found no room, the next try (the play area
    /// grows, roads get erased).
    private var nextDestinationAttempt = 0.0
    /// Cells under a motorway, where no building may appear.
    private var motorwayCells = Set<GridPoint>()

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
        self.map = GameMap(
            terrain: map.terrain,
            houses: [],
            destinations: [],
            river: map.river,
            playArea: rules.playArea(week: 1, mapWidth: map.width, mapHeight: map.height)
        )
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

    /// What a stroke along these cells would build (streets, bridges and tunnels).
    public func plan(cells: [GridPoint]) -> RoadPlan {
        RoadPlanner.plan(
            cells: cells,
            map: map,
            network: simulation.network,
            stock: stock,
            bridges: inventory.bridges,
            tunnels: inventory.tunnels
        )
    }

    /// What a motorway stroke from `start` to `end`, bulging by `bend` cells, would build.
    public func planMotorway(from start: GridPoint, to end: GridPoint, bend: Double) -> MotorwayPlan {
        RoadPlanner.planMotorway(from: start, to: end, bend: bend, map: map, network: simulation.network, available: inventory.motorways)
    }

    /// Builds a motorway (one from the inventory). Returns false when it cannot be built.
    @discardableResult
    public func build(_ motorway: Motorway) -> Bool {
        guard phase == .playing else { return false }
        let check = RoadPlanner.planMotorway(
            from: motorway.a, to: motorway.b, bend: 0, map: map, network: simulation.network, available: inventory.motorways
        )
        guard check.isBuildable else { return false }
        do {
            try simulation.addLink(from: motorway.a, to: motorway.b, length: motorway.length, kind: .motorway)
        } catch {
            return false
        }
        inventory.motorways -= 1
        motorways.append(motorway)
        updateMotorwayCells()
        builtSegments += 1
        record.actions.append(RecordedAction(step: stepCount, action: .buildMotorway(motorway)))
        return true
    }

    private func updateMotorwayCells() {
        var cells = Set<GridPoint>()
        for motorway in motorways {
            cells.formUnion(motorway.coveredCells)
        }
        motorwayCells = cells
    }

    /// The road under a point (in metres) within `radius` metres: a motorway first (it is drawn
    /// above the streets), otherwise the nearest street.
    public func road(near x: Double, _ y: Double, radius: Double) -> RoadSegment? {
        var best: Motorway?
        var bestDistance = radius
        for motorway in motorways {
            let distance = motorway.distance(toX: x, y: y)
            if distance <= bestDistance {
                bestDistance = distance
                best = motorway
            }
        }
        if let best { return best.segment }
        return RoadPlanner.segment(near: x, y, in: simulation.network, radius: radius)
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
                guard stock > 0 else { break }
            }
            do {
                try simulation.addRoad(from: segment.a, to: segment.b, kind: plan.kind)
            } catch {
                break
            }
            if crossingIndex == nil {
                stock -= 1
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
    /// erases all of it and gives the bridge or tunnel back; erasing a motorway gives it back.
    @discardableResult
    public func erase(_ segment: RoadSegment) -> Bool {
        guard phase == .playing, let kind = simulation.network.kind(of: segment) else { return false }
        if let index = motorways.firstIndex(where: { $0.segment == segment }) {
            do {
                try simulation.removeRoad(from: segment.a, to: segment.b)
            } catch {
                return false
            }
            motorways.remove(at: index)
            updateMotorwayCells()
            inventory.motorways += 1
            record.actions.append(RecordedAction(step: stepCount, action: .erase(segment)))
            return true
        }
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
        if kind == .motorway { inventory.motorways += 1 } else { stock += 1 }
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
        case .motorway(let count): inventory.motorways += count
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
        case .buildMotorway(let motorway): build(motorway)
        case .erase(let segment): erase(segment)
        case .equip(let control, let point): equip(control, at: point)
        case .chooseReward(let index): chooseReward(index)
        }
    }

    /// Offers two different rewards, drawn at random according to how useful each one is now
    /// (`rewardWeight`): no tunnel without hills in the open area, no bridge without water, more
    /// junction equipment when there are many junctions, less of what is already in stock.
    private func offerRewards() {
        var pool = Reward.pool.map { (reward: $0, weight: rewardWeight($0)) }.filter { $0.weight > 0 }
        var offer: [Reward] = []
        // A motorway at least every third week: they matter more and more as the map grows.
        if roundsWithoutMotorway >= rules.motorwayEvery - 1,
           let index = pool.firstIndex(where: { if case .motorway = $0.reward { return true } else { return false } }) {
            offer.append(pool.remove(at: index).reward)
        }
        while offer.count < 2 && !pool.isEmpty {
            let total = pool.reduce(0) { $0 + $1.weight }
            var draw = random.nextUnit() * total
            var chosen = pool.count - 1
            for (index, entry) in pool.enumerated() {
                draw -= entry.weight
                if draw < 0 {
                    chosen = index
                    break
                }
            }
            offer.append(pool.remove(at: chosen).reward)
        }
        let hasMotorway = offer.contains { if case .motorway = $0 { return true } else { return false } }
        roundsWithoutMotorway = hasMotorway ? 0 : roundsWithoutMotorway + 1
        offeredRewards = offer
        stock += rules.weeklyStock
        phase = .choosingReward
    }

    /// Houses cut off from their destination by water and by hills: those whose straight line
    /// to the nearest destination of their colour crosses a cell of water (or of hill).
    public func housesCutOff() -> (byWater: Int, byHills: Int) {
        var water = 0
        var hills = 0
        for state in houseStates {
            let house = state.house.point
            let targets = destinationStates.map(\.destination).filter { $0.color == state.house.color }
            guard let target = targets.min(by: { $0.distance(to: house) < $1.distance(to: house) }) else { continue }
            let ax = Double(house.x) + 0.5
            let ay = Double(house.y) + 0.5
            let bx = Double(target.point.x) + 0.5
            let by = Double(target.point.y) + 0.5
            let length = ((bx - ax) * (bx - ax) + (by - ay) * (by - ay)).squareRoot()
            let steps = max(1, Int(length * 4))
            var crossesWater = false
            var crossesHill = false
            for step in 1..<max(steps, 2) {
                let t = Double(step) / Double(steps)
                let cell = GridPoint(Int((ax + (bx - ax) * t).rounded(.down)), Int((ay + (by - ay) * t).rounded(.down)))
                guard map.terrain.contains(cell) else { continue }
                switch map.terrain[cell] {
                case .water: crossesWater = true
                case .mountain: crossesHill = true
                case .land: break
                }
            }
            if crossesWater { water += 1 }
            if crossesHill { hills += 1 }
        }
        return (water, hills)
    }

    /// How useful a reward is now, as a weight for the draw (0: never offered):
    /// - bridges: 0 when no house is cut off from its destination by water (`housesCutOff`),
    ///   then from about 0.5 (one house) to 2 (eight houses or more); tunnels the same with
    ///   the hills;
    /// - roundabouts and traffic lights: 1 to 2 with the junctions of three roads or more that
    ///   have no equipment yet (0.3 without any junction);
    /// - a motorway: 1.5, and always among the two offered every `GameRules.motorwayEvery`
    ///   weeks at least;
    /// - road tiles: 2 when fewer than 15 are left, 1 up to 60, 0.3 up to 150, then never (a
    ///   large stock is useless once the map is full);
    /// - each one already in stock divides the weight (1 / (1 + 0.6 per item)), road tiles apart.
    public func rewardWeight(_ reward: Reward) -> Double {
        func need(_ houses: Int) -> Double {
            houses == 0 ? 0 : 0.25 + min(1.75, Double(houses) * 0.22)
        }
        func junctionNeed() -> Double {
            let network = simulation.network
            let bare = network.nodes.filter { node in
                network.degree(at: node.point) >= 3 && node.control != .roundabout && node.control != .trafficLight
            }.count
            return bare == 0 ? 0.3 : 1 + min(1, Double(bare) / 6)
        }
        func owned(_ count: Int) -> Double { 1 / (1 + 0.6 * Double(max(count, 0))) }
        switch reward {
        case .bridges: return need(housesCutOff().byWater) * owned(inventory.bridges)
        case .tunnels: return need(housesCutOff().byHills) * owned(inventory.tunnels)
        case .roundabouts: return junctionNeed() * owned(inventory.roundabouts)
        case .trafficLights: return junctionNeed() * owned(inventory.trafficLights)
        case .motorway: return 1.5 * owned(inventory.motorways)
        case .roadTiles:
            if stock < 15 { return 2 }
            if stock <= 60 { return 1 }
            return stock <= 150 ? 0.3 : 0
        }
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
            let parked = returns.filter { $0.from == state.node }.count
            return DestinationStatus(
                destination: state.destination,
                waiting: state.unassigned,
                onTheWay: state.enRoute,
                overflowProgress: progress,
                parked: parked
            )
        }
    }

    public var houseStatuses: [HouseStatus] {
        let waiting = simulation.pendingTripsByOrigin()
        return houseStates.map { (state: HouseState) -> HouseStatus in
            HouseStatus(
                house: state.house,
                carsAway: state.carsAway,
                waitingTrips: waiting[state.node] ?? 0,
                carsAtHome: max(0, rules.carsPerHouse - state.carsAway)
            )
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
            map = map.with(playArea: rules.playArea(week: week, mapWidth: map.width, mapHeight: map.height))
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
            let houses = houseStates.filter { $0.house.color == color }
            guard !houses.isEmpty else {
                destinationStates[index].nextPinTime = time + 10
                continue
            }
            guard time >= destinationStates[index].nextPinTime else { continue }
            destinationStates[index].unassigned += 1
            let node = destinationStates[index].node
            // Each connected house shares its demand between the destinations of its colour
            // that it can reach: a second destination splits the demand, it does not double it.
            let siblings = destinationStates.filter { $0.destination.color == color }.map(\.node)
            var connected = 0.0
            for house in houses where simulation.canReach(from: house.node, to: node) {
                let reachable = siblings.filter { simulation.canReach(from: house.node, to: $0) }.count
                connected += 1 / Double(max(reachable, 1))
            }
            let minimum = Double(min(houses.count, rules.minimumDemandHouses)) / Double(max(siblings.count, 1))
            let counted = max(connected, minimum)
            let perMinute = rules.pinsPerMinutePerHouse * counted * growth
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
        // A new colour at the start of some days. Without room for its destination, it waits
        // and tries again a little later.
        let colorsDue = 1 + rules.newColorDays.filter { day >= $0 }.count
        while startedColors < min(colorsDue, BuildingColor.allCases.count) && time >= nextDestinationAttempt {
            if !startNewColor() {
                nextDestinationAttempt = time + 20
                break
            }
        }
        // One more destination for a busy colour, every few days.
        if rules.extraDestinationInterval > 0 && day >= rules.firstExtraDestinationDay {
            let due = 1 + (day - rules.firstExtraDestinationDay) / rules.extraDestinationInterval
            while extraDestinations < due && time >= nextDestinationAttempt {
                guard let color = busiestColor(), spawnDestination(color: color) else {
                    nextDestinationAttempt = time + 20
                    break
                }
                extraDestinations += 1
            }
        }
        // A new house every so often, for the colour that has the fewest per destination.
        if time >= nextHouseTime {
            nextHouseTime = time + rules.houseInterval * (0.75 + 0.5 * random.nextUnit())
            if let color = quietestColor() {
                spawnHouse(color: color)
            }
        }
    }

    /// Houses and destinations of each colour in play, in the order of the colours.
    private func colorCounts() -> [(color: BuildingColor, houses: Int, destinations: Int)] {
        BuildingColor.allCases.compactMap { (color: BuildingColor) -> (color: BuildingColor, houses: Int, destinations: Int)? in
            let destinations = destinationStates.filter { $0.destination.color == color }.count
            guard destinations > 0 else { return nil }
            let houses = houseStates.filter { $0.house.color == color }.count
            return (color: color, houses: houses, destinations: destinations)
        }
    }

    /// The colour with the most houses per destination (the first one when equal).
    private func busiestColor() -> BuildingColor? {
        var best: BuildingColor?
        var bestRatio = -1.0
        for entry in colorCounts() {
            let ratio = Double(entry.houses) / Double(entry.destinations)
            if ratio > bestRatio {
                bestRatio = ratio
                best = entry.color
            }
        }
        return best
    }

    /// The colour with the fewest houses per destination (the first one when equal).
    private func quietestColor() -> BuildingColor? {
        var best: BuildingColor?
        var bestRatio = Double.infinity
        for entry in colorCounts() {
            let ratio = Double(entry.houses) / Double(entry.destinations)
            if ratio < bestRatio {
                bestRatio = ratio
                best = entry.color
            }
        }
        return best
    }

    /// Places the destination and the first two houses of the next colour. False when there is
    /// no room for the destination (the colour is not started).
    @discardableResult
    private func startNewColor() -> Bool {
        guard startedColors < BuildingColor.allCases.count else { return false }
        let color = BuildingColor.allCases[startedColors]
        guard spawnDestination(color: color) else { return false }
        startedColors += 1
        spawnHouse(color: color)
        spawnHouse(color: color)
        return true
    }

    @discardableResult
    private func spawnDestination(color: BuildingColor) -> Bool {
        guard let destination = map.spotForDestination(color: color, network: simulation.network, avoid: motorwayCells, random: &random) else {
            return false
        }
        addDestination(destination)
        return true
    }

    private func spawnHouse(color: BuildingColor) {
        guard let point = map.spotForHouse(
            color: color,
            network: simulation.network,
            avoid: motorwayCells,
            neighbourhoodSize: rules.neighbourhoodSize,
            random: &random
        ) else { return }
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
