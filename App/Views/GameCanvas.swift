import SwiftUI
import GameCore
import TrafficEngine

/// Draws the game map like a small diorama: scenery, roads, buildings, cars, then the ambience
/// (drifting cloud shadows, day and night with headlights) and a vignette.
struct GameCanvas: View {
    let map: GameMap
    let decor: MapDecor
    let roads: [RoadSegment]
    let roadStyles: [RoadStyle]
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
    /// Day and night, cloud shadows.
    let ambient: Bool
    let dayLength: Double

    var body: some View {
        let map = self.map
        let decor = self.decor
        let roads = self.roads
        let roadStyles = self.roadStyles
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
        let ambient = self.ambient
        let dayLength = self.dayLength

        Canvas { context, size in
            let viewWidth = Double(size.width)
            let viewHeight = Double(size.height)
            let scale = camera.scale(viewWidth: viewWidth, viewHeight: viewHeight)
            let cellSize = RoadNetwork.cellSize
            let side = cellSize * scale
            let time = snapshot?.time ?? 0
            let transform = CGAffineTransform(
                a: scale, b: 0, c: 0, d: scale,
                tx: viewWidth / 2 - camera.centerX * scale,
                ty: viewHeight / 2 - camera.centerY * scale
            )

            func point(_ x: Double, _ y: Double) -> CGPoint {
                let screen = camera.toScreen(x, y, viewWidth: viewWidth, viewHeight: viewHeight)
                return CGPoint(x: screen.x, y: screen.y)
            }
            func center(_ cell: GridPoint) -> CGPoint {
                point((Double(cell.x) + 0.5) * cellSize, (Double(cell.y) + 0.5) * cellSize)
            }
            /// A rectangle in a cell, in fractions of the cell (0 to 1 from its top-left corner).
            func cellRect(_ cell: GridPoint, _ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) -> CGRect {
                let origin = point(Double(cell.x) * cellSize, Double(cell.y) * cellSize)
                return CGRect(
                    x: Double(origin.x) + x0 * side,
                    y: Double(origin.y) + y0 * side,
                    width: (x1 - x0) * side,
                    height: (y1 - y0) * side
                )
            }
            func disc(_ x: Double, _ y: Double, _ radius: Double) -> Path {
                Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius))
            }
            func polygon(_ points: [CGPoint]) -> Path {
                var path = Path()
                path.addLines(points)
                path.closeSubpath()
                return path
            }

