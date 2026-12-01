import Foundation
import UIKit

struct EQPreset: Equatable {
    let name: String
    /// 6-band gains in dB (-12.0 ... +12.0): 60Hz, 150Hz, 400Hz, 1kHz, 2.4kHz, 15kHz
    let bands: [Float]

    static let frequencies: [String] = ["60Hz", "150Hz", "400Hz", "1kHz", "2.4kHz", "15kHz"]
    static let frequencyValues: [Float] = [60, 150, 400, 1000, 2400, 15000]

    static let allPresets: [EQPreset] = [
        EQPreset(name: "Flat", bands: [0, 0, 0, 0, 0, 0]),
        EQPreset(name: "Bass Booster", bands: [6, 4.5, 1.5, 0, 0, 0]),
        EQPreset(name: "Bass Reducer", bands: [-5, -3.5, -1, 0, 0, 0]),
        EQPreset(name: "Vocal Booster", bands: [-2, -1, 2.5, 4.5, 3, 0]),
        EQPreset(name: "Electronic", bands: [5, 3, -1, 1.5, 3.5, 5]),
        EQPreset(name: "Hip-Hop", bands: [5.5, 4, 0.5, -1, 1.5, 3]),
        EQPreset(name: "Rock", bands: [4, 2, -1.5, 1, 3.5, 4.5]),
        EQPreset(name: "Pop", bands: [-1, 2, 4, 3, 1, -1]),
        EQPreset(name: "Acoustic", bands: [3, 2, 1, 2.5, 3, 2]),
        EQPreset(name: "Jazz", bands: [3, 1.5, -1, 2, 3, 3.5]),
        EQPreset(name: "Classical", bands: [3.5, 2, -1, 0, 2.5, 4]),
        EQPreset(name: "Late Night", bands: [2, 1.5, 2, 2, 1.5, 1]),
        EQPreset(name: "Podcast", bands: [-3, -1, 3, 5, 3.5, -1])
    ]
}

enum DownloadAudioFormat: String, CaseIterable {
    case m4a = "M4A"
    case flac = "FLAC"
    case wav = "WAV"
    case alac = "ALAC"

    var fileExtension: String {
        switch self {
        case .m4a: return "m4a"
        case .flac: return "flac"
        case .wav: return "wav"
        case .alac: return "m4a"
        }
    }

    var displayTitle: String {
        switch self {
        case .m4a: return "M4A (AAC — Fast & Compact)"
        case .flac: return "FLAC (Lossless)"
        case .wav: return "WAV (Uncompressed PCM)"
        case .alac: return "ALAC (Apple Lossless)"
        }
    }

    var shortLabel: String {
        switch self {
        case .m4a: return "M4A (AAC)"
        case .flac: return "FLAC"
        case .wav: return "WAV"
        case .alac: return "ALAC"
        }
    }
}

enum SleepTimerOption {
    case off
    case minutes(Int)
    case endOfTrack

    var label: String {
        switch self {
        case .off: return "Off"
        case .minutes(let m): return m == 60 ? "1 hour" : "\(m) minutes"
        case .endOfTrack: return "End of track"
        }
    }
}

final class AudioSettingsManager {
    static let shared = AudioSettingsManager()

    private let defaults = UserDefaults.standard

    private enum Keys {
        static let crossfadeSeconds = "AT_CrossfadeSeconds"
        static let gaplessEnabled = "AT_GaplessEnabled"
        static let autoplayEnabled = "AT_AutoplayEnabled"
        static let audioNormalization = "AT_AudioNormalization"
        static let playbackSpeed = "AT_PlaybackSpeed"
        static let privateSession = "AT_PrivateSession"
        static let dataSaver = "AT_DataSaver"
        static let autoDataSaverOnCellular = "AT_AutoDataSaverOnCellular"
        static let preferredWifiQuality = "AT_PreferredWifiQuality"
        static let audioQuality = "AudioQuality"
        static let eqEnabled = "AT_EQEnabled"
        static let eqPresetName = "AT_EQPresetName"
        static let eqBands = "AT_EQBands"
        static let appearanceStyle = "AT_AppearanceStyle"
        static let monoAudio = "AT_MonoAudio"
        static let downloadFormatPref = "Freqa_DownloadFormatPref"
        static let downloadFolderBookmark = "Freqa_DownloadFolderBookmark"
        static let downloadFolderName = "Freqa_DownloadFolderName"
    }

    var crossfadeSeconds: Double {
        get { defaults.double(forKey: Keys.crossfadeSeconds) }
        set {
            defaults.set(max(0, min(12, newValue)), forKey: Keys.crossfadeSeconds)
            NotificationCenter.default.post(name: .audioSettingsChanged, object: nil)
        }
    }

    var isGaplessEnabled: Bool {
        get {
            if defaults.object(forKey: Keys.gaplessEnabled) == nil { return true }
            return defaults.bool(forKey: Keys.gaplessEnabled)
        }
        set {
            defaults.set(newValue, forKey: Keys.gaplessEnabled)
            NotificationCenter.default.post(name: .audioSettingsChanged, object: nil)
        }
    }

