import SwiftUI
import TrafficEngine

/// Draws the network, the congestion of each lane, the junctions and the vehicles.
struct TrafficCanvas: View {
    let geometry: NetworkGeometry
    let snapshot: SimulationSnapshot?
    let colorsBySpeed: Bool

    var body: some View {
        let geometry = self.geometry
        let snapshot = self.snapshot
        let colorsBySpeed = self.colorsBySpeed
        Canvas { context, size in
            let transform = MapTransform(geometry: geometry, size: size)

            // Roads.
            var roads = Path()
            for road in geometry.roads {
                roads.move(to: transform.point(road.x1, road.y1))
                roads.addLine(to: transform.point(road.x2, road.y2))
            }
            let roadWidth = max(3, 8 * transform.scale)
            context.stroke(
                roads,
                with: .color(MapStyle.road),
                style: StrokeStyle(lineWidth: roadWidth, lineCap: .round, lineJoin: .round)
            )

            guard let snapshot else { return }

            // Congestion of each lane, on its side of the road.
            let laneWidth = max(1.5, 3 * transform.scale)
            for (index, level) in snapshot.laneCongestion.enumerated() where level > 0.05 && index < geometry.lanes.count {
                let lane = geometry.lanes[index]
                var path = Path()
                path.move(to: transform.point(lane.x1, lane.y1))
                path.addLine(to: transform.point(lane.x2, lane.y2))
                context.stroke(
                    path,
                    with: .color(MapStyle.congestion(level)),
                    style: StrokeStyle(lineWidth: laneWidth, lineCap: .round)
                )
            }

            // Junctions: roundabouts as rings, traffic lights as four coloured dots.
            for junction in snapshot.junctions {
                let world = RoadNetwork.worldPosition(of: junction.point)
                let center = transform.point(world.x, world.y)
                switch junction.control {
                case .roundabout:
                    let radius = max(4, 9 * transform.scale)
                    let ring = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius))
                    context.stroke(ring, with: .color(MapStyle.roundabout), lineWidth: max(1.5, 2.5 * transform.scale))
                case .trafficLight:
                    let distance = max(5, 11 * transform.scale)
                    let dot = max(2, 2.5 * transform.scale)
                    let horizontal = MapStyle.light(green: junction.horizontalGreen == true)
                    let vertical = MapStyle.light(green: junction.horizontalGreen == false)
                    for (dx, dy, color) in [(-distance, 0.0, horizontal), (distance, 0.0, horizontal), (0.0, -distance, vertical), (0.0, distance, vertical)] {
                        let rect = CGRect(x: center.x + dx - dot, y: center.y + dy - dot, width: 2 * dot, height: 2 * dot)
                        context.fill(Path(ellipseIn: rect), with: .color(color))
                    }
                case .priority, .none:
                    break
                }
            }

            // Vehicles, grouped by colour to draw them in a few batches.
            let palette = colorsBySpeed ? MapStyle.speedColors : MapStyle.destinationColors
            var batches = Array(repeating: Path(), count: palette.count)
            let length = max(4.5 * transform.scale, 4)
            let width = length * 0.5
            for vehicle in snapshot.vehicles {
                let index: Int
                if colorsBySpeed {
                    let fraction = min(max(vehicle.speed / RoadKind.street.speedLimit, 0), 0.999)
                    index = Int(fraction * Double(palette.count))
                } else {
                    index = max(vehicle.destination, 0) % palette.count
                }
                let center = transform.point(vehicle.x, vehicle.y)
                batches[index].addLines(MapStyle.carCorners(center: center, heading: vehicle.heading, length: length, width: width))
                batches[index].closeSubpath()
            }
            for (index, batch) in batches.enumerated() {
                context.fill(batch, with: .color(palette[index]))
            }
        }
        .accessibilityLabel("Carte de la simulation")
    }
}

/// Converts metres of the simulation into points of the canvas, keeping the whole network
/// visible and centred.
struct MapTransform {
    let scale: Double
    let offsetX: Double
    let offsetY: Double

    init(geometry: NetworkGeometry, size: CGSize) {
        let margin = 16.0
        let width = max(geometry.maxX - geometry.minX, 1)
        let height = max(geometry.maxY - geometry.minY, 1)
        let available = (max(Double(size.width) - 2 * margin, 1), max(Double(size.height) - 2 * margin, 1))
        scale = min(available.0 / width, available.1 / height)
        offsetX = (Double(size.width) - width * scale) / 2 - geometry.minX * scale
        offsetY = (Double(size.height) - height * scale) / 2 - geometry.minY * scale
    }

    func point(_ x: Double, _ y: Double) -> CGPoint {
        CGPoint(x: x * scale + offsetX, y: y * scale + offsetY)
    }
}

/// Colours and shapes of the map.
enum MapStyle {
    static let road = Color.gray.opacity(0.45)
    static let roundabout = Color.gray.opacity(0.9)

    /// From slow (red) to fast (green), in five steps.
    static let speedColors: [Color] = [
        Color(red: 0.86, green: 0.20, blue: 0.18),
        Color(red: 0.95, green: 0.50, blue: 0.15),
        Color(red: 0.96, green: 0.78, blue: 0.20),
        Color(red: 0.55, green: 0.80, blue: 0.30),
        Color(red: 0.20, green: 0.68, blue: 0.38),
    ]

    /// One colour per destination, as the colour of a destination building in the game.
    static let destinationColors: [Color] = [
        Color(red: 0.25, green: 0.50, blue: 0.95),
        Color(red: 0.95, green: 0.45, blue: 0.20),
        Color(red: 0.90, green: 0.30, blue: 0.55),
        Color(red: 0.15, green: 0.70, blue: 0.65),
        Color(red: 0.55, green: 0.35, blue: 0.85),
        Color(red: 0.85, green: 0.70, blue: 0.10),
    ]

    static func light(green: Bool) -> Color {
        green ? Color(red: 0.15, green: 0.75, blue: 0.35) : Color(red: 0.90, green: 0.20, blue: 0.20)
    }

    /// Congestion overlay: transparent green when flowing, then orange, then red at standstill.
    static func congestion(_ level: Double) -> Color {
        let clamped = min(max(level, 0), 1)
        if clamped < 0.5 {
            let t = clamped / 0.5
            return Color(red: 0.30 + 0.65 * t, green: 0.75 - 0.20 * t, blue: 0.30 - 0.15 * t).opacity(0.35 + 0.4 * t)
        }
        let t = (clamped - 0.5) / 0.5
        return Color(red: 0.95 - 0.10 * t, green: 0.55 - 0.40 * t, blue: 0.15).opacity(0.75 + 0.2 * t)
    }

    /// The four corners of a car seen from above.
    static func carCorners(center: CGPoint, heading: Double, length: Double, width: Double) -> [CGPoint] {
        let ux = cos(heading)
        let uy = sin(heading)
        let hl = length / 2
        let hw = width / 2
        return [
            CGPoint(x: center.x + ux * hl - uy * hw, y: center.y + uy * hl + ux * hw),
            CGPoint(x: center.x + ux * hl + uy * hw, y: center.y + uy * hl - ux * hw),
            CGPoint(x: center.x - ux * hl + uy * hw, y: center.y - uy * hl - ux * hw),
            CGPoint(x: center.x - ux * hl - uy * hw, y: center.y - uy * hl + ux * hw),
        ]
    }
}
