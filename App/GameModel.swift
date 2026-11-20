import Foundation
import CoreGraphics
import Observation
import GameCore
import TrafficEngine

/// What the finger does on the map.
enum MapTool: String, CaseIterable, Identifiable {
    case build
    case erase
    case equip
    case move

    var id: String { rawValue }

    var title: String {
        switch self {
        case .build: return "Construire"
        case .erase: return "Effacer"
        case .equip: return "Équiper"
        case .move: return "Déplacer"
        }
    }
}

/// How a road segment is drawn.
enum RoadStyle: Sendable {
    case street
    case motorway
    case bridge
    case tunnel
}

extension Reward {
    var title: String {
        switch self {
        case .roadTiles(let count): return "\(count) tronçons"
        case .roundabouts(let count): return count > 1 ? "\(count) giratoires" : "1 giratoire"
        case .trafficLights(let count): return count > 1 ? "\(count) feux" : "1 feu"
        case .bridges(let count): return count > 1 ? "\(count) ponts" : "1 pont"
        case .tunnels(let count): return count > 1 ? "\(count) tunnels" : "1 tunnel"
        case .motorway(let count): return "\(count) tronçons d'autoroute"
        }
    }

    var detail: String {
        switch self {
        case .roadTiles: return "Des routes en plus pour agrandir le réseau."
        case .roundabouts: return "À poser sur un carrefour : passage fluide, peu d'arrêts."
        case .trafficLights: return "À poser sur un carrefour : alternance par phases, utile quand le trafic est dense."
        case .bridges: return "Pour franchir l'eau en ligne droite, jusqu'à 4 cases."
        case .tunnels: return "Pour traverser une montagne en ligne droite."
        case .motorway: return "Routes à 90 km/h, pour relier vite les quartiers éloignés."
        }
    }
}

/// A game in progress on screen: runs the simulation, turns gestures into roads, and publishes
/// what the map needs for every frame.
@MainActor
@Observable
final class GameModel {
    var tool: MapTool = .build
    var isRunning = true
    /// Simulated seconds per real second.
    var speed: Double = 1
    var showCongestion = true
    /// Day and night, cloud shadows.
    var ambientEffects = true
    /// Build tool: strokes make motorway instead of streets.
    var buildsMotorway = false
    /// Junction chosen with the Equip tool, waiting for the player's choice.
    var isEquipDialogPresented = false

    private(set) var map: GameMap
    private(set) var seed: UInt64
    private(set) var decor = MapDecor.empty
    private(set) var snapshot: SimulationSnapshot?
    private(set) var roads: [RoadSegment] = []
    /// Drawing style of each road, in the order of `roads`.
    private(set) var roadStyles: [RoadStyle] = []
    private(set) var inventory = Inventory()
    private(set) var offeredRewards: [Reward] = []
    private(set) var equipTarget: GridPoint?
    private(set) var equipTargetControl: JunctionControl?
    private(set) var geometry = NetworkGeometry.empty
    private(set) var draft = RoadPlan.empty
    private(set) var stock = 0
    private(set) var houseStatuses: [HouseStatus] = []
    private(set) var destinationStatuses: [DestinationStatus] = []
    private(set) var score = 0
    private(set) var day = 1
    private(set) var week = 1
    private(set) var dayOfWeek = 1
    private(set) var phase = GamePhase.playing
    private(set) var bestScore = 0
    /// True when the game that just ended beat the previous best score.
    private(set) var isNewBest = false
    private(set) var camera: MapCamera
    /// Colour index (see `BuildingColor`) of each destination node, for the cars.
    private(set) var colorByDestination: [Int: Int] = [:]
    // Counters that trigger haptic feedback when they change.
    private(set) var buildFeedback = 0
    private(set) var eraseFeedback = 0
    private(set) var blockedFeedback = 0

    @ObservationIgnored private var session: GameSession
    @ObservationIgnored private var accumulator = 0.0
    @ObservationIgnored private var draftCells: [GridPoint] = []
    @ObservationIgnored private var lastPanTranslation = CGSize.zero
    @ObservationIgnored private var zoomAtPinchStart: Double?
    @ObservationIgnored private var isDragging = false
    @ObservationIgnored private var isPinching = false
    /// Set when a pinch starts during a stroke: the stroke is dropped, nothing is built.
    @ObservationIgnored private var strokeCancelled = false

    private static let bestScoreKey = "bestScore"

    init(seed: UInt64 = UInt64.random(in: 1...999_999)) {
        let terrain = GameMap.generateTerrain(seed: seed)
        let session = GameSession(map: terrain, seed: seed)
        self.session = session
        self.map = session.map
        self.seed = seed
        self.camera = MapCamera(
            worldWidth: Double(terrain.width) * RoadNetwork.cellSize,
            worldHeight: Double(terrain.height) * RoadNetwork.cellSize
        )
        bestScore = UserDefaults.standard.integer(forKey: Self.bestScoreKey)
        startSession()
    }