            // MARK: Table and land
            let full = CGRect(x: 0, y: 0, width: viewWidth, height: viewHeight)
            context.fill(Path(full), with: .linearGradient(
                Gradient(colors: [GameStyle.tableTop, GameStyle.tableBottom]),
                startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: viewHeight)
            ))
            let mapOrigin = point(0, 0)
            let mapRect = CGRect(x: Double(mapOrigin.x), y: Double(mapOrigin.y), width: decor.worldWidth * scale, height: decor.worldHeight * scale)
            let mapShape = Path(roundedRect: mapRect, cornerRadius: side * 0.35)
            context.fill(mapShape.offsetBy(dx: side * 0.12, dy: side * 0.2), with: .color(.black.opacity(0.35)))
            context.fill(mapShape, with: .linearGradient(
                Gradient(colors: [GameStyle.landTop, GameStyle.landBottom]),
                startPoint: CGPoint(x: mapRect.minX, y: mapRect.minY), endPoint: CGPoint(x: mapRect.maxX, y: mapRect.maxY)
            ))

            context.drawLayer { layer in
                layer.clip(to: mapShape)

                // Grass patches, soft-edged.
                for patch in decor.patches {
                    let rect = patch.rect.applying(transform)
                    let color = patch.isLight ? GameStyle.grassLight : GameStyle.grassDark
                    layer.fill(Path(ellipseIn: rect), with: .radialGradient(
                        Gradient(colors: [color.opacity(0.55), color.opacity(0)]),
                        center: CGPoint(x: rect.midX, y: rect.midY),
                        startRadius: 0,
                        endRadius: max(rect.width, rect.height) / 2
                    ))
                }

                layer.fill(decor.tufts.applying(transform), with: .color(GameStyle.grassDark.opacity(0.35)))

                // Fields: crops with furrows and a hedge.
                for field in decor.fields {
                    let rect = field.rect.applying(transform)
                    let shape = Path(roundedRect: rect, cornerRadius: side * 0.08)
                    let crop = GameStyle.crops[min(field.crop, GameStyle.crops.count - 1)]
                    layer.fill(shape, with: .color(crop.base))
                    layer.stroke(field.furrows.applying(transform), with: .color(crop.furrow), lineWidth: max(0.6, side * 0.045))
                    layer.stroke(shape, with: .color(GameStyle.treeTones[0].opacity(0.7)), lineWidth: max(1, side * 0.06))
                }

                // Lakes: beach, water in a gradient, deeper middle, foam along the shore, glints.
                let beach = decor.beach.applying(transform)
                let water = decor.water.applying(transform)
                layer.fill(beach, with: .color(GameStyle.sand))
                let waterBox = water.boundingRect
                layer.fill(water, with: .linearGradient(
                    Gradient(colors: [GameStyle.waterShallow, GameStyle.waterDeep]),
                    startPoint: CGPoint(x: waterBox.minX, y: waterBox.minY),
                    endPoint: CGPoint(x: waterBox.maxX, y: waterBox.maxY)
                ))
                layer.fill(decor.deepWater.applying(transform), with: .color(GameStyle.waterDeepest.opacity(0.22)))
                layer.fill(decor.deepestWater.applying(transform), with: .color(GameStyle.waterDeepest.opacity(0.22)))
                layer.stroke(water, with: .color(.white.opacity(0.55)), lineWidth: max(1, side * 0.035))
                for glint in decor.glints {
                    let wave = max(0, sin(time * 1.6 + glint.phase))
                    let opacity = pow(wave, 8)
                    guard opacity > 0.05 else { continue }
                    var line = Path()
                    line.move(to: point(glint.x - 0.08 * cellSize, glint.y))
                    line.addLine(to: point(glint.x + 0.08 * cellSize, glint.y))
                    layer.stroke(line, with: .color(.white.opacity(opacity * 0.9)), style: StrokeStyle(lineWidth: max(1, side * 0.03), lineCap: .round))
                }

                // Mountains: rocky base, then each peak with a lit face, a shaded face and snow.
                layer.fill(decor.rockBase.applying(transform), with: .color(GameStyle.rockBase.opacity(0.25)))
                for peak in decor.peaks {
                    let base = point(peak.x, peak.y)
                    let w = peak.width * scale
                    let h = peak.height * scale
                    let x = Double(base.x)
                    let y = Double(base.y)
                    layer.fill(
                        Path(ellipseIn: CGRect(x: x - w * 0.4, y: y - w * 0.12, width: w * 1.1, height: w * 0.3)),
                        with: .color(.black.opacity(0.18))
                    )
                    let apex = CGPoint(x: x, y: y - h)
                    let left = CGPoint(x: x - w / 2, y: y)
                    let right = CGPoint(x: x + w / 2, y: y)
                    let middle = CGPoint(x: x + w * 0.08, y: y)
                    layer.fill(polygon([left, apex, middle]), with: .color(GameStyle.rockLight))
                    layer.fill(polygon([middle, apex, right]), with: .color(GameStyle.rockDark))
                    layer.fill(polygon([
                        apex,
                        CGPoint(x: x + w * 0.13, y: y - h * 0.70),
                        CGPoint(x: x + w * 0.04, y: y - h * 0.74),
                        CGPoint(x: x - w * 0.04, y: y - h * 0.66),
                        CGPoint(x: x - w * 0.14, y: y - h * 0.72),
                    ]), with: .color(GameStyle.snow))
                }

                // Forests.
                layer.fill(decor.treeShadows.applying(transform), with: .color(.black.opacity(0.2)))
                for (tone, canopy) in decor.canopies.enumerated() {
                    layer.fill(canopy.applying(transform), with: .color(GameStyle.treeTones[min(tone, GameStyle.treeTones.count - 1)]))
                }
                layer.fill(decor.treeHighlights.applying(transform), with: .color(GameStyle.treeHighlight.opacity(0.55)))
            }

            // Grid dots while building, to aim at cells.
            if showGrid {
                var dots = Path()
                let radius = max(0.8, side * 0.035)
                for y in 0..<map.height {
                    for x in 0..<map.width {
                        let c = center(GridPoint(x, y))
                        dots.addEllipse(in: CGRect(x: Double(c.x) - radius, y: Double(c.y) - radius, width: 2 * radius, height: 2 * radius))
                    }
                }
                context.fill(dots, with: .color(.black.opacity(0.13)))
            }

            // MARK: Roads
            var streets = Path()
            var motorways = Path()
            var bridges = Path()
            var tunnels = Path()
            var portals: [CGPoint] = []
            for (index, road) in roads.enumerated() {
                let style = index < roadStyles.count ? roadStyles[index] : .street
                let a = center(road.a)
                let b = center(road.b)
                switch style {
                case .street:
                    streets.move(to: a)
                    streets.addLine(to: b)
                case .motorway:
                    motorways.move(to: a)
                    motorways.addLine(to: b)
                case .bridge:
                    bridges.move(to: a)
                    bridges.addLine(to: b)
                case .tunnel:
                    tunnels.move(to: a)
                    tunnels.addLine(to: b)
                    for (end, other) in [(road.a, b), (road.b, a)] where map.terrain.contains(end) && map.terrain[end] == .land {
                        let c = center(end)
                        portals.append(CGPoint(x: Double(c.x) + (Double(other.x) - Double(c.x)) * 0.35, y: Double(c.y) + (Double(other.y) - Double(c.y)) * 0.35))
                    }
                }
            }
            func stroke(_ path: Path, _ color: Color, _ width: Double, cap: CGLineCap = .round, dash: [CGFloat] = []) {
                context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: cap, lineJoin: .round, dash: dash))
            }
            let shadowOffset = side * 0.05
            // Shadows.
            stroke(bridges.offsetBy(dx: shadowOffset * 1.6, dy: shadowOffset * 2), .black.opacity(0.25), side * 0.48, cap: .butt)
            stroke(streets.offsetBy(dx: shadowOffset, dy: shadowOffset * 1.3), .black.opacity(0.18), side * 0.42)
            stroke(motorways.offsetBy(dx: shadowOffset, dy: shadowOffset * 1.3), .black.opacity(0.2), side * 0.54)
            // Tunnels: a dark line through the mountain and a portal at each end.
            stroke(tunnels, GameStyle.tunnel.opacity(0.65), side * 0.14, cap: .butt, dash: [CGFloat(side * 0.1), CGFloat(side * 0.08)])
            for portal in portals {
                context.fill(disc(Double(portal.x), Double(portal.y), side * 0.17), with: .color(GameStyle.tunnel))
            }
            // Kerbs and edges.
            stroke(bridges, GameStyle.railing, side * 0.46, cap: .butt)
            stroke(bridges, GameStyle.bridgeDeck, side * 0.38, cap: .butt)
            stroke(streets, GameStyle.kerb, side * 0.4)
            stroke(motorways, GameStyle.motorwayEdge, side * 0.52)
            // Asphalt.
            stroke(streets, GameStyle.asphalt, side * 0.32)
            stroke(bridges, GameStyle.asphalt, side * 0.3, cap: .butt)
            stroke(motorways, GameStyle.motorwayAsphalt, side * 0.44)
            // Markings, once they are large enough to see.
            if side > 22 {
                let dash = [CGFloat(side * 0.12), CGFloat(side * 0.14)]
                stroke(streets, GameStyle.marking, max(0.6, side * 0.018), cap: .butt, dash: dash)
                stroke(bridges, GameStyle.marking, max(0.6, side * 0.018), cap: .butt, dash: dash)
                stroke(motorways, GameStyle.marking, max(0.8, side * 0.024), cap: .butt, dash: dash)
            }

            // Junction equipment: roundabouts with a green island, traffic lights as dots.
            if let snapshot {
                for junction in snapshot.junctions {
                    let middle = center(junction.point)
                    let x = Double(middle.x)
                    let y = Double(middle.y)
                    switch junction.control {
                    case .roundabout:
                        let radius = side * 0.3
                        context.fill(disc(x, y, radius + side * 0.04), with: .color(GameStyle.kerb))
                        context.fill(disc(x, y, radius), with: .color(GameStyle.asphalt))
                        context.fill(disc(x, y, radius * 0.48), with: .color(GameStyle.kerb))
                        context.fill(disc(x, y, radius * 0.4), with: .color(GameStyle.island))
                        context.fill(disc(x - radius * 0.1, y - radius * 0.1, radius * 0.16), with: .color(GameStyle.treeTones[1]))
                    case .trafficLight:
                        let distance = side * 0.28
                        let dot = max(1.5, side * 0.055)
                        let horizontal = MapStyle.light(green: junction.horizontalGreen == true)
                        let vertical = MapStyle.light(green: junction.horizontalGreen == false)
                        for (dx, dy, color) in [(-distance, 0.0, horizontal), (distance, 0.0, horizontal), (0.0, -distance, vertical), (0.0, distance, vertical)] {
                            context.fill(disc(x + dx, y + dy, dot * 1.4), with: .color(.black.opacity(0.7)))
                            context.fill(disc(x + dx, y + dy, dot), with: .color(color))
                        }
                    case .priority, .none:
                        break
                    }
                }
            }

            // Congestion, on each lane's half of the road.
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
                    stroke(path, MapStyle.congestion(level), max(1.5, side * 0.06))
                }
            }

            // The stroke being drawn.
            if !draft.segments.isEmpty {
                var planned = Path()
                for segment in draft.segments {
                    planned.move(to: center(segment.a))
                    planned.addLine(to: center(segment.b))
                }
                stroke(planned, GameStyle.draft, side * 0.34)
            }
            if let blocked = draft.blocked {
                var path = Path()
                path.move(to: center(blocked.a))
                path.addLine(to: center(blocked.b))
                stroke(path, GameStyle.blocked, side * 0.2, dash: [CGFloat(side * 0.15), CGFloat(side * 0.12)])
            }

            // MARK: Buildings
            // Destinations: a parking lot and a building with a coloured roof; their waiting
            // demands as pins around them; a pulsing red ring while they overflow.
            for status in destinationStatuses {
                let destination = status.destination
                let colors = GameStyle.palette(destination.color.rawValue)
                let cell = destination.point
                let lot = cellRect(cell, 0.04, 0.04, 0.96, 0.96)
                let lotShape = Path(roundedRect: lot, cornerRadius: side * 0.12)
                context.fill(lotShape.offsetBy(dx: side * 0.06, dy: side * 0.09), with: .color(.black.opacity(0.25)))
                context.fill(lotShape, with: .color(GameStyle.parking))
                var stripes = Path()
                for stripe in 0..<6 {
                    let x = Double(lot.minX) + (0.16 + Double(stripe) * 0.135) * side
                    stripes.move(to: CGPoint(x: x, y: Double(lot.minY) + 0.66 * side))
                    stripes.addLine(to: CGPoint(x: x, y: Double(lot.minY) + 0.86 * side))
                }
                stroke(stripes, .white.opacity(0.75), max(0.5, side * 0.02), cap: .butt)
                let building = cellRect(cell, 0.13, 0.1, 0.87, 0.56)
                let buildingShape = Path(roundedRect: building, cornerRadius: side * 0.05)
                context.fill(buildingShape.offsetBy(dx: side * 0.03, dy: side * 0.05), with: .color(.black.opacity(0.3)))
                context.fill(buildingShape, with: .color(colors.base))
                context.fill(Path(roundedRect: building.insetBy(dx: side * 0.05, dy: side * 0.05), cornerRadius: side * 0.03), with: .color(colors.light))
                context.fill(Path(cellRect(cell, 0.24, 0.18, 0.36, 0.28)), with: .color(.white.opacity(0.7)))
                context.fill(Path(cellRect(cell, 0.62, 0.36, 0.74, 0.46)), with: .color(.white.opacity(0.7)))
                context.stroke(buildingShape, with: .color(colors.dark), lineWidth: max(0.6, side * 0.02))

                let middle = center(cell)
                let pinRadius = max(2, side * 0.085)
                let ring = side * 0.7
                for pin in 0..<min(status.pins, overflowPins) {
                    let angle = -Double.pi / 2 + Double(pin) / Double(overflowPins) * 2 * Double.pi
                    let x = Double(middle.x) + cos(angle) * ring
                    let y = Double(middle.y) + sin(angle) * ring
                    context.fill(Path(ellipseIn: CGRect(x: x - pinRadius * 0.6, y: y + pinRadius * 0.7, width: pinRadius * 1.2, height: pinRadius * 0.45)), with: .color(.black.opacity(0.25)))
                    var marker = disc(x, y - pinRadius * 0.4, pinRadius)
                    marker.addLines([
                        CGPoint(x: x - pinRadius * 0.75, y: y - pinRadius * 0.1),
                        CGPoint(x: x, y: y + pinRadius * 0.95),
                        CGPoint(x: x + pinRadius * 0.75, y: y - pinRadius * 0.1),
                    ])
                    marker.closeSubpath()
                    context.fill(marker, with: .color(colors.base))
                    context.stroke(marker, with: .color(colors.dark), lineWidth: max(0.5, pinRadius * 0.15))
                    context.fill(disc(x, y - pinRadius * 0.4, pinRadius * 0.42), with: .color(.white))
                }
                if let progress = status.overflowProgress {
                    var arc = Path()
                    arc.addArc(
                        center: middle,
                        radius: side * 0.95,
                        startAngle: .degrees(-90),
                        endAngle: .degrees(-90 + 360 * progress),
                        clockwise: false
                    )
                    let pulse = 0.65 + 0.35 * sin(time * 6)
                    stroke(arc, GameStyle.blocked.opacity(pulse), max(2.5, side * 0.11))
                }
            }

            // Houses: a little garden with a hedge, walls, a gabled roof in the colour of the
            // house, a chimney.
            for status in houseStatuses {
                let house = status.house
                let colors = GameStyle.palette(house.color.rawValue)
                let garden = Path(roundedRect: cellRect(house.point, 0.07, 0.1, 0.93, 0.9), cornerRadius: side * 0.1)
                context.fill(garden, with: .color(GameStyle.garden))
                context.stroke(garden, with: .color(GameStyle.treeTones[0].opacity(0.75)), lineWidth: max(1, side * 0.05))
                let walls = cellRect(house.point, 0.18, 0.24, 0.82, 0.76)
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
                stroke(ridge, colors.dark, max(0.6, side * 0.025), cap: .butt)
                context.fill(Path(cellRect(house.point, 0.6, 0.3, 0.68, 0.4)), with: .color(GameStyle.chimney))

                let waiting = status.waitingTrips
                if waiting > 0 {
                    let radius = max(1.5, side * 0.065)
                    let top = Double(walls.minY) - radius * 2.2
                    for dot in 0..<min(waiting, 3) {
                        let x = Double(walls.midX) + (Double(dot) - Double(min(waiting, 3) - 1) / 2) * radius * 2.6
                        context.fill(disc(x, top, radius * 1.25), with: .color(.white))
                        context.fill(disc(x, top, radius), with: .color(GameStyle.waiting))
                    }
                }
            }

            // MARK: Cars, in the colour of their destination
            let palette = GameStyle.buildingColors
            var bodies = Array(repeating: Path(), count: palette.count)
            var carShadows = Path()
            var windshields = Path()
            let carLength = max(4.5 * scale, side * 0.27)
            let carWidth = carLength * 0.55
            var carFronts: [(CGPoint, Double)] = []
            if let snapshot {
                for vehicle in snapshot.vehicles {
                    let colorIndex = colorByDestination[vehicle.destination] ?? 0
                    let index = min(max(colorIndex, 0), palette.count - 1)
                    let base = point(vehicle.x, vehicle.y)
                    let ux = cos(vehicle.heading)
                    let uy = sin(vehicle.heading)
                    let c = CGPoint(x: Double(base.x) - uy * laneShift, y: Double(base.y) + ux * laneShift)
                    carShadows.addLines(MapStyle.carCorners(
                        center: CGPoint(x: Double(c.x) + carLength * 0.12, y: Double(c.y) + carLength * 0.2),
                        heading: vehicle.heading, length: carLength, width: carWidth
                    ))
                    carShadows.closeSubpath()
                    bodies[index].addLines(MapStyle.carCorners(center: c, heading: vehicle.heading, length: carLength, width: carWidth))
                    bodies[index].closeSubpath()
                    windshields.addLines(MapStyle.carCorners(
                        center: CGPoint(x: Double(c.x) + ux * carLength * 0.17, y: Double(c.y) + uy * carLength * 0.17),
                        heading: vehicle.heading, length: carLength * 0.22, width: carWidth * 0.78
                    ))
                    windshields.closeSubpath()
                    carFronts.append((CGPoint(x: Double(c.x) + ux * carLength * 0.5, y: Double(c.y) + uy * carLength * 0.5), vehicle.heading))
                }
            }
            context.fill(carShadows, with: .color(.black.opacity(0.28)))
            for (index, body) in bodies.enumerated() {
                context.fill(body, with: .color(palette[index]))
            }
            context.fill(windshields, with: .color(GameStyle.glass))

            // MARK: Ambience
            if ambient {
                // Cloud shadows drifting slowly over the map.
                context.drawLayer { layer in
                    layer.clip(to: mapShape)
                    let span = decor.worldWidth + 8 * cellSize
                    for cloud in decor.clouds {
                        var x = (cloud.x + time * cloud.speed).truncatingRemainder(dividingBy: span)
                        if x < 0 { x += span }
                        x -= 4 * cellSize
                        for puff in cloud.puffs {
                            let c = point(x + puff.dx, cloud.y + puff.dy)
                            let radius = puff.radius * scale
                            layer.fill(disc(Double(c.x), Double(c.y), radius), with: .radialGradient(
                                Gradient(colors: [.black.opacity(0.1), .black.opacity(0)]),
                                center: c, startRadius: 0, endRadius: radius
                            ))
                        }
                    }
                }

                // Night: the map darkens, headlights and windows light up.
                let darkness = Lighting.darkness(time: time, dayLength: dayLength)
                if darkness > 0.01 {
                    context.drawLayer { layer in
                        layer.clip(to: mapShape)
                        layer.blendMode = .multiply
                        layer.fill(mapShape, with: .color(GameStyle.night.opacity(0.7 * darkness)))
                    }
                    context.drawLayer { layer in
                        layer.blendMode = .plusLighter
                        var lit: [GridPoint] = houseStatuses.map(\.house.point)
                        lit.append(contentsOf: destinationStatuses.map(\.destination.point))
                        for cell in lit {
                            let c = center(cell)
                            let radius = side * 0.6
                            layer.fill(disc(Double(c.x), Double(c.y), radius), with: .radialGradient(
                                Gradient(colors: [GameStyle.windowGlow.opacity(0.22 * darkness), GameStyle.windowGlow.opacity(0)]),
                                center: c, startRadius: side * 0.15, endRadius: radius
                            ))
                        }
                        for (front, heading) in carFronts {
                            let reach = carLength * 1.6
                            let c = CGPoint(x: Double(front.x) + cos(heading) * reach * 0.5, y: Double(front.y) + sin(heading) * reach * 0.5)
                            layer.fill(disc(Double(c.x), Double(c.y), reach * 0.6), with: .radialGradient(
                                Gradient(colors: [GameStyle.headlight.opacity(0.5 * darkness), GameStyle.headlight.opacity(0)]),
                                center: c, startRadius: 0, endRadius: reach * 0.6
                            ))
                        }
                    }
                }
            }

            // Vignette.
            context.fill(Path(full), with: .radialGradient(
                Gradient(colors: [.black.opacity(0), .black.opacity(0.32)]),
                center: CGPoint(x: viewWidth / 2, y: viewHeight / 2),
                startRadius: min(viewWidth, viewHeight) * 0.45,
                endRadius: (viewWidth * viewWidth + viewHeight * viewHeight).squareRoot() * 0.62
            ))
        }
        .accessibilityLabel("Carte de la partie")
    }
}

