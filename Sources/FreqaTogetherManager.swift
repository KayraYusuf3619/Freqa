import Foundation
import MultipeerConnectivity
import UIKit

enum TogetherRole: Equatable {
    case idle
    case host
    case guest
}

struct DiscoveredSession: Equatable {
    let peerID: MCPeerID
    let hostName: String
    let roomCode: String
    let currentTrack: String

    static func == (lhs: DiscoveredSession, rhs: DiscoveredSession) -> Bool {
        return lhs.peerID == rhs.peerID
    }
}

private enum TogetherPacketType: String, Codable {
    case fullSync
    case playSong
    case pause
    case resume
    case seek
    case addToQueue
    case playNext
}

private struct TogetherPacket: Codable {
    let type: TogetherPacketType
    let song: Song?
    let queue: [Song]?
    let upNextQueue: [Song]?
    let isPlaying: Bool?
    let position: Double?
    let sentAt: Double
    let senderName: String
}

/// Real-time peer-to-peer collaborative listening ("Freqa Together" — Spotify Jam style)
/// powered by Apple's MultipeerConnectivity (local Wi-Fi + Peer-to-Peer Wi-Fi + Bluetooth).
final class FreqaTogetherManager: NSObject {
    static let shared = FreqaTogetherManager()

    static let stateChangedNotification = Notification.Name("FreqaTogetherStateChanged")
    static let discoveredSessionsChangedNotification = Notification.Name("FreqaTogetherDiscoveredChanged")

    private let serviceType = "freqa-together" // <= 15 chars Bonjour service type
    private var myPeerID: MCPeerID
    private var session: MCSession?
    private var advertiser: MCNearbyServiceAdvertiser?
    private var browser: MCNearbyServiceBrowser?

    private(set) var role: TogetherRole = .idle
    private(set) var roomCode: String = ""
    private(set) var connectedPeers: [MCPeerID] = []
    private(set) var discoveredSessions: [DiscoveredSession] = []
    var allowGuestsToControlPlayback: Bool = true

    /// Prevents infinite echo loops when applying remote playback commands locally.
    private(set) var isApplyingRemoteSync = false

    var isActive: Bool {
        return role != .idle
    }

    var localDisplayName: String {
        return UIDevice.current.name
    }

    private override init() {
        self.myPeerID = MCPeerID(displayName: UIDevice.current.name)
        super.init()
    }

    // MARK: - Session Lifecycle
    func startHosting() {
        stopSession()
        role = .host
        roomCode = "FQ-\(Int.random(in: 1000...9999))"

        let newSession = MCSession(peer: myPeerID, securityIdentity: nil, encryptionPreference: .required)
        newSession.delegate = self
        self.session = newSession

        let info: [String: String] = [
            "room": roomCode,
            "host": localDisplayName,
            "track": HiddenPlayerManager.shared.currentSong?.title ?? "Ready to play"
        ]
        let adv = MCNearbyServiceAdvertiser(peer: myPeerID, discoveryInfo: info, serviceType: serviceType)
        adv.delegate = self
        adv.startAdvertisingPeer()
        self.advertiser = adv

        notifyStateChanged()
    }

    func startBrowsing() {
        browser?.stopBrowsingForPeers()
        discoveredSessions.removeAll()

        let br = MCNearbyServiceBrowser(peer: myPeerID, serviceType: serviceType)
        br.delegate = self
        br.startBrowsingForPeers()
        self.browser = br
        notifyDiscoveredChanged()
    }

    func stopBrowsing() {
        browser?.stopBrowsingForPeers()
        browser = nil
    }

    func joinSession(_ discovered: DiscoveredSession) {
        stopSession()
        role = .guest
        roomCode = discovered.roomCode

        let newSession = MCSession(peer: myPeerID, securityIdentity: nil, encryptionPreference: .required)
        newSession.delegate = self
        self.session = newSession

        // Ensure browser is active to send invitation
        if browser == nil {
            let br = MCNearbyServiceBrowser(peer: myPeerID, serviceType: serviceType)
            br.delegate = self
            br.startBrowsingForPeers()
            self.browser = br
        }
        browser?.invitePeer(discovered.peerID, to: newSession, withContext: nil, timeout: 15)
        notifyStateChanged()
    }

