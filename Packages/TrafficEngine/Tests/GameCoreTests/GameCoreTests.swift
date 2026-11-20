import Foundation
import Testing
import TrafficEngine
@testable import GameCore

/// A small fixed map: 12 x 6 cells, a pond at (6, 2)-(6, 3), a blue house at (1, 1) and a blue
/// destination at (10, 1).
func testMap() -> GameMap {
    var terrain = GridMap(width: 12, height: 6)
    terrain[GridPoint(6, 2)] = .water
    terrain[GridPoint(6, 3)] = .water
    terrain[GridPoint(8, 4)] = .mountain
    return GameMap(
        terrain: terrain,
        houses: [House(point: GridPoint(1, 1), color: .blue)],
        destinations: [Destination(point: GridPoint(10, 1), color: .blue)]
    )
}

func straight(_ y: Int, _ from: Int, _ to: Int) -> [GridPoint] {
    CellPath.between(GridPoint(from, y), GridPoint(to, y))
}

@Suite("Map generation")
struct MapGenerationTests {
    @Test("The same seed always gives the same map, another seed another map")
    func deterministic() {
        #expect(GameMap.generate(seed: 12) == GameMap.generate(seed: 12))
        #expect(GameMap.generate(seed: 12) != GameMap.generate(seed: 13))
    }

    @Test("Buildings stand on land, inside the map, spread out", arguments: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10] as [UInt64])
    func buildingsArePlacedSensibly(seed: UInt64) {
        let map = GameMap.generate(seed: seed)
        #expect(map.destinations.count == 2)
        #expect(map.houses.count == 6)
        #expect(Set(map.destinations.map(\.color)).count == 2)
        let points = map.houses.map(\.point) + map.destinations.map(\.point)
        #expect(Set(points).count == points.count)
        for point in points {
            #expect(point.x >= 1 && point.y >= 1 && point.x <= map.width - 2 && point.y <= map.height - 2)
            #expect(map.terrain[point] == .land)
        }
        for house in map.houses {
            for destination in map.destinations {
                #expect(house.point.distance(to: destination.point) >= 3)
            }
        }
        #expect(map.destinations[0].point.distance(to: map.destinations[1].point) >= 4)
        #expect(!map.cells(of: .water).isEmpty)
    }
}

@Suite("Road drawing")
struct RoadDrawingTests {
    @Test("A fast stroke is filled cell by cell, straight or diagonal")
    func cellPath() {
        let cells = CellPath.between(GridPoint(0, 0), GridPoint(5, 2))
        #expect(cells.first == GridPoint(0, 0))
        #expect(cells.last == GridPoint(5, 2))
        #expect(cells.count == 6)
        for index in 1..<cells.count {
            #expect(cells[index - 1].isAdjacent(to: cells[index]))
        }
        #expect(CellPath.between(GridPoint(3, 3), GridPoint(3, 3)) == [GridPoint(3, 3)])
    }

    @Test("A straight stroke costs one tile per segment")
    func straightRoad() {
        let map = testMap()
        let plan = RoadPlanner.plan(cells: straight(4, 1, 5), map: map, network: RoadNetwork(map: map.terrain), stock: 10)
        #expect(plan.cost == 4)
        #expect(plan.blocked == nil)
    }

    @Test("Water stops the road, before the water")
    func waterBlocks() {
        let map = testMap()
        let plan = RoadPlanner.plan(cells: straight(2, 3, 9), map: map, network: RoadNetwork(map: map.terrain), stock: 10)
        #expect(plan.segments == [RoadSegment(GridPoint(3, 2), GridPoint(4, 2)), RoadSegment(GridPoint(4, 2), GridPoint(5, 2))])
        #expect(plan.reason == .terrain)
        #expect(plan.blocked == RoadSegment(GridPoint(5, 2), GridPoint(6, 2)))
    }

    @Test("The stroke stops when the tiles run out")
    func stockLimit() {
        let map = testMap()
        let plan = RoadPlanner.plan(cells: straight(5, 0, 9), map: map, network: RoadNetwork(map: map.terrain), stock: 3)
        #expect(plan.cost == 3)
        #expect(plan.reason == .noStock)
    }

