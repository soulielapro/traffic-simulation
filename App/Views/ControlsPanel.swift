import SwiftUI
import TrafficEngine

/// Choice of experiment, its settings, the playback speed and the live measures.
struct ControlsPanel: View {
    @Bindable var model: BenchModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Picker("Expérience", selection: $model.scenario) {
                ForEach(BenchScenario.allCases) { scenario in
                    Text(scenario.title).tag(scenario)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: model.scenario) {
                model.rebuild()
            }

            Text(model.scenario.explanation)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            switch model.scenario {
            case .ring:
                ringSettings
            case .crossroads:
                crossroadsSettings
            case .town:
                townSettings
            }

            Toggle("Conducteurs imparfaits", isOn: $model.driverNoise)
                .onChange(of: model.driverNoise) {
                    model.rebuild()
                }

            VStack(alignment: .leading, spacing: 6) {
                Text("Vitesse de la simulation")
                    .font(.subheadline)
                Picker("Vitesse de la simulation", selection: $model.speed) {
                    Text("×1").tag(1.0)
                    Text("×2").tag(2.0)
                    Text("×4").tag(4.0)
                    Text("×8").tag(8.0)
                }
                .pickerStyle(.segmented)
            }

            StatisticsView(snapshot: model.snapshot)

            Text(model.versionText)
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }

    private var ringSettings: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Voitures sur l'anneau : \(Int(model.ringVehicleCount)) (\(Int(model.ringVehicleCount / 2)) par km)")
                .font(.subheadline)
            Slider(value: $model.ringVehicleCount, in: 20...220, step: 10, onEditingChanged: { editing in
                if !editing {
                    model.rebuild()
                }
            })
        }
    }

    private var crossroadsSettings: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Type de carrefour", selection: $model.crossroadsControl) {
                ForEach(CrossroadsControl.allCases) { control in
                    Text(control.title).tag(control)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: model.crossroadsControl) {
                model.rebuild()
            }
            Text("Demande : \(Int(model.crossroadsDemand)) véhicules/h par branche (\(Int(model.crossroadsDemand * 4)) au total)")
                .font(.subheadline)
            Slider(value: $model.crossroadsDemand, in: 100...900, step: 50)
                .onChange(of: model.crossroadsDemand) {
                    model.applyDemand()
                }
        }
    }

    private var townSettings: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Demande : \(Int(model.townDemand)) véhicules/h par maison")
                .font(.subheadline)
            Slider(value: $model.townDemand, in: 60...900, step: 30)
                .onChange(of: model.townDemand) {
                    model.applyDemand()
                }
        }
    }
}

/// Live measures of the running simulation.
struct StatisticsView: View {
    let snapshot: SimulationSnapshot?

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
            row("Temps simulé", timeText)
            row("Véhicules", "\(snapshot?.vehicles.count ?? 0)")
            row("Vitesse moyenne", "\(Int(((snapshot?.meanSpeed ?? 0) * 3.6).rounded())) km/h")
            row("À l'arrêt", "\(snapshot?.stoppedVehicles ?? 0)")
            row("Arrivés", "\(snapshot?.statistics.arrivals ?? 0)")
            row("Trajet moyen", travelText)
            row("Départs en attente", "\(snapshot?.pendingTrips ?? 0)")
            row("Corrections de sécurité", "\(snapshot?.statistics.safetyInterventions ?? 0)")
        }
        .font(.callout.monospacedDigit())
    }

    private func row(_ title: String, _ value: String) -> some View {
        GridRow {
            Text(title)
                .foregroundStyle(.secondary)
            Text(value)
        }
    }

    private var timeText: String {
        let total = Int(snapshot?.time ?? 0)
        let seconds = total % 60
        return "\(total / 60) min \(seconds < 10 ? "0" : "")\(seconds) s"
    }

    private var travelText: String {
        guard let statistics = snapshot?.statistics, statistics.arrivals > 0 else { return "–" }
        return "\(Int(statistics.meanTravelTime.rounded())) s"
    }
}