    func stopSession() {
        advertiser?.stopAdvertisingPeer()
        advertiser = nil
        browser?.stopBrowsingForPeers()
        browser = nil
        session?.disconnect()
        session = nil
        connectedPeers.removeAll()
        role = .idle
        roomCode = ""
        notifyStateChanged()
    }

    // MARK: - Broadcasting Local Actions
    func broadcastFullSync(to specificPeers: [MCPeerID]? = nil) {
        guard isActive, !isApplyingRemoteSync else { return }
        let mgr = HiddenPlayerManager.shared
        let packet = TogetherPacket(
            type: .fullSync,
            song: mgr.currentSong,
            queue: mgr.queue,
            upNextQueue: mgr.upNextQueue,
            isPlaying: mgr.isPlaying,
            position: mgr.currentTime,
            sentAt: Date().timeIntervalSince1970,
            senderName: localDisplayName
        )
        send(packet, to: specificPeers)
    }

    func notifyLocalPlay(song: Song) {
        guard isActive, !isApplyingRemoteSync else { return }
        if role == .guest && !allowGuestsToControlPlayback { return }
        let mgr = HiddenPlayerManager.shared
        let packet = TogetherPacket(
            type: .playSong,
            song: song,
            queue: mgr.queue,
            upNextQueue: mgr.upNextQueue,
            isPlaying: true,
            position: 0,
            sentAt: Date().timeIntervalSince1970,
            senderName: localDisplayName
        )
        send(packet)
    }

    func notifyLocalPause() {
        guard isActive, !isApplyingRemoteSync else { return }
        if role == .guest && !allowGuestsToControlPlayback { return }
        let packet = TogetherPacket(
            type: .pause,
            song: nil,
            queue: nil,
            upNextQueue: nil,
            isPlaying: false,
            position: HiddenPlayerManager.shared.currentTime,
            sentAt: Date().timeIntervalSince1970,
            senderName: localDisplayName
        )
        send(packet)
    }

    func notifyLocalResume() {
        guard isActive, !isApplyingRemoteSync else { return }
        if role == .guest && !allowGuestsToControlPlayback { return }
        let packet = TogetherPacket(
            type: .resume,
            song: nil,
            queue: nil,
            upNextQueue: nil,
            isPlaying: true,
            position: HiddenPlayerManager.shared.currentTime,
            sentAt: Date().timeIntervalSince1970,
            senderName: localDisplayName
        )
        send(packet)
    }

    func notifyLocalSeek(to seconds: Double) {
        guard isActive, !isApplyingRemoteSync else { return }
        if role == .guest && !allowGuestsToControlPlayback { return }
        let packet = TogetherPacket(
            type: .seek,
            song: nil,
            queue: nil,
            upNextQueue: nil,
            isPlaying: HiddenPlayerManager.shared.isPlaying,
            position: seconds,
            sentAt: Date().timeIntervalSince1970,
            senderName: localDisplayName
        )
        send(packet)
    }

    func notifyLocalAddToQueue(song: Song, playNext: Bool) {
        guard isActive, !isApplyingRemoteSync else { return }
        let packet = TogetherPacket(
            type: playNext ? .playNext : .addToQueue,
            song: song,
            queue: nil,
            upNextQueue: nil,
            isPlaying: nil,
            position: nil,
            sentAt: Date().timeIntervalSince1970,
            senderName: localDisplayName
        )
        send(packet)
    }

    private func send(_ packet: TogetherPacket, to specificPeers: [MCPeerID]? = nil) {
        guard let session = session else { return }
        let targets = specificPeers ?? session.connectedPeers
        guard !targets.isEmpty else { return }
        if let data = try? JSONEncoder().encode(packet) {
            try? session.send(data, toPeers: targets, with: .reliable)
        }
    }

