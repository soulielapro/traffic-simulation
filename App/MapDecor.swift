import SwiftUI
import GameCore
import TrafficEngine

/// Scenery of a map, purely visual: grass patches, lakes with a beach, glints on the water,
/// mountains, forests and clouds. Everything is built once per map, in metres (the units of the
/// simulation), and drawn each frame through the camera transform, which is cheap.
/// The same seed always gives the same scenery.
/// `@unchecked Sendable`: an immutable value once built (only `updateTrees` changes it, on the
/// main actor), so that the canvas can capture it whatever the concurrency rules of `Path`.
struct MapDecor: @unchecked Sendable {
    struct Patch {
        let rect: CGRect
        let isLight: Bool
    }

    struct Glint {
        let x: Double
        let y: Double
        let phase: Double
    }

    struct Peak {
        /// Middle of the base, apex height and base width, in metres.
        let x: Double
        let y: Double
        let width: Double
        let height: Double
    }

    struct Tree {
        let x: Double
        let y: Double
        let radius: Double
        /// 0 dark, 1 medium, 2 light green.
        let tone: Int
        let cell: GridPoint
    }

    struct Puff {
        let dx: Double
        let dy: Double
        let radius: Double
    }

    struct Cloud {
        let x: Double
        let y: Double
        let speed: Double
        let puffs: [Puff]
    }

    /// A cultivated field: a rectangle of crops with furrows and a hedge.
    struct Field {
        let rect: CGRect
        let furrows: Path
        /// 0 wheat, 1 green crop, 2 ploughed soil.
        let crop: Int
    }

    let worldWidth: Double
    let worldHeight: Double
    let patches: [Patch]
    /// Small darker tufts that give the grass a texture.
    let tufts: Path
    let fields: [Field]
    let beach: Path
    let water: Path
    let deepWater: Path
    let deepestWater: Path
    let glints: [Glint]
    let rockBase: Path
    /// Sorted from back to front.
    let peaks: [Peak]
    let clouds: [Cloud]
    private let allTrees: [Tree]

    // Trees left visible (not under a road or a building), batched by layer.
    private(set) var treeShadows = Path()
    private(set) var canopies = [Path(), Path(), Path()]
    private(set) var treeHighlights = Path()

    static var empty: MapDecor {
        MapDecor(
            worldWidth: 1, worldHeight: 1, patches: [], tufts: Path(), fields: [], beach: Path(), water: Path(),
            deepWater: Path(), deepestWater: Path(), glints: [], rockBase: Path(), peaks: [], clouds: [], allTrees: []
        )
    }

    private init(
        worldWidth: Double, worldHeight: Double, patches: [Patch], tufts: Path, fields: [Field], beach: Path, water: Path,
        deepWater: Path, deepestWater: Path, glints: [Glint], rockBase: Path, peaks: [Peak], clouds: [Cloud], allTrees: [Tree]
    ) {
        self.worldWidth = worldWidth
        self.worldHeight = worldHeight
        self.patches = patches
        self.tufts = tufts
        self.fields = fields
        self.beach = beach
        self.water = water
        self.deepWater = deepWater
        self.deepestWater = deepestWater
        self.glints = glints
        self.rockBase = rockBase
        self.peaks = peaks
        self.clouds = clouds
        self.allTrees = allTrees
    }

    static func make(map: GameMap, seed: UInt64) -> MapDecor {
        let cell = RoadNetwork.cellSize
        var random = SeededGenerator(seed: seed &+ 0xDEC0_7A7E)
        func unit() -> Double { random.nextUnit() }
        func center(_ point: GridPoint) -> (x: Double, y: Double) {
            ((Double(point.x) + 0.5) * cell, (Double(point.y) + 0.5) * cell)
        }
        func terrain(_ x: Int, _ y: Int) -> Terrain? {
            let point = GridPoint(x, y)
            return map.terrain.contains(point) ? map.terrain[point] : nil
        }
        func circle(_ path: inout Path, _ x: Double, _ y: Double, _ radius: Double) {
            path.addEllipse(in: CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius))
        }

        let width = Double(map.width) * cell
        let height = Double(map.height) * cell

