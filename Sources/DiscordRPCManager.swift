import Foundation
import UIKit

/// Real-time Discord Gateway v10 Rich Presence ("Listening to Freqa") with live album art & exact timestamp sync.
final class DiscordRPCManager: NSObject, URLSessionWebSocketDelegate {
    static let shared = DiscordRPCManager()

    static let statusChangedNotification = Notification.Name("FreqaDiscordRPCStatusChanged")

    private let tokenKey = "Freqa_DiscordUserToken"
    private let usernameKey = "Freqa_DiscordUsername"
    /// Public Discord Application ID used to proxy album artwork via /applications/{id}/external-assets.
    private let applicationId = "1271273225120125040"

    private var webSocketTask: URLSessionWebSocketTask?
    private var session: URLSession?
    private var heartbeatTimer: Timer?
    private var lastSequence: Int?
    private var isIdentified = false
    private var isConnecting = false

    private var pendingSong: Song?
    private var pendingDuration: Double = 0
    private var pendingElapsed: Double = 0
    private var pendingUpdatedAt: Date = Date()

    // Drift & rate-limit tracking for exact real-time timestamp sync
    private var lastSentSongId: String?
    private var lastSentAnchorDate: Date?
    private var lastSentDuration: Double = 0
    private var lastSyncSentAt: Date = .distantPast

    // Cached Discord media-proxy external asset paths (song.id -> "mp:external/...")
    private var externalAssetCache: [String: String] = [:]
    private var resolvingArtworkIds: Set<String> = []

    private(set) var connectionStatusText: String = "Not Connected"

    var connectedUsername: String? {
        get { UserDefaults.standard.string(forKey: usernameKey) }
        set {
            if let v = newValue, !v.isEmpty {
                UserDefaults.standard.set(v, forKey: usernameKey)
            } else {
                UserDefaults.standard.removeObject(forKey: usernameKey)
            }
        }
    }

    var userToken: String? {
        get {
            let t = UserDefaults.standard.string(forKey: tokenKey)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return (t?.isEmpty == false) ? t : nil
        }
        set {
            let trimmed = newValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if trimmed.isEmpty {
                UserDefaults.standard.removeObject(forKey: tokenKey)
                connectedUsername = nil
                disconnect()
                updateStatus("Not Connected")
            } else {
                UserDefaults.standard.set(trimmed, forKey: tokenKey)
                disconnect()
                connectIfNeeded()
            }
        }
    }

    var isConfigured: Bool {
        return userToken != nil
    }

