import Foundation
import CoreGraphics
import Observation
import GameCore
import TrafficEngine

/// What the finger does on the map.
enum MapTool: String, CaseIterable, Identifiable {
    case build
    case erase
    case move

    var id: String { rawValue }

    var title: String {
        switch self {
        case .build: return "Construire"
        case .erase: return "Effacer"
        case .move: return "Déplacer"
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

    private(set) var map: GameMap
    private(set) var seed: UInt64
    private(set) var waterCells: [GridPoint] = []
    private(set) var mountainCells: [GridPoint] = []
    private(set) var snapshot: SimulationSnapshot?
    private(set) var roads: [RoadSegment] = []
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
        waterCells = map.cells(of: .water)
        mountainCells = map.cells(of: .mountain)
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
        roads = session.simulation.network.roadSegments
        geometry = NetworkGeometry(network: session.simulation.network)
        stock = session.stock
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
        case .build:
            if draftCells.isEmpty {
                draftCells = [cell(at: start, viewSize: viewSize)]
            }
            let current = cell(at: location, viewSize: viewSize)
            guard let last = draftCells.last, current != last else { return }
            draftCells.append(contentsOf: CellPath.between(last, current).dropFirst())
            draft = session.plan(cells: draftCells)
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
        if tool == .build && !strokeCancelled && draft.cost > 0 {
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
        guard tool == .build, draft.cost > 0 || draft.reason != nil else { return nil }
        var text = "\(draft.cost) tronçon\(draft.cost > 1 ? "s" : "")"
        switch draft.reason {
        case .terrain: text += " · bloqué par l'eau ou la montagne"
        case .building: text += " · un bâtiment n'a qu'un accès"
        case .crossing: text += " · croisement de diagonales impossible"
        case .noStock: text += " · plus de tronçons"
        case .outsideMap: text += " · hors de la carte"
        case nil: break
        }
        return text
    }
}