/// Light of the day: the end of each game day turns to night, the next one starts at dawn.
enum Lighting {
    /// 0 in full daylight, 1 at the darkest of the night.
    static func darkness(time: Double, dayLength: Double) -> Double {
        guard dayLength > 0 else { return 0 }
        var t = time.truncatingRemainder(dividingBy: dayLength) / dayLength
        if t < 0 { t += 1 }
        func smooth(_ x: Double) -> Double {
            let c = min(max(x, 0), 1)
            return c * c * (3 - 2 * c)
        }
        // Dusk from 72 % to 82 % of the day, night until 94 %, dawn until the end of the day.
        if t < 0.72 { return 0 }
        if t < 0.82 { return smooth((t - 0.72) / 0.1) }
        if t < 0.94 { return 1 }
        return 1 - smooth((t - 0.94) / 0.06)
    }
}

/// Colours of the game map (the same in light and dark mode, like a board game).
enum GameStyle {
    static let tableTop = Color(red: 0.20, green: 0.24, blue: 0.28)
    static let tableBottom = Color(red: 0.10, green: 0.12, blue: 0.15)
    static let landTop = Color(red: 0.80, green: 0.87, blue: 0.66)
    static let landBottom = Color(red: 0.71, green: 0.80, blue: 0.57)
    static let grassLight = Color(red: 0.88, green: 0.93, blue: 0.72)
    static let grassDark = Color(red: 0.60, green: 0.73, blue: 0.48)
    static let sand = Color(red: 0.93, green: 0.87, blue: 0.70)
    static let waterShallow = Color(red: 0.58, green: 0.82, blue: 0.91)
    static let waterDeep = Color(red: 0.30, green: 0.60, blue: 0.80)
    static let waterDeepest = Color(red: 0.18, green: 0.45, blue: 0.70)
    static let rockBase = Color(red: 0.58, green: 0.53, blue: 0.46)
    static let rockLight = Color(red: 0.74, green: 0.70, blue: 0.64)
    static let rockDark = Color(red: 0.48, green: 0.44, blue: 0.41)
    static let snow = Color(red: 0.97, green: 0.98, blue: 1.0)
    static let treeTones: [Color] = [
        Color(red: 0.22, green: 0.43, blue: 0.25),
        Color(red: 0.30, green: 0.53, blue: 0.29),
        Color(red: 0.40, green: 0.61, blue: 0.33),
    ]
    static let treeHighlight = Color(red: 0.66, green: 0.82, blue: 0.48)
    static let asphalt = Color(red: 0.47, green: 0.49, blue: 0.53)
    static let motorwayAsphalt = Color(red: 0.38, green: 0.40, blue: 0.44)
    static let motorwayEdge = Color(red: 0.98, green: 0.80, blue: 0.36)
    static let kerb = Color(red: 0.93, green: 0.92, blue: 0.88)
    static let marking = Color.white.opacity(0.85)
    static let bridgeDeck = Color(red: 0.80, green: 0.72, blue: 0.60)
    static let railing = Color(red: 0.48, green: 0.38, blue: 0.30)
    static let tunnel = Color(red: 0.22, green: 0.20, blue: 0.19)
    static let island = Color(red: 0.55, green: 0.76, blue: 0.42)
    static let parking = Color(red: 0.38, green: 0.40, blue: 0.44)
    static let walls = Color(red: 0.97, green: 0.95, blue: 0.91)
    static let garden = Color(red: 0.84, green: 0.91, blue: 0.68)