    var isAutoplayEnabled: Bool {
        get {
            if defaults.object(forKey: Keys.autoplayEnabled) == nil { return true }
            return defaults.bool(forKey: Keys.autoplayEnabled)
        }
        set {
            defaults.set(newValue, forKey: Keys.autoplayEnabled)
            NotificationCenter.default.post(name: .audioSettingsChanged, object: nil)
        }
    }

    var isAudioNormalizationEnabled: Bool {
        get {
            if defaults.object(forKey: Keys.audioNormalization) == nil { return true }
            return defaults.bool(forKey: Keys.audioNormalization)
        }
        set {
            defaults.set(newValue, forKey: Keys.audioNormalization)
            NotificationCenter.default.post(name: .audioSettingsChanged, object: nil)
        }
    }

    var isMonoAudioEnabled: Bool {
        get { defaults.bool(forKey: Keys.monoAudio) }
        set {
            defaults.set(newValue, forKey: Keys.monoAudio)
            NotificationCenter.default.post(name: .audioSettingsChanged, object: nil)
        }
    }

    var playbackSpeed: Float {
        get {
            let saved = defaults.float(forKey: Keys.playbackSpeed)
            return saved > 0 ? saved : 1.0
        }
        set {
            let clamped = max(0.5, min(2.0, newValue))
            defaults.set(clamped, forKey: Keys.playbackSpeed)
            HiddenPlayerManager.shared.applyPlaybackSpeed(clamped)
            NotificationCenter.default.post(name: .audioSettingsChanged, object: nil)
        }
    }

    var isPrivateSession: Bool {
        get { defaults.bool(forKey: Keys.privateSession) }
        set {
            defaults.set(newValue, forKey: Keys.privateSession)
            NotificationCenter.default.post(name: .audioSettingsChanged, object: nil)
        }
    }

    var isDataSaverEnabled: Bool {
        get { defaults.bool(forKey: Keys.dataSaver) }
        set {
            defaults.set(newValue, forKey: Keys.dataSaver)
            if newValue {
                defaults.set("Low", forKey: Keys.audioQuality)
            } else {
                let wifiPref = defaults.string(forKey: Keys.preferredWifiQuality) ?? "High"
                defaults.set(wifiPref, forKey: Keys.audioQuality)
            }
            NotificationCenter.default.post(name: .audioSettingsChanged, object: nil)
        }
    }

    var autoDataSaverOnCellular: Bool {
        get { defaults.bool(forKey: Keys.autoDataSaverOnCellular) }
        set {
            defaults.set(newValue, forKey: Keys.autoDataSaverOnCellular)
            if newValue {
                applyCellularAutoDataSaver(isCellular: NetworkMonitor.shared.isCellular)
            }
            NotificationCenter.default.post(name: .audioSettingsChanged, object: nil)
        }
    }

    func applyCellularAutoDataSaver(isCellular: Bool) {
        if isCellular {
            if !isDataSaverEnabled {
                let current = audioQuality
                if current != "Low" {
                    defaults.set(current, forKey: Keys.preferredWifiQuality)
                }
                isDataSaverEnabled = true
            }
        } else {
            if isDataSaverEnabled {
                isDataSaverEnabled = false
            }
        }
    }

    var audioQuality: String {
        get { defaults.string(forKey: Keys.audioQuality) ?? "High" }
        set {
            defaults.set(newValue, forKey: Keys.audioQuality)
            if newValue != "Low" {
                defaults.set(newValue, forKey: Keys.preferredWifiQuality)
                defaults.set(false, forKey: Keys.dataSaver)
            }
            NotificationCenter.default.post(name: .audioSettingsChanged, object: nil)
        }
    }

    /// 0 = System, 1 = Dark, 2 = Light
    var appearanceMode: Int {
        get {
            if defaults.object(forKey: Keys.appearanceStyle) == nil { return 1 }
            return defaults.integer(forKey: Keys.appearanceStyle)
        }
        set {
            defaults.set(newValue, forKey: Keys.appearanceStyle)
            applyAppearanceToWindows()
            NotificationCenter.default.post(name: .audioSettingsChanged, object: nil)
        }
    }

    var preferredInterfaceStyle: UIUserInterfaceStyle {
        switch appearanceMode {
        case 1: return .dark
        case 2: return .light
        default: return .unspecified
        }
    }

    func applyAppearanceToWindows() {
        DispatchQueue.main.async {
            for scene in UIApplication.shared.connectedScenes {
                if let windowScene = scene as? UIWindowScene {
                    for window in windowScene.windows {
                        window.overrideUserInterfaceStyle = self.preferredInterfaceStyle
                    }
                }
            }
        }
    }


    // MARK: - Download Format & Custom Folder
    /// "Always Ask", "M4A", "FLAC", "WAV", or "ALAC"
    var downloadFormatPreference: String {
        get { defaults.string(forKey: Keys.downloadFormatPref) ?? "Always Ask" }
        set {
            defaults.set(newValue, forKey: Keys.downloadFormatPref)
            NotificationCenter.default.post(name: .audioSettingsChanged, object: nil)
        }
    }

