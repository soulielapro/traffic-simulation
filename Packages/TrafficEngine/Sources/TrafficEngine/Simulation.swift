import Foundation

/// Microscopic traffic simulation on a road network.
///
/// Every vehicle follows the Intelligent Driver Model: it adapts its acceleration to its speed,
/// to the gap to the vehicle ahead and to the speed difference with it. Junctions let vehicles
/// through one at a time (priority, roundabout) or by phases (traffic lights), and only when
/// there is room on the road they enter. Routing tables, refreshed every few seconds from the
/// speeds actually observed on each lane, send drivers around congestion.
///
/// The simulation advances by fixed time steps and uses its own seeded random generator, so the
/// same network, the same actions and the same seed always give exactly the same result.
public final class Simulation {
    /// The road network. It can change while the simulation runs (`addRoad`, `removeRoad`,
    /// `setControl`); lane and node identifiers never change.
    public private(set) var network: RoadNetwork
    public let config: SimulationConfig
    /// Simulated time in seconds since the start.
    public private(set) var time: Double = 0
    public private(set) var statistics = SimulationStatistics()
    /// Multiplies the rate of every demand added with `addDemand` (for example from a slider).
    public var demandMultiplier: Double = 1

    private var random: SeededGenerator

    // Vehicles, stored in slots that are reused after an arrival.
    private var slots: [Vehicle?] = []
    private var freeSlots: [Int] = []
    private var activeVehicles = 0
    private var nextVehicleID = 0

    // Per lane.
    private var laneVehicles: [[Int]]
    private var laneReserved: [Double]
    private var laneSpeedMemory: [Double]
    private var laneLimit: [Double]
    private var laneNextAllowed: [Double]
    private var laneExits: [Int]
    private var laneIsHorizontal: [Bool]
    private var successors: [[Successor]]

    // Per node.
    private var nodeFreeAt: [Double]
    private var controls: [EffectiveControl]
    private var lightOffsets: [Double]

    // Trips and routing.
    private var pending: [Trip] = []
    private var demands: [Demand] = []
    private var demandAccumulators: [Double] = []
    private var destinations: Set<Int> = []
    private var costToGo: [Int: [Double]] = [:]
    private var lastRoutingTime = -Double.infinity
    private var arrivalLog: [Arrival] = []

    /// A lane that can follow a given lane, with the turn between them.
    private struct Successor {
        let lane: Int
        let angle: Double
        let penalty: Double
    }

    public init(network: RoadNetwork, config: SimulationConfig = SimulationConfig(), seed: UInt64 = 1) {
        self.network = network
        self.config = config
        self.random = SeededGenerator(seed: seed)

        let laneCount = network.lanes.count
        laneVehicles = Array(repeating: [], count: laneCount)
        laneReserved = Array(repeating: 0, count: laneCount)
        laneLimit = network.lanes.map { $0.speedLimit }
        laneSpeedMemory = network.lanes.map { $0.speedLimit }
        laneNextAllowed = Array(repeating: 0, count: laneCount)
        laneExits = Array(repeating: 0, count: laneCount)
        laneIsHorizontal = network.lanes.map { network.isHorizontal($0.id) }
        successors = Self.makeSuccessors(network)
        nodeFreeAt = Array(repeating: 0, count: network.nodes.count)
        controls = network.nodes.map { network.effectiveControl(of: $0.id) }
        lightOffsets = Self.makeLightOffsets(network, cycle: config.junctions.cycleDuration)
    }

    private static func makeSuccessors(_ network: RoadNetwork) -> [[Successor]] {
        network.lanes.map { (lane: Lane) -> [Successor] in
            network[node: lane.to].outgoing.map { (next: LaneID) -> Successor in
                let angle = network.turnAngle(from: lane.id, to: next)
                return Successor(lane: next.rawValue, angle: angle, penalty: Router.turnPenalty(angle: angle))
            }
        }
    }

    /// Lights are not synchronised: each one starts at a different point of its cycle.
    private static func makeLightOffsets(_ network: RoadNetwork, cycle: Double) -> [Double] {
        let quarter = cycle / 4
        return network.nodes.map { Double($0.id.rawValue % 4) * quarter }
    }

    // MARK: - Reading the state

    /// Vehicles currently on the roads.
    public var vehicleCount: Int { activeVehicles }

    /// Trips waiting for room to leave their origin.
    public var pendingTripCount: Int { pending.count }

    public func pendingTrips(at origin: NodeID) -> Int {
        pending.reduce(0) { $0 + ($1.origin == origin ? 1 : 0) }
    }

    /// Trips waiting to leave, counted by origin, in a single pass (for the screen, which
    /// needs them for every house in every frame).
    public func pendingTripsByOrigin() -> [NodeID: Int] {
        var counts: [NodeID: Int] = [:]
        for trip in pending {
            counts[trip.origin, default: 0] += 1
        }
        return counts
    }

    /// Every vehicle, sorted by identifier.
    public var vehicles: [VehicleState] {
        slots.compactMap { $0 }.sorted { $0.id < $1.id }.map { state(of: $0) }
    }

    public func vehicle(_ id: VehicleID) -> VehicleState? {
        for case let vehicle? in slots where vehicle.id == id {
            return state(of: vehicle)
        }
        return nil
    }

