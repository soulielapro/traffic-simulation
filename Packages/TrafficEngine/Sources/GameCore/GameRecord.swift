import Foundation
import TrafficEngine

/// Something the player did, replayed exactly when a saved game is resumed.
public enum PlayerAction: Codable, Sendable, Equatable {
    case build(RoadPlan)
    case buildMotorway(Motorway)
    case erase(RoadSegment)
    case equip(JunctionControl, GridPoint)
    case chooseReward(Int)
}

/// A player action and the simulation step at which it happened.
public struct RecordedAction: Codable, Sendable, Equatable {
    public let step: Int
    public let action: PlayerAction

    public init(step: Int, action: PlayerAction) {
        self.step = step
        self.action = action
    }
}

/// A saved game. The simulation is deterministic, so the seed, the rules and the player's
/// actions with their steps are enough to rebuild the game exactly: no need to save the
/// position of every car. Small, and saved as JSON.
public struct GameRecord: Codable, Sendable, Equatable {
    /// Format of the file; changed if the record ever needs different fields, or when the rules
    /// change in a way that would make an older game replay differently (2: houses placed near
    /// the roads of their destination, demand from connected houses, in 0.5.2; 3: overflow on
    /// waiting demands only and bounded demand growth, in 0.5.4; 4: larger map with a river and
    /// a play area that grows, destinations on 2 x 2 lots, neighbourhoods of houses, raised
    /// motorways, in 0.6.0; 5: kinds of map with hills, denser neighbourhoods, turning tunnels and
    /// longer bridges, in 0.7.0; 6: buildings only where a road can reach them, in 0.7.2;
    /// 7: rewards drawn according to the map, in 0.7.4; 8: demand and cars rebalanced, closer
    /// neighbourhoods, in 0.7.5; 9: a motorway offered every third week at least, fewer road
    /// tiles when the stock is large, in 0.7.6).
    public static let currentFormat = 9

    public var format: Int
    /// Seed of the map (terrain) and of the game.
    public let seed: UInt64
    public let rules: GameRules
    public internal(set) var actions: [RecordedAction]
    /// Simulation steps played.
    public internal(set) var steps: Int

    public init(seed: UInt64, rules: GameRules) {
        self.format = Self.currentFormat
        self.seed = seed
        self.rules = rules
        self.actions = []
        self.steps = 0
    }
}
