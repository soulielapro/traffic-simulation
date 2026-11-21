import SwiftUI
import GameCore
import TrafficEngine

/// Draws the game map like a small diorama, in layers so that the screen does as little work as
/// possible in each frame:
/// - `MapGroundLayer`: everything that does not move (table, scenery, streets, roundabouts,
///   destination lots, houses). Redrawn only when it changes (`GameModel.groundVersion`), the
///   camera moves or the grid appears, not 30 times a second.
/// - `MapLiveLayer`: what moves (cars, pins, parked cars, traffic lights, congestion, the stroke
///   being drawn, raised motorways, glints and clouds).
/// - At night, `NightShade` (darkening, multiplied) and `NightLights` (windows and headlights,
///   added), each drawn in a few fills.
/// - `VignetteLayer`, then `AlertLayer` while a destination overflows.
struct GameCanvas: View {
    let model: GameModel
    let showCongestion: Bool
    let showGrid: Bool
    /// Day and night, cloud shadows, glints on the water.
    let ambient: Bool
    let dayLength: Double

    var body: some View {
        let snapshot = model.snapshot
        let time = snapshot?.time ?? 0
        let darkness = ambient ? Lighting.darkness(time: time, dayLength: dayLength) : 0
        let overflowing = model.destinationStatuses.contains { $0.overflowProgress != nil }
        ZStack {
            MapGroundLayer(
                version: model.groundVersion,
                camera: model.camera,
                showGrid: showGrid,
                map: model.map,
                decor: model.decor,
                roads: model.roadGeometry,
                roundabouts: model.roundabouts
            )
            .equatable()
            MapLiveLayer(
                decor: model.decor,
                roads: model.roadGeometry,
                glints: ambient ? model.glints : [],
                draft: model.draft,
                motorwayDraft: model.motorwayDraft,
                snapshot: snapshot,
                camera: model.camera,
                colorByDestination: model.colorByDestination,
                houseStatuses: model.houseStatuses,
                destinationStatuses: model.destinationStatuses,
                overflowPins: max(GameRules().overflowPins, 1),
                showCongestion: showCongestion,
                clouds: ambient
            )
            if darkness > 0.01 {
                NightShade(camera: model.camera, worldWidth: model.decor.worldWidth, worldHeight: model.decor.worldHeight, darkness: darkness)
                    .blendMode(.multiply)
                NightLights(
                    camera: model.camera,
                    roads: model.roadGeometry,
                    snapshot: snapshot,
                    houses: model.map.houses,
                    destinations: model.map.destinations,
                    darkness: darkness
                )
                .blendMode(.plusLighter)
            }
            VignetteLayer()
            if overflowing {
                AlertLayer(camera: model.camera, statuses: model.destinationStatuses, time: time)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Carte de la partie")
    }
}

/// The camera for a view of a given size: where cells and points of the map are on screen.
struct MapFrame {
    let camera: MapCamera
    let viewWidth: Double
    let viewHeight: Double
    /// Points per metre, and the width of a cell on screen.
    let scale: Double
    let side: Double
    /// From metres to screen points, for the paths built in metres.
    let transform: CGAffineTransform

    init(camera: MapCamera, size: CGSize) {
        self.camera = camera
        viewWidth = Double(size.width)
        viewHeight = Double(size.height)
        scale = camera.scale(viewWidth: viewWidth, viewHeight: viewHeight)
        side = RoadNetwork.cellSize * scale
        transform = CGAffineTransform(
            a: scale, b: 0, c: 0, d: scale,
            tx: viewWidth / 2 - camera.centerX * scale,
            ty: viewHeight / 2 - camera.centerY * scale
        )
    }

    func point(_ x: Double, _ y: Double) -> CGPoint {
        let screen = camera.toScreen(x, y, viewWidth: viewWidth, viewHeight: viewHeight)
        return CGPoint(x: screen.x, y: screen.y)
    }

    func screen(_ world: CGPoint) -> CGPoint {
        point(Double(world.x), Double(world.y))
    }

    func center(_ cell: GridPoint) -> CGPoint {
        point((Double(cell.x) + 0.5) * RoadNetwork.cellSize, (Double(cell.y) + 0.5) * RoadNetwork.cellSize)
    }

    /// The screen rectangle of `columns` x `rows` cells from `cell`.
    func cellsRect(_ cell: GridPoint, _ columns: Int, _ rows: Int) -> CGRect {
        let origin = point(Double(cell.x) * RoadNetwork.cellSize, Double(cell.y) * RoadNetwork.cellSize)
        return CGRect(x: Double(origin.x), y: Double(origin.y), width: Double(columns) * side, height: Double(rows) * side)
    }

    /// The map board on screen, with its rounded corners.
    func mapShape(worldWidth: Double, worldHeight: Double) -> (rect: CGRect, shape: Path) {
        let origin = point(0, 0)
        let rect = CGRect(x: Double(origin.x), y: Double(origin.y), width: worldWidth * scale, height: worldHeight * scale)
        return (rect, Path(roundedRect: rect, cornerRadius: side * 0.35))
    }

    /// Where a car is drawn: on its lane's curve, shifted to the right-hand side of the road.
    /// Also says whether it is on a raised motorway.
    func place(_ vehicle: SimulationSnapshot.VehicleDot, on roads: RoadGeometry) -> (center: CGPoint, heading: Double, onMotorway: Bool) {
        let laneShift = max(NetworkGeometry.laneOffset * scale, side * 0.1)
        let onMotorway = vehicle.lane < roads.lanes.count && roads.lanes[vehicle.lane].motorway != nil
        guard let placed = roads.place(lane: vehicle.lane, position: vehicle.position) else {
            return (point(vehicle.x, vehicle.y), vehicle.heading, onMotorway)
        }
        let base = screen(placed.point)
        // Drive on the right: with y downwards, the right-hand side of (ux, uy) is (-uy, ux).
        let ux = cos(placed.heading)
        let uy = sin(placed.heading)
        return (CGPoint(x: Double(base.x) - uy * laneShift, y: Double(base.y) + ux * laneShift), placed.heading, onMotorway)
    }

    /// Length of a car on screen.
    var carLength: Double { max(4.5 * scale, side * 0.27) }
}

/// Everything on the map that does not move. Compared by `version`, camera and grid only, so
/// that SwiftUI keeps the last drawing while nothing of it changes.
struct MapGroundLayer: View, Equatable {
    let version: Int
    let camera: MapCamera
    let showGrid: Bool
    let map: GameMap
    let decor: MapDecor
    let roads: RoadGeometry
    let roundabouts: [GridPoint]

    nonisolated static func == (lhs: MapGroundLayer, rhs: MapGroundLayer) -> Bool {
        lhs.version == rhs.version && lhs.camera == rhs.camera && lhs.showGrid == rhs.showGrid
    }

    var body: some View {
        let map = self.map
        let decor = self.decor
        let roads = self.roads
        let roundabouts = self.roundabouts
        let camera = self.camera
        let showGrid = self.showGrid
        Canvas(opaque: true) { context, size in
            let frame = MapFrame(camera: camera, size: size)
            let side = frame.side
            let scale = frame.scale
            let transform = frame.transform
            let polygon = MapPieces.polygon

            // Table and land.
            let full = CGRect(x: 0, y: 0, width: frame.viewWidth, height: frame.viewHeight)
            context.fill(Path(full), with: .linearGradient(
                Gradient(colors: [GameStyle.tableTop, GameStyle.tableBottom]),
                startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: frame.viewHeight)
            ))
            let (mapRect, mapShape) = frame.mapShape(worldWidth: decor.worldWidth, worldHeight: decor.worldHeight)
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

                // Water: beach, water in a gradient, deeper middle, foam along the shore.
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
                    let base = frame.point(peak.x, peak.y)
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
                let open = frame.cellsRect(GridPoint(area.minX, area.minY), area.width, area.height)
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
                        let c = frame.center(GridPoint(x, y))
                        dots.addEllipse(in: CGRect(x: Double(c.x) - radius, y: Double(c.y) - radius, width: 2 * radius, height: 2 * radius))
                    }
                }
                context.fill(dots, with: .color(.black.opacity(0.13)))
            }