    @Test("Roads already built are free, and a building takes a single road")
    func existingRoadsAndBuildings() throws {
        let map = testMap()
        var network = RoadNetwork(map: map.terrain)
        try network.addPath(straight(1, 1, 3))
        let again = RoadPlanner.plan(cells: straight(1, 1, 5), map: map, network: network, stock: 10)
        #expect(again.cost == 2)

        // The house at (1, 1) already has its road: another one cannot reach it.
        let second = RoadPlanner.plan(cells: [GridPoint(1, 2), GridPoint(1, 1)], map: map, network: network, stock: 10)
        #expect(second.cost == 0)
        #expect(second.reason == .building)

        // A road cannot go through the destination at (10, 1).
        let through = RoadPlanner.plan(cells: straight(1, 9, 11), map: RoadDrawingTests.mapWithoutWater(), network: RoadNetwork(), stock: 10)
        #expect(through.cost == 1)
        #expect(through.reason == .building)
    }

    static func mapWithoutWater() -> GameMap {
        GameMap(
            terrain: GridMap(width: 12, height: 6),
            houses: [],
            destinations: [Destination(point: GridPoint(10, 1), color: .blue)]
        )
    }

    @Test("Two diagonal roads cannot cross")
    func diagonalCrossing() throws {
        let map = testMap()
        var network = RoadNetwork(map: map.terrain)
        try network.addRoad(from: GridPoint(2, 3), to: GridPoint(3, 4))
        let plan = RoadPlanner.plan(cells: [GridPoint(3, 3), GridPoint(2, 4)], map: map, network: network, stock: 10)
        #expect(plan.cost == 0)
        #expect(plan.reason == .crossing)
    }

    @Test("The eraser finds the road under the finger")
    func eraserHitTest() throws {
        var network = RoadNetwork()
        try network.addPath(straight(2, 2, 4))
        // Between the centres of (2, 2) and (3, 2): x = 150, y = 125.
        #expect(RoadPlanner.segment(near: 150, 128, in: network, radius: 20) == RoadSegment(GridPoint(2, 2), GridPoint(3, 2)))
        #expect(RoadPlanner.segment(near: 150, 200, in: network, radius: 20) == nil)
    }
}

@Suite("Camera")
struct CameraTests {
    @Test("Screen and map coordinates convert back and forth")
    func roundTrip() {
        var camera = MapCamera(worldWidth: 1000, worldHeight: 700)
        camera.setZoom(2.5, viewWidth: 390, viewHeight: 500)
        camera.pan(dx: 40, dy: -30, viewWidth: 390, viewHeight: 500)
        let screen = camera.toScreen(333, 222, viewWidth: 390, viewHeight: 500)
        let world = camera.toWorld(screen.x, screen.y, viewWidth: 390, viewHeight: 500)
        #expect(abs(world.x - 333) < 1e-9)
        #expect(abs(world.y - 222) < 1e-9)
    }

    @Test("Zoom stays between 1 and 4, and the map cannot be dragged away")
    func limits() {
        var camera = MapCamera(worldWidth: 1000, worldHeight: 700)
        camera.setZoom(10, viewWidth: 390, viewHeight: 500)
        #expect(camera.zoom == MapCamera.maxZoom)
        camera.pan(dx: 100_000, dy: 100_000, viewWidth: 390, viewHeight: 500)
        let corner = camera.toScreen(0, 0, viewWidth: 390, viewHeight: 500)
        #expect(abs(corner.x) < 1e-6)
        #expect(abs(corner.y) < 1e-6)
        camera.setZoom(0.2, viewWidth: 390, viewHeight: 500)
        #expect(camera.zoom == 1)
        #expect(camera.centerX == 500)
    }
}