    /// Vehicles on a lane, the one closest to the end first.
    public func vehicles(onLane lane: LaneID) -> [VehicleState] {
        laneVehicles[lane.rawValue].compactMap { slots[$0] }.map { state(of: $0) }
    }

    /// Number of vehicles that have left a lane by its end since the start (flow counter).
    public func exits(fromLane lane: LaneID) -> Int {
        laneExits[lane.rawValue]
    }

    /// Average speed remembered for a lane (what routing believes), in m/s.
    public func rememberedSpeed(onLane lane: LaneID) -> Double {
        laneSpeedMemory[lane.rawValue]
    }

    public func speedLimit(onLane lane: LaneID) -> Double {
        laneLimit[lane.rawValue]
    }

    /// True when the traffic light at the end of a lane is green for it.
    public func isGreen(_ lane: LaneID) -> Bool {
        isGreen(laneIndex: lane.rawValue)
    }

    /// Mean speed of all vehicles, in m/s (0 without vehicles).
    public var meanSpeed: Double {
        var sum = 0.0
        var count = 0
        for case let vehicle? in slots {
            sum += vehicle.speed
            count += 1
        }
        return count > 0 ? sum / Double(count) : 0
    }

    /// Arrivals since the last call, oldest first; the list is emptied by the call. The game uses
    /// it to know which trips have been completed.
    public func takeArrivals() -> [Arrival] {
        let arrivals = arrivalLog
        arrivalLog = []
        return arrivals
    }

    /// True when a driver leaving `origin` now could reach `destination`.
    public func canReach(from origin: NodeID, to destination: NodeID) -> Bool {
        ensureRoute(to: destination.rawValue)
        return entryLane(from: origin.rawValue, to: destination.rawValue) != nil
    }

    /// Route that a new driver would take right now, as the list of cells it goes through.
    /// Empty when the destination cannot be reached.
    public func plannedPath(from origin: NodeID, to destination: NodeID) -> [GridPoint] {
        ensureRoute(to: destination.rawValue)
        guard let costs = costToGo[destination.rawValue],
              var lane = entryLane(from: origin.rawValue, to: destination.rawValue),
              costs[lane].isFinite else { return [] }
        var path = [network.nodes[origin.rawValue].point]
        for _ in 0..<network.lanes.count {
            let current = network.lanes[lane]
            path.append(network.nodes[current.to.rawValue].point)
            if current.to.rawValue == destination.rawValue { return path }
            var bestLane: Int?
            var bestValue = Double.infinity
            let options = successors[lane]
            for option in options {
                if option.lane == current.reverse.rawValue && options.count > 1 { continue }
                let cost = costs[option.lane]
                guard cost < costs[lane] else { continue }
                let value = option.penalty + cost
                if value < bestValue {
                    bestValue = value
                    bestLane = option.lane
                }
            }
            guard let next = bestLane else { return path }
            lane = next
        }
        return path
    }

    // MARK: - Acting on the simulation

    /// Places a vehicle on a lane, for tests and scenarios. A vehicle without destination drives
    /// straight on wherever it can (it never arrives).
    @discardableResult
    public func addVehicle(onLane lane: LaneID, position: Double, speed: Double, destination: NodeID? = nil) -> VehicleID {
        createVehicle(lane: lane.rawValue, position: position, speed: max(0, speed), origin: nil, destination: destination?.rawValue)
    }

    /// Adds a trip: a vehicle leaves `origin` towards `destination` as soon as there is room.
    public func requestTrip(from origin: NodeID, to destination: NodeID) {
        ensureRoute(to: destination.rawValue)
        pending.append(Trip(origin: origin, destination: destination))
    }

    /// Adds a steady flow of trips.
    public func addDemand(_ demand: Demand) {
        for destination in demand.destinations {
            ensureRoute(to: destination.rawValue)
        }
        demands.append(demand)
        demandAccumulators.append(0)
    }

    /// Changes the speed limit of a lane: road works, an accident, or 0 for a closed lane.
    /// `nil` restores the normal limit.
    public func setSpeedLimit(_ limit: Double?, onLane lane: LaneID) {
        laneLimit[lane.rawValue] = max(0, limit ?? network.lanes[lane.rawValue].speedLimit)
    }

    // MARK: - Editing the network while it runs

    /// Returns the node of a cell, creating it (without roads) when needed: a new building
    /// needs a node before the player connects it.
    @discardableResult
    public func node(at point: GridPoint) -> NodeID {
        if let existing = network.nodeID(at: point) { return existing }
        let previous = controls
        let id = network.node(at: point)
        networkDidChange(previousControls: previous, removedLanes: [])
        return id
    }

    /// Builds a road between two neighbouring cells. Drivers start using it at once.
    public func addRoad(from a: GridPoint, to b: GridPoint, kind: RoadKind = .street) throws {
        let previous = controls
        try network.addRoad(from: a, to: b, kind: kind)
        networkDidChange(previousControls: previous, removedLanes: [])
    }

    /// Builds a long link between two cells that need not be neighbours (a motorway that
    /// passes over everything between its ends), `length` metres long.
    public func addLink(from a: GridPoint, to b: GridPoint, length: Double, kind: RoadKind = .motorway) throws {
        let previous = controls
        try network.addLink(from: a, to: b, length: length, kind: kind)
        networkDidChange(previousControls: previous, removedLanes: [])
    }

