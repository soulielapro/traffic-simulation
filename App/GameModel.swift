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

    /// SF Symbol of the tool button.
    var symbol: String {
        switch self {
        case .build: return "pencil"
        case .erase: return "eraser"
        case .equip: return "hand.tap"
        case .move: return "arrow.up.and.down.and.arrow.left.and.right"
        }
    }
}

/// What the player owns, shown as tiles in the bottom bar.
enum InventoryItem: CaseIterable, Identifiable {
    case street
    case bridge
    case tunnel
    case motorway
    case roundabout
    case trafficLight

    var id: Self { self }

    var title: String {
        switch self {
        case .street: return "Routes"
        case .bridge: return "Ponts"
        case .tunnel: return "Tunnels"
        case .motorway: return "Autoroutes"
        case .roundabout: return "Giratoires"
        case .trafficLight: return "Feux"
        }
    }

    /// The piece of map drawn on the tile, as in the legend.
    var picture: LegendPicture {
        switch self {
        case .street: return .street
        case .bridge: return .bridge
        case .tunnel: return .tunnel
        case .motorway: return .motorway
        case .roundabout: return .roundabout
        case .trafficLight: return .trafficLight
        }
    }
}

extension MapKind {
    var title: String {
        switch self {
        case .river: return "Rivière"
        case .coast: return "Côte"
        case .bay: return "Baie"
        case .lakes: return "Lacs"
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
            rules.pinsPerMinutePerHouse *= 0.75
            rules.overflowDelay = 90
            rules.startingStock = 45
        case .normal:
            break
        case .hard:
            rules.pinsPerMinutePerHouse *= 1.3
            rules.overflowDelay = 45
            rules.startingStock = 30
            rules.dailyStock = 6
        }
        return rules
    }

    static var current: Difficulty {
        Difficulty(rawValue: UserDefaults.standard.string(forKey: storageKey) ?? "") ?? .normal
    }
}

extension Reward {
    var title: String {
        switch self {
        case .roadTiles(let count): return "\(count) tronçons"
        case .roundabouts(let count): return count > 1 ? "\(count) giratoires" : "1 giratoire"
        case .trafficLights(let count): return count > 1 ? "\(count) feux" : "1 feu"
        case .bridges(let count): return count > 1 ? "\(count) ponts" : "1 pont"
        case .tunnels(let count): return count > 1 ? "\(count) tunnels" : "1 tunnel"
        case .motorway(let count): return count > 1 ? "\(count) autoroutes" : "1 autoroute"
        }
    }

    var detail: String {
        switch self {
        case .roadTiles: return "Des routes en plus pour agrandir le réseau."
        case .roundabouts: return "À poser sur un carrefour : passage fluide, peu d'arrêts."
        case .trafficLights: return "À poser sur un carrefour : alternance par phases, utile quand le trafic est dense."
        case .bridges: return "Pour franchir l'eau en ligne droite, jusqu'à \(RoadPlanner.maxBridgeCells) cases."
        case .tunnels: return "Pour traverser une colline, en tournant si besoin, jusqu'à \(RoadPlanner.maxTunnelCells) cases."
        case .motorway: return "Une voie rapide surélevée à 90 km/h, droite ou un peu courbe, qui passe au-dessus de tout entre deux cases (3 à 10 cases d'écart)."
        }
    }