@Suite("Game session")
struct GameSessionTests {
    /// Rules for tests: only the buildings of the map, frequent demands.
    func fixedRules(pinsPerMinute: Double = 3) -> GameRules {
        GameRules(startingStock: 20, pinsPerMinutePerHouse: pinsPerMinute, spawnsBuildings: false)
    }

    @Test("Demands pile up at a destination without a road, and the game is lost after the countdown")
    func overflowEndsTheGame() {
        let session = GameSession(map: testMap(), rules: fixedRules(pinsPerMinute: 6), seed: 1)
        // First demand after 20 s, then about one every 10 s: 8 demands after about 100 s.
        session.advance(by: 60)
        #expect(session.phase == .playing)
        #expect(session.destinationStatuses[0].pins >= 3)
        #expect(session.destinationStatuses[0].overflowProgress == nil)
        session.advance(by: 90)
        #expect(session.destinationStatuses[0].overflowProgress != nil)
        session.advance(by: 120)
        #expect(session.phase == .over)
        // Once lost, the game no longer moves.
        let frozen = session.time
        session.advance(by: 10)
        #expect(session.time == frozen)
    }

    @Test("Once connected, cars serve the demands, score, and drive back home")
    func servingDemands() {
        // About one demand a minute: two cars keep up (a round trip takes about two minutes).
        let session = GameSession(map: testMap(), rules: fixedRules(pinsPerMinute: 1), seed: 1)
        let plan = session.plan(cells: straight(1, 1, 10))
        #expect(plan.cost == 9)
        #expect(session.build(plan) == 9)
        #expect(session.stock == 11)
        session.advance(by: 300)
        #expect(session.score >= 3)
        #expect(session.phase == .playing)
        #expect(session.houseStatuses[0].carsAway <= 2)
        #expect(session.simulation.statistics.safetyInterventions == 0)
    }

    @Test("Erasing a road gives its tile back")
    func eraseRefunds() {
        let session = GameSession(map: testMap(), rules: fixedRules(), seed: 1)
        session.build(session.plan(cells: straight(4, 1, 3)))
        #expect(session.stock == 18)
        #expect(session.erase(RoadSegment(GridPoint(1, 4), GridPoint(2, 4))))
        #expect(session.stock == 19)
        #expect(!session.erase(RoadSegment(GridPoint(1, 4), GridPoint(2, 4))))
        #expect(session.simulation.network.roadSegments == [RoadSegment(GridPoint(2, 4), GridPoint(3, 4))])
    }

    @Test("Cars take the colour of their destination")
    func destinationColours() {
        let session = GameSession(map: testMap(), rules: fixedRules(), seed: 1)
        let node = session.destinationNodes[0].rawValue
        #expect(session.color(ofDestinationNode: node) == .blue)
        #expect(session.color(ofDestinationNode: session.houseNodes[0].rawValue) == nil)
        // On their way back home, cars keep the colour of their house.
        #expect(session.color(ofBuildingNode: session.houseNodes[0].rawValue) == .blue)
        #expect(session.color(ofBuildingNode: node) == .blue)
    }

    @Test("A normal game starts with one colour and grows: new houses, a new colour on day 2")
    func buildingsAppear() {
        let terrain = GameMap.generateTerrain(seed: 4)
        let session = GameSession(map: terrain, seed: 4)
        #expect(session.map.destinations.count == 1)
        #expect(session.map.houses.count == 2)
        session.advance(by: 125)
        #expect(session.day == 2)
        #expect(session.map.destinations.count == 2)
        #expect(Set(session.map.destinations.map(\.color)).count == 2)
        #expect(session.map.houses.count >= 5)
        for house in session.map.houses {
            #expect(session.map.terrain[house.point] == .land)
        }
        // A new day gives road tiles.
        #expect(session.stock == GameRules().startingStock + GameRules().dailyStock)
    }

    @Test("The same seed gives the same game")
    func sameSeedSameGame() {
        let first = GameSession(map: GameMap.generateTerrain(seed: 9), seed: 9)
        let second = GameSession(map: GameMap.generateTerrain(seed: 9), seed: 9)
        first.advance(by: 200)
        second.advance(by: 200)
        #expect(first.map == second.map)
    }
}