    /// Removes a road. Vehicles on it disappear and their trips wait again at their origin, as
    /// if the drivers had gone back home; drivers who planned to take it choose another way.
    public func removeRoad(from a: GridPoint, to b: GridPoint) throws {
        let previous = controls
        let removed = try network.removeRoad(from: a, to: b)
        networkDidChange(previousControls: previous, removedLanes: removed.map(\.rawValue))
    }

    /// Changes how a junction is managed (priority, traffic light, roundabout).
    public func setControl(_ control: JunctionControl, at point: GridPoint) {
        let previous = controls
        network.setControl(control, at: point)
        networkDidChange(previousControls: previous, removedLanes: [])
    }

    /// Runs the simulation for a duration, in fixed steps.
    public func advance(by seconds: Double) {
        let steps = Int((seconds / config.timeStep).rounded())
        guard steps > 0 else { return }
        for _ in 0..<steps {
            step()
        }
    }

    /// Advances the simulation by one time step.
    public func step() {
        let dt = config.timeStep
        if time - lastRoutingTime >= config.routingInterval - 1e-9 {
            refreshRouting()
            lastRoutingTime = time
            reconsiderRoutes()
        }
        generateDemand(dt)
        computeAccelerations()
        integrate(dt)
        enforceSafety()
        transferVehicles()
        grantRightOfWay()
        updateSpeedMemory(dt)
        spawnPendingTrips()
        time += dt
    }

    // MARK: - Snapshot for the screen

    public func snapshot() -> SimulationSnapshot {
        let driver = config.driver
        var dots: [SimulationSnapshot.VehicleDot] = []
        dots.reserveCapacity(activeVehicles)
        var speedSum = 0.0
        var stopped = 0
        for case let vehicle? in slots {
            let lane = network.lanes[vehicle.lane]
            let a = RoadNetwork.worldPosition(of: network.nodes[lane.from.rawValue].point)
            let b = RoadNetwork.worldPosition(of: network.nodes[lane.to.rawValue].point)
            let dx = b.x - a.x
            let dy = b.y - a.y
            let length = max((dx * dx + dy * dy).squareRoot(), 0.001)
            let ux = dx / length
            let uy = dy / length
            let t = min(max(vehicle.position, 0), lane.length) / lane.length
            // Drive on the right: with y downwards, the right-hand side of the direction
            // (ux, uy) is (-uy, ux).
            let offset = 1.75
            dots.append(SimulationSnapshot.VehicleDot(
                id: vehicle.id.rawValue,
                x: a.x + dx * t - uy * offset,
                y: a.y + dy * t + ux * offset,
                heading: atan2(dy, dx),
                speed: vehicle.speed,
                destination: vehicle.destination ?? -1,
                lane: vehicle.lane,
                position: min(max(vehicle.position, 0), lane.length)
            ))
            speedSum += vehicle.speed
            if vehicle.speed < 1 { stopped += 1 }
        }

        var congestion = Array(repeating: 0.0, count: network.lanes.count)
        for laneIndex in network.lanes.indices {
            let queue = laneVehicles[laneIndex]
            guard !queue.isEmpty, laneLimit[laneIndex] > 0 else {
                congestion[laneIndex] = queue.isEmpty ? 0 : 1
                continue
            }
            var sum = 0.0
            for slot in queue {
                sum += slots[slot]?.speed ?? 0
            }
            let mean = sum / Double(queue.count)
            let slowness = max(0, min(1, 1 - mean / laneLimit[laneIndex]))
            let occupancy = Double(queue.count) * (driver.vehicleLength + driver.minimumGap) / network.lanes[laneIndex].length
            congestion[laneIndex] = slowness * min(1, occupancy * 2)
        }

        var junctions: [SimulationSnapshot.JunctionState] = []
        for node in network.nodes where controls[node.id.rawValue] != .none {
            let control = controls[node.id.rawValue]
            junctions.append(SimulationSnapshot.JunctionState(
                point: node.point,
                control: control,
                horizontalGreen: control == .trafficLight ? lightPhase(node: node.id.rawValue) : nil
            ))
        }

        return SimulationSnapshot(
            time: time,
            vehicles: dots,
            laneCongestion: congestion,
            junctions: junctions,
            statistics: statistics,
            pendingTrips: pending.count,
            meanSpeed: activeVehicles > 0 ? speedSum / Double(activeVehicles) : 0,
            stoppedVehicles: stopped
        )
    }

    // MARK: - Step details

