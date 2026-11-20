import SwiftUI
import GameCore
import TrafficEngine

/// The game map: draw roads with a finger, erase them, move and zoom the map.
struct GameView: View {
    @Bindable var model: GameModel
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(SettingsKeys.showCongestion) private var showCongestion = true
    @AppStorage(SettingsKeys.ambientEffects) private var ambientEffects = true
    @AppStorage(SettingsKeys.haptics) private var hapticsEnabled = true
    @AppStorage(HelpKeys.tutorialSeen) private var tutorialSeen = false
    @State private var isSettingsPresented = false
    @State private var isLegendPresented = false
    @State private var isTutorialPresented = false
    /// Set by the legend to open the tutorial once it has closed.
    @State private var wantsTutorial = false
    /// Whether the game was running when a help screen opened (it pauses meanwhile).
    @State private var wasRunningBeforeHelp = false

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                GameCanvas(
                    map: model.map,
                    decor: model.decor,
                    roads: model.roads,
                    roadStyles: model.roadStyles,
                    geometry: model.geometry,
                    draft: model.draft,
                    snapshot: model.snapshot,
                    camera: model.camera,
                    colorByDestination: model.colorByDestination,
                    houseStatuses: model.houseStatuses,
                    destinationStatuses: model.destinationStatuses,
                    overflowPins: GameRules().overflowPins,
                    showCongestion: showCongestion,
                    showGrid: model.tool == .build,
                    ambient: ambientEffects,
                    dayLength: GameRules().dayLength
                )
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 2)
                        .onChanged { value in
                            model.dragChanged(
                                start: value.startLocation,
                                location: value.location,
                                translation: value.translation,
                                viewSize: proxy.size
                            )
                        }
                        .onEnded { _ in
                            model.dragEnded()
                        }
                )
                .simultaneousGesture(
                    MagnifyGesture()
                        .onChanged { value in
                            model.pinchChanged(Double(value.magnification), viewSize: proxy.size)
                        }
                        .onEnded { _ in
                            model.pinchEnded()
                        }
                )
                .onTapGesture(count: 2) {
                    model.resetZoom(viewSize: proxy.size)
                }
                .onTapGesture(count: 1, coordinateSpace: .local) { location in
                    model.tapped(at: location, viewSize: proxy.size)
                }
            }
            .background(GameStyle.background)
            .safeAreaInset(edge: .bottom) {
                bottomPanel
            }
            .navigationTitle("Semaine \(model.week) · jour \(model.dayOfWeek)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        openLegend()
                    } label: {
                        Label("Légende", systemImage: "questionmark.circle")
                    }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        model.isRunning.toggle()
                    } label: {
                        Label(model.isRunning ? "Pause" : "Lecture", systemImage: model.isRunning ? "pause.fill" : "play.fill")
                    }
                    settingsMenu
                }
            }
        }
        .task {
            await model.run()
        }
        .overlay {
            if let progress = model.resumeProgress {
                resumeCard(progress)
            } else if model.phase == .over {
                gameOverCard
            } else if model.phase == .choosingReward {
                rewardCard
            }
        }
        .confirmationDialog("Carrefour", isPresented: $model.isEquipDialogPresented, titleVisibility: .visible) {
            if model.equipTargetControl != .roundabout && model.inventory.roundabouts > 0 {
                Button("Giratoire (\(model.inventory.roundabouts) en stock)") {
                    model.equip(.roundabout)
                }
            }
            if model.equipTargetControl != .trafficLight && model.inventory.trafficLights > 0 {
                Button("Feux (\(model.inventory.trafficLights) en stock)") {
                    model.equip(.trafficLight)
                }
            }
            if model.equipTargetControl != .automatic {
                Button("Revenir à la priorité (rend l'équipement)") {
                    model.equip(.automatic)
                }
            }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text(equipMessage)
        }
        .sensoryFeedback(.success, trigger: model.buildFeedback) { _, _ in hapticsEnabled }
        .sensoryFeedback(.impact(weight: .light), trigger: model.eraseFeedback) { _, _ in hapticsEnabled }
        .sensoryFeedback(.warning, trigger: model.blockedFeedback) { _, _ in hapticsEnabled }
        .onChange(of: scenePhase) {
            if scenePhase != .active {
                model.save()
            }
        }
        .sheet(isPresented: $isSettingsPresented) {
            SettingsView(model: model)
        }
        .sheet(isPresented: $isLegendPresented, onDismiss: { legendClosed() }) {
            LegendView(wantsTutorial: $wantsTutorial)
        }
        .sheet(isPresented: $isTutorialPresented, onDismiss: { tutorialClosed() }) {
            TutorialView()
        }
        .onAppear {
            if !tutorialSeen {
                openTutorial()
            }
        }
    }

    // MARK: Help

    private func pauseForHelp() {
        wasRunningBeforeHelp = model.isRunning
        model.isRunning = false
    }

    private func resumeAfterHelp() {
        if wasRunningBeforeHelp {
            model.isRunning = true
        }
        wasRunningBeforeHelp = false
    }

    private func openLegend() {
        pauseForHelp()
        isLegendPresented = true
    }

    private func openTutorial() {
        pauseForHelp()
        isTutorialPresented = true
    }

    private func legendClosed() {
        if wantsTutorial {
            // The game stays paused: the tutorial follows the legend.
            wantsTutorial = false
            isTutorialPresented = true
        } else {
            resumeAfterHelp()
        }
    }

    private func tutorialClosed() {
        tutorialSeen = true
        resumeAfterHelp()
    }

    private var bottomPanel: some View {
        VStack(spacing: 8) {
            if let text = model.draftText {
                Text(text)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Picker("Outil", selection: $model.tool) {
                ForEach(MapTool.allCases) { tool in
                    Text(tool.title).tag(tool)
                }
            }
            .pickerStyle(.segmented)
            if model.tool == .build && model.inventory.motorwayTiles > 0 {
                Toggle("Autoroute (\(model.inventory.motorwayTiles) tronçons)", isOn: $model.buildsMotorway)
                    .font(.subheadline)
            }
            if model.tool == .equip {
                Text("Touche un carrefour (trois routes ou plus) pour l'équiper.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if !inventoryText.isEmpty {
                Text(inventoryText)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 14) {
                Label("S\(model.week) · J\(model.dayOfWeek)", systemImage: "calendar")
                Label("\(model.score)", systemImage: "star.fill")
                Label("\(model.stock)", systemImage: "road.lanes")
                Label("\(model.vehicleCount)", systemImage: "car.fill")
                Label("\(model.pinsWaiting)", systemImage: "mappin")
                    .foregroundStyle(model.isOverflowing ? Color.red : Color.primary)
            }
            .font(.callout.monospacedDigit())
            .labelStyle(.titleAndIcon)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Semaine \(model.week), jour \(model.dayOfWeek), \(model.score) livraisons, \(model.stock) tronçons restants, \(model.vehicleCount) voitures, \(model.pinsWaiting) demandes en attente")
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private var gameOverCard: some View {
        VStack(spacing: 12) {
            Text("Partie terminée")
                .font(.title2.bold())
            Text("Une destination a attendu trop longtemps.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Text("\(model.score) livraison\(model.score > 1 ? "s" : "")")
                .font(.largeTitle.bold().monospacedDigit())
            Text(recordText)
                .font(.headline)
                .foregroundStyle(model.isNewBest ? Color.orange : Color.secondary)
            Text("Semaine \(model.week), jour \(model.dayOfWeek) · carte n° \(model.seed)")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button {
                model.newGame()
            } label: {
                Text("Nouvelle partie")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(24)
        .frame(maxWidth: 340)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
        .shadow(radius: 12)
        .padding()
    }

    private func resumeCard(_ progress: Double) -> some View {
        VStack(spacing: 12) {
            Text("Reprise de la partie")
                .font(.headline)
            ProgressView(value: progress)
            Text("La partie est rejouée en accéléré jusqu'à l'endroit où tu l'avais laissée.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: 320)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
        .shadow(radius: 12)
        .padding()
    }

    private var rewardCard: some View {
        VStack(spacing: 14) {
            Text("Semaine \(model.week)")
                .font(.title2.bold())
            Text("Tu reçois \(GameRules().weeklyStock) tronçons. Choisis aussi une récompense :")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            ForEach(Array(model.offeredRewards.enumerated()), id: \.offset) { index, reward in
                Button {
                    model.chooseReward(index)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(reward.title)
                            .font(.headline)
                        Text(reward.detail)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(.background, in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(24)
        .frame(maxWidth: 360)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
        .shadow(radius: 12)
        .padding()
    }

    /// Equipment owned, apart from the street tiles shown below.
    private var inventoryText: String {
        let inventory = model.inventory
        var parts: [String] = []
        if inventory.motorwayTiles > 0 { parts.append("autoroute \(inventory.motorwayTiles)") }
        if inventory.bridges > 0 { parts.append("ponts \(inventory.bridges)") }
        if inventory.tunnels > 0 { parts.append("tunnels \(inventory.tunnels)") }
        if inventory.roundabouts > 0 { parts.append("giratoires \(inventory.roundabouts)") }
        if inventory.trafficLights > 0 { parts.append("feux \(inventory.trafficLights)") }
        return parts.isEmpty ? "" : "En stock : " + parts.joined(separator: " · ")
    }

    private var equipMessage: String {
        switch model.equipTargetControl {
        case .roundabout: return "Ce carrefour a un giratoire."
        case .trafficLight: return "Ce carrefour a des feux."
        default: return "Ce carrefour suit les règles de priorité."
        }
    }

    private var recordText: String {
        model.isNewBest ? "Nouveau record !" : "Record : \(model.bestScore)"
    }

    private var settingsMenu: some View {
        Menu {
            Button {
                model.newGame()
            } label: {
                Label("Nouvelle partie", systemImage: "map")
            }
            Picker("Vitesse", selection: $model.speed) {
                Text("×1").tag(1.0)
                Text("×2").tag(2.0)
                Text("×4").tag(4.0)
            }
            Toggle("Afficher les bouchons", isOn: $showCongestion)
            Button {
                openLegend()
            } label: {
                Label("Légende", systemImage: "questionmark.circle")
            }
            Button {
                openTutorial()
            } label: {
                Label("Tutoriel", systemImage: "graduationcap")
            }
            Button {
                isSettingsPresented = true
            } label: {
                Label("Réglages…", systemImage: "gearshape")
            }
        } label: {
            Label("Réglages", systemImage: "slider.horizontal.3")
        }
    }
}