    /// Starts a new game on a new random map.
    func newGame() {
        let seed = UInt64.random(in: 1...999_999)
        let terrain = GameMap.generateTerrain(seed: seed)
        session = GameSession(map: terrain, seed: seed)
        self.seed = seed
        camera = MapCamera(
            worldWidth: Double(terrain.width) * RoadNetwork.cellSize,
            worldHeight: Double(terrain.height) * RoadNetwork.cellSize
        )
        isNewBest = false
        isRunning = true
        startSession()
    }

    private func startSession() {
        map = session.map
        decor = MapDecor.make(map: map, seed: seed)
        accumulator = 0
        draft = .empty
        draftCells = []
        networkChanged()
        refreshGameState()
        snapshot = session.simulation.snapshot()
    }

    /// Copies the state of the game that the screen shows (buildings, demands, score, day).
    private func refreshGameState() {
        if session.map.houses.count != map.houses.count || session.map.destinations.count != map.destinations.count {
            map = session.map
            updateScenery()
            var colors: [Int: Int] = [:]
            for node in session.destinationNodes {
                if let color = session.color(ofDestinationNode: node.rawValue) {
                    colors[node.rawValue] = color.rawValue
                }
            }
            colorByDestination = colors
        }
        if colorByDestination.isEmpty {
            for node in session.destinationNodes {
                if let color = session.color(ofDestinationNode: node.rawValue) {
                    colorByDestination[node.rawValue] = color.rawValue
                }
            }
        }
        houseStatuses = session.houseStatuses
        destinationStatuses = session.destinationStatuses
        stock = session.stock
        inventory = session.inventory
        offeredRewards = session.offeredRewards
        if inventory.motorwayTiles == 0 { buildsMotorway = false }
        score = session.score
        day = session.day
        week = session.week
        dayOfWeek = session.dayOfWeek
        if phase != session.phase {
            phase = session.phase
            if phase == .over {
                gameEnded()
            }
        }
    }

    private func gameEnded() {
        draft = .empty
        draftCells = []
        if score > bestScore {
            bestScore = score
            isNewBest = true
            UserDefaults.standard.set(score, forKey: Self.bestScoreKey)
        }
    }

    private func networkChanged() {
        let network = session.simulation.network
        roads = network.roadSegments
        var bridges = Set<RoadSegment>()
        var tunnels = Set<RoadSegment>()
        for crossing in session.crossings {
            for segment in crossing.segments {
                if crossing.kind == .bridge { bridges.insert(segment) } else { tunnels.insert(segment) }
            }
        }
        roadStyles = roads.map { (segment: RoadSegment) -> RoadStyle in
            if bridges.contains(segment) { return RoadStyle.bridge }
            if tunnels.contains(segment) { return RoadStyle.tunnel }
            return network.kind(of: segment) == .motorway ? RoadStyle.motorway : RoadStyle.street
        }
        geometry = NetworkGeometry(network: network)
        stock = session.stock
        inventory = session.inventory
        updateScenery()
    }

    /// Hides the trees under the roads and the buildings.
    private func updateScenery() {
        var buildings = Set<GridPoint>()
        for house in map.houses { buildings.insert(house.point) }
        for destination in map.destinations { buildings.insert(destination.point) }
        decor.updateTrees(roads: roads, buildings: buildings)
    }

    // MARK: - Animation loop