    private func computeAccelerations() {
        let driver = config.driver

        // Vehicles given way at a junction and heading for the same lane merge one behind the
        // other: each one follows the vehicle that is closer to the junction.
        var merging: [Int: [(distance: Double, lane: Int, slot: Int)]] = [:]
        for laneIndex in laneVehicles.indices {
            guard let front = laneVehicles[laneIndex].first,
                  let vehicle = slots[front],
                  vehicle.granted,
                  let next = vehicle.nextLane else { continue }
            let distance = network.lanes[laneIndex].length - vehicle.position
            merging[next, default: []].append((distance, laneIndex, front))
        }

        for laneIndex in laneVehicles.indices {
            let lane = network.lanes[laneIndex]
            let queue = laneVehicles[laneIndex]
            for order in queue.indices {
                let slot = queue[order]
                guard let vehicle = slots[slot] else { continue }
                let distanceToEnd = lane.length - vehicle.position
                let desired = desiredSpeed(of: vehicle, laneIndex: laneIndex, distanceToEnd: distanceToEnd)
                var gap: Double?
                var leaderSpeed = 0.0

                if order > 0 {
                    if let leader = slots[queue[order - 1]] {
                        gap = leader.position - driver.vehicleLength - vehicle.position
                        leaderSpeed = leader.speed
                    }
                } else if needsRightOfWay(vehicle, laneIndex: laneIndex) && !vehicle.granted {
                    // Not given way yet: the stop line acts as a stopped obstacle.
                    gap = distanceToEnd + driver.minimumGap - 0.5
                } else if let next = vehicle.nextLane {
                    let nextLane = network.lanes[next]
                    if let lastSlot = laneVehicles[next].last, let last = slots[lastSlot] {
                        gap = distanceToEnd + last.position - driver.vehicleLength
                        leaderSpeed = last.speed
                    } else {
                        let ahead = distanceToEnd + nextLane.length
                        if ahead < config.lookaheadDistance && stopLineAhead(for: vehicle, nextLane: next) {
                            gap = ahead + driver.minimumGap - 0.5
                        }
                    }
                    if vehicle.granted, let others = merging[next] {
                        for other in others where other.slot != slot {
                            let isAhead = other.distance < distanceToEnd
                                || (other.distance == distanceToEnd && other.lane < laneIndex)
                            guard isAhead else { continue }
                            let candidate = distanceToEnd - other.distance - driver.vehicleLength
                            if let current = gap, current <= candidate { continue }
                            gap = candidate
                            leaderSpeed = slots[other.slot]?.speed ?? 0
                        }
                    }
                }

                var acceleration = driver.acceleration(
                    speed: vehicle.speed,
                    desiredSpeed: desired,
                    gap: gap,
                    leaderSpeed: leaderSpeed
                )
                if config.accelerationNoise > 0 && vehicle.speed > 0.5 {
                    acceleration += config.accelerationNoise * random.nextGaussian()
                }
                slots[slot]?.acceleration = acceleration
            }
        }
    }

    /// Ballistic update (constant acceleration over the step), which never lets a vehicle
    /// reverse when it brakes to a stop within the step.
    private func integrate(_ dt: Double) {
        for slot in slots.indices {
            guard var vehicle = slots[slot] else { continue }
            let acceleration = vehicle.acceleration
            let newSpeed = vehicle.speed + acceleration * dt
            let distance: Double
            if newSpeed < 0 {
                distance = acceleration < 0 ? -0.5 * vehicle.speed * vehicle.speed / acceleration : 0
                vehicle.speed = 0
            } else {
                distance = vehicle.speed * dt + 0.5 * acceleration * dt * dt
                vehicle.speed = newSpeed
            }
            vehicle.position += max(0, distance)
            slots[slot] = vehicle
        }
    }

    /// Last safety net: no vehicle overlaps the one ahead, and no vehicle crosses a junction
    /// without having been given way. Each correction is counted.
    private func enforceSafety() {
        let driver = config.driver
        for laneIndex in laneVehicles.indices {
            let lane = network.lanes[laneIndex]
            var previous: Vehicle?
            for slot in laneVehicles[laneIndex] {
                guard var vehicle = slots[slot] else { continue }
                if let leader = previous {
                    let limit = leader.position - driver.vehicleLength - 0.05
                    if vehicle.position > limit {
                        statistics.safetyInterventions += 1
                        vehicle.position = limit
                        vehicle.speed = min(vehicle.speed, leader.speed)
                    }
                } else if needsRightOfWay(vehicle, laneIndex: laneIndex) && !vehicle.granted
                            && vehicle.position > lane.length - 0.01 {
                    if vehicle.position > lane.length + 0.05 {
                        statistics.safetyInterventions += 1
                    }
                    vehicle.position = lane.length - 0.01
                    vehicle.speed = 0
                }
                slots[slot] = vehicle
                previous = vehicle
            }
        }
    }