            // Streets, bridges, tunnels, turning circles; roundabouts.
            var roadPaths = MapPieces.RoadPaths()
            roadPaths.streets = roads.streets.applying(transform)
            roadPaths.bridges = roads.bridges.applying(transform)
            roadPaths.tunnels = roads.tunnels.applying(transform)
            roadPaths.portals = roads.portals.map(frame.screen)
            roadPaths.deadEnds = roads.deadEnds.map(frame.screen)
            MapPieces.roads(context, roadPaths, side: side)
            for point in roundabouts {
                MapPieces.roundabout(context, center: frame.center(point), side: side)
            }

            // Buildings without their moving parts.
            for destination in map.destinations {
                let colors = GameStyle.palette(destination.color.rawValue)
                if destination.size >= 2 {
                    MapPieces.destinationLot(
                        context,
                        lot: frame.cellsRect(destination.corner, destination.size, destination.size),
                        entrance: frame.cellsRect(destination.point, 1, 1),
                        vertical: (destination.corner.x + destination.corner.y) % 2 == 1,
                        colors: colors
                    )
                } else {
                    MapPieces.destination(context, cell: frame.cellsRect(destination.point, 1, 1), colors: colors)
                }
            }
            for house in map.houses {
                MapPieces.houseBody(context, cell: frame.cellsRect(house.point, 1, 1), colors: GameStyle.palette(house.color.rawValue))
            }
        }
    }
}

