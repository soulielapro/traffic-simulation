import SwiftUI
import GameCore
import TrafficEngine

/// Draws the game map like a small diorama: scenery, roads, buildings, cars, raised motorways,
/// then the ambience (drifting cloud shadows, day and night with headlights) and a vignette.
/// The part of the map not yet open to building is shaded.
struct GameCanvas: View {
    let map: GameMap
    let decor: MapDecor
    let roads: RoadGeometry
    let draft: RoadPlan
    let motorwayDraft: MotorwayPlan?
    let snapshot: SimulationSnapshot?
    let camera: MapCamera
    let colorByDestination: [Int: Int]
    let houseStatuses: [HouseStatus]
    let destinationStatuses: [DestinationStatus]
    /// Number of waiting demands from which a destination overflows (pins drawn around the
    /// small destinations of one cell).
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
        let draft = self.draft
        let motorwayDraft = self.motorwayDraft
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
            func screen(_ world: CGPoint) -> CGPoint {
                point(Double(world.x), Double(world.y))
            }
            func center(_ cell: GridPoint) -> CGPoint {
                point((Double(cell.x) + 0.5) * cellSize, (Double(cell.y) + 0.5) * cellSize)
            }
            /// The screen rectangle of `columns` x `rows` cells from `cell`.
            func cellsRect(_ cell: GridPoint, _ columns: Int, _ rows: Int) -> CGRect {
                let origin = point(Double(cell.x) * cellSize, Double(cell.y) * cellSize)
                return CGRect(x: Double(origin.x), y: Double(origin.y), width: Double(columns) * side, height: Double(rows) * side)
            }
            func disc(_ x: Double, _ y: Double, _ radius: Double) -> Path {
                MapPieces.disc(x, y, radius)
            }
            func polygon(_ points: [CGPoint]) -> Path {
                MapPieces.polygon(points)
            }
            func stroke(_ path: Path, _ color: Color, _ width: Double, cap: CGLineCap = .round, dash: [CGFloat] = []) {
                MapPieces.stroke(context, path, color, width, cap: cap, dash: dash)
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

                // River and lakes: beach, water in a gradient, deeper middle, foam along the shore, glints.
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

                // Hills: a shadow, three green terraces edged with a darker line, trees on the
                // slopes, then rocky peaks with a lit face, a shaded face and snow on the cores.
                layer.fill(decor.hillShadow.applying(transform), with: .color(.black.opacity(0.18)))
                for (index, level) in decor.hillLevels.enumerated() {
                    let shape = level.applying(transform)
                    layer.fill(shape, with: .color(GameStyle.hillTones[min(index, GameStyle.hillTones.count - 1)]))
                    layer.stroke(shape, with: .color(GameStyle.hillEdge.opacity(0.55)), lineWidth: max(0.8, side * 0.03))
                }
                layer.fill(decor.hillTrees.applying(transform).offsetBy(dx: side * 0.03, dy: side * 0.05), with: .color(.black.opacity(0.18)))
                layer.fill(decor.hillTrees.applying(transform), with: .color(GameStyle.treeTones[0]))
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

                // The part of the map not yet open: shaded, the open area edged with a dashed line.
                let area = map.playArea
                let open = cellsRect(GridPoint(area.minX, area.minY), area.width, area.height)
                if open.width < mapRect.width - 1 || open.height < mapRect.height - 1 {
                    var shade = Path(mapRect)
                    shade.addRect(open)
                    layer.fill(shade, with: .color(GameStyle.closedArea), style: FillStyle(eoFill: true))
                    layer.stroke(
                        Path(roundedRect: open, cornerRadius: side * 0.2),
                        with: .color(.white.opacity(0.6)),
                        style: StrokeStyle(lineWidth: max(1, side * 0.04), dash: [CGFloat(side * 0.25), CGFloat(side * 0.18)])
                    )
                }
            }

            // Grid dots while building, to aim at cells (in the open area only).
            if showGrid {
                var dots = Path()
                let radius = max(0.8, side * 0.035)
                let area = map.playArea
                for y in area.minY...area.maxY {
                    for x in area.minX...area.maxX {
                        let c = center(GridPoint(x, y))
                        dots.addEllipse(in: CGRect(x: Double(c.x) - radius, y: Double(c.y) - radius, width: 2 * radius, height: 2 * radius))
                    }
                }
                context.fill(dots, with: .color(.black.opacity(0.13)))
            }