    /// Moves the vehicles that reached the end of their lane onto the next lane, or removes them
    /// when they arrived.
    private func transferVehicles() {
        let driver = config.driver
        var moved: [(slot: Int, lane: Int)] = []
        for laneIndex in laneVehicles.indices {
            let length = network.lanes[laneIndex].length
            while let front = laneVehicles[laneIndex].first,
                  let vehicle = slots[front],
                  vehicle.position >= length {
                laneVehicles[laneIndex].removeFirst()
                moved.append((front, laneIndex))
            }
        }

        for (slot, laneIndex) in moved {
            guard var vehicle = slots[slot] else { continue }
            let lane = network.lanes[laneIndex]
            laneExits[laneIndex] += 1

            if let destination = vehicle.destination, destination == lane.to.rawValue {
                statistics.arrivals += 1
                statistics.totalTravelTime += time - vehicle.departureTime
                arrivalLog.append(Arrival(
                    vehicle: vehicle.id,
                    origin: vehicle.origin.map(NodeID.init),
                    destination: NodeID(destination),
                    time: time
                ))
                slots[slot] = nil
                freeSlots.append(slot)
                activeVehicles -= 1
                continue
            }

            guard let next = vehicle.nextLane else {
                // Nowhere to go (should not happen): the vehicle waits at the end of its lane.
                laneExits[laneIndex] -= 1
                vehicle.position = lane.length - 0.01
                vehicle.speed = 0
                slots[slot] = vehicle
                laneVehicles[laneIndex].insert(slot, at: 0)
                continue
            }

            if vehicle.granted {
                laneReserved[next] = max(0, laneReserved[next] - (driver.vehicleLength + driver.minimumGap))
            }
            vehicle.position -= lane.length
            vehicle.lane = next
            vehicle.granted = false
            vehicle.requestTime = nil
            vehicle.nextLane = nil
            vehicle.nextLane = chooseNextLane(for: vehicle)
            slots[slot] = vehicle

            let index = insert(slot, intoLane: next, position: vehicle.position)
            if index > 0, let leader = slots[laneVehicles[next][index - 1]] {
                let limit = leader.position - driver.vehicleLength - 0.05
                if vehicle.position > limit {
                    statistics.safetyInterventions += 1
                    vehicle.position = limit
                    vehicle.speed = min(vehicle.speed, leader.speed)
                    slots[slot] = vehicle
                }
            }
        }
    }

    /// Gives way at junctions, first come first served, to the first vehicle of each approach
    /// that is close enough, if the junction rules allow it and there is room after the junction.
    private func grantRightOfWay() {
        let driver = config.driver
        let timing = config.junctions
        let needed = driver.vehicleLength + driver.minimumGap

        for nodeIndex in network.nodes.indices {
            let control = controls[nodeIndex]
            guard control != .none else { continue }

            var requests: [(time: Double, lane: Int, slot: Int)] = []
            for incoming in network.nodes[nodeIndex].incoming {
                let laneIndex = incoming.rawValue
                guard let front = laneVehicles[laneIndex].first,
                      var vehicle = slots[front],
                      !vehicle.granted,
                      vehicle.nextLane != nil,
                      needsRightOfWay(vehicle, laneIndex: laneIndex) else { continue }
                let distance = network.lanes[laneIndex].length - vehicle.position
                guard distance <= requestDistance(control, laneIndex: laneIndex) else { continue }
                if vehicle.requestTime == nil {
                    vehicle.requestTime = time
                    slots[front] = vehicle
                }
                requests.append((vehicle.requestTime ?? time, laneIndex, front))
            }
            guard !requests.isEmpty else { continue }
            requests.sort { $0.time != $1.time ? $0.time < $1.time : $0.lane < $1.lane }

            for request in requests {
                guard var vehicle = slots[request.slot], let next = vehicle.nextLane else { continue }
                // Do not block the junction: wait until the exit road has room.
                guard entrySpace(ofLane: next) >= needed else { continue }
                if control == .trafficLight {
                    guard isGreen(laneIndex: request.lane), laneNextAllowed[request.lane] <= time else { continue }
                    laneNextAllowed[request.lane] = time + timing.lightHeadway
                } else {
                    if nodeFreeAt[nodeIndex] > time { break }
                    let headway = control == .roundabout ? timing.roundaboutHeadway : timing.priorityHeadway
                    nodeFreeAt[nodeIndex] = time + headway
                }
                vehicle.granted = true
                slots[request.slot] = vehicle
                laneReserved[next] += needed
            }
        }
    }

    private func updateSpeedMemory(_ dt: Double) {
        let blend = min(1, dt / max(config.speedMemory, dt))
        for laneIndex in laneVehicles.indices {
            var instant = laneLimit[laneIndex]
            let queue = laneVehicles[laneIndex]
            if !queue.isEmpty {
                var sum = 0.0
                for slot in queue {
                    sum += slots[slot]?.speed ?? 0
                }
                instant = min(sum / Double(queue.count), laneLimit[laneIndex])
            }
            laneSpeedMemory[laneIndex] += (instant - laneSpeedMemory[laneIndex]) * blend
        }
    }

    private func generateDemand(_ dt: Double) {
        guard !demands.isEmpty else { return }
        for index in demands.indices {
            let demand = demands[index]
            guard !demand.destinations.isEmpty else { continue }
            demandAccumulators[index] += demand.vehiclesPerHour * max(0, demandMultiplier) / 3600 * dt
            while demandAccumulators[index] >= 1 {
                demandAccumulators[index] -= 1
                let count = demand.destinations.count
                let pick = count == 1 ? 0 : min(count - 1, Int(random.nextUnit() * Double(count)))
                if config.maxPendingTripsPerOrigin < Int.max
                    && pendingTrips(at: demand.origin) >= config.maxPendingTripsPerOrigin {
                    continue
                }
                pending.append(Trip(origin: demand.origin, destination: demand.destinations[pick]))
            }
        }
    }

