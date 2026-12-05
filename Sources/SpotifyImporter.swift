import Foundation

struct SpotifyTrack {
    let title: String
    let artist: String
    let durationSeconds: Double
}

struct SpotifyPlaylistData {
    let id: String
    let title: String
    let coverUrl: String?
    let tracks: [SpotifyTrack]
}

enum SpotifyImportError: LocalizedError {
    case invalidLink
    case fetchFailed
    case emptyOrPrivatePlaylist

    var errorDescription: String? {
        switch self {
        case .invalidLink:
            return "Please enter a valid public Spotify playlist link (e.g. open.spotify.com/playlist/...)."
        case .fetchFailed:
            return "Could not reach Spotify to read that playlist."
        case .emptyOrPrivatePlaylist:
            return "This playlist is empty or private. Make sure the Spotify playlist is set to Public."
        }
    }
}

/// Imports public Spotify playlists without requiring any Spotify Developer API key
/// by reading Spotify's public embed metadata and matching tracks on YouTube Music.
final class SpotifyImporter {
    static let shared = SpotifyImporter()
    private let workQueue = DispatchQueue(label: "com.freqa.spotify.import", qos: .userInitiated)
    private let mobileUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_3 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Mobile/15E148 Safari/604.1"

    private init() {}

    static func extractPlaylistId(from rawInput: String) -> String? {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let patterns = [
            "spotify:playlist:([A-Za-z0-9]{10,})",
            "open\\.spotify\\.com/(?:intl-[^/]+/)?(?:embed/)?playlist/([A-Za-z0-9]{10,})",
            "^([A-Za-z0-9]{20,24})$"
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) {
                let ns = trimmed as NSString
                if let match = regex.firstMatch(in: trimmed, range: NSRange(location: 0, length: ns.length)),
                   match.numberOfRanges > 1 {
                    let id = ns.substring(with: match.range(at: 1))
                    if !id.isEmpty { return id }
                }
            }
        }
        return nil
    }

    static func parseEmbedHTML(_ html: String, playlistId: String) -> SpotifyPlaylistData? {
        guard let regex = try? NSRegularExpression(
            pattern: "<script[^>]*id=\"__NEXT_DATA__\"[^>]*>(.*?)</script>",
            options: [.dotMatchesLineSeparators]
        ) else {
            return nil
        }
        let ns = html as NSString
        guard let match = regex.firstMatch(in: html, range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges > 1 else {
            return nil
        }

        let jsonString = ns.substring(with: match.range(at: 1))
        guard let jsonData = jsonString.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
              let props = root["props"] as? [String: Any],
              let pageProps = props["pageProps"] as? [String: Any],
              let state = pageProps["state"] as? [String: Any],
              let data = state["data"] as? [String: Any],
              let entity = data["entity"] as? [String: Any] else {
            return nil
        }

        let rawTitle = (entity["title"] as? String) ?? (entity["name"] as? String) ?? "Spotify Playlist"
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Spotify Playlist" : rawTitle

        var coverUrl: String?
        if let visual = entity["visualIdentity"] as? [String: Any],
           let images = visual["image"] as? [[String: Any]],
           let best = images.last?["url"] as? String {
            coverUrl = best
        } else if let coverArt = entity["coverArt"] as? [String: Any] {
            if let sourcesArr = coverArt["sources"] as? [[String: Any]], let best = sourcesArr.last?["url"] as? String {
                coverUrl = best
            } else if let sourceDict = coverArt["sources"] as? [String: Any], let best = sourceDict["url"] as? String {
                coverUrl = best
            }
        }

        guard let trackList = entity["trackList"] as? [[String: Any]] else { return nil }
        var tracks: [SpotifyTrack] = []
        for item in trackList {
            guard let tTitle = (item["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !tTitle.isEmpty else { continue }
            let rawSub = (item["subtitle"] as? String) ?? ""
            let artist = rawSub
                .replacingOccurrences(of: "\u{00A0}", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let durMs = (item["duration"] as? Double) ?? Double(item["duration"] as? Int ?? 0)
            tracks.append(SpotifyTrack(title: tTitle, artist: artist, durationSeconds: durMs / 1000.0))
        }

        return SpotifyPlaylistData(id: playlistId, title: title, coverUrl: coverUrl, tracks: tracks)
    }

    func fetchPublicPlaylist(input: String, completion: @escaping (Result<SpotifyPlaylistData, Error>) -> Void) {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let directId = Self.extractPlaylistId(from: trimmed) {
            fetchEmbed(playlistId: directId, completion: completion)
            return
        }

        // Resolve spotify.link / spoti.fi short share URLs via redirect
        let lower = trimmed.lowercased()
        guard (lower.contains("spotify.link") || lower.contains("spoti.fi")),
              let url = URL(string: trimmed) else {
            DispatchQueue.main.async { completion(.failure(SpotifyImportError.invalidLink)) }
            return
        }

        var req = URLRequest(url: url, timeoutInterval: 12)
        req.setValue(mobileUA, forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { [weak self] _, response, _ in
            guard let self = self else { return }
            if let finalUrl = response?.url?.absoluteString,
               let resolvedId = Self.extractPlaylistId(from: finalUrl) {
                self.fetchEmbed(playlistId: resolvedId, completion: completion)
            } else {
                DispatchQueue.main.async { completion(.failure(SpotifyImportError.invalidLink)) }
            }
        }.resume()
    }

    private func fetchEmbed(playlistId: String, completion: @escaping (Result<SpotifyPlaylistData, Error>) -> Void) {
        guard let url = URL(string: "https://open.spotify.com/embed/playlist/\(playlistId)") else {
            DispatchQueue.main.async { completion(.failure(SpotifyImportError.invalidLink)) }
            return
        }
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue(mobileUA, forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { data, _, _ in
            guard let data = data, let html = String(data: data, encoding: .utf8) else {
                DispatchQueue.main.async { completion(.failure(SpotifyImportError.fetchFailed)) }
                return
            }
            guard let playlistData = Self.parseEmbedHTML(html, playlistId: playlistId), !playlistData.tracks.isEmpty else {
                DispatchQueue.main.async { completion(.failure(SpotifyImportError.emptyOrPrivatePlaylist)) }
                return
            }
            DispatchQueue.main.async { completion(.success(playlistData)) }
        }.resume()
    }

    func importPlaylist(
        from input: String,
        onProgress: @escaping (_ completed: Int, _ total: Int, _ currentTrack: String) -> Void,
        completion: @escaping (Result<(playlist: Playlist, matched: Int, total: Int), Error>) -> Void
    ) {
        fetchPublicPlaylist(input: input) { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .failure(let err):
                completion(.failure(err))
            case .success(let spotifyPlaylist):
                self.matchAndCreatePlaylist(spotifyPlaylist, onProgress: onProgress, completion: completion)
            }
        }
    }

    private func matchAndCreatePlaylist(
        _ spotifyPlaylist: SpotifyPlaylistData,
        onProgress: @escaping (_ completed: Int, _ total: Int, _ currentTrack: String) -> Void,
        completion: @escaping (Result<(playlist: Playlist, matched: Int, total: Int), Error>) -> Void
    ) {
        let total = spotifyPlaylist.tracks.count
        guard total > 0 else {
            completion(.failure(SpotifyImportError.emptyOrPrivatePlaylist))
            return
        }

        workQueue.async {
            var matchedByIndex = [Song?](repeating: nil, count: total)
            let resultLock = NSLock()
            let semaphore = DispatchSemaphore(value: 2)
            let group = DispatchGroup()
            var completedCount = 0

            for (idx, track) in spotifyPlaylist.tracks.enumerated() {
                group.enter()
                semaphore.wait()

                let primaryArtist = track.artist.components(separatedBy: ",").first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let cleanTitle = self.stripFeatureTags(track.title)
                let query = primaryArtist.isEmpty ? cleanTitle : "\(cleanTitle) \(primaryArtist)"

                YouTubeManager.shared.searchMusic(query: query) { results in
                    let chosen = self.pickBestMatch(for: track, candidates: results)
                    resultLock.lock()
                    matchedByIndex[idx] = chosen
                    completedCount += 1
                    let doneNow = completedCount
                    resultLock.unlock()

                    DispatchQueue.main.async {
                        onProgress(doneNow, total, track.title)
                    }
                    semaphore.signal()
                    group.leave()
                }
            }

            group.wait()
            let finalSongs = matchedByIndex.compactMap { $0 }
            DispatchQueue.main.async {
                if finalSongs.isEmpty {
                    completion(.failure(SpotifyImportError.emptyOrPrivatePlaylist))
                    return
                }
                let subtitle = "Imported from Spotify • \(finalSongs.count) tracks"
                let created = LibraryStore.shared.createPlaylist(
                    title: spotifyPlaylist.title,
                    subtitle: subtitle,
                    initialSongs: finalSongs,
                    coverUrl: spotifyPlaylist.coverUrl
                )
                completion(.success((playlist: created, matched: finalSongs.count, total: total)))
            }
        }
    }

    private func stripFeatureTags(_ title: String) -> String {
        var s = title
        s = s.replacingOccurrences(of: "\\s*\\((?:feat\\.|ft\\.|with)[^)]*\\)", with: "", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: "\\s*\\[(?:feat\\.|ft\\.|with)[^\\]]*\\]", with: "", options: [.regularExpression, .caseInsensitive])
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func pickBestMatch(for track: SpotifyTrack, candidates: [Song]) -> Song? {
        guard !candidates.isEmpty else { return nil }
        let targetTitle = stripFeatureTags(track.title).lowercased()
        let primaryArtist = (track.artist.components(separatedBy: ",").first ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        return candidates.min { a, b in
            score(candidate: a, targetTitle: targetTitle, primaryArtist: primaryArtist, targetDuration: track.durationSeconds)
                < score(candidate: b, targetTitle: targetTitle, primaryArtist: primaryArtist, targetDuration: track.durationSeconds)
        }
    }

    private func score(candidate: Song, targetTitle: String, primaryArtist: String, targetDuration: Double) -> Double {
        var penalty = 0.0
        let cTitle = candidate.title.lowercased()
        let cArtist = candidate.artist.lowercased()

        if cTitle != targetTitle && !cTitle.contains(targetTitle) && !targetTitle.contains(cTitle) {
            penalty += 18.0
        }
        if !primaryArtist.isEmpty && !cArtist.contains(primaryArtist) && !primaryArtist.contains(cArtist) {
            penalty += 14.0
        }
        if targetDuration > 15, let candDur = parseDurationSeconds(candidate.duration), candDur > 15 {
            penalty += abs(candDur - targetDuration) * 0.6
        }
        if cTitle.contains("slowed") || cTitle.contains("reverb") || cTitle.contains("nightcore") {
            penalty += 25.0
        }
        return penalty
    }

    private func parseDurationSeconds(_ str: String?) -> Double? {
        guard let s = str else { return nil }
        let parts = s.split(separator: ":").compactMap { Double($0) }
        if parts.count == 2 { return parts[0] * 60.0 + parts[1] }
        if parts.count == 3 { return parts[0] * 3600.0 + parts[1] * 60.0 + parts[2] }
        return nil
    }
}
