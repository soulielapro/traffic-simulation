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

    @Test("Buildings stand on land, destinations on 2 x 2 lots, houses apart from them", arguments: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10] as [UInt64])
    func buildingsArePlacedSensibly(seed: UInt64) {
        let map = GameMap.generate(seed: seed)
        #expect(map.destinations.count == 2)
        #expect(map.houses.count == 6)
        #expect(Set(map.destinations.map(\.color)).count == 2)
        let houses = map.houses.map(\.point)
        #expect(Set(houses).count == houses.count)
        for point in houses {
            #expect(map.terrain.contains(point))
            #expect(map.terrain[point] == .land)
        }
        for destination in map.destinations {
            #expect(destination.size == 2)
            #expect(destination.covers(destination.point))
            for cell in destination.cells {
                #expect(cell.x >= 1 && cell.y >= 1 && cell.x <= map.width - 2 && cell.y <= map.height - 2)
                #expect(map.terrain[cell] == .land)
            }
            for house in houses {
                #expect(destination.distance(to: house) >= 2)
            }
        }
        #expect(map.destinations[0].distance(to: map.destinations[1]) >= 3)
    }

    @Test("Each kind of map has its water, hills, and a starting area mostly of land", arguments: Array(1...24) as [UInt64])
    func mapKinds(seed: UInt64) throws {
        let map = GameMap.generateTerrain(seed: seed)
        #expect(map.width == 32 && map.height == 22)
        #expect(!map.cells(of: .mountain).isEmpty)
        let start = CellRect(width: 20, height: 14, centredIn: map.width, map.height)
        var land = 0
        for y in start.minY...start.maxY {
            for x in start.minX...start.maxX where map.terrain[GridPoint(x, y)] == .land {
                land += 1
            }
        }
        #expect(Double(land) >= 0.6 * Double(start.width * start.height))
        func edgeWater() -> Int {
            var count = 0
            for x in 0..<map.width where map.terrain[GridPoint(x, 0)] == .water || map.terrain[GridPoint(x, map.height - 1)] == .water {
                count += 1
            }
            for y in 0..<map.height where map.terrain[GridPoint(0, y)] == .water || map.terrain[GridPoint(map.width - 1, y)] == .water {
                count += 1
            }
            return count
        }
        switch map.kind {
        case .river:
            // From one edge to the other, one cell at a time.
            let first = try #require(map.river.first)
            let last = try #require(map.river.last)
            #expect((first.x == 0 && last.x == map.width - 1) || (first.y == 0 && last.y == map.height - 1))
            for cell in map.river {
                #expect(map.terrain[cell] == .water)
            }
            for index in 1..<map.river.count {
                let step = abs(map.river[index].x - map.river[index - 1].x) + abs(map.river[index].y - map.river[index - 1].y)
                #expect(step == 1)
            }
        case .coast, .bay:
            // The sea along a whole side.
            #expect(map.river.isEmpty)
            #expect(edgeWater() >= min(map.width, map.height))
        case .lakes:
            #expect(map.river.isEmpty)
            #expect(edgeWater() == 0)
            #expect(!map.cells(of: .water).isEmpty)
        }
    }

    @Test("The four kinds of map all come up")
    func allKinds() {
        let kinds = Set((1...40).map { GameMap.generateTerrain(seed: UInt64($0)).kind })
        #expect(kinds == Set(MapKind.allCases))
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

    @Test("Only the entrance of a destination lot takes a road")
    func lotEntrance() {
        let lot = Destination(corner: GridPoint(6, 1), entrance: GridPoint(6, 2), color: .blue)
        let map = GameMap(terrain: GridMap(width: 12, height: 6), houses: [], destinations: [lot])
        #expect(map.isBuilding(GridPoint(7, 1)))
        #expect(map.isClosedLotCell(GridPoint(7, 1)))
        #expect(!map.isClosedLotCell(GridPoint(6, 2)))
        let entrance = RoadPlanner.plan(cells: straight(2, 3, 6), map: map, network: RoadNetwork(), stock: 10)
        #expect(entrance.cost == 3)
        #expect(entrance.reason == nil)
        let side = RoadPlanner.plan(cells: straight(1, 3, 6), map: map, network: RoadNetwork(), stock: 10)
        #expect(side.cost == 2)
        #expect(side.reason == .building)
    }

    @Test("Roads stay inside the play area")
    func playArea() {
        let area = CellRect(minX: 2, minY: 1, maxX: 9, maxY: 4)
        let map = GameMap(terrain: GridMap(width: 12, height: 6), houses: [], destinations: [], playArea: area)
        let inside = RoadPlanner.plan(cells: straight(2, 2, 9), map: map, network: RoadNetwork(), stock: 10)
        #expect(inside.cost == 7)
        let outside = RoadPlanner.plan(cells: straight(2, 8, 11), map: map, network: RoadNetwork(), stock: 10)
        #expect(outside.cost == 1)
        #expect(outside.reason == .outsideMap)
        #expect(CellRect(width: 20, height: 14, centredIn: 32, 22) == CellRect(minX: 6, minY: 4, maxX: 25, maxY: 17))
        #expect(CellRect(width: 40, height: 30, centredIn: 32, 22) == CellRect(minX: 0, minY: 0, maxX: 31, maxY: 21))
    }

    @Test("A diagonal road cannot slip between two cells of water")
    func diagonalOverWater() {
        var terrain = GridMap(width: 12, height: 6)
        terrain[GridPoint(5, 2)] = .water
        terrain[GridPoint(6, 3)] = .water
        let map = GameMap(terrain: terrain, houses: [], destinations: [])
        let plan = RoadPlanner.plan(cells: [GridPoint(5, 3), GridPoint(6, 2)], map: map, network: RoadNetwork(), stock: 10)
        #expect(plan.cost == 0)
        #expect(plan.reason == .terrain)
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

    @Test("The focus fills the view at zoom 1")
    func focus() {
        var camera = MapCamera(worldWidth: 1600, worldHeight: 1100)
        camera.setFocus(minX: 300, minY: 200, width: 1000, height: 700)
        #expect(camera.centerX == 800)
        #expect(camera.centerY == 550)
        let left = camera.toScreen(300, 550, viewWidth: 1000, viewHeight: 700)
        let right = camera.toScreen(1300, 550, viewWidth: 1000, viewHeight: 700)
        #expect(abs((right.x - left.x) - 960) < 1e-6)
        camera.setZoom(2, viewWidth: 1000, viewHeight: 700)
        camera.pan(dx: 100_000, dy: 0, viewWidth: 1000, viewHeight: 700)
        let edge = camera.toScreen(300, 550, viewWidth: 1000, viewHeight: 700)
        #expect(abs(edge.x) < 1e-6)
    }

    @Test("Margins keep the focus clear of the controls, yet every part of it can be brought out")
    func margins() {
        var camera = MapCamera(worldWidth: 1000, worldHeight: 700)
        camera.setMargins(top: 60, left: 10, bottom: 10, right: 80)
        let topLeft = camera.toScreen(0, 0, viewWidth: 1000, viewHeight: 700)
        let bottomRight = camera.toScreen(1000, 700, viewWidth: 1000, viewHeight: 700)
        #expect(topLeft.x >= 10 && topLeft.y >= 60)
        #expect(bottomRight.x <= 920 && bottomRight.y <= 690)
        // There and back.
        let world = camera.toWorld(500, 300, viewWidth: 1000, viewHeight: 700)
        let screen = camera.toScreen(world.x, world.y, viewWidth: 1000, viewHeight: 700)
        #expect(abs(screen.x - 500) < 1e-9 && abs(screen.y - 300) < 1e-9)
        // Zoomed in and dragged as far as possible: the corner under the score comes out.
        camera.setZoom(3, viewWidth: 1000, viewHeight: 700)
        camera.pan(dx: -100_000, dy: 100_000, viewWidth: 1000, viewHeight: 700)
        let corner = camera.toScreen(1000, 0, viewWidth: 1000, viewHeight: 700)
        #expect(abs(corner.x - 920) < 1e-6)
        #expect(abs(corner.y - 60) < 1e-6)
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
        // About one demand a minute: the cars of the house keep up (a round trip takes about
        // two minutes).
        let session = GameSession(map: testMap(), rules: fixedRules(pinsPerMinute: 1), seed: 1)
        let plan = session.plan(cells: straight(1, 1, 10))
        #expect(plan.cost == 9)
        #expect(session.build(plan) == 9)
        #expect(session.stock == 11)
        #expect(session.houseStatuses[0].carsAtHome == session.rules.carsPerHouse)
        var sawParked = false
        for _ in 0..<300 {
            session.advance(by: 1)
            if session.destinationStatuses[0].parked > 0 { sawParked = true }
        }
        #expect(sawParked)
        #expect(session.score >= 3)
        #expect(session.phase == .playing)
        #expect(session.houseStatuses[0].carsAway <= session.rules.carsPerHouse)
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
        #expect(session.map.playArea == CellRect(minX: 6, minY: 4, maxX: 25, maxY: 17))
        #expect(session.map.destinations.count == 1)
        #expect(session.map.destinations.first?.size == 2)
        #expect(session.map.houses.count == 2)
        session.advance(by: 125)
        #expect(session.day == 2)
        #expect(session.map.destinations.count == 2)
        #expect(Set(session.map.destinations.map(\.color)).count == 2)
        #expect(session.map.houses.count >= 5)
        for house in session.map.houses {
            #expect(session.map.terrain[house.point] == .land)
            #expect(session.map.playArea.contains(house.point))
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

    @Test("Bridges go straight and are at most seven cells long")
    func bridgeLimits() {
        var terrain = GridMap(width: 12, height: 6)
        for x in 2...9 { terrain[GridPoint(x, 2)] = .water }
        let lake = GameMap(terrain: terrain, houses: [], destinations: [])
        let tooLong = RoadPlanner.plan(cells: straight(2, 1, 10), map: lake, network: RoadNetwork(), stock: 10, bridges: 1)
        #expect(tooLong.reason == .crossingTooLong)
        #expect(tooLong.segments.isEmpty)

        let crooked = RoadPlanner.plan(
            cells: [GridPoint(5, 2), GridPoint(6, 2), GridPoint(6, 3), GridPoint(7, 4)],
            map: testMap(), network: RoadNetwork(), stock: 10, bridges: 1
        )
        #expect(crooked.reason == .crookedCrossing)
        #expect(crooked.segments.isEmpty)
    }

    @Test("A tunnel may turn inside a hill, but not come back on itself")
    func turningTunnel() {
        var terrain = GridMap(width: 12, height: 8)
        for y in 1...4 {
            for x in 4...6 { terrain[GridPoint(x, y)] = .mountain }
        }
        let hill = GameMap(terrain: terrain, houses: [], destinations: [])
        let cells = [GridPoint(3, 2), GridPoint(4, 2), GridPoint(5, 2), GridPoint(5, 3), GridPoint(5, 4), GridPoint(5, 5)]
        let plan = RoadPlanner.plan(cells: cells, map: hill, network: RoadNetwork(), stock: 10, tunnels: 1)
        #expect(plan.reason == nil)
        #expect(plan.tunnelsUsed == 1)
        #expect(plan.segments.count == 5)
        #expect(plan.cost == 0)
        let loop = [GridPoint(3, 2), GridPoint(4, 2), GridPoint(5, 2), GridPoint(5, 3), GridPoint(4, 3), GridPoint(4, 2)]
        let looping = RoadPlanner.plan(cells: loop, map: hill, network: RoadNetwork(), stock: 10, tunnels: 1)
        #expect(looping.reason == .crookedCrossing)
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

    @Test("A motorway joins two distant cells over the water, curved, and is given back when erased")
    func motorway() throws {
        let rules = GameRules(startingStock: 20, startingInventory: Inventory(motorways: 1), spawnsBuildings: false)
        let session = GameSession(map: testMap(), rules: rules, seed: 1)
        #expect(session.planMotorway(from: GridPoint(3, 2), to: GridPoint(4, 2), bend: 0).reason == .motorwayLength)
        #expect(session.planMotorway(from: GridPoint(3, 2), to: GridPoint(6, 2), bend: 0).reason == .terrain)
        #expect(session.planMotorway(from: GridPoint(9, 1), to: GridPoint(10, 1), bend: 0).reason == .building)
        let plan = session.planMotorway(from: GridPoint(3, 2), to: GridPoint(9, 3), bend: 0.8)
        #expect(plan.isBuildable)
        #expect(plan.motorway.bend == 0.8)
        #expect(session.build(plan.motorway))
        #expect(session.inventory.motorways == 0)
        #expect(session.stock == 20)
        let segment = RoadSegment(GridPoint(3, 2), GridPoint(9, 3))
        #expect(session.simulation.network.kind(of: segment) == .motorway)
        // The link is as long as the curve: longer than the straight line.
        let lane = try #require(session.simulation.network.lane(from: GridPoint(3, 2), to: GridPoint(9, 3)))
        let straightLength = GridPoint(3, 2).distance(to: GridPoint(9, 3)) * RoadNetwork.cellSize
        #expect(session.simulation.network[lane: lane].length > straightLength + 1)
        #expect(session.planMotorway(from: GridPoint(1, 4), to: GridPoint(5, 4), bend: 0).reason == .noStock)
        // The eraser finds it in the middle of its curve.
        let middle = plan.motorway.point(at: 0.5)
        #expect(session.road(near: middle.x, middle.y, radius: 10) == segment)
        #expect(session.erase(segment))
        #expect(session.inventory.motorways == 1)
        #expect(session.motorways.isEmpty)
    }

    @Test("A motorway bulges to the same side whichever end the stroke starts from")
    func motorwayDirection() {
        let forward = Motorway(from: GridPoint(1, 1), to: GridPoint(7, 1), bend: 1)
        let backward = Motorway(from: GridPoint(7, 1), to: GridPoint(1, 1), bend: -1)
        #expect(forward == backward)
        #expect(forward.point(at: 0.5).y < RoadNetwork.worldPosition(of: GridPoint(4, 1)).y)
        // Limited to a quarter of the distance between the ends.
        #expect(Motorway(from: GridPoint(1, 1), to: GridPoint(5, 1), bend: 3).bend == 1)
    }

    @Test("Cars drive along a motorway between a house and its destination")
    func carsUseMotorway() {
        let rules = GameRules(startingStock: 20, startingInventory: Inventory(motorways: 1), pinsPerMinutePerHouse: 1, spawnsBuildings: false)
        let session = GameSession(map: testMap(), rules: rules, seed: 1)
        #expect(session.build(session.plan(cells: straight(1, 1, 2))) == 1)
        #expect(session.build(session.plan(cells: straight(1, 9, 10))) == 1)
        #expect(session.build(session.planMotorway(from: GridPoint(2, 1), to: GridPoint(9, 1), bend: 0.6).motorway))
        session.advance(by: 300)
        #expect(session.score >= 3)
        #expect(session.phase == .playing)
        #expect(session.simulation.statistics.safetyInterventions == 0)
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

    @Test("A motorway is offered at least every third week; no road tiles once the stock is large")
    func motorwaysAndTiles() {
        func isMotorway(_ reward: Reward) -> Bool {
            if case .motorway = reward { return true }
            return false
        }
        func isTiles(_ reward: Reward) -> Bool {
            if case .roadTiles = reward { return true }
            return false
        }
        // Many motorways in stock: their weight is low, yet one comes up every third week.
        let rules = GameRules(dayLength: 5, startingStock: 200, startingInventory: Inventory(motorways: 20), spawnsBuildings: false)
        let session = GameSession(map: testMap(), rules: rules, seed: 9)
        #expect(session.rewardWeight(.motorway(1)) < session.rewardWeight(.roundabouts(1)))
        #expect(session.rewardWeight(.roadTiles(15)) == 0)
        var offers: [[Reward]] = []
        for _ in 0..<9 {
            session.advance(by: 40)
            guard session.phase == .choosingReward else { break }
            offers.append(session.offeredRewards)
            // Never takes the motorway, so that its weight stays the same.
            let index = session.offeredRewards.firstIndex { !isMotorway($0) } ?? 0
            session.chooseReward(index)
        }
        #expect(offers.count == 9)
        for start in 0...(offers.count - 3) {
            #expect(offers[start..<(start + 3)].contains { $0.contains(where: isMotorway) })
        }
        #expect(!offers.joined().contains(where: isTiles))
    }

    @Test("Rewards fit the map: no tunnel or bridge unless a hill or water cuts a house off, less of what is in stock")
    func rewardsFitTheMap() {
        func isCrossing(_ reward: Reward) -> Bool {
            switch reward {
            case .tunnels, .bridges: return true
            default: return false
            }
        }
        let rules = GameRules(dayLength: 5, startingStock: 20, startingInventory: Inventory(), spawnsBuildings: false)
        // On the test map, nothing stands between the house and its destination: never a
        // bridge nor a tunnel.
        let plain = GameSession(map: testMap(), rules: rules, seed: 3)
        #expect(plain.rewardWeight(.tunnels(1)) == 0)
        #expect(plain.rewardWeight(.bridges(2)) == 0)
        var offered: [Reward] = []
        for _ in 0..<8 {
            plain.advance(by: 40)
            guard plain.phase == .choosingReward else { break }
            offered += plain.offeredRewards
            plain.chooseReward(0)
        }
        #expect(offered.count >= 8)
        #expect(!offered.contains(where: isCrossing))

        // A hill and a river between a house and its destination: tunnels and bridges come up,
        // less so when some are in stock.
        var terrain = GridMap(width: 20, height: 14)
        for y in 2...6 {
            for x in 3...8 { terrain[GridPoint(x, y)] = .mountain }
        }
        for y in 0..<14 { terrain[GridPoint(14, y)] = .water }
        let hillyMap = GameMap(
            terrain: terrain,
            houses: [House(point: GridPoint(1, 4), color: .blue)],
            destinations: [Destination(point: GridPoint(18, 4), color: .blue)]
        )
        let hilly = GameSession(map: hillyMap, rules: rules, seed: 3)
        #expect(hilly.housesCutOff().byHills == 1)
        #expect(hilly.housesCutOff().byWater == 1)
        #expect(hilly.rewardWeight(.tunnels(1)) > 0)
        #expect(hilly.rewardWeight(.bridges(2)) > 0)
        let stockedRules = GameRules(dayLength: 5, startingStock: 20, startingInventory: Inventory(tunnels: 2), spawnsBuildings: false)
        let stocked = GameSession(map: hillyMap, rules: stockedRules, seed: 3)
        #expect(stocked.rewardWeight(.tunnels(1)) < hilly.rewardWeight(.tunnels(1)))

        // A crossroads without equipment makes roundabouts more useful.
        let before = hilly.rewardWeight(.roundabouts(1))
        #expect(hilly.build(hilly.plan(cells: [GridPoint(10, 9), GridPoint(11, 9), GridPoint(12, 9)])) == 2)
        #expect(hilly.build(hilly.plan(cells: [GridPoint(11, 8), GridPoint(11, 9), GridPoint(11, 10)])) == 2)
        #expect(hilly.rewardWeight(.roundabouts(1)) > before)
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
        case .motorway(let count): #expect(session.inventory.motorways == count)
        }
        session.advance(by: 5)
        #expect(session.time > frozen)
    }
}

@Suite("Saved games")
struct SavedGameTests {
    @Test("A game rebuilt from its record, through a JSON file, is exactly the same")
    func replayMatchesOriginal() throws {
        let rules = GameRules(dayLength: 20, startingStock: 40, startingInventory: Inventory(roundabouts: 1, bridges: 1, motorways: 1))
        let original = GameSession(map: GameMap.generateTerrain(seed: 21), rules: rules, seed: 21)
        original.advance(by: 25)
        let house = original.map.houses[0].point
        let destination = original.map.destinations[0].point
        original.build(original.plan(cells: CellPath.between(house, destination)))
        // A curved motorway somewhere in the play area.
        let area = original.map.playArea
        search: for y in area.minY...area.maxY {
            for x in area.minX...(area.maxX - 5) {
                let plan = original.planMotorway(from: GridPoint(x, y), to: GridPoint(x + 5, y), bend: 0.7)
                if plan.isBuildable {
                    original.build(plan.motorway)
                    break search
                }
            }
        }
        #expect(original.motorways.count == 1)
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
    @Test("Houses grow in neighbourhoods, apart from other colours, within reach of their destinations", arguments: [4, 11, 23] as [UInt64])
    func neighbourhoods(seed: UInt64) {
        let rules = GameRules(overflowDelay: 100_000)
        let session = GameSession(map: GameMap.generateTerrain(seed: seed), rules: rules, seed: seed)
        session.advance(by: 700)
        let map = session.map
        #expect(Set(map.destinations.map(\.color)).count == 3)
        #expect(map.houses.count >= 12)
        var grouped = 0
        for house in map.houses {
            #expect(map.playArea.contains(house.point))
            #expect(map.terrain[house.point] == .land)
            for other in map.houses where other.color != house.color {
                #expect(other.point.chebyshevDistance(to: house.point) >= 2)
            }
            for destination in map.destinations {
                #expect(destination.distance(to: house.point) >= 2)
            }
            let sameColour = map.houses.filter { $0.color == house.color && $0.point != house.point }
            if sameColour.contains(where: { $0.point.chebyshevDistance(to: house.point) == 1 }) {
                grouped += 1
            }
            let nearest = map.destinations.filter { $0.color == house.color }.map { $0.distance(to: house.point) }.min()
            #expect(nearest != nil)
            if let nearest {
                #expect(nearest <= 16)
            }
        }
        // Most houses have a neighbour of their colour.
        #expect(grouped * 2 >= map.houses.count)
        // A road can reach every building.
        let occupied = map.buildingCells()
        for house in map.houses {
            #expect(map.canBeReached(house.point, blocked: [], occupied: occupied, network: session.simulation.network))
        }
        for destination in map.destinations {
            #expect(map.canBeReached(destination.point, blocked: [], occupied: occupied, network: session.simulation.network, diagonally: true))
        }
    }

    @Test("Houses stand back to back two deep, never with no free side")
    func denseBlocks() {
        let map = GameMap(
            terrain: GridMap(width: 12, height: 8),
            houses: [
                House(point: GridPoint(1, 1), color: .blue), House(point: GridPoint(2, 1), color: .blue),
                House(point: GridPoint(1, 2), color: .blue),
                House(point: GridPoint(7, 3), color: .blue), House(point: GridPoint(6, 4), color: .blue),
                House(point: GridPoint(8, 4), color: .blue), House(point: GridPoint(7, 5), color: .blue),
            ],
            destinations: []
        )
        // Completes a block of 2 x 2: each house still has a free side.
        #expect(map.fitsHouse(GridPoint(2, 2), color: .blue, network: RoadNetwork(), avoid: []))
        // Surrounded on its four sides: no room for a driveway.
        #expect(!map.fitsHouse(GridPoint(7, 4), color: .blue, network: RoadNetwork(), avoid: []))
        // Next to another colour.
        #expect(!map.fitsHouse(GridPoint(3, 1), color: .orange, network: RoadNetwork(), avoid: []))
    }

    @Test("A house is never shut in: its free side must lead to the rest of the map")
    func noPocket() {
        let map = GameMap(
            terrain: GridMap(width: 12, height: 8),
            houses: [
                House(point: GridPoint(2, 0), color: .blue),
                House(point: GridPoint(0, 1), color: .blue),
                House(point: GridPoint(1, 1), color: .blue),
            ],
            destinations: []
        )
        // The only free side of (1, 0) is (0, 0), shut in by the edge and the houses.
        #expect(!map.fitsHouse(GridPoint(1, 0), color: .blue, network: RoadNetwork(), avoid: []))
        // (3, 0) opens onto the rest of the map and shuts nobody in.
        #expect(map.fitsHouse(GridPoint(3, 0), color: .blue, network: RoadNetwork(), avoid: []))
        // A road already next to the pocket makes it reachable.
        var network = RoadNetwork()
        try? network.addRoad(from: GridPoint(0, 0), to: GridPoint(1, 0))
        #expect(map.canBeReached(GridPoint(0, 1), blocked: [], occupied: map.buildingCells(), network: network))
    }

    @Test("A busy colour gets a second destination, and the demand is shared between them")
    func extraDestination() {
        let rules = GameRules(overflowDelay: 100_000, newColorDays: [], firstExtraDestinationDay: 2, extraDestinationInterval: 100)
        let session = GameSession(map: GameMap.generateTerrain(seed: 5), rules: rules, seed: 5)
        #expect(session.map.destinations.count == 1)
        session.advance(by: 125)
        #expect(session.map.destinations.count == 2)
        #expect(session.map.destinations.allSatisfy { $0.color == .blue })
        #expect(session.map.destinations[0].distance(to: session.map.destinations[1]) >= 3)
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