@Suite("Bridges, tunnels and motorways")
struct CrossingTests {
    @Test("A bridge crosses the pond in a straight line and uses no road tile")
    func bridge() {
        let map = testMap()
        let network = RoadNetwork()
        let withBridge = RoadPlanner.plan(cells: straight(2, 4, 8), map: map, network: network, stock: 10, bridges: 1)
        #expect(withBridge.reason == nil)
        #expect(withBridge.segments.count == 4)
        #expect(withBridge.crossings == [Crossing(kind: .bridge, segments: [
            RoadSegment(GridPoint(5, 2), GridPoint(6, 2)), RoadSegment(GridPoint(6, 2), GridPoint(7, 2)),
        ])])
        #expect(withBridge.cost == 2)
        #expect(withBridge.bridgesUsed == 1)

        let without = RoadPlanner.plan(cells: straight(2, 4, 8), map: map, network: network, stock: 10)
        #expect(without.reason == .terrain)
        #expect(without.cost == 1)
    }

    @Test("A stroke that stops over the water builds nothing of the bridge")
    func unfinishedBridge() {
        let plan = RoadPlanner.plan(cells: straight(2, 4, 6), map: testMap(), network: RoadNetwork(), stock: 10, bridges: 1)
        #expect(plan.reason == .unfinishedCrossing)
        #expect(plan.segments == [RoadSegment(GridPoint(4, 2), GridPoint(5, 2))])
        #expect(plan.blocked == RoadSegment(GridPoint(5, 2), GridPoint(6, 2)))
    }

    @Test("Bridges go straight and are at most four cells long")
    func bridgeLimits() {
        var terrain = GridMap(width: 12, height: 6)
        for x in 3...7 { terrain[GridPoint(x, 2)] = .water }
        let lake = GameMap(terrain: terrain, houses: [], destinations: [])
        let tooLong = RoadPlanner.plan(cells: straight(2, 2, 8), map: lake, network: RoadNetwork(), stock: 10, bridges: 1)
        #expect(tooLong.reason == .crossingTooLong)
        #expect(tooLong.segments.isEmpty)

        let crooked = RoadPlanner.plan(
            cells: [GridPoint(5, 2), GridPoint(6, 2), GridPoint(6, 3), GridPoint(7, 4)],
            map: testMap(), network: RoadNetwork(), stock: 10, bridges: 1
        )
        #expect(crooked.reason == .crookedCrossing)
        #expect(crooked.segments.isEmpty)
    }

    @Test("A tunnel goes through the mountain")
    func tunnel() {
        let plan = RoadPlanner.plan(cells: straight(4, 7, 9), map: testMap(), network: RoadNetwork(), stock: 10, tunnels: 1)
        #expect(plan.reason == nil)
        #expect(plan.tunnelsUsed == 1)
        #expect(plan.cost == 0)
        let without = RoadPlanner.plan(cells: straight(4, 7, 9), map: testMap(), network: RoadNetwork(), stock: 10, bridges: 3)
        #expect(without.reason == .terrain)
    }

    @Test("Building a bridge uses it; erasing any part of it removes it all and gives it back")
    func buildAndEraseBridge() {
        let rules = GameRules(startingStock: 20, startingInventory: Inventory(bridges: 1), spawnsBuildings: false)
        let session = GameSession(map: testMap(), rules: rules, seed: 1)
        let plan = session.plan(cells: straight(2, 4, 8))
        #expect(session.build(plan) == 4)
        #expect(session.inventory.bridges == 0)
        #expect(session.stock == 18)
        #expect(session.crossings.count == 1)
        #expect(session.erase(RoadSegment(GridPoint(6, 2), GridPoint(7, 2))))
        #expect(session.simulation.network.roadSegments.count == 2)
        #expect(session.inventory.bridges == 1)
        #expect(session.stock == 18)
        #expect(session.crossings.isEmpty)
    }

    @Test("A motorway stroke uses motorway tiles and builds fast roads")
    func motorway() {
        let rules = GameRules(startingStock: 20, startingInventory: Inventory(motorwayTiles: 3), spawnsBuildings: false)
        let session = GameSession(map: testMap(), rules: rules, seed: 1)
        let plan = session.plan(cells: straight(4, 1, 3), kind: .motorway)
        #expect(plan.cost == 2)
        #expect(session.build(plan) == 2)
        #expect(session.inventory.motorwayTiles == 1)
        #expect(session.stock == 20)
        let segment = RoadSegment(GridPoint(1, 4), GridPoint(2, 4))
        #expect(session.simulation.network.kind(of: segment) == .motorway)
        #expect(session.erase(segment))
        #expect(session.inventory.motorwayTiles == 2)
        #expect(session.stock == 20)
    }
}

