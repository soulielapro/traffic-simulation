import SwiftUI

/// Pieces of the map (roads, junctions, buildings, pins, cars), drawn the same way on the game
/// map, in the legend and in the tutorial. Sizes are given by `side`, the width of a grid cell
/// on screen, in points.
enum MapPieces {
    static func disc(_ x: Double, _ y: Double, _ radius: Double) -> Path {
        Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius))
    }

    static func polygon(_ points: [CGPoint]) -> Path {
        var path = Path()
        path.addLines(points)
        path.closeSubpath()
        return path
    }

    /// A rectangle inside a cell, in fractions of the cell (0 to 1 from its top-left corner).
    static func rect(in cell: CGRect, _ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) -> CGRect {
        let side = Double(cell.width)
        return CGRect(
            x: Double(cell.minX) + x0 * side,
            y: Double(cell.minY) + y0 * side,
            width: (x1 - x0) * side,
            height: (y1 - y0) * side
        )
    }

    static func stroke(
        _ context: GraphicsContext,
        _ path: Path,
        _ color: Color,
        _ width: Double,
        cap: CGLineCap = .round,
        dash: [CGFloat] = []
    ) {
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: cap, lineJoin: .round, dash: dash))
    }

    // MARK: Roads

    /// Road centre lines, grouped by style so that each layer is stroked once.
    struct RoadPaths {
        var streets = Path()
        var motorways = Path()
        var bridges = Path()
        var tunnels = Path()
        /// Tunnel entrances, on the land side of each end.
        var portals: [CGPoint] = []
    }

    /// Shadows, kerbs, asphalt and markings of all the roads.
    static func roads(_ context: GraphicsContext, _ paths: RoadPaths, side: Double) {
        let shadowOffset = side * 0.05
        // Shadows.
        stroke(context, paths.bridges.offsetBy(dx: shadowOffset * 1.6, dy: shadowOffset * 2), .black.opacity(0.25), side * 0.48, cap: .butt)
        stroke(context, paths.streets.offsetBy(dx: shadowOffset, dy: shadowOffset * 1.3), .black.opacity(0.18), side * 0.42)
        stroke(context, paths.motorways.offsetBy(dx: shadowOffset, dy: shadowOffset * 1.3), .black.opacity(0.2), side * 0.54)
        // Tunnels: a dark line through the mountain and a portal at each end.
        stroke(context, paths.tunnels, GameStyle.tunnel.opacity(0.65), side * 0.14, cap: .butt, dash: [CGFloat(side * 0.1), CGFloat(side * 0.08)])
        for portal in paths.portals {
            context.fill(disc(Double(portal.x), Double(portal.y), side * 0.17), with: .color(GameStyle.tunnel))
        }
        // Kerbs and edges.
        stroke(context, paths.bridges, GameStyle.railing, side * 0.46, cap: .butt)
        stroke(context, paths.bridges, GameStyle.bridgeDeck, side * 0.38, cap: .butt)
        stroke(context, paths.streets, GameStyle.kerb, side * 0.4)
        stroke(context, paths.motorways, GameStyle.motorwayEdge, side * 0.52)
        // Asphalt.
        stroke(context, paths.streets, GameStyle.asphalt, side * 0.32)
        stroke(context, paths.bridges, GameStyle.asphalt, side * 0.3, cap: .butt)
        stroke(context, paths.motorways, GameStyle.motorwayAsphalt, side * 0.44)
        // Markings, once they are large enough to see.
        if side > 22 {
            let dash = [CGFloat(side * 0.12), CGFloat(side * 0.14)]
            stroke(context, paths.streets, GameStyle.marking, max(0.6, side * 0.018), cap: .butt, dash: dash)
            stroke(context, paths.bridges, GameStyle.marking, max(0.6, side * 0.018), cap: .butt, dash: dash)
            stroke(context, paths.motorways, GameStyle.marking, max(0.8, side * 0.024), cap: .butt, dash: dash)
        }
    }

    // MARK: Junctions

    /// A roundabout with a green island and a small tree.
    static func roundabout(_ context: GraphicsContext, center: CGPoint, side: Double) {
        let x = Double(center.x)
        let y = Double(center.y)
        let radius = side * 0.3
        context.fill(disc(x, y, radius + side * 0.04), with: .color(GameStyle.kerb))
        context.fill(disc(x, y, radius), with: .color(GameStyle.asphalt))
        context.fill(disc(x, y, radius * 0.48), with: .color(GameStyle.kerb))
        context.fill(disc(x, y, radius * 0.4), with: .color(GameStyle.island))
        context.fill(disc(x - radius * 0.1, y - radius * 0.1, radius * 0.16), with: .color(GameStyle.treeTones[1]))
    }

    /// Traffic lights: a dot on each side of the junction, green for the direction that may go.
    static func trafficLight(_ context: GraphicsContext, center: CGPoint, side: Double, horizontalGreen: Bool?) {
        let x = Double(center.x)
        let y = Double(center.y)
        let distance = side * 0.28
        let dot = max(1.5, side * 0.055)
        let horizontal = MapStyle.light(green: horizontalGreen == true)
        let vertical = MapStyle.light(green: horizontalGreen == false)
        for (dx, dy, color) in [(-distance, 0.0, horizontal), (distance, 0.0, horizontal), (0.0, -distance, vertical), (0.0, distance, vertical)] {
            context.fill(disc(x + dx, y + dy, dot * 1.4), with: .color(.black.opacity(0.7)))
            context.fill(disc(x + dx, y + dy, dot), with: .color(color))
        }
    }

    // MARK: Buildings

    /// A destination: a parking lot and a building with a coloured roof.
    static func destination(_ context: GraphicsContext, cell: CGRect, colors: GameStyle.Shades) {
        let side = Double(cell.width)
        let lot = rect(in: cell, 0.04, 0.04, 0.96, 0.96)
        let lotShape = Path(roundedRect: lot, cornerRadius: side * 0.12)
        context.fill(lotShape.offsetBy(dx: side * 0.06, dy: side * 0.09), with: .color(.black.opacity(0.25)))
        context.fill(lotShape, with: .color(GameStyle.parking))
        var stripes = Path()
        for stripe in 0..<6 {
            let x = Double(lot.minX) + (0.16 + Double(stripe) * 0.135) * side
            stripes.move(to: CGPoint(x: x, y: Double(lot.minY) + 0.66 * side))
            stripes.addLine(to: CGPoint(x: x, y: Double(lot.minY) + 0.86 * side))
        }
        stroke(context, stripes, .white.opacity(0.75), max(0.5, side * 0.02), cap: .butt)
        let building = rect(in: cell, 0.13, 0.1, 0.87, 0.56)
        let buildingShape = Path(roundedRect: building, cornerRadius: side * 0.05)
        context.fill(buildingShape.offsetBy(dx: side * 0.03, dy: side * 0.05), with: .color(.black.opacity(0.3)))
        context.fill(buildingShape, with: .color(colors.base))
        context.fill(Path(roundedRect: building.insetBy(dx: side * 0.05, dy: side * 0.05), cornerRadius: side * 0.03), with: .color(colors.light))
        context.fill(Path(rect(in: cell, 0.24, 0.18, 0.36, 0.28)), with: .color(.white.opacity(0.7)))
        context.fill(Path(rect(in: cell, 0.62, 0.36, 0.74, 0.46)), with: .color(.white.opacity(0.7)))
        context.stroke(buildingShape, with: .color(colors.dark), lineWidth: max(0.6, side * 0.02))
    }

    /// The demands of a destination, as pins on a ring around it: full pins for the demands
    /// waiting for a car (they count towards the overflow), then hollow pins for those with a
    /// car on its way.
    /// - Parameter slots: places on the ring (the number of waiting pins at which the
    ///   destination overflows); the ring gets more places when there are more pins, up to 16.
    static func pins(
        _ context: GraphicsContext,
        center: CGPoint,
        side: Double,
        waiting: Int,
        onTheWay: Int,
        slots: Int,
        colors: GameStyle.Shades
    ) {
        let waiting = max(waiting, 0)
        let onTheWay = max(onTheWay, 0)
        let places = min(max(slots, waiting + onTheWay, 1), 16)
        let ring = side * 0.7
        for index in 0..<min(waiting + onTheWay, places) {
            let angle = -Double.pi / 2 + Double(index) / Double(places) * 2 * Double.pi
            pin(
                context,
                x: Double(center.x) + cos(angle) * ring,
                y: Double(center.y) + sin(angle) * ring,
                side: side,
                colors: colors,
                filled: index < waiting
            )
        }
    }

    /// One pin, its tip at (`x`, `y`) roughly: full for a demand waiting for a car, hollow
    /// (white with a coloured outline) for a demand with a car on its way.
    static func pin(_ context: GraphicsContext, x: Double, y: Double, side: Double, colors: GameStyle.Shades, filled: Bool = true) {
        let pinRadius = max(2, side * 0.085)
        context.fill(Path(ellipseIn: CGRect(x: x - pinRadius * 0.6, y: y + pinRadius * 0.7, width: pinRadius * 1.2, height: pinRadius * 0.45)), with: .color(.black.opacity(0.25)))
        var marker = disc(x, y - pinRadius * 0.4, pinRadius)
        marker.addLines([
            CGPoint(x: x - pinRadius * 0.75, y: y - pinRadius * 0.1),
            CGPoint(x: x, y: y + pinRadius * 0.95),
            CGPoint(x: x + pinRadius * 0.75, y: y - pinRadius * 0.1),
        ])
        marker.closeSubpath()
        if filled {
            context.fill(marker, with: .color(colors.base))
            context.stroke(marker, with: .color(colors.dark), lineWidth: max(0.5, pinRadius * 0.15))
            context.fill(disc(x, y - pinRadius * 0.4, pinRadius * 0.42), with: .color(.white))
        } else {
            context.fill(marker, with: .color(.white.opacity(0.9)))
            context.stroke(marker, with: .color(colors.base), lineWidth: max(0.8, pinRadius * 0.28))
            context.fill(disc(x, y - pinRadius * 0.4, pinRadius * 0.3), with: .color(colors.base))
        }
    }

    /// The red ring of an overflowing destination: it closes as the countdown runs out.
    /// - Parameter pulse: opacity, 0.3 to 1, animated by the caller.
    static func overflowArc(_ context: GraphicsContext, center: CGPoint, side: Double, progress: Double, pulse: Double) {
        var arc = Path()
        arc.addArc(
            center: center,
            radius: side * 0.95,
            startAngle: .degrees(-90),
            endAngle: .degrees(-90 + 360 * progress),
            clockwise: false
        )
        stroke(context, arc, GameStyle.blocked.opacity(pulse), max(2.5, side * 0.11))
    }

    /// A house: a little garden with a hedge, walls, a gabled roof in the colour of the house, a
    /// chimney, and red dots above it for the cars that cannot leave.
    static func house(_ context: GraphicsContext, cell: CGRect, colors: GameStyle.Shades, waiting: Int) {
        let side = Double(cell.width)
        let garden = Path(roundedRect: rect(in: cell, 0.07, 0.1, 0.93, 0.9), cornerRadius: side * 0.1)
        context.fill(garden, with: .color(GameStyle.garden))
        context.stroke(garden, with: .color(GameStyle.treeTones[0].opacity(0.75)), lineWidth: max(1, side * 0.05))
        let walls = rect(in: cell, 0.18, 0.24, 0.82, 0.76)
        let wallShape = Path(roundedRect: walls, cornerRadius: side * 0.05)
        context.fill(wallShape.offsetBy(dx: side * 0.07, dy: side * 0.09), with: .color(.black.opacity(0.25)))
        context.fill(wallShape, with: .color(GameStyle.walls))
        let roof = walls.insetBy(dx: side * 0.035, dy: side * 0.035)
        let ridgeY = Double(roof.midY)
        context.fill(Path(CGRect(x: roof.minX, y: roof.minY, width: roof.width, height: roof.height / 2)), with: .color(colors.light))
        context.fill(Path(CGRect(x: roof.minX, y: CGFloat(ridgeY), width: roof.width, height: roof.height / 2)), with: .color(colors.base))
        var ridge = Path()
        ridge.move(to: CGPoint(x: Double(roof.minX), y: ridgeY))
        ridge.addLine(to: CGPoint(x: Double(roof.maxX), y: ridgeY))
        stroke(context, ridge, colors.dark, max(0.6, side * 0.025), cap: .butt)
        context.fill(Path(rect(in: cell, 0.6, 0.3, 0.68, 0.4)), with: .color(GameStyle.chimney))

        if waiting > 0 {
            let shown = min(waiting, 3)
            let radius = max(1.5, side * 0.065)
            let top = Double(walls.minY) - radius * 2.2
            for dot in 0..<shown {
                let x = Double(walls.midX) + (Double(dot) - Double(shown - 1) / 2) * radius * 2.6
                context.fill(disc(x, top, radius * 1.25), with: .color(.white))
                context.fill(disc(x, top, radius), with: .color(GameStyle.waiting))
            }
        }
    }

    // MARK: Cars

    /// One car seen from above, with its shadow and windshield. The map draws its cars in
    /// batches with the same proportions.
    static func car(_ context: GraphicsContext, center: CGPoint, heading: Double, length: Double, color: Color) {
        let width = length * 0.55
        let ux = cos(heading)
        let uy = sin(heading)
        let shadow = polygon(MapStyle.carCorners(
            center: CGPoint(x: Double(center.x) + length * 0.12, y: Double(center.y) + length * 0.2),
            heading: heading, length: length, width: width
        ))
        context.fill(shadow, with: .color(.black.opacity(0.28)))
        context.fill(polygon(MapStyle.carCorners(center: center, heading: heading, length: length, width: width)), with: .color(color))
        let windshield = polygon(MapStyle.carCorners(
            center: CGPoint(x: Double(center.x) + ux * length * 0.17, y: Double(center.y) + uy * length * 0.17),
            heading: heading, length: length * 0.22, width: width * 0.78
        ))
        context.fill(windshield, with: .color(GameStyle.glass))
    }
}