        // Large soft patches of lighter and darker grass.
        var patches: [Patch] = []
        for index in 0..<18 {
            let radiusX = (1.5 + unit() * 2.5) * cell
            let radiusY = radiusX * (0.6 + unit() * 0.5)
            let x = unit() * width
            let y = unit() * height
            patches.append(Patch(rect: CGRect(x: x - radiusX, y: y - radiusY, width: 2 * radiusX, height: 2 * radiusY), isLight: index % 2 == 0))
        }

        // Grass texture: small tufts scattered over the land.
        var tufts = Path()
        for _ in 0..<(map.width * map.height * 2) {
            let x = unit() * width
            let y = unit() * height
            let radius = (0.025 + unit() * 0.03) * cell
            tufts.addEllipse(in: CGRect(x: x - radius, y: y - radius * 0.7, width: 2 * radius, height: 1.4 * radius))
        }

        // Fields: a few rectangles of crops, on open land away from the water.
        var fields: [Field] = []
        var fieldCells = Set<GridPoint>()
        for _ in 0..<60 where fields.count < 4 {
            let fieldWidth = 2 + Int(unit() * 2)
            let fieldHeight = 2
            let x0 = 1 + Int(unit() * Double(max(1, map.width - fieldWidth - 2)))
            let y0 = 1 + Int(unit() * Double(max(1, map.height - fieldHeight - 2)))
            var fits = true
            for y in (y0 - 1)...(y0 + fieldHeight) {
                for x in (x0 - 1)...(x0 + fieldWidth) {
                    let inside = x >= x0 && x < x0 + fieldWidth && y >= y0 && y < y0 + fieldHeight
                    let kind = terrain(x, y)
                    if inside && (kind != .land || fieldCells.contains(GridPoint(x, y))) { fits = false }
                    if !inside && kind == .water { fits = false }
                }
            }
            guard fits else { continue }
            for y in y0..<(y0 + fieldHeight) {
                for x in x0..<(x0 + fieldWidth) { fieldCells.insert(GridPoint(x, y)) }
            }
            let rect = CGRect(
                x: (Double(x0) + 0.08) * cell, y: (Double(y0) + 0.08) * cell,
                width: (Double(fieldWidth) - 0.16) * cell, height: (Double(fieldHeight) - 0.16) * cell
            )
            var furrows = Path()
            let horizontal = unit() < 0.5
            let spacing = 0.16 * cell
            if horizontal {
                var y = Double(rect.minY) + spacing / 2
                while y < Double(rect.maxY) {
                    furrows.move(to: CGPoint(x: Double(rect.minX) + 0.05 * cell, y: y))
                    furrows.addLine(to: CGPoint(x: Double(rect.maxX) - 0.05 * cell, y: y))
                    y += spacing
                }
            } else {
                var x = Double(rect.minX) + spacing / 2
                while x < Double(rect.maxX) {
                    furrows.move(to: CGPoint(x: x, y: Double(rect.minY) + 0.05 * cell))
                    furrows.addLine(to: CGPoint(x: x, y: Double(rect.maxY) - 0.05 * cell))
                    x += spacing
                }
            }
            fields.append(Field(rect: rect, furrows: furrows, crop: min(2, Int(unit() * 3))))
        }