    private override init() {
        super.init()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleForeground),
            name: UIApplication.willEnterForegroundNotification,
            object: nil
        )
        if userToken != nil {
            updateStatus(connectedUsername != nil ? "@\(connectedUsername!) • Ready" : "Ready")
        }
    }

    @objc private func handleForeground() {
        if userToken != nil && !isIdentified && !isConnecting && pendingSong != nil {
            connectIfNeeded()
        } else if isIdentified, let song = HiddenPlayerManager.shared.currentSong, HiddenPlayerManager.shared.isPlaying {
            updatePresence(
                song: song,
                isPlaying: true,
                elapsed: HiddenPlayerManager.shared.currentTime,
                duration: HiddenPlayerManager.shared.duration
            )
        }
    }

    private func updateStatus(_ text: String) {
        DispatchQueue.main.async {
            self.connectionStatusText = text
            NotificationCenter.default.post(name: DiscordRPCManager.statusChangedNotification, object: nil)
            NotificationCenter.default.post(name: .audioSettingsChanged, object: nil)
        }
    }

    /// Verifies a captured Discord token via /api/v9/users/@me and returns the username if valid.
    func verifyToken(_ token: String, completion: @escaping (String?) -> Void) {
        guard let url = URL(string: "https://discord.com/api/v9/users/@me") else {
            DispatchQueue.main.async { completion(nil) }
            return
        }
        var req = URLRequest(url: url)
        req.setValue(token, forHTTPHeaderField: "Authorization")
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { data, response, _ in
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let username = json["username"] as? String else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            DispatchQueue.main.async { completion(username) }
        }.resume()
    }

    func updatePresence(song: Song?, isPlaying: Bool, elapsed: Double, duration: Double) {
        if AudioSettingsManager.shared.isPrivateSession || !isPlaying || song == nil {
            pendingSong = nil
            lastSentSongId = nil
            lastSentAnchorDate = nil
            lastSentDuration = 0
            sendClearPresence()
            return
        }

        guard let song = song, userToken != nil else { return }
        pendingSong = song
        pendingElapsed = max(0, elapsed)
        pendingDuration = max(0, duration)
        pendingUpdatedAt = Date()

        // Pre-resolve album cover into Discord's mp:external proxy format so no "?" icon appears
        resolveExternalAssetIfNeeded(for: song)

        if isIdentified {
            sendListeningPresence(song: song, elapsed: pendingElapsed, duration: pendingDuration)
        } else {
            connectIfNeeded()
        }
    }

    /// Called on playback ticks to keep Discord's progress bar locked to the exact real-time second
    /// (compensates for initial stream buffering, seeks, stalls, speed changes, or repeat-one loops).
    func syncPlaybackTick(song: Song, isPlaying: Bool, elapsed: Double, duration: Double) {
        guard isPlaying,
              !AudioSettingsManager.shared.isPrivateSession,
              userToken != nil,
              duration > 1.0,
              elapsed > 0.15 else { return }

        pendingSong = song
        pendingElapsed = elapsed
        pendingDuration = duration
        pendingUpdatedAt = Date()

        if !isIdentified {
            connectIfNeeded()
            return
        }

        let speed = max(0.25, Double(AudioSettingsManager.shared.playbackSpeed))
        let isNewSong = (lastSentSongId != song.id)
        let durationJustResolved = (lastSentDuration <= 1.0 && duration > 1.0)
        let durationChanged = abs(lastSentDuration - duration) > 1.5

        var drifted = false
        if let anchor = lastSentAnchorDate {
            let expectedElapsed = Date().timeIntervalSince(anchor) * speed
            if abs(expectedElapsed - elapsed) > 1.25 {
                drifted = true
            }
        } else {
            drifted = true
        }

        let sinceLastSync = Date().timeIntervalSince(lastSyncSentAt)
        if isNewSong || durationJustResolved || durationChanged || (drifted && sinceLastSync >= 2.5) {
            resolveExternalAssetIfNeeded(for: song)
            sendListeningPresence(song: song, elapsed: elapsed, duration: duration)
        }
    }

    // MARK: - Discord External Asset Artwork Resolution (Replaces "?" with Album Cover)
    private func resolveExternalAssetIfNeeded(for song: Song) {
        if externalAssetCache[song.id] != nil || resolvingArtworkIds.contains(song.id) { return }
        guard let token = userToken else { return }
        resolvingArtworkIds.insert(song.id)

        resolveSquareArtworkURL(for: song) { [weak self] imageUrlString in
            guard let self = self else { return }
            guard let imageUrlString = imageUrlString, !imageUrlString.isEmpty else {
                DispatchQueue.main.async { self.resolvingArtworkIds.remove(song.id) }
                return
            }
            self.proxyImageToDiscord(imageUrl: imageUrlString, token: token) { [weak self] mpPath in
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    self.resolvingArtworkIds.remove(song.id)
                    if let mpPath = mpPath, !mpPath.isEmpty {
                        self.externalAssetCache[song.id] = mpPath
                        // Immediately refresh live presence with the resolved cover art & live timestamp
                        if self.isIdentified,
                           let active = self.pendingSong,
                           active.id == song.id,
                           HiddenPlayerManager.shared.isPlaying {
                            let liveElapsed = HiddenPlayerManager.shared.currentSong?.id == song.id
                                ? HiddenPlayerManager.shared.currentTime
                                : self.liveEstimatedElapsed()
                            let liveDuration = HiddenPlayerManager.shared.currentSong?.id == song.id
                                ? HiddenPlayerManager.shared.duration
                                : self.pendingDuration
                            self.sendListeningPresence(song: active, elapsed: liveElapsed, duration: liveDuration)
                        }
                    }
                }
            }
        }
    }

    /// Prefers crisp 1:1 iTunes 600x600 album art; falls back to song.coverUrl or hqdefault.jpg.
    private func resolveSquareArtworkURL(for song: Song, completion: @escaping (String?) -> Void) {
        let fallback = sanitizedCoverURL(for: song)
        let query = "\(song.artist) \(song.title)"
            .replacingOccurrences(of: "(Official Video)", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "(Official Audio)", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "(Lyrics)", with: "", options: .caseInsensitive)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !song.isLocalImport,
              let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://itunes.apple.com/search?term=\(encoded)&entity=song&limit=1") else {
            completion(fallback)
            return
        }

        var req = URLRequest(url: url)
        req.timeoutInterval = 4.0
        URLSession.shared.dataTask(with: req) { data, _, _ in
            if let data = data,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let results = json["results"] as? [[String: Any]],
               let first = results.first,
               let art100 = first["artworkUrl100"] as? String, !art100.isEmpty {
                let art600 = art100
                    .replacingOccurrences(of: "100x100bb", with: "600x600bb")
                    .replacingOccurrences(of: "100x100", with: "600x600")
                completion(art600)
                return
            }
            completion(fallback)
        }.resume()
    }

    private func sanitizedCoverURL(for song: Song) -> String? {
        if let raw = song.coverUrl, !raw.isEmpty, raw.hasPrefix("https://") {
            if raw.contains("i.ytimg.com"), let qIdx = raw.firstIndex(of: "?") {
                return String(raw[..<qIdx])
            }
            return raw
        }
        return song.fallbackThumbnailUrl
    }

    private func proxyImageToDiscord(imageUrl: String, token: String, completion: @escaping (String?) -> Void) {
        guard let url = URL(string: "https://discord.com/api/v9/applications/\(applicationId)/external-assets") else {
            completion(nil)
            return
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 8.0
        req.setValue(token, forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["urls": [imageUrl]])

        URLSession.shared.dataTask(with: req) { data, response, _ in
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let data = data,
                  let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
                  let first = arr.first,
                  let path = first["external_asset_path"] as? String, !path.isEmpty else {
                completion(nil)
                return
            }
            let formatted = path.hasPrefix("mp:") ? path : "mp:\(path)"
            completion(formatted)
        }.resume()
    }

    private func liveEstimatedElapsed() -> Double {
        let dt = max(0, Date().timeIntervalSince(pendingUpdatedAt))
        let speed = max(0.25, Double(AudioSettingsManager.shared.playbackSpeed))
        let est = pendingElapsed + dt * speed
        return pendingDuration > 1 ? min(pendingDuration, est) : est
    }

    // MARK: - Gateway Connection
    func connectIfNeeded() {
        guard userToken != nil, !isConnecting, !isIdentified else { return }
        guard let url = URL(string: "wss://gateway.discord.gg/?v=10&encoding=json") else { return }

        isConnecting = true
        updateStatus("Connecting...")
        let config = URLSessionConfiguration.default
        session = URLSession(configuration: config, delegate: self, delegateQueue: OperationQueue.main)
        webSocketTask = session?.webSocketTask(with: url)
        webSocketTask?.resume()
        receiveNextMessage()
    }

    func disconnect() {
        heartbeatTimer?.invalidate()
        heartbeatTimer = nil
        isIdentified = false
        isConnecting = false
        webSocketTask?.cancel(with: .normalClosure, reason: nil)
        webSocketTask = nil
    }

    private func receiveNextMessage() {
        webSocketTask?.receive { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success(let message):
                switch message {
                case .string(let text):
                    self.handleGatewayJSON(text)
                case .data(let data):
                    if let text = String(data: data, encoding: .utf8) {
                        self.handleGatewayJSON(text)
                    }
                @unknown default:
                    break
                }
                self.receiveNextMessage()
            case .failure:
                self.handleDisconnect(closeCode: nil)
            }
        }
    }

    private func handleDisconnect(closeCode: Int?) {
        heartbeatTimer?.invalidate()
        heartbeatTimer = nil
        isIdentified = false
        isConnecting = false

        if closeCode == 4004 {
            updateStatus("Session Expired — Reconnect")
            return
        }

        if pendingSong != nil && userToken != nil {
            updateStatus("Reconnecting...")
            DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) { [weak self] in
                self?.connectIfNeeded()
            }
        }
    }

    private func handleGatewayJSON(_ text: String) {
        guard let data = text.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let op = json["op"] as? Int else { return }

        if let seq = json["s"] as? Int {
            lastSequence = seq
        }

        switch op {
        case 10: // Hello
            if let d = json["d"] as? [String: Any],
               let intervalMs = d["heartbeat_interval"] as? Double {
                startHeartbeat(intervalSeconds: max(10.0, intervalMs / 1000.0))
                sendIdentify()
            }
        case 1: // Server requested immediate heartbeat
            sendHeartbeat()
        case 0: // Dispatch
            if let eventType = json["t"] as? String, eventType == "READY" {
                isIdentified = true
                isConnecting = false
                if let d = json["d"] as? [String: Any],
                   let user = d["user"] as? [String: Any],
                   let uname = user["username"] as? String {
                    connectedUsername = uname
                    updateStatus("Live (@\(uname))")
                } else {
                    updateStatus("Live on Profile ✓")
                }
                if let song = pendingSong {
                    let liveElapsed = HiddenPlayerManager.shared.currentSong?.id == song.id
                        ? HiddenPlayerManager.shared.currentTime
                        : liveEstimatedElapsed()
                    let liveDuration = HiddenPlayerManager.shared.currentSong?.id == song.id
                        ? HiddenPlayerManager.shared.duration
                        : pendingDuration
                    resolveExternalAssetIfNeeded(for: song)
                    sendListeningPresence(song: song, elapsed: liveElapsed, duration: liveDuration)
                }
            }
        case 7, 9: // Reconnect / Invalid Session
            disconnect()
            if pendingSong != nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in
                    self?.connectIfNeeded()
                }
            }
        default:
            break
        }
    }

    private func startHeartbeat(intervalSeconds: Double) {
        heartbeatTimer?.invalidate()
        heartbeatTimer = Timer.scheduledTimer(withTimeInterval: intervalSeconds, repeats: true) { [weak self] _ in
            self?.sendHeartbeat()
        }
        if let timer = heartbeatTimer {
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    private func sendHeartbeat() {
        let payload: [String: Any] = ["op": 1, "d": lastSequence ?? NSNull()]
        sendJSON(payload)
    }

    private func buildPresenceDict(song: Song?, elapsed: Double, duration: Double) -> [String: Any] {
        var activities: [[String: Any]] = []
        if let song = song {
            let speed = max(0.25, Double(AudioSettingsManager.shared.playbackSpeed))
            let now = Date()
            let clampedElapsed = max(0, elapsed)
            let anchorDate = now.addingTimeInterval(-(clampedElapsed / speed))
            let startMs = Int64(anchorDate.timeIntervalSince1970 * 1000.0)

            var timestamps: [String: Int64] = ["start": startMs]
            if duration > 1.0 {
                let remainingWall = max(0, (duration - clampedElapsed) / speed)
                let endMs = Int64(now.addingTimeInterval(remainingWall).timeIntervalSince1970 * 1000.0)
                timestamps["end"] = endMs
            }

            var assets: [String: String] = [
                "large_text": (song.album?.isEmpty == false) ? song.album! : song.title
            ]
            if let mpAsset = externalAssetCache[song.id] {
                assets["large_image"] = mpAsset
            } else if !song.isLocalImport, song.id.count == 11 {
                // Immediate fallback while mp:external resolves (avoids blank "?" icon)
                assets["large_image"] = "youtube:\(song.id)"
            }

            let activity: [String: Any] = [
                "application_id": applicationId,
                "name": "Freqa",
                "type": 2, // Listening
                "details": song.title,
                "state": song.artist,
                "timestamps": timestamps,
                "assets": assets
            ]
            activities.append(activity)
        }
        return [
            "since": 0,
            "activities": activities,
            "status": "online",
            "afk": false
        ]
    }

    private func sendIdentify() {
        guard let token = userToken else { return }
        let liveElapsed = (pendingSong != nil && HiddenPlayerManager.shared.currentSong?.id == pendingSong?.id)
            ? HiddenPlayerManager.shared.currentTime
            : liveEstimatedElapsed()
        let liveDuration = (pendingSong != nil && HiddenPlayerManager.shared.currentSong?.id == pendingSong?.id)
            ? HiddenPlayerManager.shared.duration
            : pendingDuration
        let presence = buildPresenceDict(song: pendingSong, elapsed: liveElapsed, duration: liveDuration)
        let payload: [String: Any] = [
            "op": 2,
            "d": [
                "token": token,
                "properties": [
                    "os": "iOS",
                    "browser": "Discord iOS",
                    "device": "iPhone"
                ],
                "presence": presence,
                "compress": false
            ]
        ]
        sendJSON(payload)
    }

    private func sendListeningPresence(song: Song, elapsed: Double, duration: Double) {
        let speed = max(0.25, Double(AudioSettingsManager.shared.playbackSpeed))
        lastSentSongId = song.id
        lastSentAnchorDate = Date().addingTimeInterval(-(max(0, elapsed) / speed))
        lastSentDuration = duration
        lastSyncSentAt = Date()

        let presence = buildPresenceDict(song: song, elapsed: elapsed, duration: duration)
        let payload: [String: Any] = ["op": 3, "d": presence]
        sendJSON(payload)
    }

    private func sendClearPresence() {
        guard isIdentified else { return }
        let presence = buildPresenceDict(song: nil, elapsed: 0, duration: 0)
        let payload: [String: Any] = ["op": 3, "d": presence]
        sendJSON(payload)
    }

    private func sendJSON(_ object: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: object),
              let str = String(data: data, encoding: .utf8) else { return }
        webSocketTask?.send(.string(str)) { _ in }
    }

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didCloseWith closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {
        handleDisconnect(closeCode: closeCode.rawValue)
    }
}
