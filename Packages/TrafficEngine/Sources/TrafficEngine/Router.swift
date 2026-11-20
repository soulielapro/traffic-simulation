import Foundation

/// Computes, for one destination, the expected travel time from the start of every lane to that
/// destination ("cost to go"), from the current traffic conditions. Drivers then pick, at each
/// junction, among the next lanes that bring them strictly closer: since the cost to go always
/// decreases along the way, a route can never loop.
struct Router {
    /// Extra time, in seconds, given to a turn, so that drivers prefer going straight.
    static func turnPenalty(angle: Double) -> Double {
        if angle < 10 { return 0 }
        if angle < 50 { return 1 }
        return 3
    }

    /// Cost to go from the start of each lane to `destination`, in seconds; infinity when the
    /// destination cannot be reached from that lane.
    /// - Parameters:
    ///   - laneCost: expected time to drive along each lane.
    ///   - junctionDelay: expected waiting time at the end of each lane.
    ///   - turnPenalties: cached penalty for every pair of consecutive lanes, see `turnPenalty`.
    static func costToGo(
        to destination: NodeID,
        network: RoadNetwork,
        laneCost: [Double],
        junctionDelay: [Double],
        turnPenalty: (LaneID, LaneID) -> Double
    ) -> [Double] {
        var cost = Array(repeating: Double.infinity, count: network.lanes.count)
        var done = Array(repeating: false, count: network.lanes.count)
        var heap = MinHeap()

        for lane in network[node: destination].incoming {
            cost[lane.rawValue] = laneCost[lane.rawValue]
            heap.push(cost[lane.rawValue], lane.rawValue)
        }

        while let item = heap.pop() {
            let current = item.cost
            let laneIndex = item.index
            if done[laneIndex] { continue }
            done[laneIndex] = true
            let lane = network.lanes[laneIndex]
            let junction = lane.from
            let allowsUTurn = network.degree(of: junction) <= 1
            for previous in network[node: junction].incoming {
                let previousLane = network[lane: previous]
                if previousLane.reverse == lane.id && !allowsUTurn { continue }
                // A lane that ends at the destination keeps its own cost: drivers stop there.
                if previousLane.to == destination { continue }
                let candidate = current
                    + laneCost[previous.rawValue]
                    + junctionDelay[previous.rawValue]
                    + turnPenalty(previous, lane.id)
                if candidate < cost[previous.rawValue] - 1e-9 {
                    cost[previous.rawValue] = candidate
                    heap.push(candidate, previous.rawValue)
                }
            }
        }
        return cost
    }
}

/// Binary min-heap of (cost, lane index), ties broken by the lowest index so that results never
/// depend on insertion order.
struct MinHeap {
    private var items: [(cost: Double, index: Int)] = []

    var isEmpty: Bool { items.isEmpty }

    mutating func push(_ cost: Double, _ index: Int) {
        items.append((cost, index))
        var child = items.count - 1
        while child > 0 {
            let parent = (child - 1) / 2
            if Self.less(items[child], items[parent]) {
                items.swapAt(child, parent)
                child = parent
            } else {
                break
            }
        }
    }

    mutating func pop() -> (cost: Double, index: Int)? {
        guard !items.isEmpty else { return nil }
        let top = items[0]
        let last = items.removeLast()
        if !items.isEmpty {
            items[0] = last
            var parent = 0
            while true {
                let left = 2 * parent + 1
                let right = left + 1
                var smallest = parent
                if left < items.count && Self.less(items[left], items[smallest]) { smallest = left }
                if right < items.count && Self.less(items[right], items[smallest]) { smallest = right }
                if smallest == parent { break }
                items.swapAt(parent, smallest)
                parent = smallest
            }
        }
        return (top.cost, top.index)
    }

    private static func less(_ a: (cost: Double, index: Int), _ b: (cost: Double, index: Int)) -> Bool {
        if a.cost != b.cost { return a.cost < b.cost }
        return a.index < b.index
    }
}
