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
        /// Ends of the motorways (interchanges).
        var motorwayEnds: [CGPoint] = []
        /// Middle of each motorway and its number.
        var motorwayLabels: [(point: CGPoint, number: Int)] = []
        /// Dead ends of streets, where a turning circle is drawn.
        var deadEnds: [CGPoint] = []
    }

    /// Width of a street's asphalt, in cells: wide roads, as on a town plan seen from above.
    static let streetWidth = 0.42

    /// Shadows, kerbs, asphalt and markings of the streets, bridges and tunnels. Motorways are
    /// raised above everything: see `motorways`.
    static func roads(_ context: GraphicsContext, _ paths: RoadPaths, side: Double) {
        let shadowOffset = side * 0.05
        let asphalt = side * streetWidth
        // Shadows.
        stroke(context, paths.bridges.offsetBy(dx: shadowOffset * 1.8, dy: shadowOffset * 2.4), .black.opacity(0.25), asphalt + side * 0.16, cap: .butt)
        stroke(context, paths.streets.offsetBy(dx: shadowOffset, dy: shadowOffset * 1.3), .black.opacity(0.18), asphalt + side * 0.1)
        let turning = side * 0.32
        for end in paths.deadEnds {
            context.fill(disc(Double(end.x) + shadowOffset, Double(end.y) + shadowOffset * 1.3, turning + side * 0.05), with: .color(.black.opacity(0.18)))
        }
        // Tunnels: a dark line through the mountain and a portal at each end.
        stroke(context, paths.tunnels, GameStyle.tunnel.opacity(0.65), side * 0.16, cap: .butt, dash: [CGFloat(side * 0.1), CGFloat(side * 0.08)])
        for portal in paths.portals {
            context.fill(disc(Double(portal.x), Double(portal.y), side * 0.22), with: .color(GameStyle.tunnel))
        }
        // Kerbs and railings.
        stroke(context, paths.bridges, GameStyle.railing, asphalt + side * 0.14, cap: .butt)
        stroke(context, paths.bridges, GameStyle.bridgeDeck, asphalt + side * 0.07, cap: .butt)
        stroke(context, paths.streets, GameStyle.kerb, asphalt + side * 0.08)
        for end in paths.deadEnds {
            context.fill(disc(Double(end.x), Double(end.y), turning + side * 0.04), with: .color(GameStyle.kerb))
        }
        // Asphalt, and the turning circles with a little planted island.
        stroke(context, paths.streets, GameStyle.asphalt, asphalt)
        for end in paths.deadEnds {
            context.fill(disc(Double(end.x), Double(end.y), turning), with: .color(GameStyle.asphalt))
            context.fill(disc(Double(end.x), Double(end.y), turning * 0.3), with: .color(GameStyle.island))
        }
        stroke(context, paths.bridges, GameStyle.asphalt, asphalt - side * 0.02, cap: .butt)
        // Markings, once they are large enough to see.
        if side > 22 {
            let dash = [CGFloat(side * 0.12), CGFloat(side * 0.14)]
            stroke(context, paths.streets, GameStyle.marking, max(0.6, side * 0.02), cap: .butt, dash: dash)
            stroke(context, paths.bridges, GameStyle.marking, max(0.6, side * 0.02), cap: .butt, dash: dash)
        }
    }

    /// Raised motorways: a long shadow on the ground, yellow edges, dark asphalt, two lanes
    /// each way, and a round interchange at each end where they meet the streets.
    static func motorways(_ context: GraphicsContext, _ paths: RoadPaths, side: Double) {
        guard !paths.motorways.isEmpty else { return }
        let width = side * 0.6
        stroke(context, paths.motorways.offsetBy(dx: side * 0.16, dy: side * 0.26), .black.opacity(0.22), width + side * 0.06)
        for end in paths.motorwayEnds {
            let x = Double(end.x)
            let y = Double(end.y)
            context.fill(disc(x + side * 0.05, y + side * 0.07, side * 0.42), with: .color(.black.opacity(0.2)))
            context.fill(disc(x, y, side * 0.42), with: .color(GameStyle.kerb))
            context.fill(disc(x, y, side * 0.36), with: .color(GameStyle.motorwayAsphalt))
        }
        stroke(context, paths.motorways, GameStyle.motorwayEdge, width + side * 0.06)
        stroke(context, paths.motorways, GameStyle.motorwayAsphalt, width - side * 0.02)
        for end in paths.motorwayEnds {
            let x = Double(end.x)
            let y = Double(end.y)
            context.stroke(disc(x, y, side * 0.2), with: .color(GameStyle.motorwayEdge), lineWidth: max(1, side * 0.05))
            context.fill(disc(x, y, side * 0.12), with: .color(GameStyle.island))
        }
        if side > 16 {
            let dash = [CGFloat(side * 0.16), CGFloat(side * 0.14)]
            stroke(context, paths.motorways, GameStyle.marking, max(0.8, side * 0.026), cap: .butt, dash: dash)
        }
        for label in paths.motorwayLabels {
            motorwayShield(context, center: label.point, number: label.number, size: max(15, side * 0.5))
        }
    }

    /// The number of a motorway on a small shield, readable at any zoom.
    static func motorwayShield(_ context: GraphicsContext, center: CGPoint, number: Int, size: Double) {
        let x = Double(center.x)
        let y = Double(center.y)
        let w = size * 0.82
        let h = size
        var shield = Path()
        shield.move(to: CGPoint(x: x - w / 2, y: y - h / 2))
        shield.addLine(to: CGPoint(x: x + w / 2, y: y - h / 2))
        shield.addLine(to: CGPoint(x: x + w / 2, y: y + h * 0.1))
        shield.addQuadCurve(to: CGPoint(x: x, y: y + h / 2), control: CGPoint(x: x + w / 2, y: y + h * 0.42))
        shield.addQuadCurve(to: CGPoint(x: x - w / 2, y: y + h * 0.1), control: CGPoint(x: x - w / 2, y: y + h * 0.42))
        shield.closeSubpath()
        context.fill(shield.offsetBy(dx: size * 0.06, dy: size * 0.1), with: .color(.black.opacity(0.3)))
        context.fill(shield, with: .color(.white))
        context.stroke(shield, with: .color(GameStyle.motorwayAsphalt), lineWidth: max(1, size * 0.09))
        context.draw(
            Text("\(number)").font(.system(size: size * 0.55, weight: .heavy, design: .rounded)).foregroundStyle(GameStyle.motorwayAsphalt),
            at: CGPoint(x: x, y: y - h * 0.02)
        )
    }

    // MARK: Junctions

    /// A roundabout with a green island and a small tree.
    static func roundabout(_ context: GraphicsContext, center: CGPoint, side: Double) {
        let x = Double(center.x)
        let y = Double(center.y)
        let radius = side * 0.38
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
        let distance = side * 0.33
        let dot = max(1.5, side * 0.06)
        let horizontal = MapStyle.light(green: horizontalGreen == true)
        let vertical = MapStyle.light(green: horizontalGreen == false)
        for (dx, dy, color) in [(-distance, 0.0, horizontal), (distance, 0.0, horizontal), (0.0, -distance, vertical), (0.0, distance, vertical)] {
            context.fill(disc(x + dx, y + dy, dot * 1.4), with: .color(.black.opacity(0.7)))
            context.fill(disc(x + dx, y + dy, dot), with: .color(color))
        }
    }

    // MARK: Buildings

    /// A destination on a lot of 2 x 2 cells: a paved lot, a car park with marked bays along the
    /// side of the entrance, and the building with a coloured roof on the other half. The
    /// demands are pins on the roof (see `roofPins`).
    /// - Parameters:
    ///   - lot: the four cells, on screen; `entrance`: the entrance cell, on screen.
    ///   - vertical: car park along the entrance's column instead of its row (varies the look).
    /// - Returns: the roof, where the pins go, and the car park.
    @discardableResult
    static func destinationLot(
        _ context: GraphicsContext,
        lot: CGRect,
        entrance: CGRect,
        vertical: Bool,
        colors: GameStyle.Shades
    ) -> LotLayout {
        let layout = lotLayout(lot: lot, entrance: entrance, vertical: vertical)
        let side = Double(lot.width) / 2
        let pavedShape = Path(roundedRect: layout.paved, cornerRadius: side * 0.18)
        context.fill(pavedShape.offsetBy(dx: side * 0.06, dy: side * 0.1), with: .color(.black.opacity(0.25)))
        context.fill(pavedShape, with: .color(GameStyle.lot))
        context.stroke(pavedShape, with: .color(colors.dark.opacity(0.55)), lineWidth: max(1, side * 0.04))

        // The car park, with its bays.
        let parkArea = layout.park
        context.fill(Path(roundedRect: parkArea, cornerRadius: side * 0.08), with: .color(GameStyle.parking))
        var bays = Path()
        let count = 6
        for index in 1..<count {
            let f = Double(index) / Double(count)
            if vertical {
                let y = Double(parkArea.minY) + f * Double(parkArea.height)
                bays.move(to: CGPoint(x: Double(parkArea.minX) + side * 0.06, y: y))
                bays.addLine(to: CGPoint(x: Double(parkArea.minX) + Double(parkArea.width) * 0.38, y: y))
                bays.move(to: CGPoint(x: Double(parkArea.maxX) - Double(parkArea.width) * 0.38, y: y))
                bays.addLine(to: CGPoint(x: Double(parkArea.maxX) - side * 0.06, y: y))
            } else {
                let x = Double(parkArea.minX) + f * Double(parkArea.width)
                bays.move(to: CGPoint(x: x, y: Double(parkArea.minY) + side * 0.06))
                bays.addLine(to: CGPoint(x: x, y: Double(parkArea.minY) + Double(parkArea.height) * 0.38))
                bays.move(to: CGPoint(x: x, y: Double(parkArea.maxY) - Double(parkArea.height) * 0.38))
                bays.addLine(to: CGPoint(x: x, y: Double(parkArea.maxY) - side * 0.06))
            }
        }
        stroke(context, bays, .white.opacity(0.75), max(0.5, side * 0.025), cap: .butt)

        // The building.
        let wallShape = Path(roundedRect: layout.walls, cornerRadius: side * 0.08)
        context.fill(wallShape.offsetBy(dx: side * 0.05, dy: side * 0.08), with: .color(.black.opacity(0.3)))
        context.fill(wallShape, with: .color(colors.dark))
        let roof = layout.roof
        context.fill(Path(roundedRect: roof, cornerRadius: side * 0.06), with: .color(colors.base))
        context.fill(Path(roundedRect: roof.insetBy(dx: side * 0.07, dy: side * 0.07), cornerRadius: side * 0.04), with: .color(colors.light.opacity(0.45)))
        return layout
    }

    /// Where the paving, the car park, the walls and the roof of a destination lot are, without
    /// drawing anything (the moving parts are drawn every frame on top of the still lot).
    static func lotLayout(lot: CGRect, entrance: CGRect, vertical: Bool) -> LotLayout {
        let side = Double(lot.width) / 2
        let paved = lot.insetBy(dx: side * 0.06, dy: side * 0.06)
        // The car park: the half of the lot on the entrance's side.
        let entranceIsFirst = vertical ? entrance.midX < lot.midX : entrance.midY < lot.midY
        let park: CGRect
        let building: CGRect
        if vertical {
            let half = Double(paved.width) / 2
            park = CGRect(x: entranceIsFirst ? Double(paved.minX) : Double(paved.midX), y: Double(paved.minY), width: half, height: Double(paved.height))
            building = CGRect(x: entranceIsFirst ? Double(paved.midX) : Double(paved.minX), y: Double(paved.minY), width: half, height: Double(paved.height))
        } else {
            let half = Double(paved.height) / 2
            park = CGRect(x: Double(paved.minX), y: entranceIsFirst ? Double(paved.minY) : Double(paved.midY), width: Double(paved.width), height: half)
            building = CGRect(x: Double(paved.minX), y: entranceIsFirst ? Double(paved.midY) : Double(paved.minY), width: Double(paved.width), height: half)
        }
        let walls = building.insetBy(dx: side * 0.1, dy: side * 0.1)
        return LotLayout(
            paved: paved,
            roof: walls.insetBy(dx: side * 0.05, dy: side * 0.05),
            walls: walls,
            park: park.insetBy(dx: side * 0.1, dy: side * 0.1),
            vertical: vertical
        )
    }

    /// Where the parts of a destination lot are on screen.
    struct LotLayout {
        let paved: CGRect
        let roof: CGRect
        let walls: CGRect
        let park: CGRect
        /// Car park along a column (bays across it, left and right).
        let vertical: Bool
    }

    /// Cars parked in the bays of a car park (up to ten, five on each side), drawn at once.
    static func parkedCars(_ context: GraphicsContext, layout: LotLayout, count: Int, color: Color) {
        var batch = CarBatch(colors: [color])
        parkedCars(into: &batch, layout: layout, count: count, colorIndex: 0)
        batch.draw(context)
    }

    /// Adds the cars parked in a car park to a batch.
    static func parkedCars(into batch: inout CarBatch, layout: LotLayout, count: Int, colorIndex: Int) {
        guard count > 0 else { return }
        let park = layout.park
        for index in 0..<min(count, 10) {
            let row = index % 5
            let side = index / 5
            if layout.vertical {
                let length = Double(park.width) * 0.3
                let y = Double(park.minY) + (Double(row) + 0.5) / 5 * Double(park.height)
                let x = side == 0 ? Double(park.minX) + length * 0.75 : Double(park.maxX) - length * 0.75
                batch.add(center: CGPoint(x: x, y: y), heading: 0, length: length, colorIndex: colorIndex)
            } else {
                let length = Double(park.height) * 0.3
                let x = Double(park.minX) + (Double(row) + 0.5) / 5 * Double(park.width)
                let y = side == 0 ? Double(park.minY) + length * 0.75 : Double(park.maxY) - length * 0.75
                batch.add(center: CGPoint(x: x, y: y), heading: Double.pi / 2, length: length, colorIndex: colorIndex)
            }
        }
    }

    /// The alert over a destination that overflows, the same size at any zoom: a large red
    /// marker with an exclamation mark, ringed by the countdown, pulsing.
    /// - Parameter tip: the point the marker stands on (the top of the lot).
    static func overflowAlert(_ context: GraphicsContext, tip: CGPoint, progress: Double, pulse: Double) {
        let size = 34.0 * (0.92 + 0.08 * pulse)
        let x = Double(tip.x)
        let y = Double(tip.y)
        let radius = size * 0.42
        let headY = y - size * 0.72
        var marker = disc(x, headY, radius)
        marker.addLines([
            CGPoint(x: x - radius * 0.72, y: headY + radius * 0.68),
            CGPoint(x: x, y: y),
            CGPoint(x: x + radius * 0.72, y: headY + radius * 0.68),
        ])
        marker.closeSubpath()
        context.fill(marker.offsetBy(dx: 2, dy: 3), with: .color(.black.opacity(0.3)))
        context.fill(marker, with: .color(GameStyle.blocked))
        context.stroke(marker, with: .color(.white), lineWidth: 2)
        var ring = Path()
        ring.addArc(center: CGPoint(x: x, y: headY), radius: radius * 0.68, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * min(max(progress, 0), 1)), clockwise: false)
        context.stroke(ring, with: .color(.white.opacity(0.9)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
        context.draw(Text("!").font(.system(size: radius * 0.95, weight: .black, design: .rounded)).foregroundStyle(Color.white), at: CGPoint(x: x, y: headY))
    }

    /// The alert of a destination out of view: a red badge at the edge of the screen with an
    /// arrow pointing to it, ringed by the countdown.
    static func overflowArrow(_ context: GraphicsContext, at point: CGPoint, towards angle: Double, progress: Double, pulse: Double) {
        let x = Double(point.x)
        let y = Double(point.y)
        let radius = 15.0 * (0.92 + 0.08 * pulse)
        let tip = CGPoint(x: x + cos(angle) * radius * 1.75, y: y + sin(angle) * radius * 1.75)
        let left = CGPoint(x: x + cos(angle + 0.6) * radius * 0.95, y: y + sin(angle + 0.6) * radius * 0.95)
        let right = CGPoint(x: x + cos(angle - 0.6) * radius * 0.95, y: y + sin(angle - 0.6) * radius * 0.95)
        var badge = disc(x, y, radius)
        badge.addPath(polygon([left, tip, right]))
        context.fill(badge.offsetBy(dx: 2, dy: 3), with: .color(.black.opacity(0.3)))
        context.fill(badge, with: .color(GameStyle.blocked))
        var ring = Path()
        ring.addArc(center: point, radius: radius * 0.72, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * min(max(progress, 0), 1)), clockwise: false)
        context.stroke(ring, with: .color(.white.opacity(0.9)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
        context.draw(Text("!").font(.system(size: radius, weight: .black, design: .rounded)).foregroundStyle(Color.white), at: point)
    }

    /// The demands of a destination, as pins on its roof: white pins for the demands waiting
    /// for a car (they count towards the overflow), then outlined pins for those with a car on
    /// its way. Up to 16, in rows.
    static func roofPins(
        _ context: GraphicsContext,
        roof: CGRect,
        waiting: Int,
        onTheWay: Int,
        colors: GameStyle.Shades
    ) {
        let waiting = max(waiting, 0)
        let shown = min(waiting + max(onTheWay, 0), 16)
        guard shown > 0 else { return }
        let wide = roof.width >= roof.height
        let columns = wide ? min(shown, 8) : min(shown, 4)
        let rows = (shown + columns - 1) / columns
        let cellWidth = Double(roof.width) / Double(wide ? 8 : 4)
        let cellHeight = Double(roof.height) / Double(max(rows, wide ? 2 : 4))
        let size = min(cellWidth, cellHeight)
        let radius = max(1.6, size * 0.32)
        let startX = Double(roof.midX) - Double(columns - 1) * cellWidth / 2
        let startY = Double(roof.midY) - Double(rows - 1) * cellHeight / 2
        // All the pins of a roof in four fills and strokes, whatever their number.
        var full = Path()
        var dots = Path()
        var hollow = Path()
        for index in 0..<shown {
            let x = startX + Double(index % columns) * cellWidth
            let y = startY + Double(index / columns) * cellHeight
            var marker = disc(x, y - radius * 0.35, radius)
            marker.addLines([
                CGPoint(x: x - radius * 0.75, y: y - radius * 0.05),
                CGPoint(x: x, y: y + radius * 1.0),
                CGPoint(x: x + radius * 0.75, y: y - radius * 0.05),
            ])
            marker.closeSubpath()
            if index < waiting {
                full.addPath(marker)
                dots.addPath(disc(x, y - radius * 0.35, radius * 0.38))
            } else {
                hollow.addPath(marker)
            }
        }
        if !full.isEmpty {
            context.fill(full, with: .color(.white))
            context.stroke(full, with: .color(colors.dark), lineWidth: max(0.6, radius * 0.22))
            context.fill(dots, with: .color(colors.dark))
        }
        if !hollow.isEmpty {
            context.stroke(hollow, with: .color(.white.opacity(0.9)), lineWidth: max(0.6, radius * 0.24))
        }
    }

    /// A destination on a single cell (small maps of the tests): a parking lot and a building
    /// with a coloured roof.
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
    /// - Parameter radius: in cells, around the destination (1.5 for a 2 x 2 lot).
    static func overflowArc(_ context: GraphicsContext, center: CGPoint, side: Double, progress: Double, pulse: Double, radius: Double = 0.95) {
        var arc = Path()
        arc.addArc(
            center: center,
            radius: side * radius,
            startAngle: .degrees(-90),
            endAngle: .degrees(-90 + 360 * progress),
            clockwise: false
        )
        stroke(context, arc, GameStyle.blocked.opacity(pulse), max(2.5, side * 0.11))
    }

    /// A house: a little garden with a hedge, walls, a gabled roof in the colour of the house, a
    /// chimney, the cars at home and red dots above it for the cars that cannot leave. The map
    /// draws the still part once (`houseBody`) and the rest every frame.
    /// - Parameter parked: cars at home, parked along the front of the garden.
    static func house(_ context: GraphicsContext, cell: CGRect, colors: GameStyle.Shades, waiting: Int, parked: Int = 0) {
        houseBody(context, cell: cell, colors: colors)
        var batch = CarBatch(colors: [colors.base])
        houseCars(into: &batch, cell: cell, count: parked, colorIndex: 0)
        batch.draw(context)
        houseWaiting(context, cell: cell, waiting: waiting)
    }

    /// The still part of a house: garden, walls, roof, chimney.
    static func houseBody(_ context: GraphicsContext, cell: CGRect, colors: GameStyle.Shades) {
        let side = Double(cell.width)
        let garden = Path(roundedRect: rect(in: cell, 0.1, 0.12, 0.9, 0.88), cornerRadius: side * 0.12)
        context.fill(garden, with: .color(GameStyle.garden))
        context.stroke(garden, with: .color(GameStyle.treeTones[0].opacity(0.75)), lineWidth: max(1, side * 0.05))
        let walls = rect(in: cell, 0.22, 0.26, 0.78, 0.74)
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
        context.fill(Path(rect(in: cell, 0.58, 0.31, 0.66, 0.4)), with: .color(GameStyle.chimney))
    }

    /// Adds the cars parked in front of a house (at most three) to a batch.
    static func houseCars(into batch: inout CarBatch, cell: CGRect, count: Int, colorIndex: Int) {
        let side = Double(cell.width)
        let shown = min(max(count, 0), 3)
        for index in 0..<shown {
            let x = Double(cell.minX) + (0.5 + (Double(index) - Double(shown - 1) / 2) * 0.27) * side
            let y = Double(cell.minY) + 0.82 * side
            batch.add(center: CGPoint(x: x, y: y), heading: 0, length: side * 0.22, colorIndex: colorIndex)
        }
    }

    /// Red dots above a house for the trips that cannot leave (at most three).
    static func houseWaiting(_ context: GraphicsContext, cell: CGRect, waiting: Int) {
        guard waiting > 0 else { return }
        let side = Double(cell.width)
        let walls = rect(in: cell, 0.22, 0.26, 0.78, 0.74)
        let shown = min(waiting, 3)
        let radius = max(1.5, side * 0.065)
        let top = Double(walls.minY) - radius * 2.2
        for dot in 0..<shown {
            let x = Double(walls.midX) + (Double(dot) - Double(shown - 1) / 2) * radius * 2.6
            context.fill(disc(x, top, radius * 1.25), with: .color(.white))
            context.fill(disc(x, top, radius), with: .color(GameStyle.waiting))
        }
    }

    /// Cars collected in a few paths (shadows, one body path per colour, windshields), so that
    /// hundreds of cars take five fills instead of three each.
    struct CarBatch {
        let colors: [Color]
        private(set) var shadows = Path()
        private(set) var bodies: [Path]
        private(set) var windshields = Path()
        /// Front of each car and its heading (for the headlights at night).
        private(set) var fronts: [(CGPoint, Double)] = []

        init(colors: [Color]) {
            self.colors = colors
            bodies = Array(repeating: Path(), count: max(colors.count, 1))
        }

        /// - Parameter lift: shadow offset factor (raised motorways cast it further).
        mutating func add(center c: CGPoint, heading: Double, length: Double, colorIndex: Int, lift: Double = 1) {
            let width = length * 0.55
            let ux = cos(heading)
            let uy = sin(heading)
            shadows.addLines(MapStyle.carCorners(
                center: CGPoint(x: Double(c.x) + length * 0.12 * lift, y: Double(c.y) + length * 0.2 * lift),
                heading: heading, length: length, width: width
            ))
            shadows.closeSubpath()
            let index = min(max(colorIndex, 0), bodies.count - 1)
            bodies[index].addLines(MapStyle.carCorners(center: c, heading: heading, length: length, width: width))
            bodies[index].closeSubpath()
            windshields.addLines(MapStyle.carCorners(
                center: CGPoint(x: Double(c.x) + ux * length * 0.17, y: Double(c.y) + uy * length * 0.17),
                heading: heading, length: length * 0.22, width: width * 0.78
            ))
            windshields.closeSubpath()
            fronts.append((CGPoint(x: Double(c.x) + ux * length * 0.5, y: Double(c.y) + uy * length * 0.5), heading))
        }

        func draw(_ context: GraphicsContext) {
            guard !fronts.isEmpty else { return }
            context.fill(shadows, with: .color(.black.opacity(0.28)))
            for (index, body) in bodies.enumerated() where !body.isEmpty {
                context.fill(body, with: .color(colors[min(index, colors.count - 1)]))
            }
            context.fill(windshields, with: .color(GameStyle.glass))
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