    struct Crop {
        let base: Color
        let furrow: Color
    }

    /// Wheat, green crop, ploughed soil.
    static let crops: [Crop] = [
        Crop(base: Color(red: 0.93, green: 0.84, blue: 0.52), furrow: Color(red: 0.82, green: 0.70, blue: 0.38)),
        Crop(base: Color(red: 0.62, green: 0.77, blue: 0.40), furrow: Color(red: 0.50, green: 0.66, blue: 0.32)),
        Crop(base: Color(red: 0.70, green: 0.56, blue: 0.42), furrow: Color(red: 0.58, green: 0.45, blue: 0.33)),
    ]
    static let chimney = Color(red: 0.42, green: 0.36, blue: 0.33)
    static let glass = Color(red: 0.80, green: 0.90, blue: 0.98).opacity(0.85)
    static let draft = Color(red: 0.25, green: 0.50, blue: 0.95).opacity(0.55)
    static let blocked = Color(red: 0.90, green: 0.25, blue: 0.20)
    static let waiting = Color(red: 0.85, green: 0.22, blue: 0.20)
    static let night = Color(red: 0.32, green: 0.38, blue: 0.66)
    static let headlight = Color(red: 1.0, green: 0.93, blue: 0.68)
    static let windowGlow = Color(red: 1.0, green: 0.78, blue: 0.42)
    static let background = tableBottom

