import Foundation

/// Identifier of a vehicle, unique for the whole simulation (never reused).
public struct VehicleID: Hashable, Sendable, Comparable, CustomStringConvertible {
    public let rawValue: Int

    public init(_ rawValue: Int) {
        self.rawValue = rawValue
    }

    public static func < (lhs: VehicleID, rhs: VehicleID) -> Bool { lhs.rawValue < rhs.rawValue }
    public var description: String { "vehicle \(rawValue)" }
}

/// Public view of a vehicle at a given time.
public struct VehicleState: Sendable, Equatable {
    public let id: VehicleID
    public let lane: LaneID
    /// Distance from the start of the lane, in metres (front bumper).
    public let position: Double
    /// Speed in m/s.
    public let speed: Double
    /// Where the vehicle is going; nil for a vehicle that just drives around (ring road test).
    public let destination: NodeID?
    /// The lane the vehicle will take after this one, nil when it arrives at the end of this one.
    public let nextLane: LaneID?
    /// True when the vehicle has been given way at the junction ahead.
    public let hasRightOfWay: Bool
}

/// A trip that a vehicle will make as soon as there is room to leave its origin.
public struct Trip: Sendable, Equatable {
    public let origin: NodeID
    public let destination: NodeID

    public init(origin: NodeID, destination: NodeID) {
        self.origin = origin
        self.destination = destination
    }
}

/// A steady demand: vehicles leave `origin` at a constant rate, each one towards one of
/// `destinations` drawn at random (with the simulation's seeded generator).
public struct Demand: Sendable, Equatable {
    public var origin: NodeID
    public var destinations: [NodeID]
    public var vehiclesPerHour: Double

    public init(origin: NodeID, destinations: [NodeID], vehiclesPerHour: Double) {
        self.origin = origin
        self.destinations = destinations
        self.vehiclesPerHour = vehiclesPerHour
    }
}

/// A vehicle that reached its destination.
public struct Arrival: Sendable, Equatable {
    public let vehicle: VehicleID
    /// Where its trip started; nil for a vehicle placed by hand.
    public let origin: NodeID?
    public let destination: NodeID
    public let time: Double
}

/// Counters since the start of the simulation.
public struct SimulationStatistics: Sendable, Equatable {
    /// Vehicles that reached their destination.
    public internal(set) var arrivals: Int = 0
    /// Sum of the travel times of the arrived vehicles, in seconds (from the moment they left).
    public internal(set) var totalTravelTime: Double = 0
    /// Times a position had to be corrected to avoid an overlap or a stop line overshoot.
    /// Stays at 0 when the driver model behaves; tests check it.
    public internal(set) var safetyInterventions: Int = 0
    /// Vehicles removed with the road they were on; their trips waited again at their origin.
    public internal(set) var vehiclesSentHome: Int = 0

    public var meanTravelTime: Double {
        arrivals > 0 ? totalTravelTime / Double(arrivals) : 0
    }
}

/// Everything the screen needs to draw one frame: plain values, safe to hand to the UI.
public struct SimulationSnapshot: Sendable {
    public struct VehicleDot: Sendable, Equatable {
        public let id: Int
        /// Position in metres (y downwards), on the right-hand side of the road.
        public let x: Double
        public let y: Double
        /// Driving direction in radians (0 = towards +x, π/2 = towards +y).
        public let heading: Double
        public let speed: Double
        /// Destination node index, or -1 for a vehicle without a destination (used for colours).
        public let destination: Int
        /// Lane index and distance from its start in metres: lets the screen place the car on
        /// a curve (rounded bends, curved motorways) instead of the straight line.
        public let lane: Int
        public let position: Double
    }

    public struct JunctionState: Sendable, Equatable {
        public let point: GridPoint
        public let control: EffectiveControl
        /// For traffic lights: which phase is green (nil during the all-red clearance).
        public let horizontalGreen: Bool?
    }

    public let time: Double
    public let vehicles: [VehicleDot]
    /// Congestion of each lane (index = lane id), from 0 (free flow) to 1 (standstill).
    public let laneCongestion: [Double]
    public let junctions: [JunctionState]
    public let statistics: SimulationStatistics
    public let pendingTrips: Int
    public let meanSpeed: Double
    public let stoppedVehicles: Int
}

/// Internal state of a vehicle.
struct Vehicle {
    let id: VehicleID
    var lane: Int
    var position: Double
    var speed: Double
    var acceleration: Double = 0
    /// Origin node of a vehicle that left as a trip (nil for vehicles placed by hand).
    let origin: Int?
    let destination: Int?
    var nextLane: Int?
    var granted = false
    var requestTime: Double?
    let departureTime: Double
}
