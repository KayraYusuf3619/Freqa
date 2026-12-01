import Foundation
import WebKit
import AVFoundation
import UIKit
import MediaPlayer

class HiddenPlayerManager: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    static let shared = HiddenPlayerManager()

    private var webView: WKWebView!
    private var avPlayer: AVPlayer?
    private var fadingOutPlayer: AVPlayer?
    private var playerItemStatusObserver: NSKeyValueObservation?
    private var silentKeepAlivePlayer: AVAudioPlayer?
    private var timeObserverToken: Any?
    private var usingNativePlayer = false
    private var webViewActive = false
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    private var fadeInTimer: Timer?
    private var fadeOutTimer: Timer?
    private var isTransitioningTrack = false
    private var lastRecordedPlaySongId: String?
    private var activeSongPlayStartTime: Date?
    private var activeLoadToken = UUID()
    private var hasHandedOffWebStreamToNative = false

    // Fast stream URL cache (valid 25 min) + pre-warmed AVPlayerItem for <1s start & true overlapping crossfade
    private struct CachedStream {
        let url: URL
        let headers: [String: String]
        let cachedAt: Date
    }
    private lazy var innerTubeSession: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.httpMaximumConnectionsPerHost = 6
        cfg.timeoutIntervalForRequest = 4.5
        cfg.urlCache = nil
        return URLSession(configuration: cfg)
    }()
    private var audioSessionActivated = false
    private var backupStream: (songId: String, url: URL, headers: [String: String])?
    private var streamCache: [String: CachedStream] = [:]
    private var preloadedSongId: String?
    private var preloadedURL: URL?
    private var preloadedHeaders: [String: String] = [:]
    private var preloadedPlayerItem: AVPlayerItem?
    private var preloadedPlayerItemSongId: String?
    private var nextShuffledIndex: Int?
    private var isPreloadingNext = false

    // Live Deciphered Stream URL (Used by DownloadManager for instant downloads)
    var currentStreamURL: URL?
    var currentStreamUserAgent: String = "com.google.ios.youtube/19.45.4 (iPhone16,2; U; CPU iOS 17_5_1 like Mac OS X;)"
    private let webUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1"

    // Playback State & Queue
    var queue: [Song] = []
    var upNextQueue: [Song] = []
    var playedHistory: [Song] = []
    var currentIndex: Int = 0
    var currentSong: Song?
    var currentContextName: String = "Freqa"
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
        guard !audioSessionActivated else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
            audioSessionActivated = true
            DispatchQueue.main.async {
                UIApplication.shared.beginReceivingRemoteControlEvents()
            }
        } catch {
            print("AudioSession error: \(error)")
        }
    }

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
        silentKeepAlivePlayer?.volume = 0.005
        silentKeepAlivePlayer?.prepareToPlay()
    }

    private func setupLifecycleObservers() {
        NotificationCenter.default.addObserver(self, selector: #selector(skipNext), name: NSNotification.Name("SkipNext"), object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(skipPrevious), name: NSNotification.Name("SkipPrevious"), object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(avPlayerDidFinish(_:)), name: .AVPlayerItemDidPlayToEndTime, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleEnteringBackground), name: UIApplication.willResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleEnteringBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleAudioInterruption), name: AVAudioSession.interruptionNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleRouteChange), name: AVAudioSession.routeChangeNotification, object: nil)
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
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [])
        try? AVAudioSession.sharedInstance().setActive(true)

        if usingNativePlayer {
            avPlayer?.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
            if avPlayer?.timeControlStatus != .playing {
                avPlayer?.play()
                avPlayer?.rate = AudioSettingsManager.shared.playbackSpeed
            }
            return
        }

        if let streamURL = currentStreamURL, !hasHandedOffWebStreamToNative {
            handoffWebStreamToNativeAVPlayer(streamURL: streamURL, seekTime: currentTime)
            return
        }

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
    }

    @objc private func handleRouteChange(_ notification: Notification) {
        guard let userInfo = notification.userInfo,
              let reasonValue = userInfo[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue) else { return }
        if reason == .oldDeviceUnavailable && isPlaying {
            DispatchQueue.main.async { self.pause() }
        }
    }

    @objc private func handleAudioInterruption(_ notification: Notification) {
        guard let userInfo = notification.userInfo,
              let typeValue = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }

        if type == .began {
            if isPlaying { pause() }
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
        }, 150);
        """
        config.userContentController.addUserScript(WKUserScript(source: monitorJS, injectionTime: .atDocumentEnd, forMainFrameOnly: false))

        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: config)
        webView.navigationDelegate = self
        webView.customUserAgent = webUserAgent
        ensureWebViewAttached()
    }

    private func setupRemoteTransportControls() {
        let commandCenter = MPRemoteCommandCenter.shared()
        commandCenter.playCommand.addTarget { [weak self] _ in self?.resume(); return .success }
        commandCenter.pauseCommand.addTarget { [weak self] _ in self?.pause(); return .success }
        commandCenter.togglePlayPauseCommand.addTarget { [weak self] _ in
            guard let self = self else { return .commandFailed }
            self.isPlaying ? self.pause() : self.resume()
            return .success
        }
        commandCenter.nextTrackCommand.addTarget { [weak self] _ in self?.skipNext(); return .success }
        commandCenter.previousTrackCommand.addTarget { [weak self] _ in self?.skipPrevious(); return .success }
        commandCenter.changePlaybackPositionCommand.addTarget { [weak self] event in
            if let positionEvent = event as? MPChangePlaybackPositionCommandEvent {
                self?.seek(to: positionEvent.positionTime)
                return .success
            }
            return .commandFailed
        }
    }

    // MARK: - Playback & Dual-Player Crossfade Engine
    func play(song: Song, inQueue newQueue: [Song]? = nil, contextName: String? = nil, recordPrevious: Bool = true, crossfadeDuration: Double = 0) {
        if !Thread.isMainThread {
            DispatchQueue.main.async {
                self.play(song: song, inQueue: newQueue, contextName: contextName, recordPrevious: recordPrevious, crossfadeDuration: crossfadeDuration)
            }
            return
        }

        ensureWebViewAttached()
        setupAudioSession()
        fadeInTimer?.invalidate()
        isTransitioningTrack = false
        hasHandedOffWebStreamToNative = false
        isPreloadingNext = false

        let loadToken = UUID()
        activeLoadToken = loadToken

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

        // Handle outgoing player: either smooth overlapping crossfade or instant clean teardown
        if crossfadeDuration > 0.5, usingNativePlayer, let outgoing = avPlayer {
            if let token = timeObserverToken {
                outgoing.removeTimeObserver(token)
                timeObserverToken = nil
            }
            playerItemStatusObserver?.invalidate()
            playerItemStatusObserver = nil

            // Stop any previously fading player
            fadeOutTimer?.invalidate()
            fadingOutPlayer?.pause()
            fadingOutPlayer = outgoing
            avPlayer = nil
            startFadeOut(player: outgoing, duration: crossfadeDuration)
        } else {
            stopAllPlayersCleanly()
        }

        if webViewActive {
            webViewActive = false
            webView.load(URLRequest(url: URL(string: "about:blank")!))
        }

        currentSong = song
        currentStreamURL = nil
        isPlaying = true
        currentTime = 0
        duration = 0
        activeSongPlayStartTime = Date()
        lastRecordedPlaySongId = nil

        updateNowPlayingInfo(song: song)
        DiscordRPCManager.shared.updatePresence(song: song, isPlaying: true, elapsed: 0, duration: 0)
        sendDiscordWebhookIfConfigured(song: song)
        FreqaTogetherManager.shared.notifyLocalPlay(song: song)
        NotificationCenter.default.post(name: .nowPlayingUpdated, object: song)
        NotificationCenter.default.post(name: .playbackStateChanged, object: nil)
        NotificationCenter.default.post(name: .queueUpdated, object: nil)

        // 1. Instant Offline Local File Playback
        if let localURL = DownloadManager.shared.localFileURL(for: song.id) {
            startNativeAVPlayer(with: localURL, headers: nil, startAt: 0, fallbackSong: nil, loadToken: loadToken, fadeInDuration: crossfadeDuration)
            return
        }

        // 2. Instant Pre-Warmed / Cached Stream URL (Zero freeze / true overlapping crossfade!)
        if preloadedSongId == song.id, let readyURL = preloadedURL {
            let readyHeaders = preloadedHeaders
            preloadedSongId = nil
            preloadedURL = nil
            preloadedHeaders = [:]
            currentStreamURL = readyURL
            if let ua = readyHeaders["User-Agent"] { currentStreamUserAgent = ua }
            NotificationCenter.default.post(name: .streamURLResolved, object: readyURL)
            startNativeAVPlayer(with: readyURL, headers: readyHeaders, startAt: 0, fallbackSong: song, loadToken: loadToken, fadeInDuration: crossfadeDuration)
            return
        }
        if let cached = streamCache[song.id], Date().timeIntervalSince(cached.cachedAt) < 1500 {
            currentStreamURL = cached.url
            if let ua = cached.headers["User-Agent"] { currentStreamUserAgent = ua }
            NotificationCenter.default.post(name: .streamURLResolved, object: cached.url)
            startNativeAVPlayer(with: cached.url, headers: cached.headers, startAt: 0, fallbackSong: song, loadToken: loadToken, fadeInDuration: crossfadeDuration)
            return
        }

        // 3. Resolve Native InnerTube Stream URL asynchronously (never blocks main thread)
        resolveNativeStreamURL(for: song) { [weak self] resolvedURL, headers in
            guard let self = self, self.activeLoadToken == loadToken else { return }
            if let streamURL = resolvedURL {
                self.currentStreamURL = streamURL
                if let ua = headers["User-Agent"] {
                    self.currentStreamUserAgent = ua
                }
                NotificationCenter.default.post(name: .streamURLResolved, object: streamURL)
                self.startNativeAVPlayer(with: streamURL, headers: headers, startAt: 0, fallbackSong: song, loadToken: loadToken, fadeInDuration: crossfadeDuration)
            } else {
                self.startWebViewFallback(for: song, loadToken: loadToken)
            }
        }
    }

    private func stopAllPlayersCleanly() {
        fadeInTimer?.invalidate()
        fadeOutTimer?.invalidate()
        if let token = timeObserverToken {
            avPlayer?.removeTimeObserver(token)
            timeObserverToken = nil
        }
        playerItemStatusObserver?.invalidate()
        playerItemStatusObserver = nil
        avPlayer?.pause()
        avPlayer = nil
        fadingOutPlayer?.pause()
        fadingOutPlayer = nil
    }

    private func startFadeOut(player: AVPlayer, duration: Double) {
        fadeOutTimer?.invalidate()
        let startVol = player.volume
        let steps = max(8, Int(duration * 15))
        var step = 0
        let interval = duration / Double(steps)
        let timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self, weak player] t in
            guard let player = player else {
                t.invalidate()
                return
            }
            step += 1
            let progress = Float(step) / Float(steps)
            player.volume = max(0.0, startVol * (1.0 - min(1.0, progress)))
            if step >= steps {
                t.invalidate()
                player.pause()
                if self?.fadingOutPlayer === player {
                    self?.fadingOutPlayer = nil
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        fadeOutTimer = timer
    }

    private func startFadeIn(player: AVPlayer, targetVolume: Float, duration: Double) {
        fadeInTimer?.invalidate()
        player.volume = 0.0
        let steps = max(8, Int(duration * 15))
        var step = 0
        let interval = duration / Double(steps)
        let timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak player] t in
            guard let player = player else {
                t.invalidate()
                return
            }
            step += 1
            let progress = Float(step) / Float(steps)
            player.volume = targetVolume * min(1.0, progress)
            if step >= steps {
                t.invalidate()
                player.volume = targetVolume
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        fadeInTimer = timer
    }

    private func peekNextSongForPreload() -> Song? {
        if let first = upNextQueue.first { return first }
        guard !queue.isEmpty else { return nil }
        if shuffleMode != .off && queue.count > 1 {
            if let idx = nextShuffledIndex, idx >= 0, idx < queue.count, idx != currentIndex {
                return queue[idx]
            }
            var pick = currentIndex
            var tries = 0
            while pick == currentIndex && tries < 10 {
                pick = Int.random(in: 0..<queue.count)
                tries += 1
            }
            nextShuffledIndex = pick
            return queue[pick]
        }
        if currentIndex + 1 < queue.count { return queue[currentIndex + 1] }
        if repeatMode == .all { return queue[0] }
        return nil
    }

    private func prewarmPlayerItem(for songId: String, url: URL, headers: [String: String]?) {
        let asset: AVURLAsset
        if let headers = headers, !headers.isEmpty {
            asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
        } else {
            asset = AVURLAsset(url: url)
        }
        asset.loadValuesAsynchronously(forKeys: ["playable", "duration"], completionHandler: nil)
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = 3.0
        preloadedPlayerItem = item
        preloadedPlayerItemSongId = songId
    }

    private func preloadNextTrackIfNeeded() {
        guard !isPreloadingNext, let nextSong = peekNextSongForPreload() else { return }
        if let localURL = DownloadManager.shared.localFileURL(for: nextSong.id) {
            if preloadedPlayerItemSongId != nextSong.id {
                prewarmPlayerItem(for: nextSong.id, url: localURL, headers: nil)
            }
            return
        }
        if preloadedSongId == nextSong.id && preloadedPlayerItemSongId == nextSong.id { return }
        if let cached = streamCache[nextSong.id], Date().timeIntervalSince(cached.cachedAt) < 1500 {
            preloadedSongId = nextSong.id
            preloadedURL = cached.url
            preloadedHeaders = cached.headers
            prewarmPlayerItem(for: nextSong.id, url: cached.url, headers: cached.headers)
            return
        }
        isPreloadingNext = true
        resolveNativeStreamURL(for: nextSong) { [weak self] url, headers in
            guard let self = self else { return }
            self.isPreloadingNext = false
            if let url = url {
                self.preloadedSongId = nextSong.id
                self.preloadedURL = url
                self.preloadedHeaders = headers
                self.prewarmPlayerItem(for: nextSong.id, url: url, headers: headers)
            }
        }
    }

    /// Quietly resolves and caches direct audio stream URLs for the top tracks so tapping plays nearly instantly.
    func prefetchStreamURLs(for songs: [Song]) {
        let candidates = songs.filter { !$0.isLocalImport && DownloadManager.shared.localFileURL(for: $0.id) == nil }
        for song in candidates.prefix(3) {
            if let cached = streamCache[song.id], Date().timeIntervalSince(cached.cachedAt) < 1500 {
                continue
            }
            resolveNativeStreamURL(for: song) { _, _ in }
        }
    }

    private func resolveNativeStreamURL(for song: Song, completion: @escaping (URL?, [String: String]) -> Void) {
        if let cached = streamCache[song.id], Date().timeIntervalSince(cached.cachedAt) < 1500 {
            DispatchQueue.main.async { completion(cached.url, cached.headers) }
            return
        }
        guard let url = URL(string: "https://www.youtube.com/youtubei/v1/player?prettyPrint=false") else {
            DispatchQueue.main.async { completion(nil, [:]) }
            return
        }

        let clients: [(ua: String, clientDict: [String: Any])] = [
            (
                "com.google.android.apps.youtube.vr.oculus/1.65.10 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip",
                [
                    "clientName": "ANDROID_VR",
                    "clientVersion": "1.65.10",
                    "deviceMake": "Oculus",
                    "deviceModel": "Quest 3",
                    "osName": "Android",
                    "osVersion": "12L",
                    "hl": "en",
                    "gl": "US"
                ]
            ),
            (
                "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)",
                [
                    "clientName": "IOS",
                    "clientVersion": "20.10.4",
                    "deviceMake": "Apple",
                    "deviceModel": "iPhone16,2",
                    "osName": "iPhone",
                    "osVersion": "18.3.2.22D82",
                    "hl": "en",
                    "gl": "US"
                ]
            )
        ]

        let lock = NSLock()
        var completed = false
        var remaining = clients.count

        let quality = AudioSettingsManager.shared.audioQuality
        let preferredItags: [Int]
        if quality == "Low" {
            preferredItags = [139, 140, 18]
        } else if quality == "Normal" {
            preferredItags = [140, 18, 139]
        } else {
            preferredItags = [141, 140, 18]
        }

        for client in clients {
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.timeoutInterval = 4.5
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue(client.ua, forHTTPHeaderField: "User-Agent")

            let payload: [String: Any] = [
                "videoId": song.id,
                "context": ["client": client.clientDict],
                "contentCheckOk": true,
                "racyCheckOk": true
            ]
            request.httpBody = try? JSONSerialization.data(withJSONObject: payload)

            innerTubeSession.dataTask(with: request) { [weak self] data, _, _ in
                var foundURL: URL?
                if let data = data,
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let streamingData = json["streamingData"] as? [String: Any] {
                    let adaptive = streamingData["adaptiveFormats"] as? [[String: Any]] ?? []
                    let muxed = streamingData["formats"] as? [[String: Any]] ?? []
                    let allFormats = adaptive + muxed
                    for itag in preferredItags {
                        if let match = allFormats.first(where: { ($0["itag"] as? Int) == itag }),
                           let urlStr = match["url"] as? String,
                           let streamURL = URL(string: urlStr) {
                            foundURL = streamURL
                            break
                        }
                    }
                    if foundURL == nil,
                       let hlsStr = streamingData["hlsManifestUrl"] as? String,
                       let hlsURL = URL(string: hlsStr) {
                        foundURL = hlsURL
                    }
                }

                lock.lock()
                if let winURL = foundURL {
                    let headers = ["User-Agent": client.ua]
                    if !completed {
                        completed = true
                        lock.unlock()
                        DispatchQueue.main.async {
                            self?.streamCache[song.id] = CachedStream(url: winURL, headers: headers, cachedAt: Date())
                            completion(winURL, headers)
                        }
                        return
                    } else {
                        lock.unlock()
                        DispatchQueue.main.async {
                            self?.backupStream = (songId: song.id, url: winURL, headers: headers)
                        }
                        return
                    }
                }
                remaining -= 1
                let allFailed = (!completed && remaining == 0)
                if allFailed { completed = true }
                lock.unlock()

                if allFailed {
                    DispatchQueue.main.async { completion(nil, [:]) }
                }
            }.resume()
        }
    }

    private func startWebViewFallback(for song: Song, loadToken: UUID) {
        guard activeLoadToken == loadToken else { return }
        usingNativePlayer = false
        webViewActive = true
        currentStreamUserAgent = webUserAgent
        silentKeepAlivePlayer?.play()
        if let url = URL(string: "https://m.youtube.com/watch?v=\(song.id)") {
            webView.load(URLRequest(url: url))
        }
    }

    private func handoffWebStreamToNativeAVPlayer(streamURL: URL, seekTime: Double) {
        guard !usingNativePlayer, !hasHandedOffWebStreamToNative else { return }
        hasHandedOffWebStreamToNative = true
        let token = activeLoadToken

        WKWebsiteDataStore.default().httpCookieStore.getAllCookies { [weak self] cookies in
            guard let self = self, self.activeLoadToken == token else { return }
            var headers: [String: String] = [
                "User-Agent": self.webUserAgent,
                "Origin": "https://m.youtube.com",
                "Referer": "https://m.youtube.com/"
            ]
            let ytCookies = cookies.filter { $0.domain.contains("youtube.com") || $0.domain.contains("googlevideo.com") }
            if !ytCookies.isEmpty {
                headers["Cookie"] = ytCookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
            }
            DispatchQueue.main.async {
                guard self.activeLoadToken == token else { return }
                self.webView.evaluateJavaScript("let v = document.querySelector('video'); if(v) { v.pause(); v.muted = true; }", completionHandler: nil)
                self.webView.load(URLRequest(url: URL(string: "about:blank")!))
                self.webViewActive = false
                self.silentKeepAlivePlayer?.pause()
                self.startNativeAVPlayer(with: streamURL, headers: headers, startAt: seekTime, fallbackSong: nil, loadToken: token, fadeInDuration: 0)
            }
        }
    }

    func playNext(_ song: Song) {
        upNextQueue.removeAll { $0.id == song.id }
        upNextQueue.insert(song, at: 0)
        FreqaTogetherManager.shared.notifyLocalAddToQueue(song: song, playNext: true)
        preloadedSongId = nil
        preloadNextTrackIfNeeded()
        NotificationCenter.default.post(name: .queueUpdated, object: nil)
    }

    func addToQueue(_ song: Song) {
        upNextQueue.append(song)
        FreqaTogetherManager.shared.notifyLocalAddToQueue(song: song, playNext: false)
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

    func moveInContextQueue(fromOffset: Int, toOffset: Int) {
        let base = currentIndex + 1
        let srcIdx = base + fromOffset
        let dstIdx = base + toOffset
        guard srcIdx >= base, srcIdx < queue.count, dstIdx >= base, dstIdx < queue.count else { return }
        let moved = queue.remove(at: srcIdx)
        queue.insert(moved, at: dstIdx)
        preloadedSongId = nil
        preloadedURL = nil
        preloadNextTrackIfNeeded()
        NotificationCenter.default.post(name: .queueUpdated, object: nil)
    }

    func removeFromContextQueue(atOffset offset: Int) {
        let idx = currentIndex + 1 + offset
        guard idx > currentIndex, idx < queue.count else { return }
        queue.remove(at: idx)
        preloadedSongId = nil
        preloadedURL = nil
        preloadNextTrackIfNeeded()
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

    private func startNativeAVPlayer(with url: URL, headers: [String: String]?, startAt: Double, fallbackSong: Song?, loadToken: UUID, fadeInDuration: Double) {
        guard activeLoadToken == loadToken else { return }
        usingNativePlayer = true
        silentKeepAlivePlayer?.pause()

        if let token = timeObserverToken {
            avPlayer?.removeTimeObserver(token)
            timeObserverToken = nil
        }
        playerItemStatusObserver?.invalidate()
        playerItemStatusObserver = nil

        let playerItem: AVPlayerItem
        if let songId = currentSong?.id, preloadedPlayerItemSongId == songId, let warmItem = preloadedPlayerItem {
            playerItem = warmItem
            preloadedPlayerItem = nil
            preloadedPlayerItemSongId = nil
        } else {
            let asset: AVURLAsset
            if let headers = headers, !headers.isEmpty {
                asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
            } else {
                asset = AVURLAsset(url: url)
            }
            playerItem = AVPlayerItem(asset: asset)
        }
        playerItem.preferredForwardBufferDuration = 1.0

        let newPlayer = AVPlayer(playerItem: playerItem)
        newPlayer.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
        newPlayer.automaticallyWaitsToMinimizeStalling = false
        avPlayer = newPlayer

        let targetVolume = targetPlaybackVolume()
        newPlayer.volume = fadeInDuration > 0.5 ? 0.0 : targetVolume

        if startAt > 0.5 {
            let cm = CMTime(seconds: startAt, preferredTimescale: 600)
            newPlayer.seek(to: cm)
        }

        var didStartFadeIn = false
        let speed = AudioSettingsManager.shared.playbackSpeed

        playerItemStatusObserver = playerItem.observe(\.status, options: [.new, .initial]) { [weak self] item, _ in
            guard let self = self, self.activeLoadToken == loadToken else { return }
            DispatchQueue.main.async {
                if item.status == .readyToPlay {
                    if self.isPlaying {
                        newPlayer.playImmediately(atRate: speed)
                        if fadeInDuration > 0.5 && !didStartFadeIn {
                            didStartFadeIn = true
                            self.startFadeIn(player: newPlayer, targetVolume: targetVolume, duration: fadeInDuration)
                        }
                    }
                } else if item.status == .failed, let fbSong = fallbackSong {
                    if let backup = self.backupStream, backup.songId == fbSong.id {
                        self.backupStream = nil
                        self.streamCache[fbSong.id] = CachedStream(url: backup.url, headers: backup.headers, cachedAt: Date())
                        self.startNativeAVPlayer(with: backup.url, headers: backup.headers, startAt: startAt, fallbackSong: fbSong, loadToken: loadToken, fadeInDuration: fadeInDuration)
                    } else {
                        self.startWebViewFallback(for: fbSong, loadToken: loadToken)
                    }
                }
            }
        }

        if isPlaying {
            newPlayer.playImmediately(atRate: speed)
            if fadeInDuration > 0.5 && playerItem.status == .readyToPlay && !didStartFadeIn {
                didStartFadeIn = true
                startFadeIn(player: newPlayer, targetVolume: targetVolume, duration: fadeInDuration)
            }
        }
        // Immediately preload next track in background for instant, gapless transitions
        preloadNextTrackIfNeeded()

        let interval = CMTime(seconds: 0.1, preferredTimescale: CMTimeScale(NSEC_PER_SEC))
        timeObserverToken = newPlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            guard let self = self,
                  self.avPlayer === newPlayer,
                  let item = newPlayer.currentItem else { return }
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

        if let song = currentSong {
            DiscordRPCManager.shared.syncPlaybackTick(song: song, isPlaying: isPlaying, elapsed: cTime, duration: dur)
        }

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

        // TRUE OVERLAPPING CROSSFADE: start next track while current track fades out!
        let crossfade = AudioSettingsManager.shared.crossfadeSeconds
        if crossfade > 0.5,
           usingNativePlayer,
           dur > crossfade + 3.0,
           (dur - cTime) <= crossfade,
           repeatMode != .one,
           !isTransitioningTrack,
           !AudioSettingsManager.shared.sleepAtEndOfTrack {
            isTransitioningTrack = true
            advanceTrack(withCrossfade: min(crossfade, max(1.0, dur - cTime)))
        }
    }

    private func targetPlaybackVolume() -> Float {
        return AudioSettingsManager.shared.isAudioNormalizationEnabled ? 0.85 : 1.0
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
        guard let player = avPlayer, usingNativePlayer else {
            pause()
            return
        }
        let startVol = player.volume
        let steps = 20
        var step = 0
        fadeOutTimer?.invalidate()
        let timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self, weak player] t in
            step += 1
            player?.volume = max(0.0, startVol * (1.0 - Float(step) / Float(steps)))
            if step >= steps {
                t.invalidate()
                self?.pause()
                player?.volume = self?.targetPlaybackVolume() ?? 1.0
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        fadeOutTimer = timer
    }

    func applyPlaybackSpeed(_ speed: Float) {
        if usingNativePlayer {
            if isPlaying { avPlayer?.rate = speed }
        } else {
            webView.evaluateJavaScript("let v = document.querySelector('video'); if(v) { v.playbackRate = \(speed); }", completionHandler: nil)
        }
        var nowPlayingInfo = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [String: Any]()
        nowPlayingInfo[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? Double(speed) : 0.0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nowPlayingInfo
        if isPlaying, let song = currentSong, duration > 1 {
            DiscordRPCManager.shared.updatePresence(song: song, isPlaying: true, elapsed: currentTime, duration: duration)
        }
    }

    func applyAudioSettings() {
        setPlayerVolume(targetPlaybackVolume())
        applyPlaybackSpeed(AudioSettingsManager.shared.playbackSpeed)
    }

    @objc private func avPlayerDidFinish(_ notification: Notification) {
        guard usingNativePlayer else { return }
        // Ignore end notification from an outgoing crossfading player!
        if let finishedItem = notification.object as? AVPlayerItem,
           finishedItem !== avPlayer?.currentItem {
            return
        }
        handleTrackCompleted()
    }

    private func handleTrackCompleted() {
        if AudioSettingsManager.shared.consumeEndOfTrackSleepIfNeeded() {
            pause()
            return
        }
        if repeatMode == .one {
            if usingNativePlayer {
                avPlayer?.seek(to: .zero) { [weak self] _ in
                    guard let self = self else { return }
                    DiscordRPCManager.shared.updatePresence(song: self.currentSong, isPlaying: true, elapsed: 0, duration: self.duration)
                }
                avPlayer?.play()
                avPlayer?.rate = AudioSettingsManager.shared.playbackSpeed
            } else {
                seek(to: 0)
                resume()
            }
        } else {
            advanceTrack(withCrossfade: 0)
        }
    }

    @objc func skipNext() {
        advanceTrack(withCrossfade: 0)
    }

    func advanceTrack(withCrossfade crossfade: Double) {
        if !upNextQueue.isEmpty {
            let nextPriority = upNextQueue.removeFirst()
            play(song: nextPriority, crossfadeDuration: crossfade)
            return
        }

        guard !queue.isEmpty else { return }

        if shuffleMode != .off && queue.count > 1 {
            var nextIdx = nextShuffledIndex ?? currentIndex
            nextShuffledIndex = nil
            var attempts = 0
            while (nextIdx == currentIndex || nextIdx < 0 || nextIdx >= queue.count) && attempts < 10 {
                nextIdx = Int.random(in: 0..<queue.count)
                attempts += 1
            }
            currentIndex = nextIdx
            play(song: queue[currentIndex], crossfadeDuration: crossfade)
            return
        }

        if currentIndex + 1 < queue.count {
            currentIndex += 1
            play(song: queue[currentIndex], crossfadeDuration: crossfade)
        } else if repeatMode == .all {
            currentIndex = 0
            play(song: queue[currentIndex], crossfadeDuration: crossfade)
        } else if AudioSettingsManager.shared.isAutoplayEnabled, let seedSong = currentSong {
            YouTubeManager.shared.fetchRelatedSongs(for: seedSong) { [weak self] related in
                guard let self = self else { return }
                let existingIds = Set(self.queue.map { $0.id })
                let fresh = related.filter { !existingIds.contains($0.id) }
                if let first = fresh.first {
                    self.queue.append(contentsOf: fresh)
                    self.currentIndex = self.queue.firstIndex(of: first) ?? (self.queue.count - fresh.count)
                    self.play(song: first, crossfadeDuration: crossfade)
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
        fadingOutPlayer?.pause()
        if usingNativePlayer {
            avPlayer?.pause()
        } else {
            webView.evaluateJavaScript("document.querySelector('video')?.pause();", completionHandler: nil)
        }
        FreqaTogetherManager.shared.notifyLocalPause()
        DiscordRPCManager.shared.updatePresence(song: currentSong, isPlaying: false, elapsed: currentTime, duration: duration)
        var nowPlayingInfo = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [String: Any]()
        nowPlayingInfo[MPNowPlayingInfoPropertyPlaybackRate] = 0.0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nowPlayingInfo
        NotificationCenter.default.post(name: .playbackStateChanged, object: nil)
    }

    func resume() {
        isPlaying = true
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [])
        try? AVAudioSession.sharedInstance().setActive(true)
        let speed = AudioSettingsManager.shared.playbackSpeed
        if usingNativePlayer {
            avPlayer?.play()
            avPlayer?.rate = speed
        } else {
            silentKeepAlivePlayer?.play()
            webView.evaluateJavaScript("let v = document.querySelector('video'); if(v) { v.playbackRate = \(speed); v.play(); }", completionHandler: nil)
        }
        FreqaTogetherManager.shared.notifyLocalResume()
        DiscordRPCManager.shared.updatePresence(song: currentSong, isPlaying: true, elapsed: currentTime, duration: duration)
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
            avPlayer?.seek(to: cmTime, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
                guard let self = self else { return }
                DiscordRPCManager.shared.updatePresence(song: self.currentSong, isPlaying: self.isPlaying, elapsed: clamped, duration: self.duration)
            }
        } else {
            webView.evaluateJavaScript("let v = document.querySelector('video'); if(v) { v.currentTime = \(clamped); }", completionHandler: nil)
            DiscordRPCManager.shared.updatePresence(song: currentSong, isPlaying: isPlaying, elapsed: clamped, duration: duration)
        }
        FreqaTogetherManager.shared.notifyLocalSeek(to: clamped)
        var nowPlayingInfo = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [String: Any]()
        nowPlayingInfo[MPNowPlayingInfoPropertyElapsedPlaybackTime] = clamped
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nowPlayingInfo
    }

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
        guard !usingNativePlayer, webViewActive else { return }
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
        guard !usingNativePlayer, webViewActive, message.name == "timeObserver" else { return }

        if let msgString = message.body as? String, msgString == "TRACK_ENDED" {
            handleTrackCompleted()
            return
        }

        if let data = message.body as? [String: Any] {
            let cTime = data["currentTime"] as? Double ?? 0
            let dur = data["duration"] as? Double ?? 0

            if let streamUrlStr = data["streamUrl"] as? String,
               !streamUrlStr.isEmpty,
               let url = URL(string: streamUrlStr),
               self.currentStreamURL != url {
                self.currentStreamURL = url
                NotificationCenter.default.post(name: .streamURLResolved, object: url)
                handoffWebStreamToNativeAVPlayer(streamURL: url, seekTime: cTime)
                return
            }

            if dur > 0 {
                handleProgressTick(currentTime: cTime, duration: dur)
            }
        }
    }

    private func sendDiscordWebhookIfConfigured(song: Song) {
        guard !AudioSettingsManager.shared.isPrivateSession else { return }
        guard !song.isLocalImport,
              let webhookUrlString = UserDefaults.standard.string(forKey: "DiscordWebhook"),
              !webhookUrlString.isEmpty,
              let url = URL(string: webhookUrlString) else { return }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let embed: [String: Any] = [
            "title": "🎧 Now Playing: \(song.title)",
            "description": "**Artist:** \(song.artist)\n[Listen on YouTube Music](https://music.youtube.com/watch?v=\(song.id))",
            "color": 1947988,
            "thumbnail": ["url": song.coverUrl ?? ""],
            "footer": ["text": "Freqa iOS"]
        ]

        let payload: [String: Any] = [
            "username": "Freqa Status",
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
        if let album = song.album { nowPlayingInfo[MPMediaItemPropertyAlbumTitle] = album }
        nowPlayingInfo[MPNowPlayingInfoPropertyPlaybackRate] = Double(AudioSettingsManager.shared.playbackSpeed)
        nowPlayingInfo[MPNowPlayingInfoPropertyElapsedPlaybackTime] = 0.0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nowPlayingInfo

        ImageLoader.shared.fetchImage(song: song, size: 600) { [weak self] image in
            guard let image = image, self?.currentSong?.id == songId else { return }
            var currentInfo = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? nowPlayingInfo
            let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in return image }
            currentInfo[MPMediaItemPropertyArtwork] = artwork
            MPNowPlayingInfoCenter.default().nowPlayingInfo = currentInfo
        }
    }
}