            // MARK: Streets
            var roadPaths = MapPieces.RoadPaths()
            roadPaths.streets = roads.streets.applying(transform)
            roadPaths.bridges = roads.bridges.applying(transform)
            roadPaths.tunnels = roads.tunnels.applying(transform)
            roadPaths.portals = roads.portals.map(screen)
            roadPaths.motorways = roads.motorways.applying(transform)
            roadPaths.motorwayEnds = roads.motorwayEnds.map(screen)
            roadPaths.motorwayLabels = roads.motorwayLabels.map { (point: screen($0.point), number: $0.number) }
            roadPaths.deadEnds = roads.deadEnds.map(screen)
            MapPieces.roads(context, roadPaths, side: side)

            // Junction equipment: roundabouts with a green island, traffic lights as dots.
            if let snapshot {
                for junction in snapshot.junctions {
                    let middle = center(junction.point)
                    switch junction.control {
                    case .roundabout:
                        MapPieces.roundabout(context, center: middle, side: side)
                    case .trafficLight:
                        MapPieces.trafficLight(context, center: middle, side: side, horizontalGreen: junction.horizontalGreen)
                    case .priority, .none:
                        break
                    }
                }
            }

            // Congestion, on each lane's half of the road.
            let laneShift = max(NetworkGeometry.laneOffset * scale, side * 0.1)
            func congestion(motorways: Bool) {
                guard showCongestion, let snapshot else { return }
                for (index, level) in snapshot.laneCongestion.enumerated() where level > 0.1 && index < roads.lanes.count {
                    let lane = roads.lanes[index]
                    guard lane.isActive, (lane.motorway != nil) == motorways else { continue }
                    let points = roads.polyline(lane: index).map(screen)
                    guard points.count >= 2 else { continue }
                    var path = Path()
                    for (position, current) in points.enumerated() {
                        let before = points[max(position - 1, 0)]
                        let after = points[min(position + 1, points.count - 1)]
                        let dx = Double(after.x) - Double(before.x)
                        let dy = Double(after.y) - Double(before.y)
                        let length = max((dx * dx + dy * dy).squareRoot(), 0.001)
                        let shifted = CGPoint(x: Double(current.x) - dy / length * laneShift, y: Double(current.y) + dx / length * laneShift)
                        if position == 0 { path.move(to: shifted) } else { path.addLine(to: shifted) }
                    }
                    stroke(path, MapStyle.congestion(level), max(1.5, side * 0.07))
                }
            }
            congestion(motorways: false)

            // The street being drawn.
            if !draft.segments.isEmpty {
                var planned = Path()
                for segment in draft.segments {
                    planned.move(to: center(segment.a))
                    planned.addLine(to: center(segment.b))
                }
                stroke(planned, GameStyle.draft, side * (MapPieces.streetWidth + 0.04))
            }
            if let blocked = draft.blocked {
                var path = Path()
                path.move(to: center(blocked.a))
                path.addLine(to: center(blocked.b))
                stroke(path, GameStyle.blocked, side * 0.2, dash: [CGFloat(side * 0.15), CGFloat(side * 0.12)])
            }

            // MARK: Buildings
            // Destinations: a lot with its car park and building, the demands as pins on the
            // roof, a pulsing red ring while they overflow.
            for status in destinationStatuses {
                let destination = status.destination
                let colors = GameStyle.palette(destination.color.rawValue)
                if destination.size >= 2 {
                    let lot = cellsRect(destination.corner, destination.size, destination.size)
                    let layout = MapPieces.destinationLot(
                        context,
                        lot: lot,
                        entrance: cellsRect(destination.point, 1, 1),
                        vertical: (destination.corner.x + destination.corner.y) % 2 == 1,
                        colors: colors
                    )
                    MapPieces.parkedCars(context, layout: layout, count: status.parked, color: GameStyle.building(destination.color.rawValue))
                    MapPieces.roofPins(context, roof: layout.roof, waiting: status.waiting, onTheWay: status.onTheWay, colors: colors)
                    if let progress = status.overflowProgress {
                        MapPieces.overflowArc(
                            context, center: CGPoint(x: lot.midX, y: lot.midY), side: side, progress: progress,
                            pulse: 0.65 + 0.35 * sin(time * 6), radius: 1.55
                        )
                    }
                } else {
                    let cell = destination.point
                    MapPieces.destination(context, cell: cellsRect(cell, 1, 1), colors: colors)
                    let middle = center(cell)
                    MapPieces.pins(context, center: middle, side: side, waiting: status.waiting, onTheWay: status.onTheWay, slots: overflowPins, colors: colors)
                    if let progress = status.overflowProgress {
                        MapPieces.overflowArc(context, center: middle, side: side, progress: progress, pulse: 0.65 + 0.35 * sin(time * 6))
                    }
                }
            }

