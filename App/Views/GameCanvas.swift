import SwiftUI
import GameCore
import TrafficEngine

/// Draws the game map: terrain, roads, the stroke being drawn, buildings and cars.
struct GameCanvas: View {
    let map: GameMap
    let waterCells: [GridPoint]
    let mountainCells: [GridPoint]
    let roads: [RoadSegment]
    let geometry: NetworkGeometry
    let draft: RoadPlan
    let snapshot: SimulationSnapshot?
    let camera: MapCamera
    let colorByDestination: [Int: Int]
    let houseStatuses: [HouseStatus]
    let destinationStatuses: [DestinationStatus]
    /// Number of waiting demands from which a destination overflows (pins drawn around it).
    let overflowPins: Int
    let showCongestion: Bool
    let showGrid: Bool

    var body: some View {
        let map = self.map
        let waterCells = self.waterCells
        let mountainCells = self.mountainCells
        let roads = self.roads
        let geometry = self.geometry
        let draft = self.draft
        let snapshot = self.snapshot
        let camera = self.camera
        let colorByDestination = self.colorByDestination
        let houseStatuses = self.houseStatuses
        let destinationStatuses = self.destinationStatuses
        let overflowPins = max(self.overflowPins, 1)
        let showCongestion = self.showCongestion
        let showGrid = self.showGrid

        Canvas { context, size in
            let viewWidth = Double(size.width)
            let viewHeight = Double(size.height)
            let scale = camera.scale(viewWidth: viewWidth, viewHeight: viewHeight)
            let cellSize = RoadNetwork.cellSize
            let side = cellSize * scale

            func point(_ x: Double, _ y: Double) -> CGPoint {
                let screen = camera.toScreen(x, y, viewWidth: viewWidth, viewHeight: viewHeight)
                return CGPoint(x: screen.x, y: screen.y)
            }
            func center(_ cell: GridPoint) -> CGPoint {
                point((Double(cell.x) + 0.5) * cellSize, (Double(cell.y) + 0.5) * cellSize)
            }
            func rect(_ cell: GridPoint, inset: Double) -> CGRect {
                let origin = point(Double(cell.x) * cellSize, Double(cell.y) * cellSize)
                return CGRect(
                    x: Double(origin.x) + inset * side,
                    y: Double(origin.y) + inset * side,
                    width: side * (1 - 2 * inset),
                    height: side * (1 - 2 * inset)
                )
            }

            // Land.
            let mapOrigin = point(0, 0)
            let mapRect = CGRect(
                x: Double(mapOrigin.x),
                y: Double(mapOrigin.y),
                width: Double(map.width) * side,
                height: Double(map.height) * side
            )
            context.fill(Path(roundedRect: mapRect, cornerRadius: side * 0.3), with: .color(GameStyle.land))

            // Water: overlapping rounded cells make soft shores.
            var water = Path()
            for cell in waterCells {
                water.addRoundedRect(in: rect(cell, inset: -0.04), cornerSize: CGSize(width: side * 0.35, height: side * 0.35))
            }
            context.fill(water, with: .color(GameStyle.water))

            // Mountains: a triangle per cell.
            var mountains = Path()
            for cell in mountainCells {
                let box = rect(cell, inset: 0.1)
                mountains.move(to: CGPoint(x: box.midX, y: box.minY))
                mountains.addLine(to: CGPoint(x: box.maxX, y: box.maxY))
                mountains.addLine(to: CGPoint(x: box.minX, y: box.maxY))
                mountains.closeSubpath()
            }
            context.fill(mountains, with: .color(GameStyle.mountain))

            // Grid dots while building, to aim at cells.
            if showGrid {
                var dots = Path()
                let radius = max(1, side * 0.04)
                for y in 0..<map.height {
                    for x in 0..<map.width {
                        let c = center(GridPoint(x, y))
                        dots.addEllipse(in: CGRect(x: Double(c.x) - radius, y: Double(c.y) - radius, width: 2 * radius, height: 2 * radius))
                    }
                }
                context.fill(dots, with: .color(GameStyle.gridDot))
            }

            // Roads: a grey border under a white surface.
            var roadPath = Path()
            for road in roads {
                roadPath.move(to: center(road.a))
                roadPath.addLine(to: center(road.b))
            }
            context.stroke(roadPath, with: .color(GameStyle.roadBorder), style: StrokeStyle(lineWidth: side * 0.42, lineCap: .round, lineJoin: .round))
            context.stroke(roadPath, with: .color(GameStyle.road), style: StrokeStyle(lineWidth: side * 0.32, lineCap: .round, lineJoin: .round))

            // Roads are drawn wider than real ones: shift lanes and cars to their half of the road.
            let laneShift = max(0, side * 0.08 - NetworkGeometry.laneOffset * scale)

            if showCongestion, let snapshot {
                for (index, level) in snapshot.laneCongestion.enumerated() where level > 0.1 && index < geometry.lanes.count {
                    let lane = geometry.lanes[index]
                    let dx = lane.x2 - lane.x1
                    let dy = lane.y2 - lane.y1
                    let length = max((dx * dx + dy * dy).squareRoot(), 0.001)
                    let nx = -dy / length * laneShift
                    let ny = dx / length * laneShift
                    let a = point(lane.x1, lane.y1)
                    let b = point(lane.x2, lane.y2)
                    var path = Path()
                    path.move(to: CGPoint(x: Double(a.x) + nx, y: Double(a.y) + ny))
                    path.addLine(to: CGPoint(x: Double(b.x) + nx, y: Double(b.y) + ny))
                    context.stroke(path, with: .color(MapStyle.congestion(level)), style: StrokeStyle(lineWidth: max(1.5, side * 0.07), lineCap: .round))
                }
            }

            // The stroke being drawn.
            if !draft.segments.isEmpty {
                var planned = Path()
                for segment in draft.segments {
                    planned.move(to: center(segment.a))
                    planned.addLine(to: center(segment.b))
                }
                context.stroke(planned, with: .color(GameStyle.draft), style: StrokeStyle(lineWidth: side * 0.32, lineCap: .round, lineJoin: .round))
            }
            if let blocked = draft.blocked {
                var path = Path()
                path.move(to: center(blocked.a))
                path.addLine(to: center(blocked.b))
                context.stroke(path, with: .color(GameStyle.blocked), style: StrokeStyle(lineWidth: side * 0.2, lineCap: .round, dash: [CGFloat(side * 0.15), CGFloat(side * 0.12)]))
            }

            // Destinations: a large square with a white yard, its waiting demands as pins around
            // it, and a red countdown ring while it overflows.
            for status in destinationStatuses {
                let destination = status.destination
                let color = GameStyle.building(destination.color.rawValue)
                let box = rect(destination.point, inset: 0.04)
                context.fill(Path(roundedRect: box, cornerRadius: side * 0.18), with: .color(color))
                let yard = rect(destination.point, inset: 0.3)
                context.fill(Path(roundedRect: yard, cornerRadius: side * 0.1), with: .color(.white.opacity(0.85)))

                let middle = center(destination.point)
                let pinRadius = max(1.5, side * 0.07)
                let ring = side * 0.66
                for pin in 0..<min(status.pins, overflowPins) {
                    let angle = -Double.pi / 2 + Double(pin) / Double(overflowPins) * 2 * Double.pi
                    let x = Double(middle.x) + cos(angle) * ring
                    let y = Double(middle.y) + sin(angle) * ring
                    let pinRect = CGRect(x: x - pinRadius, y: y - pinRadius, width: 2 * pinRadius, height: 2 * pinRadius)
                    context.fill(Path(ellipseIn: pinRect), with: .color(color))
                    context.stroke(Path(ellipseIn: pinRect), with: .color(.white), lineWidth: max(0.5, pinRadius * 0.4))
                }
                if let progress = status.overflowProgress {
                    var arc = Path()
                    arc.addArc(
                        center: middle,
                        radius: side * 0.85,
                        startAngle: .degrees(-90),
                        endAngle: .degrees(-90 + 360 * progress),
                        clockwise: false
                    )
                    context.stroke(arc, with: .color(GameStyle.blocked), style: StrokeStyle(lineWidth: max(2, side * 0.1), lineCap: .round))
                }
            }

            // Houses, with a dot for each driver waiting to leave.
            for status in houseStatuses {
                let house = status.house
                let color = GameStyle.building(house.color.rawValue)
                let box = rect(house.point, inset: 0.2)
                context.fill(Path(roundedRect: box, cornerRadius: side * 0.12), with: .color(color))
                let waiting = status.waitingTrips
                if waiting > 0 {
                    let radius = max(1.5, side * 0.07)
                    let top = Double(box.minY) - radius * 2.2
                    for dot in 0..<min(waiting, 3) {
                        let x = Double(box.midX) + (Double(dot) - Double(min(waiting, 3) - 1) / 2) * radius * 2.6
                        context.fill(
                            Path(ellipseIn: CGRect(x: x - radius, y: top - radius, width: 2 * radius, height: 2 * radius)),
                            with: .color(GameStyle.waiting)
                        )
                    }
                }
            }

            // Cars, in the colour of their destination.
            guard let snapshot else { return }
            let palette = GameStyle.buildingColors
            var batches = Array(repeating: Path(), count: palette.count)
            let length = max(4.5 * scale, side * 0.26)
            let width = length * 0.55
            for vehicle in snapshot.vehicles {
                let colorIndex = colorByDestination[vehicle.destination] ?? 0
                let index = min(max(colorIndex, 0), palette.count - 1)
                let base = point(vehicle.x, vehicle.y)
                let shifted = CGPoint(
                    x: Double(base.x) - sin(vehicle.heading) * laneShift,
                    y: Double(base.y) + cos(vehicle.heading) * laneShift
                )
                batches[index].addLines(MapStyle.carCorners(center: shifted, heading: vehicle.heading, length: length, width: width))
                batches[index].closeSubpath()
            }
            for (index, batch) in batches.enumerated() {
                context.fill(batch, with: .color(palette[index]))
            }
        }
        .accessibilityLabel("Carte de la partie")
    }
}