    /// The tile of the bottom bar where this reward goes.
    var item: InventoryItem {
        switch self {
        case .roadTiles: return .street
        case .roundabouts: return .roundabout
        case .trafficLights: return .trafficLight
        case .bridges: return .bridge
        case .tunnels: return .tunnel
        case .motorway: return .motorway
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
    /// Build tool: a stroke makes a raised motorway instead of streets.
    var buildsMotorway = false
    /// Junction chosen with the Equip tool, waiting for the player's choice.
    var isEquipDialogPresented = false

    private(set) var map: GameMap
    private(set) var seed: UInt64
    private(set) var decor = MapDecor.empty
    private(set) var snapshot: SimulationSnapshot?
    /// Shapes of the roads, and where the cars are drawn on them.
    private(set) var roadGeometry = RoadGeometry.empty
    /// Grows whenever something of the still part of the map changes (scenery, roads,
    /// buildings, roundabouts, open area): the map redraws that layer only then.
    private(set) var groundVersion = 0
    /// Junctions with a roundabout (drawn with the still part of the map).
    private(set) var roundabouts: [GridPoint] = []
    /// Glints on the water, away from the bridges.
    private(set) var glints: [MapDecor.Glint] = []
    /// Low Power Mode or a hot device: 20 frames a second and no ambience.
    private(set) var lowPower = false
    /// False while the app is not on screen (in the background, or the app switcher): the loop
    /// then sleeps.
    @ObservationIgnored var isActive = true
    private(set) var inventory = Inventory()
    private(set) var offeredRewards: [Reward] = []
    /// The tile that just received a reward: it stands out for a few seconds.
    private(set) var highlightedItem: InventoryItem?
    private(set) var equipTarget: GridPoint?
    private(set) var equipTargetControl: JunctionControl?
    private(set) var draft = RoadPlan.empty
    /// The motorway being drawn, while the finger moves.
    private(set) var motorwayDraft: MotorwayPlan?
    private(set) var stock = 0
    private(set) var houseStatuses: [HouseStatus] = []
    private(set) var destinationStatuses: [DestinationStatus] = []
    private(set) var score = 0
    private(set) var day = 1
    private(set) var week = 1
    private(set) var dayOfWeek = 1
    /// How far the current week has gone, from 0 to 1 (the week clock).
    private(set) var weekProgress = 0.0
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
    /// Points crossed by the finger while drawing a motorway, in metres: they set its bend.
    @ObservationIgnored private var motorwayTrace: [(x: Double, y: Double)] = []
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
        var camera = MapCamera(
            worldWidth: Double(terrain.width) * RoadNetwork.cellSize,
            worldHeight: Double(terrain.height) * RoadNetwork.cellSize
        )
        camera.setFocus(area: session.map.playArea)
        self.camera = camera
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
        camera.setFocus(area: session.map.playArea)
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
        camera.setFocus(area: map.playArea)
        lastSavedStep = session.stepCount
        soundsArmed = true
    }

    private func startSession() {
        map = session.map
        decor = MapDecor.make(map: map, seed: seed)
        accumulator = 0
        draft = .empty
        draftCells = []
        motorwayDraft = nil
        motorwayTrace = []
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
        if session.map.houses.count != map.houses.count || session.map.destinations.count != map.destinations.count
            || session.map.playArea != map.playArea {
            // A new week opens more of the map: the view widens to show it all (not while a
            // saved game is replayed: the view is set once it is done).
            if session.map.playArea != map.playArea && pendingResume == nil {
                camera.setFocus(area: session.map.playArea)
            }
            map = session.map
            updateScenery()
            colorByDestination = buildingColors()
        }
        if colorByDestination.isEmpty {
            colorByDestination = buildingColors()
        }
        // Each property is set only when it changes: setting an observed property, even to the
        // same value, makes SwiftUI evaluate again the views that read it.
        let houses = session.houseStatuses
        if houses != houseStatuses { houseStatuses = houses }
        let destinations = session.destinationStatuses
        if destinations != destinationStatuses { destinationStatuses = destinations }
        if session.stock != stock { stock = session.stock }
        if session.inventory != inventory { inventory = session.inventory }
        if session.offeredRewards != offeredRewards { offeredRewards = session.offeredRewards }
        if inventory.motorways == 0 && buildsMotorway { buildsMotorway = false }
        if session.score != score { score = session.score }
        if session.day != day { day = session.day }
        if session.week != week { week = session.week }
        if session.dayOfWeek != dayOfWeek { dayOfWeek = session.dayOfWeek }
        // The week clock moves in steps of 1/500 of a week (about 1.7 s at normal speed).
        let days = session.time / max(session.rules.dayLength, 1)
        let progress = (days.truncatingRemainder(dividingBy: 7) / 7 * 500).rounded() / 500
        if progress != weekProgress { weekProgress = progress }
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
        motorwayDraft = nil
        motorwayTrace = []
        save()
        if score > bestScore {
            bestScore = score
            isNewBest = true
            UserDefaults.standard.set(score, forKey: Self.bestScoreKey)
        }
    }

    private func networkChanged() {
        roundabouts = session.simulation.network.nodes
            .filter { $0.control == .roundabout && $0.outgoing.count >= 3 }
            .map(\.point)
            .sorted()
        var buildings = Set(session.map.houses.map(\.point))
        for destination in session.map.destinations {
            buildings.insert(destination.point)
        }
        roadGeometry = RoadGeometry(
            network: session.simulation.network,
            crossings: session.crossings,
            motorways: session.motorways,
            terrain: session.map.terrain,
            buildings: buildings
        )
        stock = session.stock
        inventory = session.inventory
        updateScenery()
    }

    /// Hides the trees under the streets and the buildings (the motorways pass above them).
    private func updateScenery() {
        var buildings = Set<GridPoint>()
        for house in map.houses { buildings.insert(house.point) }
        for destination in map.destinations { buildings.formUnion(destination.cells) }
        decor.updateTrees(roads: roadGeometry.streetSegments, buildings: buildings)
        let bridges = session.crossings.filter { $0.kind == .bridge }.flatMap(\.segments)
        glints = decor.glints(awayFrom: bridges)
        groundVersion &+= 1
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

    /// Animation loop. The simulation advances in fixed steps of 1/30 s, so the screen is
    /// refreshed at most 30 times a second (20 in Low Power Mode or when the device is hot),
    /// whatever the display can do. While nothing moves (paused, reward to choose, game over,
    /// app not on screen), the loop only wakes 4 times a second to see whether that changed,
    /// and touches nothing that the screen observes.
    func run() async {
        let clock = ContinuousClock()
        var last = clock.now
        var powerCheck = clock.now
        while !Task.isCancelled {
            let idle = pendingResume == nil && (!isRunning || session.phase != .playing || !isActive)
            let frame: Duration = idle ? .milliseconds(250) : (lowPower ? .milliseconds(50) : .milliseconds(33))
            try? await Task.sleep(for: frame)
            let now = clock.now
            let elapsed = now - last
            last = now
            if now - powerCheck > .seconds(2) {
                powerCheck = now
                let info = ProcessInfo.processInfo
                let saving = info.isLowPowerModeEnabled || info.thermalState == .serious || info.thermalState == .critical
                if saving != lowPower { lowPower = saving }
            }
            if let record = pendingResume {
                await resume(record)
                last = clock.now
                continue
            }
            guard isRunning, isActive, session.phase == .playing else { continue }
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
                // Saves about every 30 simulated seconds, besides after each action and when
                // the app leaves the screen.
                if session.stepCount - lastSavedStep >= 900 { save() }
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
        case .build where buildsMotorway:
            // A motorway goes from the cell where the finger started to the cell under it; the
            // farthest point of the stroke from the straight line sets its bulge.
            let first = cell(at: start, viewSize: viewSize)
            let current = cell(at: location, viewSize: viewSize)
            motorwayTrace.append(camera.toWorld(Double(location.x), Double(location.y), viewWidth: Double(viewSize.width), viewHeight: Double(viewSize.height)))
            motorwayDraft = session.planMotorway(from: first, to: current, bend: bend(from: first, to: current))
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
            if let segment = session.road(near: world.x, world.y, radius: radius),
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

    /// Bulge of a motorway from `start` to `end`, in cells, from the farthest point of the
    /// stroke from the straight line between their centres, on the side of (dy, -dx) as in
    /// `Motorway`.
    private func bend(from start: GridPoint, to end: GridPoint) -> Double {
        let a = RoadNetwork.worldPosition(of: start)
        let b = RoadNetwork.worldPosition(of: end)
        let dx = b.x - a.x
        let dy = b.y - a.y
        let length = (dx * dx + dy * dy).squareRoot()
        guard length > 1 else { return 0 }
        var farthest = 0.0
        for trace in motorwayTrace {
            // Only the points between the two ends, along the line.
            let along = ((trace.x - a.x) * dx + (trace.y - a.y) * dy) / (length * length)
            guard along > 0.1 && along < 0.9 else { continue }
            let offset = ((trace.x - a.x) * dy - (trace.y - a.y) * dx) / length
            if abs(offset) > abs(farthest) { farthest = offset }
        }
        return farthest / RoadNetwork.cellSize
    }

    func dragEnded() {
        isDragging = false
        if tool == .build && buildsMotorway {
            if !strokeCancelled, let plan = motorwayDraft {
                if plan.isBuildable && session.build(plan.motorway) {
                    buildFeedback += 1
                    SoundPlayer.shared.play(.build)
                    networkChanged()
                    save()
                } else if plan.motorway.a != plan.motorway.b {
                    blockedFeedback += 1
                    SoundPlayer.shared.play(.blocked)
                }
            }
            motorwayDraft = nil
            motorwayTrace = []
        }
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
            roundabouts = session.simulation.network.nodes
                .filter { $0.control == .roundabout && $0.outgoing.count >= 3 }
                .map(\.point)
                .sorted()
            groundVersion &+= 1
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
        let item = offeredRewards.indices.contains(index) ? offeredRewards[index].item : nil
        session.chooseReward(index)
        if let item {
            highlightedItem = item
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(4))
                if self?.highlightedItem == item { self?.highlightedItem = nil }
            }
        }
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
            motorwayDraft = nil
            motorwayTrace = []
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

    // MARK: - Inventory bar

    func count(of item: InventoryItem) -> Int {
        switch item {
        case .street: return stock
        case .bridge: return inventory.bridges
        case .tunnel: return inventory.tunnels
        case .motorway: return inventory.motorways
        case .roundabout: return inventory.roundabouts
        case .trafficLight: return inventory.trafficLights
        }
    }

    /// True when the item's tile is the current way of building or equipping.
    func isSelected(_ item: InventoryItem) -> Bool {
        switch item {
        case .street: return tool == .build && !buildsMotorway
        case .motorway: return tool == .build && buildsMotorway
        case .roundabout, .trafficLight: return tool == .equip
        case .bridge, .tunnel: return false
        }
    }

    /// A tap on a tile: streets (bridges and tunnels come with them) or motorways with the
    /// Build tool, junction equipment with the Equip tool.
    func select(_ item: InventoryItem) {
        switch item {
        case .street, .bridge, .tunnel:
            tool = .build
            buildsMotorway = false
        case .motorway:
            guard inventory.motorways > 0 else { return }
            buildsMotorway = !(tool == .build && buildsMotorway)
            tool = .build
        case .roundabout, .trafficLight:
            tool = .equip
            buildsMotorway = false
        }
    }

    func select(_ newTool: MapTool) {
        tool = newTool
        if newTool != .build { buildsMotorway = false }
    }

    // MARK: - Texts

    var vehicleCount: Int { snapshot?.vehicles.count ?? 0 }
    /// Demands not yet served, all destinations together.
    /// Demands waiting for a car, on the whole map (those with a car on its way are not counted).
    var pinsWaiting: Int { destinationStatuses.reduce(0) { $0 + $1.waiting } }
    /// True while a destination overflows (its countdown is running).
    var isOverflowing: Bool { destinationStatuses.contains { $0.overflowProgress != nil } }

    var draftText: String? {
        guard tool == .build else { return nil }
        if let plan = motorwayDraft {
            let span = plan.motorway.span
            var text = "Autoroute de \(String(format: "%.1f", span)) cases"
            switch plan.reason {
            case .motorwayLength: text += " · de 3 à 10 cases d'écart"
            case .terrain: text += " · chaque bout doit être sur la terre"
            case .building: text += " · pas sur un bâtiment"
            case .outsideMap: text += " · hors de la zone ouverte"
            case .alreadyBuilt: text += " · elle existe déjà"
            case .noStock: text += " · plus d'autoroute en stock"
            default: break
            }
            return text
        }
        guard !draft.segments.isEmpty || draft.reason != nil else { return nil }
        var text = "\(draft.cost) tronçon\(draft.cost > 1 ? "s" : "")"
        switch draft.reason {
        case .terrain: text += " · il faut un pont ou un tunnel"
        case .building: text += " · un bâtiment n'a qu'un accès (l'entrée, pour une destination)"
        case .crossing: text += " · croisement de diagonales impossible"
        case .noStock: text += " · plus de tronçons"
        case .outsideMap: text += " · hors de la zone ouverte"
        case .crookedCrossing: text += " · un pont va tout droit, un tunnel ne revient pas sur lui-même"
        case .crossingTooLong: text += " · trop long (pont \(RoadPlanner.maxBridgeCells) cases, tunnel \(RoadPlanner.maxTunnelCells) au plus)"
        case .unfinishedCrossing: text += " · termine le pont ou le tunnel sur la terre"
        case .motorwayLength, .alreadyBuilt: break
        case nil: break
        }
        if draft.bridgesUsed > 0 { text += " · \(draft.bridgesUsed) pont\(draft.bridgesUsed > 1 ? "s" : "")" }
        if draft.tunnelsUsed > 0 { text += " · \(draft.tunnelsUsed) tunnel\(draft.tunnelsUsed > 1 ? "s" : "")" }
        return text
    }
}

extension MapCamera {
    /// Fits the view to an area of cells, leaving room for the controls drawn over the map:
    /// the score and week clock at the top, the tool buttons on the right.
    mutating func setFocus(area: CellRect) {
        setMargins(top: 66, left: 10, bottom: 10, right: 76)
        let cell = RoadNetwork.cellSize
        setFocus(
            minX: Double(area.minX) * cell,
            minY: Double(area.minY) * cell,
            width: Double(area.width) * cell,
            height: Double(area.height) * cell
        )
    }
}
