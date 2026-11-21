import Testing
@testable import TrafficEngine

/// Runs a building step and returns the network error it threw, if any. Keeps mutating code out
/// of the test macros.
func networkError(_ body: () throws -> Void) -> RoadNetworkError? {
    do {
        try body()
        return nil
    } catch let error as RoadNetworkError {
        return error
    } catch {
        return nil
    }
}

@Suite("Road network")
struct RoadNetworkTests {
    @Test("A road creates two lanes of opposite directions, 50 m straight, about 70.7 m diagonal")
    func lanesAndLengths() throws {
        var network = RoadNetwork()
        try network.addRoad(from: GridPoint(0, 0), to: GridPoint(1, 0))
        try network.addRoad(from: GridPoint(1, 0), to: GridPoint(2, 1))
        #expect(network.lanes.count == 4)
        let straight = try #require(network.lane(from: GridPoint(0, 0), to: GridPoint(1, 0)))
        let back = try #require(network.lane(from: GridPoint(1, 0), to: GridPoint(0, 0)))
        #expect(network[lane: straight].reverse == back)
        #expect(network[lane: straight].length == 50)
        let diagonal = try #require(network.lane(from: GridPoint(1, 0), to: GridPoint(2, 1)))
        #expect(abs(network[lane: diagonal].length - 70.710678) < 1e-4)
    }

    @Test("A link joins cells that are not neighbours, as long as given but never shorter than the straight line")
    func links() throws {
        var network = RoadNetwork()
        try network.addLink(from: GridPoint(0, 0), to: GridPoint(5, 0), length: 300)
        let lane = try #require(network.lane(from: GridPoint(0, 0), to: GridPoint(5, 0)))
        #expect(network[lane: lane].length == 300)
        #expect(network[lane: lane].kind == .motorway)
        #expect(network.roadSegments == [RoadSegment(GridPoint(0, 0), GridPoint(5, 0))])
        #expect(network.roadSegments[0].isLink)
        #expect(!RoadSegment(GridPoint(0, 0), GridPoint(1, 1)).isLink)
        try network.addLink(from: GridPoint(0, 2), to: GridPoint(4, 2), length: 10)
        let short = try #require(network.lane(from: GridPoint(0, 2), to: GridPoint(4, 2)))
        #expect(network[lane: short].length == 200)
        let twice = networkError { try network.addLink(from: GridPoint(5, 0), to: GridPoint(0, 0), length: 300) }
        #expect(twice == .roadAlreadyExists(GridPoint(5, 0), GridPoint(0, 0)))
    }

    @Test("Roads only link neighbouring cells and are never built twice")
    func invalidRoads() throws {
        var network = RoadNetwork()
        let tooFar = networkError { try network.addRoad(from: GridPoint(0, 0), to: GridPoint(2, 0)) }
        #expect(tooFar == .notAdjacent(GridPoint(0, 0), GridPoint(2, 0)))
        try network.addRoad(from: GridPoint(0, 0), to: GridPoint(1, 0))
        let twice = networkError { try network.addRoad(from: GridPoint(1, 0), to: GridPoint(0, 0)) }
        #expect(twice == .roadAlreadyExists(GridPoint(1, 0), GridPoint(0, 0)))
        #expect(network.lanes.count == 2)
    }

    @Test("Two diagonal roads cannot cross between four cells")
    func diagonalCrossing() throws {
        var network = RoadNetwork()
        try network.addRoad(from: GridPoint(0, 0), to: GridPoint(1, 1))
        let crossing = networkError { try network.addRoad(from: GridPoint(1, 0), to: GridPoint(0, 1)) }
        #expect(crossing == .crossesDiagonalRoad(GridPoint(0, 0), GridPoint(1, 1)))
    }

    @Test("Roads stay inside the map and off water and mountains")
    func terrain() throws {
        var map = GridMap(width: 4, height: 4)
        map[GridPoint(2, 0)] = .water
        var network = RoadNetwork(map: map)
        try network.addRoad(from: GridPoint(0, 0), to: GridPoint(1, 0))
        let water = networkError { try network.addRoad(from: GridPoint(1, 0), to: GridPoint(2, 0)) }
        #expect(water == .blockedTerrain(GridPoint(2, 0)))
        let outside = networkError { try network.addRoad(from: GridPoint(0, 0), to: GridPoint(-1, 0)) }
        #expect(outside == .outsideMap(GridPoint(-1, 0)))
    }

    @Test("A junction needs three roads: dead ends and bends have no control")
    func effectiveControl() throws {
        var network = RoadNetwork()
        try network.addPath([GridPoint(0, 1), GridPoint(1, 1), GridPoint(2, 1)])
        try network.addRoad(from: GridPoint(1, 1), to: GridPoint(1, 0))
        let junction = try #require(network.nodeID(at: GridPoint(1, 1)))
        let deadEnd = try #require(network.nodeID(at: GridPoint(0, 1)))
        #expect(network.effectiveControl(of: junction) == .priority)
        #expect(network.effectiveControl(of: deadEnd) == .none)
        network.setControl(.roundabout, at: GridPoint(1, 1))
        #expect(network.effectiveControl(of: junction) == .roundabout)
        network.setControl(.trafficLight, at: GridPoint(0, 1))
        #expect(network.effectiveControl(of: deadEnd) == .none)
    }

    @Test("Turn angles: straight 0, gentle bend 45, turn 90, U-turn 180")
    func turnAngles() throws {
        var network = RoadNetwork()
        try network.addPath([GridPoint(0, 0), GridPoint(1, 0), GridPoint(2, 0)])
        try network.addRoad(from: GridPoint(1, 0), to: GridPoint(1, 1))
        try network.addRoad(from: GridPoint(1, 0), to: GridPoint(2, 1))
        let incoming = try #require(network.lane(from: GridPoint(0, 0), to: GridPoint(1, 0)))
        let straight = try #require(network.lane(from: GridPoint(1, 0), to: GridPoint(2, 0)))
        let turn = try #require(network.lane(from: GridPoint(1, 0), to: GridPoint(1, 1)))
        let bend = try #require(network.lane(from: GridPoint(1, 0), to: GridPoint(2, 1)))
        let back = try #require(network.lane(from: GridPoint(1, 0), to: GridPoint(0, 0)))
        #expect(abs(network.turnAngle(from: incoming, to: straight)) < 1e-9)
        #expect(abs(network.turnAngle(from: incoming, to: bend) - 45) < 1e-9)
        #expect(abs(network.turnAngle(from: incoming, to: turn) - 90) < 1e-9)
        #expect(abs(network.turnAngle(from: incoming, to: back) - 180) < 1e-9)
    }

    @Test("The seeded generator always gives the same sequence")
    func seededGenerator() {
        var a = SeededGenerator(seed: 7)
        var b = SeededGenerator(seed: 7)
        var c = SeededGenerator(seed: 8)
        var first: [UInt64] = []
        var same: [UInt64] = []
        var other: [UInt64] = []
        for _ in 0..<5 {
            first.append(a.next())
            same.append(b.next())
            other.append(c.next())
        }
        #expect(first == same)
        #expect(first != other)
        var allInRange = true
        for _ in 0..<1000 {
            let value = a.nextUnit()
            if value < 0 || value >= 1 { allInRange = false }
        }
        #expect(allInRange)
    }
}