@Suite("Equipment and rewards")
struct EquipmentTests {
    @Test("A roundabout is placed on a junction from the inventory, and given back when removed")
    func roundabout() {
        let rules = GameRules(startingStock: 20, startingInventory: Inventory(roundabouts: 1), spawnsBuildings: false)
        let session = GameSession(map: testMap(), rules: rules, seed: 1)
        session.build(session.plan(cells: straight(4, 2, 6)))
        session.build(session.plan(cells: [GridPoint(4, 3), GridPoint(4, 4), GridPoint(4, 5)]))
        let junction = GridPoint(4, 4)
        #expect(session.junctionControl(at: junction) == .automatic)
        #expect(session.junctionControl(at: GridPoint(2, 4)) == nil)

        #expect(session.equip(.roundabout, at: junction))
        #expect(session.inventory.roundabouts == 0)
        #expect(session.junctionControl(at: junction) == .roundabout)
        let node = session.simulation.network.nodeID(at: junction)
        #expect(node.map { session.simulation.network.effectiveControl(of: $0) } == .roundabout)
        #expect(!session.equip(.trafficLight, at: junction))

        #expect(session.equip(.automatic, at: junction))
        #expect(session.inventory.roundabouts == 1)
        #expect(session.junctionControl(at: junction) == .automatic)
    }

    @Test("A new week pauses the game on a choice of two rewards")
    func weeklyReward() {
        let rules = GameRules(dayLength: 5, startingStock: 20, startingInventory: Inventory(), spawnsBuildings: false)
        let session = GameSession(map: testMap(), rules: rules, seed: 1)
        session.advance(by: 40)
        #expect(session.phase == .choosingReward)
        #expect(session.offeredRewards.count == 2)
        #expect(session.offeredRewards[0] != session.offeredRewards[1])
        #expect(session.stock >= 20 + rules.weeklyStock)

        let frozen = session.time
        session.advance(by: 5)
        #expect(session.time == frozen)

        let reward = session.offeredRewards[0]
        let stockBefore = session.stock
        session.chooseReward(0)
        #expect(session.phase == .playing)
        #expect(session.offeredRewards.isEmpty)
        switch reward {
        case .roadTiles(let count): #expect(session.stock == stockBefore + count)
        case .roundabouts(let count): #expect(session.inventory.roundabouts == count)
        case .trafficLights(let count): #expect(session.inventory.trafficLights == count)
        case .bridges(let count): #expect(session.inventory.bridges == count)
        case .tunnels(let count): #expect(session.inventory.tunnels == count)
        case .motorway(let count): #expect(session.inventory.motorwayTiles == count)
        }
        session.advance(by: 5)
        #expect(session.time > frozen)
    }
}