    var defaultDownloadFormat: DownloadAudioFormat? {
        return DownloadAudioFormat(rawValue: downloadFormatPreference)
    }

    var customDownloadFolderName: String? {
        get { defaults.string(forKey: Keys.downloadFolderName) }
        set {
            if let v = newValue, !v.isEmpty {
                defaults.set(v, forKey: Keys.downloadFolderName)
            } else {
                defaults.removeObject(forKey: Keys.downloadFolderName)
            }
            NotificationCenter.default.post(name: .audioSettingsChanged, object: nil)
        }
    }

    func setCustomDownloadFolder(url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        if let bookmark = try? url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil) {
            defaults.set(bookmark, forKey: Keys.downloadFolderBookmark)
            customDownloadFolderName = url.lastPathComponent.isEmpty ? "Custom Folder" : url.lastPathComponent
        }
    }

    func clearCustomDownloadFolder() {
        defaults.removeObject(forKey: Keys.downloadFolderBookmark)
        customDownloadFolderName = nil
    }

    func resolveCustomDownloadFolderURL() -> URL? {
        guard let data = defaults.data(forKey: Keys.downloadFolderBookmark) else { return nil }
        var isStale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &isStale) else {
            return nil
        }
        if isStale {
            setCustomDownloadFolder(url: url)
        }
        return url
    }

    // MARK: - Equalizer
    var isEQEnabled: Bool {
        get { defaults.bool(forKey: Keys.eqEnabled) }
        set {
            defaults.set(newValue, forKey: Keys.eqEnabled)
            HiddenPlayerManager.shared.applyAudioSettings()
            NotificationCenter.default.post(name: .audioSettingsChanged, object: nil)
        }
    }

    var eqPresetName: String {
        get { defaults.string(forKey: Keys.eqPresetName) ?? "Flat" }
        set {
            defaults.set(newValue, forKey: Keys.eqPresetName)
            NotificationCenter.default.post(name: .audioSettingsChanged, object: nil)
        }
    }

    var eqBands: [Float] {
        get {
            if let saved = defaults.array(forKey: Keys.eqBands) as? [Double], saved.count == 6 {
                return saved.map { Float($0) }
            }
            return [0, 0, 0, 0, 0, 0]
        }
        set {
            let clamped = newValue.prefix(6).map { Double(max(-12.0, min(12.0, $0))) }
            defaults.set(clamped, forKey: Keys.eqBands)
            HiddenPlayerManager.shared.applyAudioSettings()
            NotificationCenter.default.post(name: .audioSettingsChanged, object: nil)
        }
    }

    func selectEQPreset(_ preset: EQPreset) {
        eqPresetName = preset.name
        eqBands = preset.bands
    }

    // MARK: - Sleep Timer
    private var sleepTimer: Timer?
    private(set) var sleepTimerEndDate: Date?
    private(set) var sleepAtEndOfTrack: Bool = false

    var isSleepTimerActive: Bool {
        return sleepAtEndOfTrack || (sleepTimerEndDate != nil && (sleepTimerEndDate?.timeIntervalSinceNow ?? 0) > 0)
    }

    var sleepTimerRemainingText: String? {
        if sleepAtEndOfTrack {
            return "End of track"
        }
        guard let endDate = sleepTimerEndDate else { return nil }
        let remaining = Int(ceil(endDate.timeIntervalSinceNow))
        guard remaining > 0 else { return nil }
        let mins = remaining / 60
        let secs = remaining % 60
        return String(format: "%d:%02d", mins, secs)
    }

    func setSleepTimer(_ option: SleepTimerOption) {
        cancelSleepTimer(notify: false)

        switch option {
        case .off:
            break
        case .endOfTrack:
            sleepAtEndOfTrack = true
        case .minutes(let mins):
            let endDate = Date().addingTimeInterval(TimeInterval(mins * 60))
            sleepTimerEndDate = endDate
            sleepTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
                self?.handleSleepTimerTick()
            }
            if let timer = sleepTimer {
                RunLoop.main.add(timer, forMode: .common)
            }
        }
        NotificationCenter.default.post(name: .sleepTimerUpdated, object: nil)
    }

    func cancelSleepTimer(notify: Bool = true) {
        sleepTimer?.invalidate()
        sleepTimer = nil
        sleepTimerEndDate = nil
        sleepAtEndOfTrack = false
        if notify {
            NotificationCenter.default.post(name: .sleepTimerUpdated, object: nil)
        }
    }

    func consumeEndOfTrackSleepIfNeeded() -> Bool {
        guard sleepAtEndOfTrack else { return false }
        cancelSleepTimer(notify: true)
        return true
    }

    private func handleSleepTimerTick() {
        guard let endDate = sleepTimerEndDate else {
            cancelSleepTimer()
            return
        }
        let remaining = endDate.timeIntervalSinceNow
        if remaining <= 0 {
            cancelSleepTimer()
            HiddenPlayerManager.shared.fadeOutAndPause()
        } else {
            NotificationCenter.default.post(name: .sleepTimerUpdated, object: nil)
        }
    }
}