/// What moves, drawn every frame in as few fills as possible.
struct MapLiveLayer: View {
    let decor: MapDecor
    let roads: RoadGeometry
    /// Glints on the water (empty without the ambience), away from the bridges.
    let glints: [MapDecor.Glint]
    let draft: RoadPlan
    let motorwayDraft: MotorwayPlan?
    let snapshot: SimulationSnapshot?
    let camera: MapCamera
    let colorByDestination: [Int: Int]
    let houseStatuses: [HouseStatus]
    let destinationStatuses: [DestinationStatus]
    let overflowPins: Int
    let showCongestion: Bool
    /// Cloud shadows (the ambience).
    let clouds: Bool

    var body: some View {
        let decor = self.decor
        let roads = self.roads
        let glints = self.glints
        let draft = self.draft
        let motorwayDraft = self.motorwayDraft
        let snapshot = self.snapshot
        let camera = self.camera
        let colorByDestination = self.colorByDestination
        let houseStatuses = self.houseStatuses
        let destinationStatuses = self.destinationStatuses
        let overflowPins = self.overflowPins
        let showCongestion = self.showCongestion
        let clouds = self.clouds
        Canvas { context, size in
            let frame = MapFrame(camera: camera, size: size)
            let side = frame.side
            let time = snapshot?.time ?? 0
            let cellSize = RoadNetwork.cellSize
            func stroke(_ path: Path, _ color: Color, _ width: Double, cap: CGLineCap = .round, dash: [CGFloat] = []) {
                MapPieces.stroke(context, path, color, width, cap: cap, dash: dash)
            }

            // Glints on the water, one stroke per brightness step.
            if !glints.isEmpty {
                var steps = [Path(), Path(), Path()]
                for glint in glints {
                    let wave = max(0, sin(time * 1.6 + glint.phase))
                    let opacity = pow(wave, 8)
                    guard opacity > 0.05 else { continue }
                    var line = Path()
                    line.move(to: frame.point(glint.x - 0.08 * cellSize, glint.y))
                    line.addLine(to: frame.point(glint.x + 0.08 * cellSize, glint.y))
                    steps[min(2, Int(opacity * 3))].addPath(line)
                }
                for (index, path) in steps.enumerated() where !path.isEmpty {
                    context.stroke(path, with: .color(.white.opacity(0.3 + 0.3 * Double(index))), style: StrokeStyle(lineWidth: max(1, side * 0.03), lineCap: .round))
                }
            }

            // Traffic lights (their colours change).
            if let snapshot {
                for junction in snapshot.junctions where junction.control == .trafficLight {
                    MapPieces.trafficLight(context, center: frame.center(junction.point), side: side, horizontalGreen: junction.horizontalGreen)
                }
            }

            // Congestion on each lane's half of the road, one stroke per level.
            let laneShift = max(NetworkGeometry.laneOffset * frame.scale, side * 0.1)
            func congestion(motorways: Bool) {
                guard showCongestion, let snapshot else { return }
                var levels = Array(repeating: Path(), count: 6)
                for (index, level) in snapshot.laneCongestion.enumerated() where level > 0.1 && index < roads.lanes.count {
                    let lane = roads.lanes[index]
                    guard lane.isActive, (lane.motorway != nil) == motorways else { continue }
                    let points = roads.polyline(lane: index).map(frame.screen)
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
                    levels[min(5, Int(level * 6))].addPath(path)
                }
                for (index, path) in levels.enumerated() where !path.isEmpty {
                    stroke(path, MapStyle.congestion((Double(index) + 0.5) / 6), max(1.5, side * 0.07))
                }
            }
            congestion(motorways: false)

            // The street being drawn.
            if !draft.segments.isEmpty {
                var planned = Path()
                for segment in draft.segments {
                    planned.move(to: frame.center(segment.a))
                    planned.addLine(to: frame.center(segment.b))
                }
                stroke(planned, GameStyle.draft, side * (MapPieces.streetWidth + 0.04))
            }
            if let blocked = draft.blocked {
                var path = Path()
                path.move(to: frame.center(blocked.a))
                path.addLine(to: frame.center(blocked.b))
                stroke(path, GameStyle.blocked, side * 0.2, dash: [CGFloat(side * 0.15), CGFloat(side * 0.12)])
            }

            // Buildings: parked cars, pins on the roofs, pulsing countdown rings, red dots.
            var parked = MapPieces.CarBatch(colors: GameStyle.buildingColors)
            for status in destinationStatuses {
                let destination = status.destination
                let colors = GameStyle.palette(destination.color.rawValue)
                if destination.size >= 2 {
                    let lot = frame.cellsRect(destination.corner, destination.size, destination.size)
                    let layout = MapPieces.lotLayout(
                        lot: lot,
                        entrance: frame.cellsRect(destination.point, 1, 1),
                        vertical: (destination.corner.x + destination.corner.y) % 2 == 1
                    )
                    MapPieces.parkedCars(into: &parked, layout: layout, count: status.parked, colorIndex: destination.color.rawValue)
                    MapPieces.roofPins(context, roof: layout.roof, waiting: status.waiting, onTheWay: status.onTheWay, colors: colors)
                    if let progress = status.overflowProgress {
                        MapPieces.overflowArc(
                            context, center: CGPoint(x: lot.midX, y: lot.midY), side: side, progress: progress,
                            pulse: 0.65 + 0.35 * sin(time * 6), radius: 1.55
                        )
                    }
                } else {
                    let middle = frame.center(destination.point)
                    MapPieces.pins(context, center: middle, side: side, waiting: status.waiting, onTheWay: status.onTheWay, slots: overflowPins, colors: colors)
                    if let progress = status.overflowProgress {
                        MapPieces.overflowArc(context, center: middle, side: side, progress: progress, pulse: 0.65 + 0.35 * sin(time * 6))
                    }
                }
            }
            for status in houseStatuses {
                let cell = frame.cellsRect(status.house.point, 1, 1)
                MapPieces.houseCars(into: &parked, cell: cell, count: status.carsAtHome, colorIndex: status.house.color.rawValue)
                MapPieces.houseWaiting(context, cell: cell, waiting: status.waitingTrips)
            }
            parked.draw(context)

            // Cars on the ground, raised motorways, then the cars on them.
            let carLength = frame.carLength
            var ground = MapPieces.CarBatch(colors: GameStyle.buildingColors)
            var raised = MapPieces.CarBatch(colors: GameStyle.buildingColors)
            if let snapshot {
                for vehicle in snapshot.vehicles {
                    let placed = frame.place(vehicle, on: roads)
                    let colorIndex = colorByDestination[vehicle.destination] ?? 0
                    if placed.onMotorway {
                        raised.add(center: placed.center, heading: placed.heading, length: carLength, colorIndex: colorIndex, lift: 1.8)
                    } else {
                        ground.add(center: placed.center, heading: placed.heading, length: carLength, colorIndex: colorIndex)
                    }
                }
            }
            ground.draw(context)

            var motorwayPaths = MapPieces.RoadPaths()
            motorwayPaths.motorways = roads.motorways.applying(frame.transform)
            motorwayPaths.motorwayEnds = roads.motorwayEnds.map(frame.screen)
            motorwayPaths.motorwayLabels = roads.motorwayLabels.map { (point: frame.screen($0.point), number: $0.number) }
            MapPieces.motorways(context, motorwayPaths, side: side)
            congestion(motorways: true)
            raised.draw(context)

            // The motorway being drawn: blue when it can be built, red dashes otherwise.
            if let motorwayDraft {
                let (p0, p1, p2) = motorwayDraft.motorway.controlPoints
                var curve = Path()
                curve.move(to: frame.point(p0.x, p0.y))
                curve.addQuadCurve(to: frame.point(p2.x, p2.y), control: frame.point(p1.x, p1.y))
                if motorwayDraft.isBuildable {
                    stroke(curve, GameStyle.draft, side * 0.6)
                } else {
                    stroke(curve, GameStyle.blocked, side * 0.22, dash: [CGFloat(side * 0.15), CGFloat(side * 0.12)])
                }
                var ends = Path()
                for end in [frame.point(p0.x, p0.y), frame.point(p2.x, p2.y)] {
                    ends.addPath(MapPieces.disc(Double(end.x), Double(end.y), side * 0.3))
                }
                context.fill(ends, with: .color(motorwayDraft.isBuildable ? GameStyle.draft : GameStyle.blocked.opacity(0.6)))
            }

            // Cloud shadows drifting slowly over the map.
            if clouds {
                let (_, mapShape) = frame.mapShape(worldWidth: decor.worldWidth, worldHeight: decor.worldHeight)
                context.drawLayer { layer in
                    layer.clip(to: mapShape)
                    let span = decor.worldWidth + 8 * cellSize
                    for cloud in decor.clouds {
                        var x = (cloud.x + time * cloud.speed).truncatingRemainder(dividingBy: span)
                        if x < 0 { x += span }
                        x -= 4 * cellSize
                        for puff in cloud.puffs {
                            let c = frame.point(x + puff.dx, cloud.y + puff.dy)
                            let radius = puff.radius * frame.scale
                            layer.fill(MapPieces.disc(Double(c.x), Double(c.y), radius), with: .radialGradient(
                                Gradient(colors: [.black.opacity(0.1), .black.opacity(0)]),
                                center: c, startRadius: 0, endRadius: radius
                            ))
                        }
                    }
                }
            }
        }
    }
}

