import Foundation
import WebKit
import CryptoKit
import UIKit

/// Resolved playable/downloadable audio stream with all required HTTP headers & metadata.
struct ResolvedAudioStream {
    let videoId: String
    let url: URL
    let headers: [String: String]
    let contentLength: Int64
    let isHLS: Bool
    let isAudioOnly: Bool
    let sourceName: String
    let resolvedAt: Date

    var isFresh: Bool {
        return Date().timeIntervalSince(resolvedAt) < 1500
    }
}

/// High-speed, BotGuard-resilient YouTube audio stream resolver shared by BOTH
/// HiddenPlayerManager (playback) and DownloadManager (offline downloads).
///
/// v3.3.2 Fix: Strictly binds every captured stream URL to its exact `videoId`,
/// clears `<video>` src before loading the next track, permanently tracks previously
/// seen URLs so stale `video.currentSrc` can NEVER be attributed to a new song,
/// and prioritizes active playback above background downloads/prefetch.
final class StreamResolver: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    static let shared = StreamResolver()

    enum Priority: Int {
        case background = 0
        case download = 1
        case playback = 2
    }

    private let cacheLock = NSLock()
    private var streamCache: [String: ResolvedAudioStream] = [:]
    private var cachedVisitorData: String?
    private var visitorDataFetchedAt: Date?

    private lazy var apiSession: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.httpMaximumConnectionsPerHost = 8
        cfg.timeoutIntervalForRequest = 4.5
        cfg.urlCache = nil
        return URLSession(configuration: cfg)
    }()

    private lazy var probeSession: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.httpMaximumConnectionsPerHost = 8
        cfg.timeoutIntervalForRequest = 3.0
        cfg.urlCache = nil
        return URLSession(configuration: cfg)
    }()

    private struct WebExtractRequest {
        let videoId: String
        let preferNonHLS: Bool
        let priority: Priority
        let token: UUID
        let completion: (ResolvedAudioStream?) -> Void
    }

    // Persistent warm, muted WKWebView exclusively for BotGuard-authenticated stream URL extraction
    private var extractorWebView: WKWebView?
    private var isWebViewBooted = false
    private var webExtractQueue: [WebExtractRequest] = []
    private var activeWebExtraction: WebExtractRequest?
    private var webExtractionTimeout: DispatchWorkItem?
    /// Remember URLs already assigned to OTHER videoIds so a lingering video.currentSrc can NEVER cross-contaminate!
    private var assignedURLToVideoId: [String: String] = [:]

    let mobileSafariUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_3 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Mobile/15E148 Safari/604.1"

    private struct InnerTubeClient {
        let name: String
        let clientNameHeader: String
        let clientVersionHeader: String
        let ua: String
        let makeClientDict: (String?) -> [String: Any]
    }

    private let clients: [InnerTubeClient] = [
        InnerTubeClient(
            name: "ANDROID_VR_161",
            clientNameHeader: "28",
            clientVersionHeader: "1.61.48",
            ua: "com.google.android.apps.youtube.vr.oculus/1.61.48 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip",
            makeClientDict: { vd in
                var d: [String: Any] = [
                    "clientName": "ANDROID_VR",
                    "clientVersion": "1.61.48",
                    "deviceMake": "Oculus",
                    "deviceModel": "Quest 3",
                    "osName": "Android",
                    "osVersion": "12L",
                    "androidSdkVersion": 32,
                    "hl": "en",
                    "gl": "US"
                ]
                if let vd = vd { d["visitorData"] = vd }
                return d
            }
        ),
        InnerTubeClient(
            name: "ANDROID_VR_165",
            clientNameHeader: "28",
            clientVersionHeader: "1.65.10",
            ua: "com.google.android.apps.youtube.vr.oculus/1.65.10 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip",
            makeClientDict: { vd in
                var d: [String: Any] = [
                    "clientName": "ANDROID_VR",
                    "clientVersion": "1.65.10",
                    "deviceMake": "Oculus",
                    "deviceModel": "Quest 3",
                    "osName": "Android",
                    "osVersion": "12L",
                    "androidSdkVersion": 32,
                    "hl": "en",
                    "gl": "US"
                ]
                if let vd = vd { d["visitorData"] = vd }
                return d
            }
        ),
        InnerTubeClient(
            name: "IOS_21",
            clientNameHeader: "5",
            clientVersionHeader: "21.02.3",
            ua: "com.google.ios.youtube/21.02.3 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)",
            makeClientDict: { vd in
                var d: [String: Any] = [
                    "clientName": "IOS",
                    "clientVersion": "21.02.3",
                    "deviceMake": "Apple",
                    "deviceModel": "iPhone16,2",
                    "osName": "iPhone",
                    "osVersion": "18.3.2.22D82",
                    "hl": "en",
                    "gl": "US"
                ]
                if let vd = vd { d["visitorData"] = vd }
                return d
            }
        )
    ]

    override init() {
        super.init()
        refreshVisitorData(force: false) { _ in }
    }

    /// Pre-warms visitorData + muted m.youtube.com WebView right at launch so first song starts fast.
    func warmUp() {
        refreshVisitorData(force: false) { _ in }
        DispatchQueue.main.async {
            self.setupExtractorWebViewIfNeeded()
        }
    }

    func cachedStream(for videoId: String) -> ResolvedAudioStream? {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        if let entry = streamCache[videoId], entry.isFresh, entry.videoId == videoId {
            return entry
        }
        return nil
    }

    func storeCachedStream(_ stream: ResolvedAudioStream, for videoId: String) {
        guard stream.videoId == videoId else { return }
        cacheLock.lock()
        streamCache[videoId] = stream
        cacheLock.unlock()
    }

    func invalidateCache(for videoId: String) {
        cacheLock.lock()
        streamCache.removeValue(forKey: videoId)
        cacheLock.unlock()
    }

    /// Pure-function URL ownership validator (unit-tested in FreqaTests).
    static func isURLValidForVideo(urlString: String, targetVideoId: String, pageVideoId: String?, previouslyAssigned: [String: String]) -> Bool {
        guard urlString.hasPrefix("http"), !urlString.hasPrefix("blob:") else { return false }
        guard urlString.contains("googlevideo.com") || urlString.contains(".m3u8") else { return false }
        // Never allow a URL already assigned to a different song!
        if let owner = previouslyAssigned[urlString], owner != targetVideoId {
            return false
        }
        // If the page reports an explicit video_id, it MUST match targetVideoId!
        if let pvid = pageVideoId, !pvid.isEmpty, pvid != targetVideoId {
            return false
        }
        return true
    }

    // MARK: - Public Resolution API

    func resolveStream(
        for videoId: String,
        preferNonHLS: Bool = false,
        priority: Priority = .playback,
        allowWebView: Bool = true,
        completion: @escaping (ResolvedAudioStream?) -> Void
    ) {
        if let cached = cachedStream(for: videoId), (!preferNonHLS || !cached.isHLS) {
            DispatchQueue.main.async { completion(cached) }
            return
        }

        ensureVisitorData { [weak self] vd in
            guard let self = self else { return }
            self.raceInnerTubeClients(videoId: videoId, visitorData: vd, preferNonHLS: preferNonHLS) { [weak self] innerStream in
                guard let self = self else { return }
                if let stream = innerStream {
                    self.storeCachedStream(stream, for: videoId)
                    DispatchQueue.main.async { completion(stream) }
                    return
                }
                guard allowWebView else {
                    DispatchQueue.main.async { completion(nil) }
                    return
                }
                self.extractViaWarmWebView(videoId: videoId, preferNonHLS: preferNonHLS, priority: priority) { webStream in
                    if let webStream = webStream {
                        self.storeCachedStream(webStream, for: videoId)
                    }
                    DispatchQueue.main.async { completion(webStream) }
                }
            }
        }
    }

    // MARK: - VisitorData Management

    private func ensureVisitorData(completion: @escaping (String?) -> Void) {
        cacheLock.lock()
        let current = cachedVisitorData
        let age = visitorDataFetchedAt.map { Date().timeIntervalSince($0) } ?? 9999
        cacheLock.unlock()

        if let current = current, age < 900 {
            completion(current)
            return
        }
        refreshVisitorData(force: true, completion: completion)
    }

    private func refreshVisitorData(force: Bool, completion: @escaping (String?) -> Void) {
        guard let url = URL(string: "https://www.youtube.com/youtubei/v1/visitor_id?prettyPrint=false") else {
            completion(nil)
            return
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 3.0
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let payload: [String: Any] = [
            "context": [
                "client": [
                    "clientName": "WEB",
                    "clientVersion": "2.20250310.01.00"
                ]
            ]
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: payload)

        apiSession.dataTask(with: req) { [weak self] data, _, _ in
            var found: String?
            if let data = data,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let rc = json["responseContext"] as? [String: Any],
               let vd = rc["visitorData"] as? String, !vd.isEmpty {
                found = vd
            }
            if let vd = found {
                self?.cacheLock.lock()
                self?.cachedVisitorData = vd
                self?.visitorDataFetchedAt = Date()
                self?.cacheLock.unlock()
            }
            completion(found)
        }.resume()
    }

    // MARK: - Parallel InnerTube Race + 40ms Past-1MB Probe

    private func addSignedInAuthIfAvailable(to request: inout URLRequest) {
        guard let cookies = UserDefaults.standard.string(forKey: "YTCookies"),
              let sapisid = UserDefaults.standard.string(forKey: "SAPISID"),
              !cookies.isEmpty, !sapisid.isEmpty else { return }
        let origin = "https://www.youtube.com"
        let ts = Int(Date().timeIntervalSince1970)
        let hash = Insecure.SHA1.hash(data: Data("\(ts) \(sapisid) \(origin)".utf8))
        let hex = hash.map { String(format: "%02x", $0) }.joined()
        request.setValue(cookies, forHTTPHeaderField: "Cookie")
        request.setValue(origin, forHTTPHeaderField: "Origin")
        request.setValue("SAPISIDHASH \(ts)_\(hex)", forHTTPHeaderField: "Authorization")
        request.setValue("0", forHTTPHeaderField: "X-Goog-AuthUser")
    }

    private func raceInnerTubeClients(
        videoId: String,
        visitorData: String?,
        preferNonHLS: Bool,
        completion: @escaping (ResolvedAudioStream?) -> Void
    ) {
        guard let endpoint = URL(string: "https://www.youtube.com/youtubei/v1/player?prettyPrint=false") else {
            completion(nil)
            return
        }

        let quality = AudioSettingsManager.shared.audioQuality
        let preferredItags: [Int]
        if quality == "Low" {
            preferredItags = [139, 140, 18]
        } else if quality == "Normal" {
            preferredItags = [140, 139, 18]
        } else {
            preferredItags = [141, 140, 139, 18]
        }

        let lock = NSLock()
        var finished = false
        var remaining = clients.count

        func completeIfFirst(_ stream: ResolvedAudioStream?) {
            lock.lock()
            if finished {
                lock.unlock()
                return
            }
            if let stream = stream {
                finished = true
                lock.unlock()
                completion(stream)
                return
            }
            remaining -= 1
            if remaining <= 0 {
                finished = true
                lock.unlock()
                completion(nil)
            } else {
                lock.unlock()
            }
        }

        for client in clients {
            var req = URLRequest(url: endpoint)
            req.httpMethod = "POST"
            req.timeoutInterval = 4.0
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue(client.ua, forHTTPHeaderField: "User-Agent")
            req.setValue(client.clientNameHeader, forHTTPHeaderField: "X-YouTube-Client-Name")
            req.setValue(client.clientVersionHeader, forHTTPHeaderField: "X-YouTube-Client-Version")
            if let vd = visitorData {
                req.setValue(vd, forHTTPHeaderField: "X-Goog-Visitor-Id")
            }
            if client.name.hasPrefix("ANDROID_VR") {
                addSignedInAuthIfAvailable(to: &req)
            }

            let payload: [String: Any] = [
                "videoId": videoId,
                "context": ["client": client.makeClientDict(visitorData)],
                "contentCheckOk": true,
                "racyCheckOk": true
            ]
            req.httpBody = try? JSONSerialization.data(withJSONObject: payload)

            apiSession.dataTask(with: req) { [weak self] data, _, _ in
                guard let self = self,
                      let data = data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let streamingData = json["streamingData"] as? [String: Any] else {
                    completeIfFirst(nil)
                    return
                }

                // Verify response videoDetails matches requested videoId
                if let details = json["videoDetails"] as? [String: Any],
                   let respVid = details["videoId"] as? String,
                   !respVid.isEmpty, respVid != videoId {
                    completeIfFirst(nil)
                    return
                }

                let adaptive = streamingData["adaptiveFormats"] as? [[String: Any]] ?? []
                let muxed = streamingData["formats"] as? [[String: Any]] ?? []
                let allFormats = adaptive + muxed

                var candidateURL: URL?
                var contentLength: Int64 = 0
                var isAudioOnly = true
                var isHLS = false

                for itag in preferredItags {
                    if let match = allFormats.first(where: { ($0["itag"] as? Int) == itag }),
                       let urlStr = match["url"] as? String,
                       let u = URL(string: urlStr) {
                        candidateURL = u
                        if let clStr = match["contentLength"] as? String, let cl = Int64(clStr) {
                            contentLength = cl
                        } else if let clNum = match["contentLength"] as? Int64 {
                            contentLength = clNum
                        }
                        isAudioOnly = (itag != 18)
                        break
                    }
                }

                if candidateURL == nil,
                   let anyAudio = adaptive.first(where: {
                       let mime = ($0["mimeType"] as? String ?? "").lowercased()
                       return mime.contains("audio/mp4") && ($0["url"] as? String)?.isEmpty == false
                   }),
                   let urlStr = anyAudio["url"] as? String,
                   let u = URL(string: urlStr) {
                    candidateURL = u
                    if let clStr = anyAudio["contentLength"] as? String, let cl = Int64(clStr) {
                        contentLength = cl
                    }
                    isAudioOnly = true
                }

                if candidateURL == nil, !preferNonHLS,
                   let hlsStr = streamingData["hlsManifestUrl"] as? String,
                   let u = URL(string: hlsStr) {
                    candidateURL = u
                    isHLS = true
                }

                guard let finalURL = candidateURL else {
                    completeIfFirst(nil)
                    return
                }

                var streamHeaders: [String: String] = ["User-Agent": client.ua]
                if let cookies = UserDefaults.standard.string(forKey: "YTCookies"), !cookies.isEmpty, client.name.hasPrefix("ANDROID_VR") {
                    streamHeaders["Cookie"] = cookies
                }

                self.probeStreamHealth(url: finalURL, headers: streamHeaders, contentLength: contentLength, isHLS: isHLS) { healthy in
                    if healthy {
                        let resolved = ResolvedAudioStream(
                            videoId: videoId,
                            url: finalURL,
                            headers: streamHeaders,
                            contentLength: contentLength,
                            isHLS: isHLS,
                            isAudioOnly: isAudioOnly,
                            sourceName: client.name,
                            resolvedAt: Date()
                        )
                        completeIfFirst(resolved)
                    } else {
                        completeIfFirst(nil)
                    }
                }
            }.resume()
        }
    }

    private func probeStreamHealth(
        url: URL,
        headers: [String: String],
        contentLength: Int64,
        isHLS: Bool,
        completion: @escaping (Bool) -> Void
    ) {
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 3.0
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }

        if !isHLS {
            let probeOffset: Int64
            if contentLength > 1_300_000 {
                probeOffset = 1_200_000
            } else if contentLength > 65_536 {
                probeOffset = contentLength - 16_384
            } else {
                probeOffset = 0
            }
            req.setValue("bytes=\(probeOffset)-\(probeOffset + 1023)", forHTTPHeaderField: "Range")
        }

        probeSession.dataTask(with: req) { data, response, error in
            guard error == nil, let http = response as? HTTPURLResponse else {
                completion(false)
                return
            }
            let ok = (200...299).contains(http.statusCode) && (data?.count ?? 0) > 0
            completion(ok)
        }.resume()
    }

    // MARK: - Persistent Warm Muted WKWebView BotGuard Extractor (Strictly Video-ID Verified!)

    private func setupExtractorWebViewIfNeeded() {
        guard extractorWebView == nil else { return }

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.mediaTypesRequiringUserActionForPlayback = []
        config.allowsInlineMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = false
        config.userContentController.add(self, name: "freqaStream")

        // Delete MediaSource so m.youtube.com uses direct progressive/HLS URLs,
        // keep audio permanently muted, AND strictly tag every reported URL with current page video_id!
        let hookJS = """
        (function() {
            try { delete window.MediaSource; } catch(e) {}
            try { delete window.ManagedMediaSource; } catch(e) {}
            try { delete window.WebKitMediaSource; } catch(e) {}
            Object.defineProperty(document, 'hidden', { get: function() { return false; }, configurable: true });
            Object.defineProperty(document, 'visibilityState', { get: function() { return 'visible'; }, configurable: true });

            window.__freqaTargetId = "";
            window.__freqaSeenUrls = {};

            function currentPageVideoId() {
                try {
                    var p = document.querySelector('#movie_player');
                    if (p && typeof p.getVideoData === 'function') {
                        var vd = p.getVideoData();
                        if (vd && vd.video_id) return String(vd.video_id);
                    }
                } catch(e) {}
                try {
                    var sp = new URLSearchParams(window.location.search);
                    var v = sp.get('v');
                    if (v) return v;
                } catch(e) {}
                return "";
            }

            function reportUrl(u, source) {
                if (!u || typeof u !== 'string') return;
                if (u.indexOf('http') !== 0 || u.indexOf('blob:') === 0) return;
                if (u.indexOf('googlevideo.com') === -1 && u.indexOf('.m3u8') === -1) return;
                var p = document.querySelector('#movie_player, .html5-video-player');
                if (p && p.classList.contains('ad-showing')) return;
                var pageVid = currentPageVideoId();
                var target = window.__freqaTargetId || "";
                if (target && pageVid && pageVid !== target) return;
                if (target && !pageVid) return;
                if (window.__freqaSeenUrls[u]) return;
                window.__freqaSeenUrls[u] = pageVid || target || "1";
                try {
                    window.webkit.messageHandlers.freqaStream.postMessage({
                        url: u,
                        source: source,
                        pageVideoId: pageVid
                    });
                } catch(e) {}
            }

            try {
                var desc = Object.getOwnPropertyDescriptor(HTMLMediaElement.prototype, 'src');
                if (desc && desc.set) {
                    Object.defineProperty(HTMLMediaElement.prototype, 'src', {
                        get: function() { return desc.get.call(this); },
                        set: function(val) {
                            this.muted = true;
                            this.volume = 0;
                            if (val) reportUrl(String(val), 'srcSetter');
                            return desc.set.call(this, val);
                        },
                        configurable: true
                    });
                }
            } catch(e) {}

            setInterval(function() {
                var v = document.querySelector('video');
                if (v) {
                    v.muted = true;
                    v.volume = 0;
                    var p = document.querySelector('#movie_player, .html5-video-player');
                    var isAd = p && p.classList.contains('ad-showing');
                    if (isAd) {
                        if (!isNaN(v.duration) && v.duration > 0) v.currentTime = v.duration;
                        var sb = document.querySelector('.ytp-ad-skip-button, .ytp-ad-skip-button-modern, .ytp-skip-ad-button');
                        if (sb) sb.click();
                        return;
                    }
                    if (v.currentSrc && v.currentSrc.indexOf('http') === 0 && v.currentSrc.indexOf('blob:') === -1) {
                        var pageVid = currentPageVideoId();
                        if (window.__freqaTargetId && pageVid === window.__freqaTargetId) {
                            reportUrl(v.currentSrc, 'currentSrc');
                            v.pause();
                        }
                    }
                }
            }, 120);
        })();
        """
        config.userContentController.addUserScript(WKUserScript(source: hookJS, injectionTime: .atDocumentStart, forMainFrameOnly: false))

        let wv = WKWebView(frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: config)
        wv.navigationDelegate = self
        wv.customUserAgent = mobileSafariUA
        wv.alpha = 0.01
        wv.isUserInteractionEnabled = false
        extractorWebView = wv
        ensureExtractorAttached()

        if let homeURL = URL(string: "https://m.youtube.com/") {
            wv.load(URLRequest(url: homeURL))
        }
    }

    private func ensureExtractorAttached() {
        guard let wv = extractorWebView, wv.superview == nil else { return }
        let scenes = UIApplication.shared.connectedScenes
        let windowScene = scenes.first { $0.activationState == .foregroundActive } as? UIWindowScene ?? scenes.first as? UIWindowScene
        if let window = windowScene?.windows.first(where: { $0.isKeyWindow }) ?? windowScene?.windows.first {
            window.addSubview(wv)
        }
    }

    private func extractViaWarmWebView(
        videoId: String,
        preferNonHLS: Bool,
        priority: Priority,
        completion: @escaping (ResolvedAudioStream?) -> Void
    ) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.setupExtractorWebViewIfNeeded()
            self.ensureExtractorAttached()

            let req = WebExtractRequest(
                videoId: videoId,
                preferNonHLS: preferNonHLS,
                priority: priority,
                token: UUID(),
                completion: completion
            )

            // Playback requests preempt stale queued playback requests & jump ahead of downloads!
            if priority == .playback {
                self.webExtractQueue.removeAll { $0.priority == .playback }
                self.webExtractQueue.insert(req, at: 0)
                // If a lower-priority download or older playback is currently running, preempt it immediately!
                if let active = self.activeWebExtraction, active.videoId != videoId {
                    if active.priority == .playback {
                        self.finishActiveWebExtraction(with: nil)
                    } else {
                        // Re-queue the interrupted download right after playback finishes
                        let interrupted = active
                        self.webExtractionTimeout?.cancel()
                        self.webExtractionTimeout = nil
                        self.activeWebExtraction = nil
                        self.webExtractQueue.insert(interrupted, at: 1)
                    }
                }
            } else {
                self.webExtractQueue.append(req)
            }

            self.pumpWebExtractQueue()
        }
    }

    private func pumpWebExtractQueue() {
        guard activeWebExtraction == nil, !webExtractQueue.isEmpty else { return }
        let next = webExtractQueue.removeFirst()

        if let cached = cachedStream(for: next.videoId), (!next.preferNonHLS || !cached.isHLS) {
            next.completion(cached)
            pumpWebExtractQueue()
            return
        }

        activeWebExtraction = next

        let timeout = DispatchWorkItem { [weak self] in
            guard let self = self, self.activeWebExtraction?.token == next.token else { return }
            self.finishActiveWebExtraction(with: nil)
        }
        webExtractionTimeout?.cancel()
        webExtractionTimeout = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 9.0, execute: timeout)

        guard let wv = extractorWebView else {
            finishActiveWebExtraction(with: nil)
            return
        }

        // CRITICAL FIX: Always set __freqaTargetId BEFORE navigating, AND mark old video.currentSrc
        // as permanently seen + clear it so the previous song can NEVER be reported for the new song!
        let prepareJS = """
        (function() {
            var v = document.querySelector('video');
            if (v) {
                if (v.currentSrc) window.__freqaSeenUrls[v.currentSrc] = window.__freqaTargetId || 'prev';
                v.muted = true;
                v.pause();
                try { v.removeAttribute('src'); v.load(); } catch(e) {}
            }
            window.__freqaTargetId = '\(next.videoId)';
            var p = document.querySelector('#movie_player');
            if (p && typeof p.loadVideoById === 'function' && window.location.pathname === '/watch') {
                p.mute();
                p.loadVideoById('\(next.videoId)');
                return 'SPA_PLAYER';
            }
            return 'NAVIGATE';
        })();
        """

        if isWebViewBooted, wv.url?.host?.contains("youtube.com") == true {
            wv.evaluateJavaScript(prepareJS) { [weak self] res, _ in
                guard let self = self, self.activeWebExtraction?.token == next.token else { return }
                if (res as? String) != "SPA_PLAYER", let watchURL = URL(string: "https://m.youtube.com/watch?v=\(next.videoId)") {
                    wv.load(URLRequest(url: watchURL))
                }
            }
        } else if let watchURL = URL(string: "https://m.youtube.com/watch?v=\(next.videoId)") {
            wv.load(URLRequest(url: watchURL))
        }
    }

    private func finishActiveWebExtraction(with stream: ResolvedAudioStream?) {
        webExtractionTimeout?.cancel()
        webExtractionTimeout = nil
        guard let current = activeWebExtraction else { return }
        activeWebExtraction = nil
        extractorWebView?.evaluateJavaScript("var v=document.querySelector('video'); if(v){v.muted=true;v.pause();}", completionHandler: nil)
        current.completion(stream)
        pumpWebExtractQueue()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if webView.url?.host?.contains("youtube.com") == true {
            isWebViewBooted = true
            let targetId = activeWebExtraction?.videoId ?? ""
            let pokeJS = """
            (function() {
                if ('\(targetId)'.length > 0) { window.__freqaTargetId = '\(targetId)'; }
                var v = document.querySelector('video');
                if (v) { v.muted = true; v.volume = 0; v.play().catch(function(){}); }
                var btn = document.querySelector('.ytp-large-play-button, button[aria-label="Play"]');
                if (btn) btn.click();
            })();
            """
            webView.evaluateJavaScript(pokeJS, completionHandler: nil)
        }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "freqaStream",
              let active = activeWebExtraction,
              let body = message.body as? [String: Any],
              let urlStr = body["url"] as? String,
              let streamURL = URL(string: urlStr) else { return }

        let pageVid = body["pageVideoId"] as? String
        guard Self.isURLValidForVideo(
            urlString: urlStr,
            targetVideoId: active.videoId,
            pageVideoId: pageVid,
            previouslyAssigned: assignedURLToVideoId
        ) else {
            return
        }

        assignedURLToVideoId[urlStr] = active.videoId
        if assignedURLToVideoId.count > 200 {
            assignedURLToVideoId.removeAll()
            assignedURLToVideoId[urlStr] = active.videoId
        }

        let isHLS = urlStr.contains(".m3u8") || urlStr.contains("hls_variant") || urlStr.contains("hls_playlist")
        let token = active.token
        let videoId = active.videoId

        WKWebsiteDataStore.default().httpCookieStore.getAllCookies { [weak self] cookies in
            guard let self = self, self.activeWebExtraction?.token == token else { return }
            var headers: [String: String] = [
                "User-Agent": self.mobileSafariUA,
                "Origin": "https://m.youtube.com",
                "Referer": "https://m.youtube.com/"
            ]
            let ytCookies = cookies.filter { $0.domain.contains("youtube.com") || $0.domain.contains("googlevideo.com") }
            if !ytCookies.isEmpty {
                headers["Cookie"] = ytCookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
            }
            let resolved = ResolvedAudioStream(
                videoId: videoId,
                url: streamURL,
                headers: headers,
                contentLength: 0,
                isHLS: isHLS,
                isAudioOnly: urlStr.contains("mime=audio"),
                sourceName: "WARM_WEBVIEW",
                resolvedAt: Date()
            )
            DispatchQueue.main.async {
                guard self.activeWebExtraction?.token == token else { return }
                self.finishActiveWebExtraction(with: resolved)
            }
        }
    }
}
