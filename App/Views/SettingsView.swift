import SwiftUI

/// Keys of the settings kept in UserDefaults (shared by `@AppStorage` and the code that reads
/// them outside the views).
enum SettingsKeys {
    static let sounds = "soundsEnabled"
    static let volume = "soundVolume"
    static let haptics = "hapticsEnabled"
    static let ambientEffects = "ambientEffects"
    static let showCongestion = "showCongestion"
}

/// The game settings, kept from one launch to the next.
struct SettingsView: View {
    let model: GameModel
    @Environment(\.dismiss) private var dismiss
    @AppStorage(SettingsKeys.sounds) private var soundsEnabled = true
    @AppStorage(SettingsKeys.volume) private var volume = 0.8
    @AppStorage(SettingsKeys.haptics) private var hapticsEnabled = true
    @AppStorage(SettingsKeys.ambientEffects) private var ambientEffects = true
    @AppStorage(SettingsKeys.showCongestion) private var showCongestion = true
    @AppStorage(Difficulty.storageKey) private var difficulty = Difficulty.normal.rawValue
    @State private var isResetConfirmationPresented = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Son et vibrations") {
                    Toggle("Sons", isOn: $soundsEnabled)
                    if soundsEnabled {
                        HStack {
                            Image(systemName: "speaker.fill")
                                .foregroundStyle(.secondary)
                            Slider(value: $volume, in: 0.1...1, onEditingChanged: { editing in
                                if !editing {
                                    SoundPlayer.shared.play(.delivery)
                                }
                            })
                            Image(systemName: "speaker.wave.3.fill")
                                .foregroundStyle(.secondary)
                        }
                    }
                    Toggle("Retours haptiques", isOn: $hapticsEnabled)
                }

                Section {
                    Toggle("Ambiance (jour et nuit, nuages)", isOn: $ambientEffects)
                    Toggle("Afficher les bouchons", isOn: $showCongestion)
                } header: {
                    Text("Affichage")
                } footer: {
                    Text("Sans l'ambiance (nuit, nuages, reflets sur l'eau), la carte reste en plein jour et consomme moins. En mode économie d'énergie ou si l'appareil chauffe, l'ambiance est coupée et l'affichage passe de 30 à 20 images par seconde.")
                }

                Section {
                    Picker("Difficulté", selection: $difficulty) {
                        ForEach(Difficulty.allCases) { level in
                            Text(level.title).tag(level.rawValue)
                        }
                    }
                    Text((Difficulty(rawValue: difficulty) ?? .normal).detail)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Partie")
                } footer: {
                    Text("La difficulté s'applique à la prochaine partie. La partie en cours est sauvegardée automatiquement et reprend au prochain lancement.")
                }

                Section {
                    LabeledContent("Record", value: "\(model.bestScore)")
                    Button("Effacer le record", role: .destructive) {
                        isResetConfirmationPresented = true
                    }
                    .confirmationDialog("Effacer le record ?", isPresented: $isResetConfirmationPresented, titleVisibility: .visible) {
                        Button("Effacer", role: .destructive) {
                            model.resetBestScore()
                        }
                        Button("Annuler", role: .cancel) {}
                    }
                }

                Section {
                    LabeledContent("Version", value: Self.versionText)
                } footer: {
                    Text("Sons et graphismes créés pour le projet.")
                }
            }
            .navigationTitle("Réglages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") {
                        dismiss()
                    }
                }
            }
        }
    }

    private static var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }
}
