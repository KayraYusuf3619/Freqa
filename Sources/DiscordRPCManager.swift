import Foundation
import UIKit

/// Real-time Discord Gateway v10 Rich Presence ("Listening to Freqa") on the user's profile.
final class DiscordRPCManager: NSObject, URLSessionWebSocketDelegate {
    static let shared = DiscordRPCManager()

    static let statusChangedNotification = Notification.Name("FreqaDiscordRPCStatusChanged")

    private let tokenKey = "Freqa_DiscordUserToken"
    private let usernameKey = "Freqa_DiscordUsername"

    private var webSocketTask: URLSessionWebSocketTask?
    private var session: URLSession?
    private var heartbeatTimer: Timer?
    private var lastSequence: Int?
    private var isIdentified = false
    private var isConnecting = false
    private var pendingSong: Song?
    private var pendingDuration: Double = 0
    private var pendingElapsed: Double = 0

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
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            let startMs = nowMs - Int64(max(0, elapsed) * 1000)
            var timestamps: [String: Int64] = ["start": startMs]
            if duration > 1 {
                timestamps["end"] = startMs + Int64(duration * 1000)
            }
            var activity: [String: Any] = [
                "name": "Freqa",
                "type": 2, // Listening
                "details": song.title,
                "state": song.artist,
                "timestamps": timestamps
            ]
            if let album = song.album, !album.isEmpty {
                activity["assets"] = ["large_text": album]
            }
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
        let presence = buildPresenceDict(song: pendingSong, elapsed: pendingElapsed, duration: pendingDuration)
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