    // MARK: - Applying Received Commands
    private func handleReceivedPacket(_ packet: TogetherPacket) {
        DispatchQueue.main.async {
            self.isApplyingRemoteSync = true
            defer { self.isApplyingRemoteSync = false }

            let mgr = HiddenPlayerManager.shared
            let transitDelay = max(0, min(2.0, Date().timeIntervalSince1970 - packet.sentAt))

            switch packet.type {
            case .fullSync, .playSong:
                if let upNext = packet.upNextQueue {
                    mgr.upNextQueue = upNext
                }
                if let song = packet.song {
                    let needsNewTrack = (mgr.currentSong?.id != song.id)
                    if needsNewTrack {
                        mgr.play(song: song, inQueue: packet.queue, contextName: "Freqa Together")
                    }
                    if let pos = packet.position {
                        let compensated = pos + ((packet.isPlaying ?? true) ? transitDelay : 0)
                        if compensated > 0.8 {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                                self.isApplyingRemoteSync = true
                                mgr.seek(to: compensated)
                                if packet.isPlaying == false { mgr.pause() }
                                self.isApplyingRemoteSync = false
                            }
                        }
                    }
                    if packet.isPlaying == false {
                        mgr.pause()
                    }
                }

            case .pause:
                mgr.pause()
                if let pos = packet.position {
                    mgr.seek(to: pos)
                }

            case .resume:
                if let pos = packet.position {
                    mgr.seek(to: pos + transitDelay)
                }
                mgr.resume()

            case .seek:
                if let pos = packet.position {
                    mgr.seek(to: pos + ((packet.isPlaying ?? true) ? transitDelay : 0))
                }

            case .addToQueue:
                if let song = packet.song {
                    mgr.addToQueue(song)
                }

            case .playNext:
                if let song = packet.song {
                    mgr.playNext(song)
                }
            }
        }
    }

    private func notifyStateChanged() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: FreqaTogetherManager.stateChangedNotification, object: nil)
        }
    }

    private func notifyDiscoveredChanged() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: FreqaTogetherManager.discoveredSessionsChangedNotification, object: nil)
        }
    }
}

// MARK: - MCSessionDelegate
extension FreqaTogetherManager: MCSessionDelegate {
    func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        DispatchQueue.main.async {
            self.connectedPeers = session.connectedPeers
            if state == .connected && self.role == .host {
                // Immediately sync newly joined friend to current track & timestamp
                self.broadcastFullSync(to: [peerID])
            }
            self.notifyStateChanged()
        }
    }

    func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        if let packet = try? JSONDecoder().decode(TogetherPacket.self, from: data) {
            handleReceivedPacket(packet)
            // If host receives an action from one guest, relay it to all other guests
            if role == .host {
                let others = session.connectedPeers.filter { $0 != peerID }
                if !others.isEmpty {
                    send(packet, to: others)
                }
            }
        }
    }

    func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}
    func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {}
    func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {}
}

// MARK: - MCNearbyServiceAdvertiserDelegate
extension FreqaTogetherManager: MCNearbyServiceAdvertiserDelegate {
    func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peerID: MCPeerID, withContext context: Data?, invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        invitationHandler(true, session)
    }

    func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didNotStartAdvertisingPeer error: Error) {
        print("Freqa Together advertise error: \(error)")
    }
}

// MARK: - MCNearbyServiceBrowserDelegate
extension FreqaTogetherManager: MCNearbyServiceBrowserDelegate {
    func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        guard peerID != myPeerID else { return }
        let entry = DiscoveredSession(
            peerID: peerID,
            hostName: info?["host"] ?? peerID.displayName,
            roomCode: info?["room"] ?? "LIVE",
            currentTrack: info?["track"] ?? "Listening on Freqa"
        )
        DispatchQueue.main.async {
            self.discoveredSessions.removeAll { $0.peerID == peerID }
            self.discoveredSessions.append(entry)
            self.notifyDiscoveredChanged()
        }
    }

    func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        DispatchQueue.main.async {
            self.discoveredSessions.removeAll { $0.peerID == peerID }
            self.notifyDiscoveredChanged()
        }
    }
}