    func run() async {
        let clock = ContinuousClock()
        var last = clock.now
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(16))
            let now = clock.now
            let elapsed = now - last
            last = now
            guard isRunning, session.phase == .playing else { continue }
            let components = elapsed.components
            let seconds = Double(components.seconds) + Double(components.attoseconds) / 1e18
            accumulator += min(seconds, 0.1) * speed
            let timeStep = session.simulation.config.timeStep
            var steps = 0
            while accumulator >= timeStep && steps < 60 && session.phase == .playing {
                session.step()
                accumulator -= timeStep
                steps += 1
            }
            if steps == 60 { accumulator = 0 }
            if steps > 0 {
                snapshot = session.simulation.snapshot()
                refreshGameState()
            }
        }
    }

    // MARK: - Gestures

    func dragChanged(start: CGPoint, location: CGPoint, translation: CGSize, viewSize: CGSize) {
        isDragging = true
        guard !strokeCancelled, !isPinching else { return }
        // Once the game is over, the map can still be looked at but not changed.
        guard phase == .playing || tool == .move else { return }
        switch tool {
        case .equip:
            return
        case .build:
            if draftCells.isEmpty {
                draftCells = [cell(at: start, viewSize: viewSize)]
            }
            let current = cell(at: location, viewSize: viewSize)
            guard let last = draftCells.last, current != last else { return }
            draftCells.append(contentsOf: CellPath.between(last, current).dropFirst())
            draft = session.plan(cells: draftCells, kind: buildsMotorway ? .motorway : .street)
        case .erase:
            let world = camera.toWorld(Double(location.x), Double(location.y), viewWidth: Double(viewSize.width), viewHeight: Double(viewSize.height))
            let radius = RoadNetwork.cellSize * 0.35
            if let segment = RoadPlanner.segment(near: world.x, world.y, in: session.simulation.network, radius: radius),
               session.erase(segment) {
                eraseFeedback += 1
                networkChanged()
            }
        case .move:
            let dx = Double(translation.width - lastPanTranslation.width)
            let dy = Double(translation.height - lastPanTranslation.height)
            lastPanTranslation = translation
            camera.pan(dx: dx, dy: dy, viewWidth: Double(viewSize.width), viewHeight: Double(viewSize.height))
        }
    }

    func dragEnded() {
        isDragging = false
        if tool == .build && !strokeCancelled && !draft.segments.isEmpty {
            let built = session.build(draft)
            if built > 0 {
                buildFeedback += 1
                networkChanged()
            }
        }
        if tool == .build && !strokeCancelled && draft.reason != nil {
            blockedFeedback += 1
        }
        draft = .empty
        draftCells = []
        lastPanTranslation = .zero
        if !isPinching { strokeCancelled = false }
    }

    /// A tap on the map: with the Equip tool, opens the choice for the junction under the finger.
    func tapped(at location: CGPoint, viewSize: CGSize) {
        guard tool == .equip, phase == .playing else { return }
        let point = cell(at: location, viewSize: viewSize)
        guard let control = session.junctionControl(at: point) else {
            blockedFeedback += 1
            return
        }
        equipTarget = point
        equipTargetControl = control
        isEquipDialogPresented = true
    }

    /// Applies the choice made for the junction selected with the Equip tool.
    func equip(_ control: JunctionControl) {
        guard let point = equipTarget else { return }
        if session.equip(control, at: point) {
            buildFeedback += 1
        }
        equipTarget = nil
        equipTargetControl = nil
        refreshGameState()
        snapshot = session.simulation.snapshot()
    }

    func chooseReward(_ index: Int) {
        session.chooseReward(index)
        refreshGameState()
        networkChanged()
    }

    func pinchChanged(_ magnification: Double, viewSize: CGSize) {
        if zoomAtPinchStart == nil {
            zoomAtPinchStart = camera.zoom
            isPinching = true
            strokeCancelled = true
            draft = .empty
            draftCells = []
        }
        let start = zoomAtPinchStart ?? camera.zoom
        camera.setZoom(start * magnification, viewWidth: Double(viewSize.width), viewHeight: Double(viewSize.height))
    }

    func pinchEnded() {
        zoomAtPinchStart = nil
        isPinching = false
        if !isDragging { strokeCancelled = false }
    }

    func resetZoom(viewSize: CGSize) {
        camera.setZoom(1, viewWidth: Double(viewSize.width), viewHeight: Double(viewSize.height))
    }

    private func cell(at point: CGPoint, viewSize: CGSize) -> GridPoint {
        let world = camera.toWorld(Double(point.x), Double(point.y), viewWidth: Double(viewSize.width), viewHeight: Double(viewSize.height))
        let size = RoadNetwork.cellSize
        return GridPoint(Int((world.x / size).rounded(.down)), Int((world.y / size).rounded(.down)))
    }

    // MARK: - Texts

    var vehicleCount: Int { snapshot?.vehicles.count ?? 0 }
    /// Demands not yet served, all destinations together.
    var pinsTotal: Int { destinationStatuses.reduce(0) { $0 + $1.pins } }
    /// True while a destination overflows (its countdown is running).
    var isOverflowing: Bool { destinationStatuses.contains { $0.overflowProgress != nil } }

    var draftText: String? {
        guard tool == .build, !draft.segments.isEmpty || draft.reason != nil else { return nil }
        var text = "\(draft.cost) tronçon\(draft.cost > 1 ? "s" : "")"
        if draft.kind == .motorway { text += " d'autoroute" }
        switch draft.reason {
        case .terrain: text += " · il faut un pont ou un tunnel"
        case .building: text += " · un bâtiment n'a qu'un accès"
        case .crossing: text += " · croisement de diagonales impossible"
        case .noStock: text += " · plus de tronçons"
        case .outsideMap: text += " · hors de la carte"
        case .crookedCrossing: text += " · un pont ou un tunnel va tout droit"
        case .crossingTooLong: text += " · pont ou tunnel trop long (4 cases au plus)"
        case .unfinishedCrossing: text += " · termine le pont ou le tunnel sur la terre"
        case nil: break
        }
        if draft.bridgesUsed > 0 { text += " · \(draft.bridgesUsed) pont\(draft.bridgesUsed > 1 ? "s" : "")" }
        if draft.tunnelsUsed > 0 { text += " · \(draft.tunnelsUsed) tunnel\(draft.tunnelsUsed > 1 ? "s" : "")" }
        return text
    }
}
