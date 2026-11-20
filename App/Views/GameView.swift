import SwiftUI
import GameCore

/// The game map: draw roads with a finger, erase them, move and zoom the map.
struct GameView: View {
    @Bindable var model: GameModel

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                GameCanvas(
                    map: model.map,
                    waterCells: model.waterCells,
                    mountainCells: model.mountainCells,
                    roads: model.roads,
                    geometry: model.geometry,
                    draft: model.draft,
                    snapshot: model.snapshot,
                    camera: model.camera,
                    colorByDestination: model.colorByDestination,
                    houseStatuses: model.houseStatuses,
                    destinationStatuses: model.destinationStatuses,
                    overflowPins: GameRules().overflowPins,
                    showCongestion: model.showCongestion,
                    showGrid: model.tool == .build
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
            }
            .background(GameStyle.background)
            .safeAreaInset(edge: .bottom) {
                bottomPanel
            }
            .navigationTitle("Semaine \(model.week) · jour \(model.dayOfWeek)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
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
            if model.phase == .over {
                gameOverCard
            }
        }
        .sensoryFeedback(.success, trigger: model.buildFeedback)
        .sensoryFeedback(.impact(weight: .light), trigger: model.eraseFeedback)
        .sensoryFeedback(.warning, trigger: model.blockedFeedback)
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
            HStack(spacing: 14) {
                Label("\(model.score)", systemImage: "star.fill")
                Label("\(model.stock)", systemImage: "road.lanes")
                Label("\(model.vehicleCount)", systemImage: "car.fill")
                Label("\(model.pinsTotal)", systemImage: "mappin")
                    .foregroundStyle(model.isOverflowing ? Color.red : Color.primary)
            }
            .font(.callout.monospacedDigit())
            .labelStyle(.titleAndIcon)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(model.score) livraisons, \(model.stock) tronçons restants, \(model.vehicleCount) voitures, \(model.pinsTotal) demandes en attente")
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
            Toggle("Afficher les bouchons", isOn: $model.showCongestion)
        } label: {
            Label("Réglages", systemImage: "slider.horizontal.3")
        }
    }
}
