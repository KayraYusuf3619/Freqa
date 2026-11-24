import Foundation

/// Connects directly to Discord Gateway WebSocket (v10) to display live
/// "Listening to Freqa" Rich Presence on the user's Discord profile.
final class DiscordRPCManager: NSObject, URLSessionWebSocketDelegate {
    static let shared = DiscordRPCManager()

    private let tokenKey = "Freqa_DiscordUserToken"
    private var webSocketTask: URLSessionWebSocketTask?
    private var session: URLSession?
    private var heartbeatTimer: Timer?
    private var lastSequence: Int?
    private var isIdentified = false
    private var isConnecting = false
    private var pendingSong: Song?
    private var pendingDuration: Double = 0
    private var pendingElapsed: Double = 0

    var userToken: String? {
        get {
            let t = UserDefaults.standard.string(forKey: tokenKey)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return (t?.isEmpty == false) ? t : nil
        }
        set {
            let trimmed = newValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if trimmed.isEmpty {
                UserDefaults.standard.removeObject(forKey: tokenKey)
                disconnect()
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

    func updatePresence(song: Song?, isPlaying: Bool, elapsed: Double, duration: Double) {
        if AudioSettingsManager.shared.isPrivateSession || !isPlaying || song == nil {
            pendingSong = nil
            sendClearPresence()
            return
        }

        guard let song = song, userToken != nil else { return }
        pendingSong = song
        pendingElapsed = elapsed
        pendingDuration = duration

        if isIdentified {
            sendListeningPresence(song: song, elapsed: elapsed, duration: duration)
        } else {
            connectIfNeeded()
        }
    }

    func connectIfNeeded() {
        guard userToken != nil, !isConnecting, !isIdentified else { return }
        guard let url = URL(string: "wss://gateway.discord.gg/?v=10&encoding=json") else { return }

        isConnecting = true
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

    // MARK: - WebSocket Receive Loop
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
                self.handleDisconnect()
            }
        }
    }

    private func handleDisconnect() {
        heartbeatTimer?.invalidate()
        heartbeatTimer = nil
        isIdentified = false
        isConnecting = false
        if pendingSong != nil && userToken != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 5.0) { [weak self] in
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
        case 0: // Dispatch
            if let eventType = json["t"] as? String, eventType == "READY" {
                isIdentified = true
                isConnecting = false
                if let song = pendingSong {
                    sendListeningPresence(song: song, elapsed: pendingElapsed, duration: pendingDuration)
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
            guard let self = self else { return }
            let payload: [String: Any] = ["op": 1, "d": self.lastSequence as Any]
            self.sendJSON(payload)
        }
        if let timer = heartbeatTimer {
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    private func sendIdentify() {
        guard let token = userToken else { return }
        let payload: [String: Any] = [
            "op": 2,
            "d": [
                "token": token,
                "capabilities": 16381,
                "properties": [
                    "$os": "iOS",
                    "$browser": "Discord iOS",
                    "$device": "iPhone"
                ],
                "compress": false
            ]
        ]
        sendJSON(payload)
    }

    private func sendListeningPresence(song: Song, elapsed: Double, duration: Double) {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let startMs = nowMs - Int64(max(0, elapsed) * 1000)
        var timestamps: [String: Int64] = ["start": startMs]
        if duration > 1 {
            timestamps["end"] = startMs + Int64(duration * 1000)
        }

        var activity: [String: Any] = [
            "name": "Freqa",
            "type": 2, // 2 = Listening (shows "Listening to Freqa" on profile)
            "details": song.title,
            "state": "by \(song.artist)",
            "timestamps": timestamps
        ]
        if let album = song.album, !album.isEmpty {
            activity["assets"] = ["large_text": album]
        }

        let payload: [String: Any] = [
            "op": 3,
            "d": [
                "since": NSNull(),
                "activities": [activity],
                "status": "online",
                "afk": false
            ]
        ]
        sendJSON(payload)
    }

    private func sendClearPresence() {
        guard isIdentified else { return }
        let payload: [String: Any] = [
            "op": 3,
            "d": [
                "since": NSNull(),
                "activities": [],
                "status": "online",
                "afk": false
            ]
        ]
        sendJSON(payload)
    }

    private func sendJSON(_ object: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: object),
              let str = String(data: data, encoding: .utf8) else { return }
        webSocketTask?.send(.string(str)) { _ in }
    }

    // MARK: - URLSessionWebSocketDelegate
    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didCloseWith closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {
        handleDisconnect()
    }
}