/// Night: the map darkens (this view is multiplied with what is under it).
struct NightShade: View {
    let camera: MapCamera
    let worldWidth: Double
    let worldHeight: Double
    let darkness: Double

    var body: some View {
        let camera = self.camera
        let worldWidth = self.worldWidth
        let worldHeight = self.worldHeight
        let darkness = self.darkness
        Canvas { context, size in
            let frame = MapFrame(camera: camera, size: size)
            let (_, shape) = frame.mapShape(worldWidth: worldWidth, worldHeight: worldHeight)
            context.fill(shape, with: .color(GameStyle.night.opacity(0.7 * darkness)))
        }
        .allowsHitTesting(false)
    }
}

/// Night: lit windows and headlights (this view is added to what is under it), each kind in two
/// soft fills instead of one gradient per light.
struct NightLights: View {
    let camera: MapCamera
    let roads: RoadGeometry
    let snapshot: SimulationSnapshot?
    let houses: [House]
    let destinations: [Destination]
    let darkness: Double

    var body: some View {
        let camera = self.camera
        let roads = self.roads
        let snapshot = self.snapshot
        let houses = self.houses
        let destinations = self.destinations
        let darkness = self.darkness
        Canvas { context, size in
            let frame = MapFrame(camera: camera, size: size)
            let side = frame.side
            var outer = Path()
            var inner = Path()
            for house in houses {
                let c = frame.center(house.point)
                outer.addPath(MapPieces.disc(Double(c.x), Double(c.y), side * 0.55))
                inner.addPath(MapPieces.disc(Double(c.x), Double(c.y), side * 0.32))
            }
            for destination in destinations {
                let lot = frame.cellsRect(destination.corner, destination.size, destination.size)
                let radius = side * 0.55 * Double(destination.size)
                outer.addPath(MapPieces.disc(Double(lot.midX), Double(lot.midY), radius))
                inner.addPath(MapPieces.disc(Double(lot.midX), Double(lot.midY), radius * 0.6))
            }
            context.fill(outer, with: .color(GameStyle.windowGlow.opacity(0.1 * darkness)))
            context.fill(inner, with: .color(GameStyle.windowGlow.opacity(0.12 * darkness)))

            guard let snapshot else { return }
            let reach = frame.carLength * 1.6
            var beams = Path()
            var cores = Path()
            for vehicle in snapshot.vehicles {
                let placed = frame.place(vehicle, on: roads)
                let ux = cos(placed.heading)
                let uy = sin(placed.heading)
                let x = Double(placed.center.x) + ux * (frame.carLength * 0.5 + reach * 0.5)
                let y = Double(placed.center.y) + uy * (frame.carLength * 0.5 + reach * 0.5)
                beams.addPath(MapPieces.disc(x, y, reach * 0.55))
                cores.addPath(MapPieces.disc(x - ux * reach * 0.2, y - uy * reach * 0.2, reach * 0.3))
            }
            context.fill(beams, with: .color(GameStyle.headlight.opacity(0.18 * darkness)))
            context.fill(cores, with: .color(GameStyle.headlight.opacity(0.22 * darkness)))
        }
        .allowsHitTesting(false)
    }
}

