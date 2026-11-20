import Testing
@testable import TrafficEngine

@Suite("Driver model (IDM)")
struct DriverModelTests {
    let driver = DriverParameters()

    @Test("A stopped car on a free road starts with its maximum acceleration")
    func startsWithMaxAcceleration() {
        let acceleration = driver.acceleration(speed: 0, desiredSpeed: 13.9, gap: nil, leaderSpeed: 0)
        #expect(abs(acceleration - driver.maxAcceleration) < 1e-9)
    }

    @Test("A car at its desired speed on a free road no longer accelerates")
    func cruisesAtDesiredSpeed() {
        let acceleration = driver.acceleration(speed: 13.9, desiredSpeed: 13.9, gap: nil, leaderSpeed: 0)
        #expect(abs(acceleration) < 1e-9)
    }

    @Test("On a closed road a moving car brakes comfortably, a stopped one stays stopped")
    func closedRoad() {
        #expect(driver.acceleration(speed: 5, desiredSpeed: 0, gap: nil, leaderSpeed: 0) == -driver.comfortableDeceleration)
        #expect(driver.acceleration(speed: 0, desiredSpeed: 0, gap: nil, leaderSpeed: 0) == 0)
    }

    @Test("In a steady queue at the equilibrium gap, acceleration is zero")
    func equilibrium() {
        for speed in [2.0, 6.0, 10.0] {
            let gap = driver.equilibriumGap(speed: speed, desiredSpeed: 13.9)
            let acceleration = driver.acceleration(speed: speed, desiredSpeed: 13.9, gap: gap, leaderSpeed: speed)
            #expect(abs(acceleration) < 1e-9, "speed \(speed)")
        }
    }

    @Test("Braking never exceeds the physical limit, even right behind an obstacle")
    func brakingIsBounded() {
        let acceleration = driver.acceleration(speed: 20, desiredSpeed: 25, gap: 1, leaderSpeed: 0)
        #expect(acceleration == -driver.maxBraking)
    }

    @Test("A car approaching a stopped obstacle stops smoothly at the minimum gap, without contact")
    func stopsBehindObstacle() {
        let dt = 0.1
        var position = 0.0
        var speed = 13.9
        let obstacle = 150.0
        var smallestGap = Double.infinity
        var strongestBraking = 0.0
        for _ in 0..<1200 {
            let gap = obstacle - position
            let acceleration = driver.acceleration(speed: speed, desiredSpeed: 13.9, gap: gap, leaderSpeed: 0)
            strongestBraking = min(strongestBraking, acceleration)
            let newSpeed = speed + acceleration * dt
            if newSpeed < 0 {
                position += acceleration < 0 ? -0.5 * speed * speed / acceleration : 0
                speed = 0
            } else {
                position += speed * dt + 0.5 * acceleration * dt * dt
                speed = newSpeed
            }
            smallestGap = min(smallestGap, obstacle - position)
        }
        #expect(speed < 0.05)
        #expect(smallestGap > 1.0)
        #expect(obstacle - position < 3.0)
        // Seen from far enough, the stop needs no emergency braking.
        #expect(strongestBraking > -4.0)
    }
}
