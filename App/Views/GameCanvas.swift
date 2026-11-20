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
                MapPieces.disc(x, y, radius)
            }
            func polygon(_ points: [CGPoint]) -> Path {
                MapPieces.polygon(points)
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
            var roadPaths = MapPieces.RoadPaths()
            for (index, road) in roads.enumerated() {
                let style = index < roadStyles.count ? roadStyles[index] : .street
                let a = center(road.a)
                let b = center(road.b)
                switch style {
                case .street:
                    roadPaths.streets.move(to: a)
                    roadPaths.streets.addLine(to: b)
                case .motorway:
                    roadPaths.motorways.move(to: a)
                    roadPaths.motorways.addLine(to: b)
                case .bridge:
                    roadPaths.bridges.move(to: a)
                    roadPaths.bridges.addLine(to: b)
                case .tunnel:
                    roadPaths.tunnels.move(to: a)
                    roadPaths.tunnels.addLine(to: b)
                    for (end, other) in [(road.a, b), (road.b, a)] where map.terrain.contains(end) && map.terrain[end] == .land {
                        let c = center(end)
                        roadPaths.portals.append(CGPoint(x: Double(c.x) + (Double(other.x) - Double(c.x)) * 0.35, y: Double(c.y) + (Double(other.y) - Double(c.y)) * 0.35))
                    }
                }
            }
            func stroke(_ path: Path, _ color: Color, _ width: Double, cap: CGLineCap = .round, dash: [CGFloat] = []) {
                MapPieces.stroke(context, path, color, width, cap: cap, dash: dash)
            }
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
                MapPieces.destination(context, cell: cellRect(cell, 0, 0, 1, 1), colors: colors)
                let middle = center(cell)
                MapPieces.pins(context, center: middle, side: side, waiting: status.waiting, onTheWay: status.onTheWay, slots: overflowPins, colors: colors)
                if let progress = status.overflowProgress {
                    MapPieces.overflowArc(context, center: middle, side: side, progress: progress, pulse: 0.65 + 0.35 * sin(time * 6))
                }
            }

            // Houses, with red dots above them for the cars that cannot leave.
            for status in houseStatuses {
                let house = status.house
                MapPieces.house(
                    context,
                    cell: cellRect(house.point, 0, 0, 1, 1),
                    colors: GameStyle.palette(house.color.rawValue),
                    waiting: status.waitingTrips
                )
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
