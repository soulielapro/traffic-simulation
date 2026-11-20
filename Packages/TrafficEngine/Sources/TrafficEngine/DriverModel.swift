import Foundation

/// Parameters of the Intelligent Driver Model (Treiber, Hennecke and Helbing, 2000), with the
/// values usually used for town traffic. With these values a steady flow becomes unstable above
/// about 60 vehicles per kilometre: a small braking grows into a stop-and-go wave that travels
/// backwards along the queue ("phantom" traffic jam), as on real roads.
public struct DriverParameters: Sendable, Equatable {
    /// Desired time gap to the vehicle ahead, in seconds.
    public var timeGap: Double
    /// Maximum acceleration, in m/s².
    public var maxAcceleration: Double
    /// Comfortable deceleration, in m/s².
    public var comfortableDeceleration: Double
    /// Gap kept to the vehicle ahead when stopped, in metres.
    public var minimumGap: Double
    /// Acceleration exponent of the free-road term.
    public var accelerationExponent: Double
    /// Vehicle length, in metres.
    public var vehicleLength: Double
    /// Strongest possible braking (emergency), in m/s².
    public var maxBraking: Double

    public init(
        timeGap: Double = 1.2,
        maxAcceleration: Double = 1.0,
        comfortableDeceleration: Double = 1.5,
        minimumGap: Double = 2.0,
        accelerationExponent: Double = 4,
        vehicleLength: Double = 4.5,
        maxBraking: Double = 9.0
    ) {
        self.timeGap = timeGap
        self.maxAcceleration = maxAcceleration
        self.comfortableDeceleration = comfortableDeceleration
        self.minimumGap = minimumGap
        self.accelerationExponent = accelerationExponent
        self.vehicleLength = vehicleLength
        self.maxBraking = maxBraking
    }

    /// Strongest slowdown applied by the free-road term alone, when a vehicle drives faster than
    /// its desired speed (for example before a bend). Avoids emergency braking for a bend.
    public static let freeRoadBrakingLimit: Double = 3.0

    /// Acceleration of a vehicle, in m/s².
    /// - Parameters:
    ///   - speed: current speed, m/s.
    ///   - desiredSpeed: speed the driver wants on a free road, m/s (0 for a closed road).
    ///   - gap: bumper-to-bumper distance to the vehicle or obstacle ahead, metres; nil when the
    ///     road ahead is free.
    ///   - leaderSpeed: speed of that vehicle or obstacle, m/s (0 for a stop line).
    public func acceleration(speed: Double, desiredSpeed: Double, gap: Double?, leaderSpeed: Double) -> Double {
        let free: Double
        if desiredSpeed <= 0.01 {
            free = speed > 0 ? -comfortableDeceleration : 0
        } else {
            let ratio = speed / desiredSpeed
            free = max(maxAcceleration * (1 - pow(ratio, accelerationExponent)), -Self.freeRoadBrakingLimit)
        }
        guard let gap else { return free }
        let approachTerm = speed * (speed - leaderSpeed) / (2 * (maxAcceleration * comfortableDeceleration).squareRoot())
        let desiredGap = minimumGap + max(0, speed * timeGap + approachTerm)
        let interaction = desiredGap / max(gap, 0.01)
        return max(free - maxAcceleration * interaction * interaction, -maxBraking)
    }

    /// Bumper-to-bumper gap that a driver keeps in a steady queue at a given speed.
    public func equilibriumGap(speed: Double, desiredSpeed: Double) -> Double {
        let ratio = speed / desiredSpeed
        let free = 1 - pow(ratio, accelerationExponent)
        guard free > 0 else { return .infinity }
        return (minimumGap + speed * timeGap) / free.squareRoot()
    }
}
