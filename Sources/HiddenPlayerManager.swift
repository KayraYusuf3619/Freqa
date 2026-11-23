import Foundation
import WebKit
import AVFoundation
import UIKit
import MediaPlayer

class HiddenPlayerManager: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    static let shared = HiddenPlayerManager()

    private var webView: WKWebView!
    private var avPlayer: AVPlayer?
    private var silentKeepAlivePlayer: AVAudioPlayer?
    private var timeObserverToken: Any?
    private var usingNativePlayer = false
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    private var fadeTimer: Timer?
    private var isTransitioningTrack = false
    private var lastRecordedPlaySongId: String?
    private var activeSongPlayStartTime: Date?

    // Live Deciphered Stream URL (Used by DownloadManager for instant downloads)
    var currentStreamURL: URL?
    var currentStreamUserAgent: String = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1"

    // Playback State & Spotify-style Queue
    var queue: [Song] = []              // Main context queue
    var upNextQueue: [Song] = []        // Priority user-added queue ("Play Next" / "Add to Queue")
    var playedHistory: [Song] = []      // Back-skip history (essential for Shuffle/Smart Shuffle)
    var currentIndex: Int = 0
    var currentSong: Song?
    var currentContextName: String = "ArchiveTune"
    var isPlaying = false
    var currentTime: Double = 0.0
    var duration: Double = 0.0
    var shuffleMode: ShuffleMode = .off
    var repeatMode: RepeatMode = .off

    var isShuffleEnabled: Bool {
        return shuffleMode != .off
    }

    override init() {
        super.init()
        setupAudioSession()
        setupSilentKeepAlivePlayer()
        setupWebView()
        setupRemoteTransportControls()
        setupLifecycleObservers()
    }

    private func setupAudioSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
            DispatchQueue.main.async {
                UIApplication.shared.beginReceivingRemoteControlEvents()
            }
        } catch {
            print("AudioSession error: \(error)")
        }
    }

    // FIXED: Uses safe little-endian byte serialization (eliminates `let` inout compiler error)
    private func setupSilentKeepAlivePlayer() {
        let sampleRate: Int32 = 8000
        let numSamples = Int(sampleRate)
        var wavData = Data()

        let fileSize: Int32 = Int32(36 + numSamples * 2)
        let byteRate: Int32 = sampleRate * 2
        let blockAlign: Int16 = 2
        let bitsPerSample: Int16 = 16
        let dataSize: Int32 = Int32(numSamples * 2)
        let fmtChunkSize: Int32 = 16
        let audioFormat: Int16 = 1
        let numChannels: Int16 = 1

        func appendLE<T: FixedWidthInteger>(_ value: T) {
            var le = value.littleEndian
            withUnsafeBytes(of: &le) { wavData.append(contentsOf: $0) }
        }

        wavData.append(Data("RIFF".utf8))
        appendLE(fileSize)
        wavData.append(Data("WAVEfmt ".utf8))
        appendLE(fmtChunkSize)
        appendLE(audioFormat)
        appendLE(numChannels)
        appendLE(sampleRate)
        appendLE(byteRate)
        appendLE(blockAlign)
        appendLE(bitsPerSample)
        wavData.append(Data("data".utf8))
        appendLE(dataSize)
        wavData.append(Data(count: numSamples * 2))

        silentKeepAlivePlayer = try? AVAudioPlayer(data: wavData, fileTypeHint: AVFileType.wav.rawValue)
        silentKeepAlivePlayer?.numberOfLoops = -1
        silentKeepAlivePlayer?.volume = 0.01
        silentKeepAlivePlayer?.prepareToPlay()
    }

    private func setupLifecycleObservers() {
        NotificationCenter.default.addObserver(self, selector: #selector(skipNext), name: NSNotification.Name("SkipNext"), object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(skipPrevious), name: NSNotification.Name("SkipPrevious"), object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(avPlayerDidFinish), name: .AVPlayerItemDidPlayToEndTime, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleEnteringBackground), name: UIApplication.willResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleEnteringBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleAudioInterruption), name: AVAudioSession.interruptionNotification, object: nil)
    }

    private func ensureWebViewAttached() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.webView.superview == nil else { return }
            let scenes = UIApplication.shared.connectedScenes
            let windowScene = scenes.first { $0.activationState == .foregroundActive } as? UIWindowScene
                ?? scenes.first as? UIWindowScene
            if let window = windowScene?.windows.first(where: { $0.isKeyWindow }) ?? windowScene?.windows.first {
                window.addSubview(self.webView)
                self.webView.alpha = 0.01
                self.webView.isUserInteractionEnabled = false
            }
        }
    }

    @objc private func handleEnteringBackground() {
        guard isPlaying else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        if silentKeepAlivePlayer?.isPlaying == false {
            silentKeepAlivePlayer?.play()
        }

        if backgroundTask == .invalid {
            backgroundTask = UIApplication.shared.beginBackgroundTask { [weak self] in
                if let task = self?.backgroundTask, task != .invalid {
                    UIApplication.shared.endBackgroundTask(task)
                    self?.backgroundTask = .invalid
                }
            }
        }

        let delays: [Double] = [0.05, 0.25, 0.5, 0.9, 1.5]
        for delay in delays {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self = self, self.isPlaying else { return }
                if self.usingNativePlayer {
                    self.avPlayer?.play()
                    self.avPlayer?.rate = AudioSettingsManager.shared.playbackSpeed
                } else {
                    let speed = AudioSettingsManager.shared.playbackSpeed
                    self.webView.evaluateJavaScript("let v = document.querySelector('video'); if (v && v.paused) { v.playbackRate = \(speed); v.play(); }", completionHandler: nil)
                }
            }
        }
    }

    @objc private func handleAudioInterruption(_ notification: Notification) {
        guard let userInfo = notification.userInfo,
              let typeValue = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }

        if type == .began {
            if isPlaying {
                pause()
            }
        } else if type == .ended {
            let optionsValue = userInfo[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let options = AVAudioSession.InterruptionOptions(rawValue: optionsValue)
            if options.contains(.shouldResume) {
                try? AVAudioSession.sharedInstance().setActive(true)
                resume()
            }
        }
    }

    private func setupWebView() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.mediaTypesRequiringUserActionForPlayback = []
        config.allowsInlineMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = false
        config.userContentController.add(self, name: "timeObserver")

        let preloadJS = """
        delete window.MediaSource;
        delete window.ManagedMediaSource;
        delete window.WebKitMediaSource;
        Object.defineProperty(document, 'hidden', { get: function() { return false; }, configurable: true });
        Object.defineProperty(document, 'webkitHidden', { get: function() { return false; }, configurable: true });
        Object.defineProperty(document, 'visibilityState', { get: function() { return 'visible'; }, configurable: true });
        Object.defineProperty(document, 'webkitVisibilityState', { get: function() { return 'visible'; }, configurable: true });
        window.addEventListener('visibilitychange', function(e) { e.stopImmediatePropagation(); }, true);
        window.addEventListener('webkitvisibilitychange', function(e) { e.stopImmediatePropagation(); }, true);
        window.addEventListener('pagehide', function(e) { e.stopImmediatePropagation(); }, true);
        window.addEventListener('blur', function(e) { e.stopImmediatePropagation(); }, true);
        """
        config.userContentController.addUserScript(WKUserScript(source: preloadJS, injectionTime: .atDocumentStart, forMainFrameOnly: false))

        let monitorJS = """
        window.__atEndedNotified = false;
        setInterval(function() {
            const player = document.querySelector('#movie_player') || document.querySelector('.html5-video-player');
            const video = document.querySelector('video');
            const skipBtn = document.querySelector('.ytp-ad-skip-button, .ytp-ad-skip-button-modern, .ytp-skip-ad-button, .videoAdUiSkipButton');
            if (skipBtn) { skipBtn.click(); }

            const isAd = player && player.classList.contains('ad-showing');
            if (isAd && video) {
                video.muted = true;
                if (!isNaN(video.duration) && video.duration > 0) {
                    video.currentTime = video.duration;
                } else {
                    video.playbackRate = 16.0;
                }
                return;
            }

            if (video) {
                video.muted = false;
                video.setAttribute('playsinline', 'true');
                video.setAttribute('webkit-playsinline', 'true');

                let directUrl = "";
                if (video.currentSrc && video.currentSrc.indexOf('http') === 0 && video.currentSrc.indexOf('blob:') === -1) {
                    directUrl = video.currentSrc;
                }

                const cTime = isNaN(video.currentTime) ? 0 : video.currentTime;
                const dur = isNaN(video.duration) ? 0 : video.duration;

                window.webkit.messageHandlers.timeObserver.postMessage({
                    currentTime: cTime,
                    duration: dur,
                    streamUrl: directUrl
                });

                if (video.ended && !video.loop && !window.__atEndedNotified) {
                    window.__atEndedNotified = true;
                    window.webkit.messageHandlers.timeObserver.postMessage("TRACK_ENDED");
                }
            }
        }, 120);
        """
        config.userContentController.addUserScript(WKUserScript(source: monitorJS, injectionTime: .atDocumentEnd, forMainFrameOnly: false))

        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: config)
        webView.navigationDelegate = self
        webView.customUserAgent = currentStreamUserAgent
        ensureWebViewAttached()
    }

    private func setupRemoteTransportControls() {
        let commandCenter = MPRemoteCommandCenter.shared()
        commandCenter.playCommand.addTarget { [weak self] _ in
            self?.resume()
            return .success
        }
        commandCenter.pauseCommand.addTarget { [weak self] _ in
            self?.pause()
            return .success
        }
        commandCenter.togglePlayPauseCommand.addTarget { [weak self] _ in
            guard let self = self else { return .commandFailed }
            self.isPlaying ? self.pause() : self.resume()
            return .success
        }
        commandCenter.nextTrackCommand.addTarget { [weak self] _ in
            self?.skipNext()
            return .success
        }
        commandCenter.previousTrackCommand.addTarget { [weak self] _ in
            self?.skipPrevious()
            return .success
        }
        commandCenter.changePlaybackPositionCommand.addTarget { [weak self] event in
            if let positionEvent = event as? MPChangePlaybackPositionCommandEvent {
                self?.seek(to: positionEvent.positionTime)
                return .success
            }
            return .commandFailed
        }
    }

    // MARK: - Playback & Queue Management
    func play(song: Song, inQueue newQueue: [Song]? = nil, contextName: String? = nil, recordPrevious: Bool = true) {
        ensureWebViewAttached()
        setupAudioSession()
        silentKeepAlivePlayer?.play()
        fadeTimer?.invalidate()
        isTransitioningTrack = false

        if recordPrevious, let prev = currentSong, prev.id != song.id {
            finalizeListeningRecord(for: prev)
            playedHistory.append(prev)
            if playedHistory.count > 50 {
                playedHistory.removeFirst()
            }
        }

        if let contextName = contextName {
            currentContextName = contextName
        }

        if let newQueue = newQueue, !newQueue.isEmpty {
            self.queue = newQueue
            self.currentIndex = newQueue.firstIndex(of: song) ?? 0
        } else if !queue.contains(song) {
            queue.append(song)
            currentIndex = queue.count - 1
        } else if let idx = queue.firstIndex(of: song) {
            currentIndex = idx
        }

        currentSong = song
        currentStreamURL = nil
        isPlaying = true
        currentTime = 0
        duration = 0
        activeSongPlayStartTime = Date()
        lastRecordedPlaySongId = nil

        avPlayer?.pause()
        updateNowPlayingInfo(song: song)
        sendDiscordRichPresence(song: song)
        NotificationCenter.default.post(name: .nowPlayingUpdated, object: song)
        NotificationCenter.default.post(name: .playbackStateChanged, object: nil)
        NotificationCenter.default.post(name: .queueUpdated, object: nil)

        // 1. Instant Offline Local File Playback (Downloaded or Local Import)
        if let localURL = DownloadManager.shared.localFileURL(for: song.id) {
            webView.load(URLRequest(url: URL(string: "about:blank")!))
            startNativeAVPlayer(with: localURL)
            return
        }

        // 2. Instant Mobile Web Stream
        usingNativePlayer = false
        if let url = URL(string: "https://m.youtube.com/watch?v=\(song.id)") {
            webView.load(URLRequest(url: url))
        }
    }

    func playNext(_ song: Song) {
        upNextQueue.removeAll { $0.id == song.id }
        upNextQueue.insert(song, at: 0)
        NotificationCenter.default.post(name: .queueUpdated, object: nil)
    }

    func addToQueue(_ song: Song) {
        upNextQueue.append(song)
        NotificationCenter.default.post(name: .queueUpdated, object: nil)
    }

    func removeFromUpNext(at index: Int) {
        guard index >= 0 && index < upNextQueue.count else { return }
        upNextQueue.remove(at: index)
        NotificationCenter.default.post(name: .queueUpdated, object: nil)
    }

    func moveInUpNext(from source: Int, to destination: Int) {
        guard source >= 0 && source < upNextQueue.count && destination >= 0 && destination < upNextQueue.count else { return }
        let moved = upNextQueue.remove(at: source)
        upNextQueue.insert(moved, at: destination)
        NotificationCenter.default.post(name: .queueUpdated, object: nil)
    }

    func clearUpNextQueue() {
        upNextQueue.removeAll()
        NotificationCenter.default.post(name: .queueUpdated, object: nil)
    }

    func startSongRadio(from song: Song, completion: (() -> Void)? = nil) {
        YouTubeManager.shared.fetchRelatedSongs(for: song) { [weak self] related in
            guard let self = self else { return }
            let radioQueue = [song] + related
            self.play(song: song, inQueue: radioQueue, contextName: "\(song.title) Radio")
            completion?()
        }
    }

    private func finalizeListeningRecord(for song: Song) {
        guard lastRecordedPlaySongId != song.id else { return }
        let elapsed: Double
        if let start = activeSongPlayStartTime {
            elapsed = max(currentTime, Date().timeIntervalSince(start))
        } else {
            elapsed = currentTime
        }
        if elapsed >= 5.0 {
            lastRecordedPlaySongId = song.id
            LibraryStore.shared.recordPlay(song: song, listenedSeconds: min(elapsed, max(duration, 600)))
        }
    }

    private func startNativeAVPlayer(with url: URL) {
        usingNativePlayer = true
        if let token = timeObserverToken {
            avPlayer?.removeTimeObserver(token)
            timeObserverToken = nil
        }

        let playerItem = AVPlayerItem(url: url)
        avPlayer = AVPlayer(playerItem: playerItem)
        avPlayer?.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
        avPlayer?.automaticallyWaitsToMinimizeStalling = false

        let crossfade = AudioSettingsManager.shared.crossfadeSeconds
        let targetVolume = targetPlaybackVolume()
        avPlayer?.volume = crossfade > 0 ? 0.05 : targetVolume
        avPlayer?.play()
        avPlayer?.rate = AudioSettingsManager.shared.playbackSpeed

        if crossfade > 0 {
            rampVolume(from: 0.05, to: targetVolume, duration: min(crossfade * 0.5, 3.0))
        }

        let interval = CMTime(seconds: 0.1, preferredTimescale: CMTimeScale(NSEC_PER_SEC))
        timeObserverToken = avPlayer?.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            guard let self = self,
                  let item = self.avPlayer?.currentItem else { return }
            let cTime = CMTimeGetSeconds(time)
            let dur = CMTimeGetSeconds(item.duration)
            if !cTime.isNaN && !dur.isNaN && dur > 0 {
                self.handleProgressTick(currentTime: cTime, duration: dur)
            }
        }
    }

    private func handleProgressTick(currentTime cTime: Double, duration dur: Double) {
        self.currentTime = cTime
        self.duration = dur

        // Record play after 15 seconds of listening so stats update even without skipping
        if cTime >= 15.0, let song = currentSong, lastRecordedPlaySongId != song.id {
            lastRecordedPlaySongId = song.id
            LibraryStore.shared.recordPlay(song: song, listenedSeconds: dur > 0 ? dur : 180.0)
        }

        let timeData: [String: Double] = ["currentTime": cTime, "duration": dur]
        NotificationCenter.default.post(name: .timeUpdated, object: nil, userInfo: timeData)

        var nowPlayingInfo = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [String: Any]()
        nowPlayingInfo[MPMediaItemPropertyPlaybackDuration] = dur
        nowPlayingInfo[MPNowPlayingInfoPropertyElapsedPlaybackTime] = cTime
        nowPlayingInfo[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? Double(AudioSettingsManager.shared.playbackSpeed) : 0.0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nowPlayingInfo

        // Crossfade early transition check
        let crossfade = AudioSettingsManager.shared.crossfadeSeconds
        if crossfade > 0.5,
           dur > crossfade + 3.0,
           (dur - cTime) <= crossfade,
           repeatMode != .one,
           !isTransitioningTrack,
           !AudioSettingsManager.shared.sleepAtEndOfTrack {
            isTransitioningTrack = true
            rampVolume(from: targetPlaybackVolume(), to: 0.02, duration: min(crossfade * 0.85, max(0.5, dur - cTime))) { [weak self] in
                self?.skipNext()
            }
        }
    }

    private func targetPlaybackVolume() -> Float {
        return AudioSettingsManager.shared.isAudioNormalizationEnabled ? 0.85 : 1.0
    }

    private func rampVolume(from startVol: Float, to endVol: Float, duration: Double, completion: (() -> Void)? = nil) {
        fadeTimer?.invalidate()
        let steps = max(4, Int(duration * 12))
        var step = 0
        let interval = duration / Double(steps)
        fadeTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] timer in
            guard let self = self else {
                timer.invalidate()
                return
            }
            step += 1
            let progress = Float(step) / Float(steps)
            let vol = startVol + (endVol - startVol) * min(1.0, progress)
            self.setPlayerVolume(vol)
            if step >= steps {
                timer.invalidate()
                completion?()
            }
        }
    }

    private func setPlayerVolume(_ volume: Float) {
        let clamped = max(0.0, min(1.0, volume))
        if usingNativePlayer {
            avPlayer?.volume = clamped
        } else {
            webView.evaluateJavaScript("let v = document.querySelector('video'); if(v) { v.volume = \(clamped); }", completionHandler: nil)
        }
    }

    func fadeOutAndPause() {
        rampVolume(from: targetPlaybackVolume(), to: 0.0, duration: 2.0) { [weak self] in
            self?.pause()
            self?.setPlayerVolume(self?.targetPlaybackVolume() ?? 1.0)
        }
    }

    func applyPlaybackSpeed(_ speed: Float) {
        if usingNativePlayer {
            if isPlaying {
                avPlayer?.rate = speed
            }
        } else {
            webView.evaluateJavaScript("let v = document.querySelector('video'); if(v) { v.playbackRate = \(speed); }", completionHandler: nil)
        }
        var nowPlayingInfo = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [String: Any]()
        nowPlayingInfo[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? Double(speed) : 0.0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nowPlayingInfo
    }

    func applyAudioSettings() {
        setPlayerVolume(targetPlaybackVolume())
        applyPlaybackSpeed(AudioSettingsManager.shared.playbackSpeed)
    }

    @objc private func avPlayerDidFinish() {
        guard usingNativePlayer else { return }
        handleTrackCompleted()
    }

    private func handleTrackCompleted() {
        if AudioSettingsManager.shared.consumeEndOfTrackSleepIfNeeded() {
            pause()
            return
        }
        if repeatMode == .one {
            if usingNativePlayer {
                avPlayer?.seek(to: .zero)
                avPlayer?.play()
                avPlayer?.rate = AudioSettingsManager.shared.playbackSpeed
            } else {
                seek(to: 0)
                resume()
            }
        } else {
            skipNext()
        }
    }

    @objc func skipNext() {
        // 1. Always play priority Up Next queue first (like Spotify)
        if !upNextQueue.isEmpty {
            let nextPriority = upNextQueue.removeFirst()
            play(song: nextPriority)
            return
        }

        guard !queue.isEmpty else { return }

        if shuffleMode != .off && queue.count > 1 {
            var nextIdx = currentIndex
            var attempts = 0
            while nextIdx == currentIndex && attempts < 10 {
                nextIdx = Int.random(in: 0..<queue.count)
                attempts += 1
            }
            currentIndex = nextIdx
            play(song: queue[currentIndex])
            return
        }

        if currentIndex + 1 < queue.count {
            currentIndex += 1
            play(song: queue[currentIndex])
        } else if repeatMode == .all {
            currentIndex = 0
            play(song: queue[currentIndex])
        } else if AudioSettingsManager.shared.isAutoplayEnabled, let seedSong = currentSong {
            // Spotify Autoplay: fetch similar songs automatically when queue ends
            YouTubeManager.shared.fetchRelatedSongs(for: seedSong) { [weak self] related in
                guard let self = self else { return }
                let existingIds = Set(self.queue.map { $0.id })
                let fresh = related.filter { !existingIds.contains($0.id) }
                if let first = fresh.first {
                    self.queue.append(contentsOf: fresh)
                    self.currentIndex = self.queue.firstIndex(of: first) ?? (self.queue.count - fresh.count)
                    self.play(song: first)
                } else {
                    self.pause()
                }
            }
        } else {
            pause()
        }
    }

    @objc func skipPrevious() {
        if currentTime > 3.0 {
            seek(to: 0)
            return
        }
        if let lastPlayed = playedHistory.popLast() {
            play(song: lastPlayed, recordPrevious: false)
            return
        }
        guard !queue.isEmpty else { return }
        if currentIndex - 1 >= 0 {
            currentIndex -= 1
        } else if repeatMode == .all {
            currentIndex = queue.count - 1
        } else {
            seek(to: 0)
            return
        }
        play(song: queue[currentIndex], recordPrevious: false)
    }

    func pause() {
        isPlaying = false
        silentKeepAlivePlayer?.pause()
        if usingNativePlayer {
            avPlayer?.pause()
        } else {
            webView.evaluateJavaScript("document.querySelector('video')?.pause();", completionHandler: nil)
        }
        var nowPlayingInfo = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [String: Any]()
        nowPlayingInfo[MPNowPlayingInfoPropertyPlaybackRate] = 0.0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nowPlayingInfo
        NotificationCenter.default.post(name: .playbackStateChanged, object: nil)
    }

    func resume() {
        isPlaying = true
        try? AVAudioSession.sharedInstance().setActive(true)
        silentKeepAlivePlayer?.play()
        let speed = AudioSettingsManager.shared.playbackSpeed
        if usingNativePlayer {
            avPlayer?.play()
            avPlayer?.rate = speed
        } else {
            webView.evaluateJavaScript("let v = document.querySelector('video'); if(v) { v.playbackRate = \(speed); v.play(); }", completionHandler: nil)
        }
        var nowPlayingInfo = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [String: Any]()
        nowPlayingInfo[MPNowPlayingInfoPropertyPlaybackRate] = Double(speed)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nowPlayingInfo
        NotificationCenter.default.post(name: .playbackStateChanged, object: nil)
    }

    func seek(to seconds: Double) {
        let clamped = max(0, seconds)
        currentTime = clamped
        if usingNativePlayer {
            let cmTime = CMTime(seconds: clamped, preferredTimescale: 600)
            avPlayer?.seek(to: cmTime)
        } else {
            webView.evaluateJavaScript("let v = document.querySelector('video'); if(v) { v.currentTime = \(clamped); }", completionHandler: nil)
        }
        var nowPlayingInfo = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [String: Any]()
        nowPlayingInfo[MPNowPlayingInfoPropertyElapsedPlaybackTime] = clamped
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nowPlayingInfo
    }

    /// Cycles Spotify-style: Off -> Shuffle -> Smart Shuffle (adds recommended tracks)
    func toggleShuffle() {
        let nextRaw = (shuffleMode.rawValue + 1) % 3
        shuffleMode = ShuffleMode(rawValue: nextRaw) ?? .off
        NotificationCenter.default.post(name: .shuffleStateChanged, object: nil)

        if shuffleMode == .smart, let seed = currentSong {
            YouTubeManager.shared.fetchRelatedSongs(for: seed) { [weak self] recs in
                guard let self = self, self.shuffleMode == .smart else { return }
                let existing = Set(self.queue.map { $0.id })
                let fresh = Array(recs.filter { !existing.contains($0.id) }.prefix(6))
                if !fresh.isEmpty {
                    self.queue.append(contentsOf: fresh)
                    NotificationCenter.default.post(name: .queueUpdated, object: nil)
                }
            }
        }
    }

    func toggleRepeat() {
        repeatMode = RepeatMode(rawValue: (repeatMode.rawValue + 1) % 3) ?? .off
        if !usingNativePlayer {
            let loopBool = repeatMode == .one ? "true" : "false"
            webView.evaluateJavaScript("let v = document.querySelector('video'); if(v) { v.loop = \(loopBool); }", completionHandler: nil)
        }
        NotificationCenter.default.post(name: .repeatStateChanged, object: nil)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard !usingNativePlayer else { return }
        let loopBool = repeatMode == .one ? "true" : "false"
        let speed = AudioSettingsManager.shared.playbackSpeed
        let vol = targetPlaybackVolume()
        let js = """
        (function() {
            window.__atEndedNotified = false;
            let attempts = 0;
            let starter = setInterval(function() {
                attempts++;
                let video = document.querySelector('video');
                if (video) {
                    video.loop = \(loopBool);
                    video.muted = false;
                    video.volume = \(vol);
                    video.playbackRate = \(speed);
                    video.play();
                    if (!video.paused || attempts > 15) { clearInterval(starter); }
                } else {
                    let btn = document.querySelector('.ytp-large-play-button, button[aria-label="Play"]');
                    if (btn) { btn.click(); }
                }
            }, 250);
        })();
        """
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard !usingNativePlayer, message.name == "timeObserver" else { return }

        if let msgString = message.body as? String, msgString == "TRACK_ENDED" {
            handleTrackCompleted()
            return
        }

        if let data = message.body as? [String: Any] {
            if let streamUrlStr = data["streamUrl"] as? String,
               !streamUrlStr.isEmpty,
               let url = URL(string: streamUrlStr),
               self.currentStreamURL != url {
                self.currentStreamURL = url
                NotificationCenter.default.post(name: .streamURLResolved, object: url)
            }

            if let cTime = data["currentTime"] as? Double,
               let dur = data["duration"] as? Double, dur > 0 {
                handleProgressTick(currentTime: cTime, duration: dur)
            }
        }
    }

    func sendDiscordRichPresence(song: Song) {
        guard !AudioSettingsManager.shared.isPrivateSession else { return }
        guard !song.isLocalImport,
              let webhookUrlString = UserDefaults.standard.string(forKey: "DiscordWebhook"),
              let url = URL(string: webhookUrlString) else { return }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let embed: [String: Any] = [
            "title": "🎧 Now Playing: \(song.title)",
            "description": "**Artist:** \(song.artist)\n[Listen on YouTube Music](https://music.youtube.com/watch?v=\(song.id))",
            "color": 1947988, // Spotify green
            "thumbnail": ["url": song.coverUrl ?? ""],
            "footer": ["text": "ArchiveTune iOS • Rich Presence"]
        ]

        let payload: [String: Any] = [
            "username": "ArchiveTune Status",
            "embeds": [embed]
        ]

        request.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        URLSession.shared.dataTask(with: request).resume()
    }

    private func updateNowPlayingInfo(song: Song) {
        let songId = song.id
        var nowPlayingInfo = [String: Any]()
        nowPlayingInfo[MPMediaItemPropertyTitle] = song.title
        nowPlayingInfo[MPMediaItemPropertyArtist] = song.artist
        nowPlayingInfo[MPNowPlayingInfoPropertyPlaybackRate] = Double(AudioSettingsManager.shared.playbackSpeed)
        nowPlayingInfo[MPNowPlayingInfoPropertyElapsedPlaybackTime] = 0.0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nowPlayingInfo

        ImageLoader.shared.fetchImage(urlString: song.coverUrl, size: 600) { [weak self] image in
            guard let image = image, self?.currentSong?.id == songId else { return }
            var currentInfo = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? nowPlayingInfo
            let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in return image }
            currentInfo[MPMediaItemPropertyArtwork] = artwork
            MPNowPlayingInfoCenter.default().nowPlayingInfo = currentInfo
        }
    }
}
