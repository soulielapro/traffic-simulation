import AVFoundation
import Foundation

/// Sound effects of the game: short WAV files synthesised for the project (App/Resources/Sounds).
enum GameSound: String, CaseIterable {
    case build
    case erase
    case blocked
    case equip
    case delivery
    case spawn
    case newDay = "newday"
    case reward
    case alarm
    case gameOver = "gameover"

    /// Shortest time between two plays of the same sound, so that a burst of deliveries does
    /// not turn into noise.
    var minimumInterval: TimeInterval {
        switch self {
        case .delivery: return 0.25
        case .spawn: return 0.5
        case .alarm: return 2
        default: return 0.05
        }
    }
}

/// Plays the sound effects. The audio session is "ambient": the sounds mix with the music of
/// other apps and follow the silent switch, as players expect from a casual game.
@MainActor
final class SoundPlayer {
    static let shared = SoundPlayer()

    private var players: [GameSound: [AVAudioPlayer]] = [:]
    private var lastPlayed: [GameSound: Date] = [:]
    private var isConfigured = false

    private init() {}

    private func configure() {
        guard !isConfigured else { return }
        isConfigured = true
        try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default)
        for sound in GameSound.allCases {
            guard let url = Bundle.main.url(forResource: sound.rawValue, withExtension: "wav") else { continue }
            // Three players per sound, so that the same sound can overlap itself.
            var list: [AVAudioPlayer] = []
            for _ in 0..<3 {
                if let player = try? AVAudioPlayer(contentsOf: url) {
                    player.prepareToPlay()
                    list.append(player)
                }
            }
            players[sound] = list
        }
    }

    func play(_ sound: GameSound) {
        let defaults = UserDefaults.standard
        let enabled = defaults.object(forKey: SettingsKeys.sounds) as? Bool ?? true
        guard enabled else { return }
        let now = Date()
        if let last = lastPlayed[sound], now.timeIntervalSince(last) < sound.minimumInterval { return }
        lastPlayed[sound] = now
        configure()
        guard let list = players[sound], !list.isEmpty else { return }
        let volume = Float(defaults.object(forKey: SettingsKeys.volume) as? Double ?? 0.8)
        let player = list.first { !$0.isPlaying } ?? list[0]
        player.volume = volume
        player.currentTime = 0
        player.play()
    }
}