            // Houses, with red dots above them for the cars that cannot leave.
            for status in houseStatuses {
                let house = status.house
                MapPieces.house(
                    context,
                    cell: cellsRect(house.point, 1, 1),
                    colors: GameStyle.palette(house.color.rawValue),
                    waiting: status.waitingTrips,
                    parked: status.carsAtHome
                )
            }

            // MARK: Cars, in the colour of where they drive
            let palette = GameStyle.buildingColors
            let carLength = max(4.5 * scale, side * 0.27)
            let carWidth = carLength * 0.55
            var carFronts: [(CGPoint, Double)] = []

            /// Cars on the ground, or on the raised motorways.
            func drawCars(onMotorways: Bool) {
                guard let snapshot else { return }
                var bodies = Array(repeating: Path(), count: palette.count)
                var carShadows = Path()
                var windshields = Path()
                for vehicle in snapshot.vehicles {
                    let onMotorway = vehicle.lane < roads.lanes.count && roads.lanes[vehicle.lane].motorway != nil
                    guard onMotorway == onMotorways else { continue }
                    let colorIndex = colorByDestination[vehicle.destination] ?? 0
                    let index = min(max(colorIndex, 0), palette.count - 1)
                    let placed = roads.place(lane: vehicle.lane, position: vehicle.position)
                    let heading = placed?.heading ?? vehicle.heading
                    let base = placed.map { screen($0.point) } ?? point(vehicle.x, vehicle.y)
                    let ux = cos(heading)
                    let uy = sin(heading)
                    // Drive on the right: with y downwards, the right-hand side of (ux, uy) is (-uy, ux).
                    let shift = placed == nil ? 0 : laneShift
                    let c = CGPoint(x: Double(base.x) - uy * shift, y: Double(base.y) + ux * shift)
                    let lift = onMotorways ? 1.8 : 1.0
                    carShadows.addLines(MapStyle.carCorners(
                        center: CGPoint(x: Double(c.x) + carLength * 0.12 * lift, y: Double(c.y) + carLength * 0.2 * lift),
                        heading: heading, length: carLength, width: carWidth
                    ))
                    carShadows.closeSubpath()
                    bodies[index].addLines(MapStyle.carCorners(center: c, heading: heading, length: carLength, width: carWidth))
                    bodies[index].closeSubpath()
                    windshields.addLines(MapStyle.carCorners(
                        center: CGPoint(x: Double(c.x) + ux * carLength * 0.17, y: Double(c.y) + uy * carLength * 0.17),
                        heading: heading, length: carLength * 0.22, width: carWidth * 0.78
                    ))
                    windshields.closeSubpath()
                    carFronts.append((CGPoint(x: Double(c.x) + ux * carLength * 0.5, y: Double(c.y) + uy * carLength * 0.5), heading))
                }
                context.fill(carShadows, with: .color(.black.opacity(0.28)))
                for (index, body) in bodies.enumerated() {
                    context.fill(body, with: .color(palette[index]))
                }
                context.fill(windshields, with: .color(GameStyle.glass))
            }
            drawCars(onMotorways: false)

            // MARK: Raised motorways, above everything on the ground
            MapPieces.motorways(context, roadPaths, side: side)
            congestion(motorways: true)
            drawCars(onMotorways: true)

