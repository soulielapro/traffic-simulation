import SwiftUI
import TrafficEngine

/// Test bench of the traffic engine: the map on one side, the settings and measures on the
/// other (side by side on iPad, one above the other on iPhone).
struct BenchView: View {
    @Bindable var model: BenchModel
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        NavigationStack {
            Group {
                if sizeClass == .regular {
                    HStack(spacing: 0) {
                        ScrollView {
                            ControlsPanel(model: model)
                                .padding()
                        }
                        .frame(width: 360)
                        Divider()
                        map
                    }
                } else {
                    VStack(spacing: 0) {
                        map
                        Divider()
                        ScrollView {
                            ControlsPanel(model: model)
                                .padding()
                        }
                        .frame(maxHeight: 340)
                    }
                }
            }
            .navigationTitle("Banc d'essai")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        model.rebuild()
                    } label: {
                        Label("Recommencer", systemImage: "arrow.counterclockwise")
                    }
                    Button {
                        model.stepOnce()
                    } label: {
                        Label("Avancer d'une seconde", systemImage: "forward.frame")
                    }
                    .disabled(model.isRunning)
                    Button {
                        model.isRunning.toggle()
                    } label: {
                        Label(model.isRunning ? "Pause" : "Lecture", systemImage: model.isRunning ? "pause.fill" : "play.fill")
                    }
                }
            }
        }
        .task {
            await model.run()
        }
    }

    private var map: some View {
        TrafficCanvas(geometry: model.geometry, snapshot: model.snapshot, colorsBySpeed: model.colorsBySpeed)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.secondarySystemBackground))
    }
}