@Suite("Saved games")
struct SavedGameTests {
    @Test("A game rebuilt from its record, through a JSON file, is exactly the same")
    func replayMatchesOriginal() throws {
        let rules = GameRules(dayLength: 20, startingStock: 40, startingInventory: Inventory(roundabouts: 1, bridges: 1))
        let original = GameSession(map: GameMap.generateTerrain(seed: 21), rules: rules, seed: 21)
        original.advance(by: 25)
        let house = original.map.houses[0].point
        let destination = original.map.destinations[0].point
        original.build(original.plan(cells: CellPath.between(house, destination)))
        original.advance(by: 40)
        if let first = original.simulation.network.roadSegments.first {
            original.erase(first)
        }
        original.build(original.plan(cells: CellPath.between(house, destination)))
        while original.phase == .playing && original.time < 170 {
            original.advance(by: 1)
        }
        if original.phase == .choosingReward {
            original.chooseReward(0)
        }
        original.advance(by: 10)
        #expect(!original.record.actions.isEmpty)

        let data = try JSONEncoder().encode(original.record)
        let saved = try JSONDecoder().decode(GameRecord.self, from: data)
        #expect(saved == original.record)

        let copy = GameSession(map: GameMap.generateTerrain(seed: saved.seed), rules: saved.rules, seed: saved.seed)
        copy.replay(saved, upTo: 1500)
        #expect(copy.stepCount == 1500)
        copy.replay(saved, upTo: Int.max)
        #expect(copy.stepCount == original.stepCount)
        #expect(copy.record == original.record)
        #expect(copy.map == original.map)
        #expect(copy.score == original.score)
        #expect(copy.stock == original.stock)
        #expect(copy.inventory == original.inventory)
        #expect(copy.phase == original.phase)
        #expect(copy.simulation.snapshot().vehicles == original.simulation.snapshot().vehicles)
    }
}

@Suite("Balance")
struct BalanceTests {
    @Test("New houses grow close to their destination", arguments: [4, 11, 23] as [UInt64])
    func housesStayClose(seed: UInt64) {
        let session = GameSession(map: GameMap.generateTerrain(seed: seed), seed: seed)
        session.advance(by: 300)
        #expect(session.map.houses.count >= 6)
        for house in session.map.houses {
            let destination = session.map.destinations.first { $0.color == house.color }
            #expect(destination != nil)
            if let destination {
                let distance = house.point.chebyshevDistance(to: destination.point)
                #expect(distance >= 2 && distance <= 5)
            }
        }
    }

    @Test("A car on its way serves its demand: it does not make the destination overflow")
    func carsOnTheWayDoNotOverflow() {
        // One house, two cars, about one demand every two minutes, and the countdown starts
        // from a single demand and lasts 3 s. Each car drives for about 40 s: if its demand still
        // counted, the game would be lost on the first trip.
        let rules = GameRules(startingStock: 20, pinsPerMinutePerHouse: 0.5, overflowPins: 1, overflowDelay: 3, spawnsBuildings: false)
        let session = GameSession(map: testMap(), rules: rules, seed: 2)
        #expect(session.build(session.plan(cells: straight(1, 1, 10))) == 9)
        var sawCarOnTheWay = false
        for _ in 0..<400 {
            session.advance(by: 1)
            if session.destinationStatuses[0].onTheWay > 0 { sawCarOnTheWay = true }
        }
        #expect(sawCarOnTheWay)
        #expect(session.phase == .playing)
        #expect(session.score >= 2)
    }

    @Test("Houses without a road add no demand beyond the minimum")
    func unconnectedHousesAddNoDemand() {
        let map = GameMap(
            terrain: GridMap(width: 12, height: 6),
            houses: [
                House(point: GridPoint(1, 1), color: .blue),
                House(point: GridPoint(1, 4), color: .blue),
                House(point: GridPoint(4, 1), color: .blue),
                House(point: GridPoint(4, 4), color: .blue),
            ],
            destinations: [Destination(point: GridPoint(10, 1), color: .blue)]
        )
        let rules = GameRules(pinsPerMinutePerHouse: 6, minimumDemandHouses: 2, overflowDelay: 10_000, spawnsBuildings: false)
        let session = GameSession(map: map, rules: rules, seed: 3)
        session.advance(by: 200)
        // Two houses counted: about 12 demands a minute after the first one at 20 s (four houses
        // would give about twice as many).
        let pins = session.destinationStatuses[0].pins
        #expect(pins >= 25 && pins <= 54)
    }
}