            // The motorway being drawn: blue when it can be built, red dashes otherwise.
            if let motorwayDraft {
                let (p0, p1, p2) = motorwayDraft.motorway.controlPoints
                var curve = Path()
                curve.move(to: point(p0.x, p0.y))
                curve.addQuadCurve(to: point(p2.x, p2.y), control: point(p1.x, p1.y))
                if motorwayDraft.isBuildable {
                    stroke(curve, GameStyle.draft, side * 0.6)
                } else {
                    stroke(curve, GameStyle.blocked, side * 0.22, dash: [CGFloat(side * 0.15), CGFloat(side * 0.12)])
                }
                for end in [point(p0.x, p0.y), point(p2.x, p2.y)] {
                    context.fill(disc(Double(end.x), Double(end.y), side * 0.3), with: .color(motorwayDraft.isBuildable ? GameStyle.draft : GameStyle.blocked.opacity(0.6)))
                }
            }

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
                        var lit: [(CGPoint, Double)] = houseStatuses.map { (center($0.house.point), side * 0.6) }
                        for status in destinationStatuses {
                            let destination = status.destination
                            let lot = cellsRect(destination.corner, destination.size, destination.size)
                            lit.append((CGPoint(x: lot.midX, y: lot.midY), side * 0.6 * Double(destination.size)))
                        }
                        for (c, radius) in lit {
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

            // MARK: Overflow alerts, above everything and the same size at any zoom
            let pulse = 0.5 + 0.5 * sin(time * 6)
            let margin = 30.0
            for status in destinationStatuses {
                guard let progress = status.overflowProgress else { continue }
                let destination = status.destination
                let lot = cellsRect(destination.corner, destination.size, destination.size)
                let tip = CGPoint(x: Double(lot.midX), y: Double(lot.minY) + side * 0.2)
                let inside = Double(tip.x) >= margin && Double(tip.x) <= viewWidth - margin
                    && Double(tip.y) >= margin + 20 && Double(tip.y) <= viewHeight - margin
                if inside {
                    MapPieces.overflowAlert(context, tip: tip, progress: progress, pulse: pulse)
                } else {
                    // At the edge of the screen, on the line from the middle towards the destination.
                    let cx = viewWidth / 2
                    let cy = viewHeight / 2
                    let dx = Double(lot.midX) - cx
                    let dy = Double(lot.midY) - cy
                    let reachX = dx == 0 ? Double.infinity : (viewWidth / 2 - margin) / abs(dx)
                    let reachY = dy == 0 ? Double.infinity : (viewHeight / 2 - margin) / abs(dy)
                    let t = min(reachX, reachY, 1)
                    let edge = CGPoint(x: cx + dx * t, y: cy + dy * t)
                    MapPieces.overflowArrow(context, at: edge, towards: atan2(dy, dx), progress: progress, pulse: pulse)
                }
            }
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
    /// Terraces of the hills, from the foot to the top, and the line along their edges.
    static let hillTones: [Color] = [
        Color(red: 0.49, green: 0.64, blue: 0.39),
        Color(red: 0.42, green: 0.58, blue: 0.34),
        Color(red: 0.36, green: 0.52, blue: 0.30),
    ]
    static let hillEdge = Color(red: 0.22, green: 0.36, blue: 0.20)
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
    /// Paving of a destination lot.
    static let lot = Color(red: 0.86, green: 0.85, blue: 0.80)
    /// Shade over the part of the map not yet open to building.
    static let closedArea = Color(red: 0.10, green: 0.14, blue: 0.20).opacity(0.38)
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

    /// Car colours, in the order of `BuildingColor`: blue, orange, pink, green, purple, teal.
    static let buildingColors: [Color] = [
        Color(red: 0.25, green: 0.50, blue: 0.95),
        Color(red: 0.95, green: 0.50, blue: 0.20),
        Color(red: 0.90, green: 0.35, blue: 0.60),
        Color(red: 0.25, green: 0.70, blue: 0.45),
        Color(red: 0.55, green: 0.36, blue: 0.86),
        Color(red: 0.10, green: 0.66, blue: 0.72),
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
        Shades(light: Color(red: 0.76, green: 0.64, blue: 0.98), base: Color(red: 0.55, green: 0.36, blue: 0.86), dark: Color(red: 0.38, green: 0.22, blue: 0.66)),
        Shades(light: Color(red: 0.48, green: 0.88, blue: 0.90), base: Color(red: 0.10, green: 0.66, blue: 0.72), dark: Color(red: 0.04, green: 0.45, blue: 0.52)),
    ]

    static func palette(_ index: Int) -> Shades {
        palettes[min(max(index, 0), palettes.count - 1)]
    }

    static func building(_ index: Int) -> Color {
        buildingColors[min(max(index, 0), buildingColors.count - 1)]
    }
}