    /// Lets waiting trips leave, one per origin and per step, in the order they were asked for.
    private func spawnPendingTrips() {
        guard !pending.isEmpty else { return }
        let driver = config.driver
        var remaining: [Trip] = []
        var triedOrigins = Set<Int>()
        for trip in pending {
            let origin = trip.origin.rawValue
            if triedOrigins.contains(origin) {
                remaining.append(trip)
                continue
            }
            triedOrigins.insert(origin)
            guard let entry = entryLane(from: origin, to: trip.destination.rawValue),
                  entrySpace(ofLane: entry) >= driver.vehicleLength + driver.minimumGap + 1 else {
                remaining.append(trip)
                continue
            }
            createVehicle(lane: entry, position: 0, speed: 0, origin: origin, destination: trip.destination.rawValue)
        }
        pending = remaining
    }

    // MARK: - Routing

    private func ensureRoute(to destination: Int) {
        guard !destinations.contains(destination) else { return }
        destinations.insert(destination)
        costToGo[destination] = computeCostToGo(to: destination, laneCost: currentLaneCosts(), junctionDelay: currentJunctionDelays())
    }

    private func refreshRouting() {
        guard !destinations.isEmpty else { return }
        let laneCost = currentLaneCosts()
        let delays = currentJunctionDelays()
        for destination in destinations.sorted() {
            costToGo[destination] = computeCostToGo(to: destination, laneCost: laneCost, junctionDelay: delays)
        }
    }

    private func computeCostToGo(to destination: Int, laneCost: [Double], junctionDelay: [Double]) -> [Double] {
        Router.costToGo(
            to: NodeID(destination),
            network: network,
            laneCost: laneCost,
            junctionDelay: junctionDelay,
            turnPenalty: { previous, next in self.penalty(from: previous.rawValue, to: next.rawValue) }
        )
    }

    /// Expected time to drive along each lane, from the speed remembered for it.
    private func currentLaneCosts() -> [Double] {
        network.lanes.indices.map { index in
            network.lanes[index].length / max(min(laneSpeedMemory[index], laneLimit[index]), 0.5)
        }
    }

    /// Expected waiting time at the end of each lane: stopped vehicles times the junction headway.
    private func currentJunctionDelays() -> [Double] {
        let timing = config.junctions
        return network.lanes.indices.map { (index: Int) -> Double in
            let headway: Double
            switch controls[network.lanes[index].to.rawValue] {
            case .none: return 0
            case .priority: headway = timing.priorityHeadway
            case .roundabout: headway = timing.roundaboutHeadway
            case .trafficLight: headway = timing.lightHeadway
            }
            var stopped = 0
            for slot in laneVehicles[index] where (slots[slot]?.speed ?? 0) < 2 {
                stopped += 1
            }
            return Double(stopped) * headway
        }
    }

    /// After a routing update, drivers whose planned next lane has become clearly worse than the
    /// best one change their mind (not those already given way or about to turn).
    private func reconsiderRoutes() {
        let threshold = 2 * config.routeChoiceSpread
        for slot in slots.indices {
            guard let vehicle = slots[slot],
                  !vehicle.granted,
                  let destination = vehicle.destination,
                  let costs = costToGo[destination] else { continue }
            let lane = network.lanes[vehicle.lane]
            guard lane.to.rawValue != destination, lane.length - vehicle.position > 5 else { continue }
            var best = Double.infinity
            for option in successors[vehicle.lane] where option.lane != lane.reverse.rawValue {
                best = min(best, option.penalty + costs[option.lane])
            }
            guard best.isFinite else { continue }
            var current = Double.infinity
            if let next = vehicle.nextLane {
                current = penalty(from: vehicle.lane, to: next) + costs[next]
            }
            if current > best + threshold {
                slots[slot]?.nextLane = chooseNextLane(for: vehicle)
            }
        }
    }

    /// Picks the lane after the current one. Among the lanes that bring the vehicle strictly
    /// closer to its destination, better ones are more likely (logit choice); a vehicle without
    /// destination or route drives straight on, and only turns back at a dead end.
    private func chooseNextLane(for vehicle: Vehicle) -> Int? {
        let lane = network.lanes[vehicle.lane]
        if let destination = vehicle.destination, destination == lane.to.rawValue { return nil }
        let options = successors[vehicle.lane]
        let isDeadEnd = options.count <= 1

        if let destination = vehicle.destination,
           let costs = costToGo[destination],
           costs[vehicle.lane].isFinite {
            var candidates: [(value: Double, lane: Int)] = []
            for option in options {
                if option.lane == lane.reverse.rawValue && !isDeadEnd { continue }
                let cost = costs[option.lane]
                if cost < costs[vehicle.lane] {
                    candidates.append((option.penalty + cost, option.lane))
                }
            }
            if candidates.count == 1 { return candidates[0].lane }
            if !candidates.isEmpty {
                var best = Double.infinity
                for candidate in candidates {
                    best = min(best, candidate.value)
                }
                let spread = max(config.routeChoiceSpread, 0.001)
                let weights = candidates.map { exp(-($0.value - best) / spread) }
                let total = weights.reduce(0, +)
                var draw = random.nextUnit() * total
                for index in candidates.indices {
                    draw -= weights[index]
                    if draw <= 0 { return candidates[index].lane }
                }
                return candidates[candidates.count - 1].lane
            }
        }

        for option in options where option.lane != lane.reverse.rawValue {
            return option.lane
        }
        return lane.reverse.rawValue
    }

