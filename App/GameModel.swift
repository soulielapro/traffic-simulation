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

/// Difficulty chosen in the settings, applied when a new game starts.
enum Difficulty: String, CaseIterable, Identifiable {
    case relaxed
    case normal
    case hard

    static let storageKey = "difficulty"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .relaxed: return "Détendu"
        case .normal: return "Normal"
        case .hard: return "Difficile"
        }
    }

    var detail: String {
        switch self {
        case .relaxed: return "Moins de demandes, 90 s avant la défaite."
        case .normal: return "Le jeu tel qu'il est réglé."
        case .hard: return "Plus de demandes, 45 s avant la défaite, moins de tronçons."
        }
    }

    var rules: GameRules {
        var rules = GameRules()
        switch self {
        case .relaxed:
            rules.pinsPerMinutePerHouse = 0.45
            rules.overflowDelay = 90
            rules.startingStock = 45
        case .normal:
            break
        case .hard:
            rules.pinsPerMinutePerHouse = 0.8
            rules.overflowDelay = 45
            rules.startingStock = 30
            rules.dailyStock = 5
        }
        return rules
    }

    static var current: Difficulty {
        Difficulty(rawValue: UserDefaults.standard.string(forKey: storageKey) ?? "") ?? .normal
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
    /// Colour index of the building at each node (destinations and houses): a car takes the
    /// colour of where it drives, so it keeps its colour on its way back home.
    private(set) var colorByDestination: [Int: Int] = [:]
    // Counters that trigger haptic feedback when they change.
    private(set) var buildFeedback = 0
    private(set) var eraseFeedback = 0
    private(set) var blockedFeedback = 0
    /// Progress (0 to 1) while a saved game is being replayed; nil otherwise.
    private(set) var resumeProgress: Double?

    @ObservationIgnored private var session: GameSession
    @ObservationIgnored private var accumulator = 0.0
    @ObservationIgnored private var draftCells: [GridPoint] = []
    @ObservationIgnored private var lastPanTranslation = CGSize.zero
    @ObservationIgnored private var zoomAtPinchStart: Double?
    @ObservationIgnored private var isDragging = false
    @ObservationIgnored private var isPinching = false
    /// Set when a pinch starts during a stroke: the stroke is dropped, nothing is built.
    @ObservationIgnored private var strokeCancelled = false
    /// A saved game waiting to be replayed by the animation loop.
    @ObservationIgnored private var pendingResume: GameRecord?
    /// Sounds stay silent while a saved game is replayed.
    @ObservationIgnored private var soundsArmed = false
    @ObservationIgnored private var lastSavedStep = 0

    private static let bestScoreKey = "bestScore"

    init() {
        let record = Self.loadSavedGame()
        let seed = record?.seed ?? UInt64.random(in: 1...999_999)
        let rules = record?.rules ?? Difficulty.current.rules
        let terrain = GameMap.generateTerrain(seed: seed)
        let session = GameSession(map: terrain, rules: rules, seed: seed)
        self.session = session
        self.map = session.map
        self.seed = seed
        self.camera = MapCamera(
            worldWidth: Double(terrain.width) * RoadNetwork.cellSize,
            worldHeight: Double(terrain.height) * RoadNetwork.cellSize
        )
        bestScore = UserDefaults.standard.integer(forKey: Self.bestScoreKey)
        if let record, record.steps > 0 || !record.actions.isEmpty {
            pendingResume = record
            resumeProgress = 0
        }
        startSession()
        soundsArmed = pendingResume == nil
    }

    /// Starts a new game on a new random map, with the difficulty chosen in the settings.
    func newGame() {
        let seed = UInt64.random(in: 1...999_999)
        let terrain = GameMap.generateTerrain(seed: seed)
        session = GameSession(map: terrain, rules: Difficulty.current.rules, seed: seed)
        self.seed = seed
        camera = MapCamera(
            worldWidth: Double(terrain.width) * RoadNetwork.cellSize,
            worldHeight: Double(terrain.height) * RoadNetwork.cellSize
        )
        isNewBest = false
        isRunning = true
        pendingResume = nil
        resumeProgress = nil
        soundsArmed = false
        startSession()
        soundsArmed = true
        lastSavedStep = 0
        save()
    }

    func resetBestScore() {
        bestScore = 0
        isNewBest = false
        UserDefaults.standard.set(0, forKey: Self.bestScoreKey)
    }

    // MARK: - Saving

    /// The game in progress, in Application Support (saved by the system with the app's data).
    private static var saveURL: URL? {
        guard let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        return folder.appendingPathComponent("current-game.json")
    }

    private static func loadSavedGame() -> GameRecord? {
        guard let url = saveURL, let data = try? Data(contentsOf: url),
              let record = try? JSONDecoder().decode(GameRecord.self, from: data),
              record.format == GameRecord.currentFormat else { return nil }
        return record
    }

    /// Saves the game in progress (only its seed, rules and actions: see `GameRecord`).
    func save() {
        guard pendingResume == nil, let url = Self.saveURL else { return }
        if session.phase == .over {
            try? FileManager.default.removeItem(at: url)
            return
        }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(session.record)
            try data.write(to: url, options: .atomic)
            lastSavedStep = session.stepCount
        } catch {
            // A failed save only means the game cannot be resumed; the game itself goes on.
        }
    }

    /// Replays the saved game in chunks, letting the screen show the progress.
    private func resume(_ record: GameRecord) async {
        let chunk = 1500
        var target = 0
        while session.stepCount < record.steps && !Task.isCancelled {
            target = min(record.steps, session.stepCount + chunk)
            session.replay(record, upTo: target)
            resumeProgress = record.steps > 0 ? Double(session.stepCount) / Double(record.steps) : 1
            if session.stepCount < target { break }
            // A short pause lets the screen draw the progress between two chunks.
            try? await Task.sleep(for: .milliseconds(1))
        }
        session.replay(record, upTo: record.steps)
        pendingResume = nil
        resumeProgress = nil
        networkChanged()
        refreshGameState()
        snapshot = session.simulation.snapshot()
        lastSavedStep = session.stepCount
        soundsArmed = true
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

    /// Copies the state of the game that the screen shows (buildings, demands, score, day), and
    /// plays the sounds of what changed.
    private func refreshGameState() {
        let previousScore = score
        let previousDay = day
        let previousBuildings = map.houses.count + map.destinations.count
        let wasOverflowing = isOverflowing
        let previousPhase = phase
        if session.map.houses.count != map.houses.count || session.map.destinations.count != map.destinations.count {
            map = session.map
            updateScenery()
            colorByDestination = buildingColors()
        }
        if colorByDestination.isEmpty {
            colorByDestination = buildingColors()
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
        guard soundsArmed else { return }
        let sounds = SoundPlayer.shared
        if phase != previousPhase {
            if phase == .over { sounds.play(.gameOver) }
            if phase == .choosingReward { sounds.play(.reward) }
        }
        if isOverflowing && !wasOverflowing { sounds.play(.alarm) }
        if score > previousScore { sounds.play(.delivery) }
        if day > previousDay { sounds.play(.newDay) }
        if map.houses.count + map.destinations.count > previousBuildings && day == previousDay { sounds.play(.spawn) }
    }

    private func gameEnded() {
        draft = .empty
        draftCells = []
        save()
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

    private func buildingColors() -> [Int: Int] {
        var colors: [Int: Int] = [:]
        for node in session.destinationNodes + session.houseNodes {
            if let color = session.color(ofBuildingNode: node.rawValue) {
                colors[node.rawValue] = color.rawValue
            }
        }
        return colors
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
            if let record = pendingResume {
                await resume(record)
                last = clock.now
                continue
            }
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
                // Saves about every 10 simulated seconds, besides after each action.
                if session.stepCount - lastSavedStep >= 300 { save() }
            }
        }
    }

    // MARK: - Gestures

    func dragChanged(start: CGPoint, location: CGPoint, translation: CGSize, viewSize: CGSize) {
        isDragging = true
        guard !strokeCancelled, !isPinching, pendingResume == nil else { return }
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
                SoundPlayer.shared.play(.erase)
                networkChanged()
                save()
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
                SoundPlayer.shared.play(.build)
                networkChanged()
                save()
            }
        }
        if tool == .build && !strokeCancelled && draft.reason != nil {
            blockedFeedback += 1
            SoundPlayer.shared.play(.blocked)
        }
        draft = .empty
        draftCells = []
        lastPanTranslation = .zero
        if !isPinching { strokeCancelled = false }
    }

    /// A tap on the map: with the Equip tool, opens the choice for the junction under the finger.
    func tapped(at location: CGPoint, viewSize: CGSize) {
        guard tool == .equip, phase == .playing, pendingResume == nil else { return }
        let point = cell(at: location, viewSize: viewSize)
        guard let control = session.junctionControl(at: point) else {
            blockedFeedback += 1
            SoundPlayer.shared.play(.blocked)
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
            SoundPlayer.shared.play(.equip)
            save()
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
        save()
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
    /// Demands waiting for a car, on the whole map (those with a car on its way are not counted).
    var pinsWaiting: Int { destinationStatuses.reduce(0) { $0 + $1.waiting } }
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
