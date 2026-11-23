import AVFoundation

/// Legacy compatibility wrapper around AVPlayer. Primary playback is managed by HiddenPlayerManager.
class PlayerManager {
    static let shared = PlayerManager()
    var player: AVPlayer?

    init() {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            print("Audio session error: \(error)")
        }
    }

    func playStream(url: URL) {
        player = AVPlayer(url: url)
        player?.play()
    }
}