    /// Best lane to leave an origin towards a destination; nil when the destination cannot be
    /// reached from there (the trip then keeps waiting, as a house with no road to its target).
    private func entryLane(from origin: Int, to destination: Int) -> Int? {
        let outgoing = network.nodes[origin].outgoing
        guard !outgoing.isEmpty else { return nil }
        guard let costs = costToGo[destination] else { return outgoing[0].rawValue }
        var best: Int?
        var bestCost = Double.infinity
        for lane in outgoing where costs[lane.rawValue] < bestCost {
            best = lane.rawValue
            bestCost = costs[lane.rawValue]
        }
        return best
    }

    private func penalty(from lane: Int, to next: Int) -> Double {
        for option in successors[lane] where option.lane == next {
            return option.penalty
        }
        return 0
    }

    // MARK: - Network changes

    /// Recomputes everything derived from the network and keeps the vehicles consistent with it.
    private func networkDidChange(previousControls: [EffectiveControl], removedLanes: [Int]) {
        let driver = config.driver
        let needed = driver.vehicleLength + driver.minimumGap

        // New lanes and nodes get their per-lane and per-node state.
        while laneVehicles.count < network.lanes.count {
            let lane = network.lanes[laneVehicles.count]
            laneVehicles.append([])
            laneReserved.append(0)
            laneLimit.append(lane.speedLimit)
            laneSpeedMemory.append(lane.speedLimit)
            laneNextAllowed.append(0)
            laneExits.append(0)
        }
        while nodeFreeAt.count < network.nodes.count {
            nodeFreeAt.append(0)
        }
        laneIsHorizontal = network.lanes.map { network.isHorizontal($0.id) }
        successors = Self.makeSuccessors(network)
        controls = network.nodes.map { network.effectiveControl(of: $0.id) }
        lightOffsets = Self.makeLightOffsets(network, cycle: config.junctions.cycleDuration)

        // Vehicles on a removed road go back home: their trip waits again at its origin.
        let removed = Set(removedLanes)
        for lane in removedLanes {
            for slot in laneVehicles[lane] {
                sendHome(slot: slot, removedLanes: removed)
            }
            laneVehicles[lane] = []
            laneReserved[lane] = 0
        }

        refreshRouting()
        lastRoutingTime = time

        for slot in slots.indices {
            guard var vehicle = slots[slot] else { continue }
            let lane = network.lanes[vehicle.lane]
            // Cut off from its destination: the driver goes back home.
            if let destination = vehicle.destination,
               lane.to.rawValue != destination,
               !(costToGo[destination]?[vehicle.lane].isFinite ?? false) {
                sendHome(slot: slot, removedLanes: removed)
                continue
            }
            // A driver whose next lane no longer follows its lane chooses again.
            let isValid: Bool
            if let next = vehicle.nextLane {
                isValid = !removed.contains(next) && successors[vehicle.lane].contains { $0.lane == next }
            } else {
                isValid = vehicle.destination == lane.to.rawValue
            }
            guard !isValid else { continue }
            if vehicle.granted, let next = vehicle.nextLane, !removed.contains(next) {
                laneReserved[next] = max(0, laneReserved[next] - needed)
            }
            vehicle.granted = false
            vehicle.requestTime = nil
            vehicle.nextLane = nil
            vehicle.nextLane = chooseNextLane(for: vehicle)
            slots[slot] = vehicle
        }

        reconsiderRoutes()

        // A junction that has just appeared: the first vehicle already too close to stop goes on.
        for laneIndex in laneVehicles.indices {
            let end = network.lanes[laneIndex].to.rawValue
            let before = end < previousControls.count ? previousControls[end] : EffectiveControl.none
            guard before == .none, controls[end] != .none,
                  let front = laneVehicles[laneIndex].first,
                  var vehicle = slots[front],
                  !vehicle.granted,
                  let next = vehicle.nextLane,
                  network.lanes[laneIndex].length - vehicle.position < 15 else { continue }
            vehicle.granted = true
            slots[front] = vehicle
            laneReserved[next] += needed
        }
    }

    /// Removes a vehicle from the roads; its trip, if it had one, waits again at its origin.
    private func sendHome(slot: Int, removedLanes: Set<Int>) {
        guard let vehicle = slots[slot] else { return }
        if vehicle.granted, let next = vehicle.nextLane, !removedLanes.contains(next) {
            laneReserved[next] = max(0, laneReserved[next] - (config.driver.vehicleLength + config.driver.minimumGap))
        }
        laneVehicles[vehicle.lane].removeAll { $0 == slot }
        if let origin = vehicle.origin, let destination = vehicle.destination {
            pending.insert(Trip(origin: NodeID(origin), destination: NodeID(destination)), at: 0)
        }
        slots[slot] = nil
        freeSlots.append(slot)
        activeVehicles -= 1
        statistics.vehiclesSentHome += 1
    }

    // MARK: - Helpers

    @discardableResult
    private func createVehicle(lane: Int, position: Double, speed: Double, origin: Int?, destination: Int?) -> VehicleID {
        if let destination {
            ensureRoute(to: destination)
        }
        let id = VehicleID(nextVehicleID)
        nextVehicleID += 1
        var vehicle = Vehicle(
            id: id,
            lane: lane,
            position: position,
            speed: speed,
            origin: origin,
            destination: destination,
            departureTime: time
        )
        vehicle.nextLane = chooseNextLane(for: vehicle)
        let slot: Int
        if let free = freeSlots.popLast() {
            slot = free
            slots[slot] = vehicle
        } else {
            slot = slots.count
            slots.append(vehicle)
        }
        insert(slot, intoLane: lane, position: position)
        activeVehicles += 1
        return id
    }