    /// Car colours, in the order of `BuildingColor`: blue, orange, pink, green.
    static let buildingColors: [Color] = [
        Color(red: 0.25, green: 0.50, blue: 0.95),
        Color(red: 0.95, green: 0.50, blue: 0.20),
        Color(red: 0.90, green: 0.35, blue: 0.60),
        Color(red: 0.25, green: 0.70, blue: 0.45),
    ]

    struct Shades {
        let light: Color
        let base: Color
        let dark: Color
    }

    private static let palettes: [Shades] = [
        Shades(light: Color(red: 0.50, green: 0.70, blue: 0.99), base: Color(red: 0.25, green: 0.50, blue: 0.95), dark: Color(red: 0.15, green: 0.34, blue: 0.72)),
        Shades(light: Color(red: 1.00, green: 0.72, blue: 0.44), base: Color(red: 0.95, green: 0.50, blue: 0.20), dark: Color(red: 0.76, green: 0.35, blue: 0.10)),
        Shades(light: Color(red: 0.98, green: 0.62, blue: 0.78), base: Color(red: 0.90, green: 0.35, blue: 0.60), dark: Color(red: 0.70, green: 0.21, blue: 0.44)),
        Shades(light: Color(red: 0.55, green: 0.86, blue: 0.64), base: Color(red: 0.25, green: 0.70, blue: 0.45), dark: Color(red: 0.14, green: 0.50, blue: 0.31)),
    ]

    static func palette(_ index: Int) -> Shades {
        palettes[min(max(index, 0), palettes.count - 1)]
    }

    static func building(_ index: Int) -> Color {
        buildingColors[min(max(index, 0), buildingColors.count - 1)]
    }
}