/// Colours of the game map (the same in light and dark mode, like a board).
enum GameStyle {
    static let land = Color(red: 0.95, green: 0.92, blue: 0.86)
    static let water = Color(red: 0.62, green: 0.80, blue: 0.92)
    static let mountain = Color(red: 0.70, green: 0.64, blue: 0.56)
    static let gridDot = Color.black.opacity(0.10)
    static let road = Color.white
    static let roadBorder = Color(red: 0.82, green: 0.78, blue: 0.72)
    static let draft = Color(red: 0.25, green: 0.50, blue: 0.95).opacity(0.55)
    static let blocked = Color(red: 0.90, green: 0.25, blue: 0.20)
    static let waiting = Color(red: 0.85, green: 0.22, blue: 0.20)
    static let background = Color(red: 0.86, green: 0.83, blue: 0.77)

    /// In the order of `BuildingColor`: blue, orange, pink, green.
    static let buildingColors: [Color] = [
        Color(red: 0.25, green: 0.50, blue: 0.95),
        Color(red: 0.95, green: 0.50, blue: 0.20),
        Color(red: 0.90, green: 0.35, blue: 0.60),
        Color(red: 0.25, green: 0.70, blue: 0.45),
    ]

    static func building(_ index: Int) -> Color {
        buildingColors[min(max(index, 0), buildingColors.count - 1)]
    }
}
