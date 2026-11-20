import Foundation
import TrafficEngine

/// Fixed drawing data of a network: the lanes as segments in metres, and the extent to show.
struct NetworkGeometry: Sendable {
    struct Segment: Sendable {
        let x1: Double
        let y1: Double
        let x2: Double
        let y2: Double
    }

    /// One segment per road (both lanes share it).
    let roads: [Segment]
    /// One segment per lane, shifted to its side of the road (index = lane id).
    let lanes: [Segment]
    let minX: Double
    let minY: Double
    let maxX: Double
    let maxY: Double

    static let empty = NetworkGeometry(roads: [], lanes: [], minX: 0, minY: 0, maxX: 1, maxY: 1)

    /// Half the distance between the two lanes of a road, in metres (same as the engine).
    static let laneOffset = 1.75

    init(roads: [Segment], lanes: [Segment], minX: Double, minY: Double, maxX: Double, maxY: Double) {
        self.roads = roads
        self.lanes = lanes
        self.minX = minX
        self.minY = minY
        self.maxX = maxX
        self.maxY = maxY
    }

    init(network: RoadNetwork) {
        var roads: [Segment] = []
        var lanes: [Segment] = []
        for lane in network.lanes {
            let a = RoadNetwork.worldPosition(of: network[node: lane.from].point)
            let b = RoadNetwork.worldPosition(of: network[node: lane.to].point)
            let dx = b.x - a.x
            let dy = b.y - a.y
            let length = max((dx * dx + dy * dy).squareRoot(), 0.001)
            let nx = -dy / length * Self.laneOffset
            let ny = dx / length * Self.laneOffset
            lanes.append(Segment(x1: a.x + nx, y1: a.y + ny, x2: b.x + nx, y2: b.y + ny))
            if lane.isActive && lane.id.rawValue < lane.reverse.rawValue {
                roads.append(Segment(x1: a.x, y1: a.y, x2: b.x, y2: b.y))
            }
        }
        let cell = RoadNetwork.cellSize
        if let bounds = network.bounds {
            self.init(
                roads: roads,
                lanes: lanes,
                minX: Double(bounds.minX) * cell,
                minY: Double(bounds.minY) * cell,
                maxX: Double(bounds.maxX + 1) * cell,
                maxY: Double(bounds.maxY + 1) * cell
            )
        } else {
            self.init(roads: roads, lanes: lanes, minX: 0, minY: 0, maxX: cell, maxY: cell)
        }
    }
}