/// A soft darkening towards the corners of the screen. No input: drawn again only when the
/// view changes size.
struct VignetteLayer: View {
    var body: some View {
        Canvas { context, size in
            let width = Double(size.width)
            let height = Double(size.height)
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(
                Gradient(colors: [.black.opacity(0), .black.opacity(0.32)]),
                center: CGPoint(x: width / 2, y: height / 2),
                startRadius: min(width, height) * 0.45,
                endRadius: (width * width + height * height).squareRoot() * 0.62
            ))
        }
        .allowsHitTesting(false)
    }
}

/// The alerts of the destinations that overflow, above everything and the same size at any
/// zoom; at the edge of the screen for those out of view.
struct AlertLayer: View {
    let camera: MapCamera
    let statuses: [DestinationStatus]
    let time: Double

    var body: some View {
        let camera = self.camera
        let statuses = self.statuses
        let time = self.time
        Canvas { context, size in
            let frame = MapFrame(camera: camera, size: size)
            let pulse = 0.5 + 0.5 * sin(time * 6)
            let margin = 30.0
            for status in statuses {
                guard let progress = status.overflowProgress else { continue }
                let destination = status.destination
                let lot = frame.cellsRect(destination.corner, destination.size, destination.size)
                let tip = CGPoint(x: Double(lot.midX), y: Double(lot.minY) + frame.side * 0.2)
                let inside = Double(tip.x) >= margin && Double(tip.x) <= frame.viewWidth - margin
                    && Double(tip.y) >= margin + 20 && Double(tip.y) <= frame.viewHeight - margin
                if inside {
                    MapPieces.overflowAlert(context, tip: tip, progress: progress, pulse: pulse)
                } else {
                    // At the edge of the screen, on the line from the middle towards the destination.
                    let cx = frame.viewWidth / 2
                    let cy = frame.viewHeight / 2
                    let dx = Double(lot.midX) - cx
                    let dy = Double(lot.midY) - cy
                    let reachX = dx == 0 ? Double.infinity : (frame.viewWidth / 2 - margin) / abs(dx)
                    let reachY = dy == 0 ? Double.infinity : (frame.viewHeight / 2 - margin) / abs(dy)
                    let t = min(reachX, reachY, 1)
                    let edge = CGPoint(x: cx + dx * t, y: cy + dy * t)
                    MapPieces.overflowArrow(context, at: edge, towards: atan2(dy, dx), progress: progress, pulse: pulse)
                }
            }
        }
        .allowsHitTesting(false)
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
