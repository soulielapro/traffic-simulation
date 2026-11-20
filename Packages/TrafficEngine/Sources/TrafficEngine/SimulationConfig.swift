import Foundation

/// Timings of the three junction types. A vehicle may cross a junction only after it has been
/// given way ("granted"), and only if there is room for it on the road it enters: drivers do not
/// block the junction, so a full exit road makes the queue grow upstream instead.
public struct JunctionTiming: Sendable, Equatable {
    /// Priority junction: minimum time between two vehicles crossing, all directions together.
    /// 2 s gives about 1,800 vehicles per hour for the whole junction.
    public var priorityHeadway: Double
    /// Distance to the stop line from which a vehicle asks to cross a priority junction.
    public var priorityRequestDistance: Double
    /// Roundabout: vehicles merge one after the other with a shorter gap and barely slow down.
    public var roundaboutHeadway: Double
    public var roundaboutRequestDistance: Double
    /// Traffic light: minimum time between two vehicles of the same lane on green (saturation
    /// flow of 1,800 vehicles per hour and per lane). Opposite approaches move together.
    public var lightHeadway: Double
    /// On red, a vehicle asks from this distance (it has to stop anyway).
    public var lightRedRequestDistance: Double
    /// On green, drivers see the light from further away and go through without slowing.
    public var lightGreenRequestDistance: Double
    /// Green time of each phase (left-right roads, then up-down roads).
    public var greenDuration: Double
    /// All-red time between two phases.
    public var clearanceDuration: Double

    public init(
        priorityHeadway: Double = 2.0,
        priorityRequestDistance: Double = 25,
        roundaboutHeadway: Double = 1.2,
        roundaboutRequestDistance: Double = 35,
        lightHeadway: Double = 2.0,
        lightRedRequestDistance: Double = 40,
        lightGreenRequestDistance: Double = 120,
        greenDuration: Double = 15,
        clearanceDuration: Double = 3
    ) {
        self.priorityHeadway = priorityHeadway
        self.priorityRequestDistance = priorityRequestDistance
        self.roundaboutHeadway = roundaboutHeadway
        self.roundaboutRequestDistance = roundaboutRequestDistance
        self.lightHeadway = lightHeadway
        self.lightRedRequestDistance = lightRedRequestDistance
        self.lightGreenRequestDistance = lightGreenRequestDistance
        self.greenDuration = greenDuration
        self.clearanceDuration = clearanceDuration
    }

    /// Duration of a full traffic light cycle.
    public var cycleDuration: Double { 2 * (greenDuration + clearanceDuration) }
}

/// Settings of a simulation. The defaults are the realistic ones; tests change some of them to
/// isolate one phenomenon.
public struct SimulationConfig: Sendable, Equatable {
    /// Fixed time step in seconds. The simulation never depends on the frame rate, so that a
    /// given seed always plays out the same way.
    public var timeStep: Double
    public var driver: DriverParameters
    public var junctions: JunctionTiming
    /// Standard deviation of a random acceleration added to every moving driver, in m/s².
    /// A little noise triggers stop-and-go waves the way real, imperfect drivers do.
    public var accelerationNoise: Double
    /// Drivers slow down before bends, turns and their destination. Off only for the ring road
    /// test, which needs a perfectly straight road.
    public var cornerSlowdown: Bool
    /// Seconds between two updates of the routing tables.
    public var routingInterval: Double
    /// How much drivers spread over almost equivalent routes, in seconds of travel time
    /// (logit route choice). Avoids everybody switching to the same road at the same time.
    public var routeChoiceSpread: Double
    /// Time constant, in seconds, of the average speed remembered for each lane, which routing
    /// uses to estimate travel times.
    public var speedMemory: Double
    /// Distance, in metres, at which a driver anticipates the stop line of the next junction.
    public var lookaheadDistance: Double
    /// Steady demands stop adding trips at an origin that already has this many waiting
    /// (a house only has so many drivers). No limit by default.
    public var maxPendingTripsPerOrigin: Int

    public init(
        timeStep: Double = 1.0 / 30.0,
        driver: DriverParameters = DriverParameters(),
        junctions: JunctionTiming = JunctionTiming(),
        accelerationNoise: Double = 0,
        cornerSlowdown: Bool = true,
        routingInterval: Double = 2,
        routeChoiceSpread: Double = 8,
        speedMemory: Double = 10,
        lookaheadDistance: Double = 80,
        maxPendingTripsPerOrigin: Int = .max
    ) {
        self.timeStep = timeStep
        self.driver = driver
        self.junctions = junctions
        self.accelerationNoise = accelerationNoise
        self.cornerSlowdown = cornerSlowdown
        self.routingInterval = routingInterval
        self.routeChoiceSpread = routeChoiceSpread
        self.speedMemory = speedMemory
        self.lookaheadDistance = lookaheadDistance
        self.maxPendingTripsPerOrigin = maxPendingTripsPerOrigin
    }
}