    /// Inserts a vehicle in a lane queue, which stays sorted from the end of the lane backwards.
    /// Returns its index in the queue.
    @discardableResult
    private func insert(_ slot: Int, intoLane lane: Int, position: Double) -> Int {
        var index = laneVehicles[lane].count
        while index > 0, let other = slots[laneVehicles[lane][index - 1]], other.position < position {
            index -= 1
        }
        laneVehicles[lane].insert(slot, at: index)
        return index
    }

    /// Free length at the start of a lane, minus the room promised to vehicles already given way.
    private func entrySpace(ofLane lane: Int) -> Double {
        var back = network.lanes[lane].length
        if let lastSlot = laneVehicles[lane].last, let last = slots[lastSlot] {
            back = last.position - config.driver.vehicleLength
        }
        return back - laneReserved[lane]
    }

    private func needsRightOfWay(_ vehicle: Vehicle, laneIndex: Int) -> Bool {
        let end = network.lanes[laneIndex].to.rawValue
        guard controls[end] != .none else { return false }
        if let destination = vehicle.destination, destination == end { return false }
        return true
    }

    /// True when the next lane ends at a junction where the vehicle will have to wait.
    private func stopLineAhead(for vehicle: Vehicle, nextLane: Int) -> Bool {
        let end = network.lanes[nextLane].to.rawValue
        let control = controls[end]
        guard control != .none else { return false }
        if let destination = vehicle.destination, destination == end { return false }
        if control == .trafficLight && isGreen(laneIndex: nextLane) { return false }
        return true
    }

    private func requestDistance(_ control: EffectiveControl, laneIndex: Int) -> Double {
        let timing = config.junctions
        switch control {
        case .none: return 0
        case .priority: return timing.priorityRequestDistance
        case .roundabout: return timing.roundaboutRequestDistance
        case .trafficLight:
            return isGreen(laneIndex: laneIndex) ? timing.lightGreenRequestDistance : timing.lightRedRequestDistance
        }
    }

    /// Speed the driver wants: the speed limit, reduced before a bend, a turn, a roundabout or
    /// the destination so that the vehicle arrives there at a sensible speed.
    private func desiredSpeed(of vehicle: Vehicle, laneIndex: Int, distanceToEnd: Double) -> Double {
        let limit = laneLimit[laneIndex]
        guard config.cornerSlowdown else { return limit }
        let lane = network.lanes[laneIndex]
        var turnSpeed: Double
        if let destination = vehicle.destination, destination == lane.to.rawValue {
            turnSpeed = 4
        } else if let next = vehicle.nextLane {
            let angle = turnAngle(from: laneIndex, to: next)
            if angle < 10 {
                turnSpeed = .infinity
            } else if angle < 50 {
                turnSpeed = 9
            } else if angle < 150 {
                turnSpeed = 6
            } else {
                turnSpeed = 3
            }
            if controls[lane.to.rawValue] == .roundabout {
                turnSpeed = min(turnSpeed, 7)
            }
        } else {
            return limit
        }
        guard turnSpeed.isFinite else { return limit }
        let comfortable = 1.0
        let approach = (turnSpeed * turnSpeed + 2 * comfortable * max(0, distanceToEnd - 2)).squareRoot()
        return min(limit, approach)
    }

    /// Turn angle between two consecutive lanes, in degrees (0 straight on, 180 for a U-turn).
    private func turnAngle(from lane: Int, to next: Int) -> Double {
        for option in successors[lane] where option.lane == next {
            return option.angle
        }
        return 0
    }

    /// Phase of a traffic light: true when left-right roads have green, false when up-down roads
    /// have green, nil during the all-red clearance.
    private func lightPhase(node: Int) -> Bool? {
        let timing = config.junctions
        let cycle = timing.cycleDuration
        guard cycle > 0 else { return nil }
        var phase = (time + lightOffsets[node]).truncatingRemainder(dividingBy: cycle)
        if phase < 0 { phase += cycle }
        if phase < timing.greenDuration { return true }
        let verticalStart = timing.greenDuration + timing.clearanceDuration
        if phase >= verticalStart && phase < verticalStart + timing.greenDuration { return false }
        return nil
    }

    private func isGreen(laneIndex: Int) -> Bool {
        let end = network.lanes[laneIndex].to.rawValue
        guard controls[end] == .trafficLight, let horizontalGreen = lightPhase(node: end) else { return false }
        return horizontalGreen == laneIsHorizontal[laneIndex]
    }

    private func state(of vehicle: Vehicle) -> VehicleState {
        VehicleState(
            id: vehicle.id,
            lane: LaneID(vehicle.lane),
            position: vehicle.position,
            speed: vehicle.speed,
            destination: vehicle.destination.map(NodeID.init),
            nextLane: vehicle.nextLane.map(LaneID.init),
            hasRightOfWay: vehicle.granted
        )
    }
}
