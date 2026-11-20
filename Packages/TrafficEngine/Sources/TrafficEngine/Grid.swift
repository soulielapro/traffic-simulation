import Foundation

/// A cell of the map grid. `x` grows to the right and `y` grows downwards, like the screen.
public struct GridPoint: Hashable, Sendable, Comparable, Codable, CustomStringConvertible {
    public var x: Int
    public var y: Int

    public init(_ x: Int, _ y: Int) {
        self.x = x
        self.y = y
    }

    /// True for the eight neighbouring cells (straight and diagonal), false for the cell itself.
    public func isAdjacent(to other: GridPoint) -> Bool {
        let dx = abs(x - other.x)
        let dy = abs(y - other.y)
        return max(dx, dy) == 1
    }

    /// Distance in cells (1 for a straight neighbour, about 1.414 for a diagonal one).
    public func distance(to other: GridPoint) -> Double {
        let dx = Double(other.x - x)
        let dy = Double(other.y - y)
        return (dx * dx + dy * dy).squareRoot()
    }

    /// Distance in moves between neighbouring cells, straight or diagonal: the number of road
    /// tiles of the shortest road between two cells, without obstacles.
    public func chebyshevDistance(to other: GridPoint) -> Int {
        max(abs(other.x - x), abs(other.y - y))
    }

    public static func < (lhs: GridPoint, rhs: GridPoint) -> Bool {
        if lhs.y != rhs.y { return lhs.y < rhs.y }
        return lhs.x < rhs.x
    }

    public var description: String { "(\(x), \(y))" }
}

/// What a map cell is made of. Roads can only be built on land in this first version; bridges
/// and tunnels arrive with the weekly upgrades.
public enum Terrain: UInt8, Sendable, CaseIterable {
    case land
    case water
    case mountain
}

/// The map: a rectangle of cells, each with a terrain.
public struct GridMap: Sendable, Equatable {
    public let width: Int
    public let height: Int
    private var cells: [Terrain]

    public init(width: Int, height: Int, fill: Terrain = .land) {
        precondition(width > 0 && height > 0, "a map needs at least one cell")
        self.width = width
        self.height = height
        self.cells = Array(repeating: fill, count: width * height)
    }

    public func contains(_ point: GridPoint) -> Bool {
        point.x >= 0 && point.y >= 0 && point.x < width && point.y < height
    }

    public subscript(point: GridPoint) -> Terrain {
        get {
            precondition(contains(point), "\(point) is outside the map")
            return cells[point.y * width + point.x]
        }
        set {
            precondition(contains(point), "\(point) is outside the map")
            cells[point.y * width + point.x] = newValue
        }
    }
}
