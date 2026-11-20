import SwiftUI

@main
struct TrafficSimulationApp: App {
    @State private var game = GameModel()
    @State private var bench = BenchModel()

    var body: some Scene {
        WindowGroup {
            TabView {
                Tab("Carte", systemImage: "map") {
                    GameView(model: game)
                }
                Tab("Banc d'essai", systemImage: "gauge.with.dots.needle.33percent") {
                    BenchView(model: bench)
                }
            }
        }
    }
}
