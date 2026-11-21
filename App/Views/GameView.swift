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
                    model: model,
                    showCongestion: showCongestion,
                    showGrid: model.tool == .build,
                    ambient: ambientEffects && !model.lowPower,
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
            .overlay(alignment: .topTrailing) {
                scoreBadge
            }
            .overlay(alignment: .trailing) {
                toolRail
            }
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
            // Off screen, the loop sleeps; the game is saved.
            model.isActive = scenePhase == .active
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

    /// Score, demands waiting and the week clock, at the top right of the map.
    private var scoreBadge: some View {
        HStack(spacing: 12) {
            Label("\(model.score)", systemImage: "star.fill")
            Label("\(model.pinsWaiting)", systemImage: "mappin")
                .foregroundStyle(model.isOverflowing ? Color.red : Color.primary)
            WeekClock(progress: model.weekProgress, dayOfWeek: model.dayOfWeek, week: model.week)
        }
        .font(.callout.monospacedDigit().bold())
        .labelStyle(.titleAndIcon)
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .padding(.vertical, 5)
        .background(.regularMaterial, in: Capsule())
        .padding(10)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(model.score) livraisons, \(model.pinsWaiting) demandes en attente, semaine \(model.week), jour \(model.dayOfWeek)")
    }

    /// The four tools, one above the other on the right of the map.
    private var toolRail: some View {
        VStack(spacing: 8) {
            ForEach(MapTool.allCases) { tool in
                Button {
                    model.select(tool)
                } label: {
                    Image(systemName: tool.symbol)
                        .font(.title3)
                        .frame(width: 46, height: 46)
                        .foregroundStyle(model.tool == tool ? Color.white : Color.primary)
                        .background(model.tool == tool ? Color.accentColor : Color.clear, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tool.title)
                .accessibilityAddTraits(model.tool == tool ? .isSelected : [])
            }
        }
        .padding(6)
        .background(.regularMaterial, in: Capsule())
        .padding(.trailing, 10)
    }

    /// What the stroke would build or a hint, then the tiles of everything the player owns.
    private var bottomPanel: some View {
        VStack(spacing: 6) {
            if let text = model.draftText {
                Text(text)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else if let hint {
                Text(hint)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(InventoryItem.allCases) { item in
                            InventoryTile(
                                item: item,
                                count: model.count(of: item),
                                isSelected: model.isSelected(item),
                                isHighlighted: model.highlightedItem == item
                            ) {
                                model.select(item)
                            }
                            .id(item)
                        }
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                }
                // The tile that just received a reward comes into view.
                .onChange(of: model.highlightedItem) {
                    if let item = model.highlightedItem {
                        withAnimation { proxy.scrollTo(item, anchor: .center) }
                    }
                }
            }
        }
        .padding(.vertical, 8)
        .background(.bar)
    }

    /// A short help line for the current tool.
    private var hint: String? {
        switch model.tool {
        case .build where model.buildsMotorway:
            return "Autoroute : glisse d'une case à une autre, de 3 à 10 cases plus loin ; courbe le geste pour la courber."
        case .equip:
            return "Touche un carrefour (trois routes ou plus) pour l'équiper."
        case .erase:
            return "Glisse sur une route pour l'effacer."
        default:
            return nil
        }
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
            Text("Semaine \(model.week), jour \(model.dayOfWeek) · \(model.map.kind.title), carte n° \(model.seed)")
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
            Text("La carte s'agrandit et tu reçois \(GameRules().weeklyStock) tronçons.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Text("Prends une seule récompense parmi ces deux :")
                .font(.subheadline.bold())
                .multilineTextAlignment(.center)
            ForEach(Array(model.offeredRewards.enumerated()), id: \.offset) { index, reward in
                Button {
                    model.chooseReward(index)
                } label: {
                    HStack(spacing: 12) {
                        MapPictureView(picture: reward.item.picture)
                            .frame(width: 58, height: 40)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(reward.title)
                                .font(.headline)
                            Text(reward.detail)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.leading)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Text("Prendre")
                            .font(.subheadline.bold())
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.accentColor, in: Capsule())
                    }
                    .padding(12)
                    .background(.background, in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Prendre \(reward.title)")
                if index == 0 && model.offeredRewards.count > 1 {
                    Text("ou")
                        .font(.footnote.bold())
                        .foregroundStyle(.secondary)
                }
            }
            Text("Elle s'ajoute à la tuile du même nom, en bas de l'écran. Les propositions dépendent de ta carte : un tunnel seulement si une colline sépare des maisons de leur destination, un pont seulement s'il y a de l'eau entre elles.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: 360)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
        .shadow(radius: 12)
        .padding()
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

/// A tile of the bottom bar: the piece of map, the number owned, the name. Tapping it chooses
/// that way of building or equipping.
struct InventoryTile: View {
    let item: InventoryItem
    let count: Int
    let isSelected: Bool
    /// Just received a reward: a yellow glow, a little larger.
    var isHighlighted = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                MapPictureView(picture: item.picture)
                    .frame(width: 58, height: 40)
                    .overlay {
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(isHighlighted ? Color.yellow : (isSelected ? Color.accentColor : Color.clear), lineWidth: 3)
                    }
                    .shadow(color: isHighlighted ? Color.yellow.opacity(0.9) : Color.clear, radius: isHighlighted ? 8 : 0)
                    .overlay(alignment: .topTrailing) {
                        Text("\(count)")
                            .font(.caption2.bold().monospacedDigit())
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(count > 0 ? Color.accentColor : Color.gray, in: Capsule())
                            .offset(x: 8, y: -8)
                    }
                Text(item.title)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .opacity(count > 0 ? 1 : 0.45)
            .scaleEffect(isHighlighted ? 1.12 : 1)
            .animation(.spring(duration: 0.4), value: isHighlighted)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(item.title) : \(count)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The week as a clock: an arc that fills up day after day until the next reward, the day of
/// the week in the middle and the week number below it.
struct WeekClock: View {
    let progress: Double
    let dayOfWeek: Int
    let week: Int

    private static let days = ["LUN", "MAR", "MER", "JEU", "VEN", "SAM", "DIM"]

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.secondary.opacity(0.25), lineWidth: 4)
            Circle()
                .trim(from: 0, to: min(max(progress, 0), 1))
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
            ForEach(0..<7, id: \.self) { index in
                Capsule()
                    .fill(Color.secondary.opacity(0.6))
                    .frame(width: 1.5, height: 4)
                    .offset(y: -19)
                    .rotationEffect(.degrees(Double(index) / 7 * 360))
            }
            VStack(spacing: -1) {
                Text(Self.days[min(max(dayOfWeek, 1), 7) - 1])
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                Text("S\(week)")
                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 42, height: 42)
    }
}