        // Lakes: overlapping discs on the water cells, between neighbouring ones and in the
        // middle of each 2 x 2 block give a smooth shore; the beach is the same shape, a little
        // wider; the water gets deeper where the lake is wide.
        let waterCells = map.cells(of: .water)
        var beach = Path()
        var water = Path()
        var deepWater = Path()
        var deepestWater = Path()
        var glints: [Glint] = []
        // Distance of each water cell to the shore, in cells (1 next to the land).
        var shoreDistance: [GridPoint: Int] = [:]
        var frontier: [GridPoint] = []
        for point in waterCells {
            for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] where terrain(point.x + dx, point.y + dy) != .water {
                shoreDistance[point] = 1
                frontier.append(point)
                break
            }
        }
        while !frontier.isEmpty {
            var next: [GridPoint] = []
            for point in frontier {
                let distance = shoreDistance[point] ?? 1
                for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                    let neighbour = GridPoint(point.x + dx, point.y + dy)
                    if terrain(neighbour.x, neighbour.y) == .water && shoreDistance[neighbour] == nil {
                        shoreDistance[neighbour] = distance + 1
                        next.append(neighbour)
                    }
                }
            }
            frontier = next
        }

        /// The lake shape made of the water cells at least `minimum` cells from the shore, its
        /// discs shrunk by `inset` cells: the beach (negative inset), the water, then depth
        /// contours that follow the shore.
        func lake(_ path: inout Path, minimum: Int, inset: Double) {
            func deep(_ x: Int, _ y: Int) -> Bool {
                (shoreDistance[GridPoint(x, y)] ?? 0) >= minimum
            }
            for point in waterCells where deep(point.x, point.y) {
                let c = center(point)
                circle(&path, c.x, c.y, (0.75 - inset) * cell)
                for (dx, dy) in [(1, 0), (0, 1), (1, 1), (1, -1)] where deep(point.x + dx, point.y + dy) {
                    circle(&path, c.x + Double(dx) * cell / 2, c.y + Double(dy) * cell / 2, (0.68 - inset) * cell)
                }
                if deep(point.x + 1, point.y) && deep(point.x, point.y + 1) && deep(point.x + 1, point.y + 1) {
                    circle(&path, c.x + cell / 2, c.y + cell / 2, (0.72 - inset) * cell)
                }
            }
        }
        lake(&beach, minimum: 1, inset: -0.2)
        lake(&water, minimum: 1, inset: 0)
        lake(&deepWater, minimum: 2, inset: 0.12)
        lake(&deepestWater, minimum: 3, inset: 0.2)
        // The discs overlap: merge each shape into its outline, so that the shoreline drawn
        // around the water follows the lake instead of circling every disc (iOS 17 and later).
        beach = beach.normalized(eoFill: false)
        water = water.normalized(eoFill: false)
        deepWater = deepWater.normalized(eoFill: false)
        deepestWater = deepestWater.normalized(eoFill: false)
        for point in waterCells {
            let c = center(point)
            for _ in 0..<2 {
                glints.append(Glint(x: c.x + (unit() - 0.5) * 0.8 * cell, y: c.y + (unit() - 0.5) * 0.8 * cell, phase: unit() * 2 * Double.pi))
            }
        }

        // Mountains: a rocky base and two or three peaks per cell.
        var rockBase = Path()
        var peaks: [Peak] = []
        for point in map.cells(of: .mountain) {
            let c = center(point)
            circle(&rockBase, c.x, c.y + 0.12 * cell, 0.66 * cell)
            let count = 2 + Int(unit() * 2)
            for _ in 0..<count {
                peaks.append(Peak(
                    x: c.x + (unit() - 0.5) * 0.55 * cell,
                    y: c.y + (0.15 + unit() * 0.25) * cell,
                    width: (0.5 + unit() * 0.35) * cell,
                    height: (0.6 + unit() * 0.4) * cell
                ))
            }
        }
        peaks.sort { $0.y < $1.y }

        // Forests: a few clusters plus scattered trees, on land away from the water.
        var forestCenters: [(x: Double, y: Double, radius: Double)] = []
        for _ in 0..<(3 + Int(unit() * 3)) {
            forestCenters.append((unit() * Double(map.width), unit() * Double(map.height), 1.5 + unit() * 2.2))
        }
        var trees: [Tree] = []
        for y in 0..<map.height {
            for x in 0..<map.width {
                let point = GridPoint(x, y)
                guard terrain(x, y) == .land, !fieldCells.contains(point) else { continue }
                var nearWater = false
                for dy in -1...1 {
                    for dx in -1...1 where terrain(x + dx, y + dy) == .water { nearWater = true }
                }
                var density = 0.0
                for forest in forestCenters {
                    let distance = ((Double(x) + 0.5 - forest.x) * (Double(x) + 0.5 - forest.x)
                        + (Double(y) + 0.5 - forest.y) * (Double(y) + 0.5 - forest.y)).squareRoot()
                    density = max(density, 1 - distance / forest.radius)
                }
                let draw = unit()
                var count = 0
                if density > 0.2 {
                    count = 3 + Int(density * 5)
                } else if draw < 0.07 {
                    count = 1
                }
                if nearWater { count = min(count, 1) }
                for _ in 0..<count {
                    let radius = (0.1 + unit() * 0.08) * cell * (1 + density * 0.35)
                    let tx = (Double(x) + 0.15 + unit() * 0.7) * cell
                    let ty = (Double(y) + 0.15 + unit() * 0.7) * cell
                    let tone = min(2, Int(unit() * 3))
                    trees.append(Tree(x: tx, y: ty, radius: radius, tone: tone, cell: point))
                }
            }
        }
        trees.sort { $0.y < $1.y }

        // Clouds: a few soft shadows drifting across the map.
        var clouds: [Cloud] = []
        for _ in 0..<3 {
            var puffs: [Puff] = []
            for _ in 0..<4 {
                puffs.append(Puff(dx: (unit() - 0.5) * 3 * cell, dy: (unit() - 0.5) * 1.5 * cell, radius: (1.2 + unit() * 1.2) * cell))
            }
            clouds.append(Cloud(x: unit() * width, y: unit() * height, speed: 3 + unit() * 4, puffs: puffs))
        }

        var decor = MapDecor(
            worldWidth: width, worldHeight: height, patches: patches, tufts: tufts, fields: fields, beach: beach, water: water,
            deepWater: deepWater, deepestWater: deepestWater, glints: glints, rockBase: rockBase, peaks: peaks,
            clouds: clouds, allTrees: trees
        )
        decor.updateTrees(roads: [], buildings: [])
        return decor
    }

    /// Hides the trees under roads and buildings (call it when the network or the buildings
    /// change).
    mutating func updateTrees(roads: [RoadSegment], buildings: Set<GridPoint>) {
        let cell = RoadNetwork.cellSize
        var roadsByCell: [GridPoint: [RoadSegment]] = [:]
        for road in roads {
            roadsByCell[road.a, default: []].append(road)
            roadsByCell[road.b, default: []].append(road)
        }
        var shadows = Path()
        var tones = [Path(), Path(), Path()]
        var highlights = Path()
        for tree in allTrees {
            if buildings.contains(tree.cell) { continue }
            var hidden = false
            search: for dy in -1...1 {
                for dx in -1...1 {
                    for road in roadsByCell[GridPoint(tree.cell.x + dx, tree.cell.y + dy)] ?? [] {
                        let a = RoadNetwork.worldPosition(of: road.a)
                        let b = RoadNetwork.worldPosition(of: road.b)
                        if Self.distance(tree.x, tree.y, a.x, a.y, b.x, b.y) < 0.24 * cell + tree.radius * 0.6 {
                            hidden = true
                            break search
                        }
                    }
                }
            }
            if hidden { continue }
            let r = tree.radius
            shadows.addEllipse(in: CGRect(x: tree.x - r + 0.25 * r, y: tree.y - r + 0.35 * r, width: 2 * r, height: 2 * r))
            tones[tree.tone].addEllipse(in: CGRect(x: tree.x - r, y: tree.y - r, width: 2 * r, height: 2 * r))
            let h = r * 0.45
            highlights.addEllipse(in: CGRect(x: tree.x - 0.35 * r - h, y: tree.y - 0.35 * r - h, width: 2 * h, height: 2 * h))
        }
        treeShadows = shadows
        canopies = tones
        treeHighlights = highlights
    }

    static func distance(_ px: Double, _ py: Double, _ ax: Double, _ ay: Double, _ bx: Double, _ by: Double) -> Double {
        let vx = bx - ax
        let vy = by - ay
        let lengthSquared = vx * vx + vy * vy
        guard lengthSquared > 0 else { return ((px - ax) * (px - ax) + (py - ay) * (py - ay)).squareRoot() }
        let t = max(0, min(1, ((px - ax) * vx + (py - ay) * vy) / lengthSquared))
        let cx = ax + t * vx
        let cy = ay + t * vy
        return ((px - cx) * (px - cx) + (py - cy) * (py - cy)).squareRoot()
    }
}
