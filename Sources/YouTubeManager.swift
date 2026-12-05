import Foundation
import CryptoKit

class YouTubeManager {
    static let shared = YouTubeManager()
    private let origin = "https://music.youtube.com"
    private let syncQueue = DispatchQueue(label: "com.freqa.yt.sync")

    /// Dedicated cookieless ephemeral session so Freqa searches NEVER appear in the user's personal YouTube history.
    private lazy var anonymousSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.urlCache = nil
        return URLSession(configuration: config)
    }()

    private func addAnonymousHeaders(to request: inout URLRequest) {
        request.httpShouldHandleCookies = false
        request.setValue(origin, forHTTPHeaderField: "Origin")
        request.setValue("\(origin)/", forHTTPHeaderField: "Referer")
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36", forHTTPHeaderField: "User-Agent")
    }

    private var webMusicContext: [String: Any] {
        return [
            "context": [
                "client": [
                    "clientName": "WEB_REMIX",
                    "clientVersion": "1.20240724.00.00",
                    "hl": "en",
                    "gl": "US"
                ]
            ]
        ]
    }

    private func addAuthHeaders(to request: inout URLRequest) {
        if let cookies = UserDefaults.standard.string(forKey: "YTCookies"),
           let sapisid = UserDefaults.standard.string(forKey: "SAPISID") {
            request.setValue(cookies, forHTTPHeaderField: "Cookie")
            request.setValue(origin, forHTTPHeaderField: "Origin")
            request.setValue(origin, forHTTPHeaderField: "X-Origin")
            request.setValue("0", forHTTPHeaderField: "X-Goog-AuthUser")

            let timestamp = Int(Date().timeIntervalSince1970)
            let input = "\(timestamp) \(sapisid) \(origin)"
            let hash = Insecure.SHA1.hash(data: Data(input.utf8))
            let hashString = hash.map { String(format: "%02x", $0) }.joined()
            request.setValue("SAPISIDHASH \(timestamp)_\(hashString)", forHTTPHeaderField: "Authorization")
        } else {
            request.setValue(origin, forHTTPHeaderField: "Origin")
        }
    }

    /// Safely normalizes thumbnail URLs without corrupting i.ytimg.com query parameters.
    private func safeCoverUrl(from rawUrl: String?, videoId: String?, targetSize: Int = 600) -> String? {
        if var raw = rawUrl?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            if raw.hasPrefix("//") { raw = "https:" + raw }
            if raw.contains("googleusercontent.com") || raw.contains("ggpht.com") {
                let base = raw.components(separatedBy: "=").first ?? raw
                return "\(base)=w\(targetSize)-h\(targetSize)-l90-rj"
            }
            return raw
        }
        if let vid = videoId, vid.count == 11 {
            return "https://i.ytimg.com/vi/\(vid)/hqdefault.jpg"
        }
        return nil
    }

    // MARK: - Search Music & Playlists (100% Anonymous + Songs Filter)
    /// YouTube Music official "Songs" filter params so title-only queries return songs directly without needing artist name.
    private let songsSearchParams = "EgWKAQIIAWoKEAkQBRAKEAMQBA%3D%3D"

    func searchMusic(query: String, completion: @escaping ([Song]) -> Void) {
        searchAll(query: query) { songs, _ in
            completion(songs)
        }
    }

    func searchAll(query: String, completion: @escaping ([Song], [Playlist]) -> Void) {
        guard let url = URL(string: "\(origin)/youtubei/v1/search") else {
            DispatchQueue.main.async { completion([], []) }
            return
        }

        let group = DispatchGroup()
        var filteredSongs: [Song] = []
        var generalSongs: [Song] = []
        var playlists: [Playlist] = []

        // 1. Dedicated Songs-filtered anonymous search (finds tracks by song title alone!)
        group.enter()
        var songReq = URLRequest(url: url)
        songReq.httpMethod = "POST"
        songReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
        addAnonymousHeaders(to: &songReq)
        var songPayload = webMusicContext
        songPayload["query"] = query
        songPayload["params"] = songsSearchParams
        songReq.httpBody = try? JSONSerialization.data(withJSONObject: songPayload)

        anonymousSession.dataTask(with: songReq) { data, _, _ in
            defer { group.leave() }
            guard let data = data, let json = try? JSONSerialization.jsonObject(with: data) else { return }
            let parsed = self.parseSongs(from: json)
            self.syncQueue.sync { filteredSongs = parsed }
        }.resume()

        // 2. General anonymous search (returns Top Result + Videos + Playlists)
        group.enter()
        var genReq = URLRequest(url: url)
        genReq.httpMethod = "POST"
        genReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
        addAnonymousHeaders(to: &genReq)
        var genPayload = webMusicContext
        genPayload["query"] = query
        genReq.httpBody = try? JSONSerialization.data(withJSONObject: genPayload)

        anonymousSession.dataTask(with: genReq) { data, _, _ in
            defer { group.leave() }
            guard let data = data, let json = try? JSONSerialization.jsonObject(with: data) else { return }
            let s = self.parseSongs(from: json)
            let p = self.parsePlaylists(from: json)
            self.syncQueue.sync {
                generalSongs = s
                playlists = p
            }
        }.resume()

        group.notify(queue: .main) {
            // Merge deduplicated songs: Songs-filtered results first, followed by any extra general matches
            var merged: [Song] = []
            var seen = Set<String>()
            for s in filteredSongs + generalSongs {
                if !seen.contains(s.id) {
                    seen.insert(s.id)
                    merged.append(s)
                }
            }
            completion(merged, playlists)
        }
    }

    // MARK: - Related Songs / Song Radio / Autoplay
    func fetchRelatedSongs(for song: Song, completion: @escaping ([Song]) -> Void) {
        guard !song.isLocalImport else {
            searchMusic(query: "\(song.artist) \(song.title) mix", completion: completion)
            return
        }
        guard let url = URL(string: "\(origin)/youtubei/v1/next") else {
            DispatchQueue.main.async { completion([]) }
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        addAuthHeaders(to: &request)

        var payload = webMusicContext
        payload["videoId"] = song.id
        payload["playlistId"] = "RDAMVM\(song.id)"
        request.httpBody = try? JSONSerialization.data(withJSONObject: payload)

        URLSession.shared.dataTask(with: request) { data, _, _ in
            var related: [Song] = []
            if let data = data, let json = try? JSONSerialization.jsonObject(with: data) {
                related = self.parseUpNextSongs(from: json).filter { $0.id != song.id }
            }
            if related.isEmpty {
                self.searchMusic(query: "\(song.artist) songs") { fallback in
                    completion(fallback.filter { $0.id != song.id })
                }
            } else {
                DispatchQueue.main.async { completion(related) }
            }
        }.resume()
    }

    private func parseUpNextSongs(from json: Any) -> [Song] {
        var songs: [Song] = []
        var seen = Set<String>()

        func walk(_ node: Any) {
            if let dict = node as? [String: Any] {
                if let item = dict["playlistPanelVideoRenderer"] as? [String: Any],
                   let vid = item["videoId"] as? String,
                   vid.count == 11,
                   !seen.contains(vid) {
                    seen.insert(vid)
                    let title = ((item["title"] as? [String: Any])?["runs"] as? [[String: Any]])?.first?["text"] as? String ?? "Unknown"
                    let artistRuns = ((item["longBylineText"] as? [String: Any])?["runs"] as? [[String: Any]])
                        ?? ((item["shortBylineText"] as? [String: Any])?["runs"] as? [[String: Any]]) ?? []
                    let (artist, album) = extractArtistAndAlbum(from: artistRuns)
                    let thumbs = (item["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]]
                    let coverUrl = safeCoverUrl(from: thumbs?.last?["url"] as? String, videoId: vid, targetSize: 600)
                    let duration = ((item["lengthText"] as? [String: Any])?["runs"] as? [[String: Any]])?.first?["text"] as? String
                    let downloaded = DownloadManager.shared.isSongDownloaded(vid)
                    let liked = LibraryStore.shared.isLiked(vid)
                    songs.append(Song(id: vid, title: title, artist: artist, album: album, coverUrl: coverUrl, duration: duration, isDownloaded: downloaded, isLiked: liked, localFilePath: downloaded ? "\(vid).m4a" : nil))
                }
                for val in dict.values { walk(val) }
            } else if let arr = node as? [Any] {
                for el in arr { walk(el) }
            }
        }
        walk(json)
        return songs
    }

    // MARK: - Home Feed
    func fetchHomeFeed(completion: @escaping ([HomeFeedSection]) -> Void) {
        guard let url = URL(string: "\(origin)/youtubei/v1/browse") else {
            DispatchQueue.main.async { completion([]) }
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        addAuthHeaders(to: &request)

        var payload = webMusicContext
        payload["browseId"] = UserDefaults.standard.string(forKey: "YTCookies") != nil ? "FEmusic_home" : "FEmusic_explore"
        request.httpBody = try? JSONSerialization.data(withJSONObject: payload)

        URLSession.shared.dataTask(with: request) { data, _, _ in
            guard let data = data, let json = try? JSONSerialization.jsonObject(with: data) else {
                DispatchQueue.main.async { completion([]) }
                return
            }
            var sections: [HomeFeedSection] = []
            self.findCarousels(in: json) { title, items in
                let songs = self.parseSongs(from: items)
                if !songs.isEmpty {
                    sections.append(HomeFeedSection(title: title, items: songs))
                }
            }
            DispatchQueue.main.async { completion(sections) }
        }.resume()
    }

    // MARK: - Account Playlists Fetching
    func fetchUserPlaylists(completion: @escaping ([Playlist]) -> Void) {
        let hasAuth = UserDefaults.standard.string(forKey: "YTCookies") != nil
        guard hasAuth, let url = URL(string: "\(origin)/youtubei/v1/browse") else {
            fetchFeaturedPlaylistsFallback(completion: completion)
            return
        }

        var results: [Playlist] = [
            Playlist(id: "VLLM", title: "YouTube Liked Music", subtitle: "Synced from YouTube Music", coverUrl: nil, songs: [])
        ]
        let group = DispatchGroup()
        let browseEndpoints = ["FEmusic_liked_playlists", "FEmusic_library_landing"]

        for browseId in browseEndpoints {
            group.enter()
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            addAuthHeaders(to: &request)

            var payload = webMusicContext
            payload["browseId"] = browseId
            request.httpBody = try? JSONSerialization.data(withJSONObject: payload)

            URLSession.shared.dataTask(with: request) { data, _, _ in
                if let data = data, let json = try? JSONSerialization.jsonObject(with: data) {
                    let parsed = self.parsePlaylists(from: json)
                    self.syncQueue.async {
                        for pl in parsed where !results.contains(where: { $0.id == pl.id }) {
                            results.append(pl)
                        }
                        group.leave()
                    }
                } else {
                    group.leave()
                }
            }.resume()
        }

        group.notify(queue: .main) {
            if results.count <= 1 {
                self.fetchFeaturedPlaylistsFallback { fallback in
                    completion(results + fallback)
                }
            } else {
                completion(results)
            }
        }
    }

    private func fetchFeaturedPlaylistsFallback(completion: @escaping ([Playlist]) -> Void) {
        guard let url = URL(string: "\(origin)/youtubei/v1/search") else {
            DispatchQueue.main.async { completion([]) }
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        addAnonymousHeaders(to: &request)

        var payload = webMusicContext
        payload["query"] = "Top Hits & Popular Playlists"
        request.httpBody = try? JSONSerialization.data(withJSONObject: payload)

        anonymousSession.dataTask(with: request) { data, _, _ in
            guard let data = data, let json = try? JSONSerialization.jsonObject(with: data) else {
                DispatchQueue.main.async { completion([]) }
                return
            }
            let playlists = self.parsePlaylists(from: json)
            DispatchQueue.main.async { completion(playlists) }
        }.resume()
    }

    func fetchPlaylistSongs(browseId: String, completion: @escaping ([Song]) -> Void) {
        if let localPl = LibraryStore.shared.playlist(byId: browseId) {
            DispatchQueue.main.async { completion(localPl.songs) }
            return
        }
        let formattedId = (browseId.hasPrefix("VL") || browseId.hasPrefix("MP") || browseId.hasPrefix("FE")) ? browseId : "VL\(browseId)"
        fetchPlaylistPage(browseId: formattedId, continuation: nil, accumulated: [], seenIds: Set<String>(), pageCount: 0, completion: completion)
    }

    /// Returns a writable YouTube playlist ID (without the leading `VL` browse prefix) or nil for system/liked/radio lists.
    static func editablePlaylistId(from browseId: String) -> String? {
        let trimmed = browseId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let upper = trimmed.uppercased()
        if upper == "VLLM" || upper == "VLSE" || upper == "VLLL" || upper.hasPrefix("RD") || upper.hasPrefix("FE") || upper.hasPrefix("LOCAL_") {
            return nil
        }
        let cleanId = trimmed.hasPrefix("VL") ? String(trimmed.dropFirst(2)) : trimmed
        guard cleanId.hasPrefix("PL") && cleanId.count > 4 else { return nil }
        return cleanId
    }

    /// Adds one or more tracks directly to a synced YouTube Music playlist via `browse/edit_playlist`.
    func addSongs(_ songs: [Song], toYouTubePlaylist browseId: String, completion: @escaping (_ success: Bool, _ addedCount: Int, _ errorMessage: String?) -> Void) {
        guard UserDefaults.standard.string(forKey: "YTCookies") != nil,
              UserDefaults.standard.string(forKey: "SAPISID") != nil else {
            DispatchQueue.main.async { completion(false, 0, "Sign in to YouTube Music first.") }
            return
        }
        guard let playlistId = Self.editablePlaylistId(from: browseId) else {
            DispatchQueue.main.async { completion(false, 0, "This YouTube playlist cannot be edited.") }
            return
        }
        let validSongs = songs.filter { !$0.isLocalImport && $0.id.count == 11 }
        guard !validSongs.isEmpty else {
            DispatchQueue.main.async { completion(false, 0, "Local files can only be added to custom playlists.") }
            return
        }
        guard let url = URL(string: "\(origin)/youtubei/v1/browse/edit_playlist") else {
            DispatchQueue.main.async { completion(false, 0, "Invalid endpoint.") }
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        addAuthHeaders(to: &request)

        var payload = webMusicContext
        payload["playlistId"] = playlistId
        payload["actions"] = validSongs.map { s in
            return [
                "addedVideoId": s.id,
                "action": "ACTION_ADD_VIDEO",
                "dedupeOption": "DEDUPE_OPTION_SKIP"
            ]
        }
        request.httpBody = try? JSONSerialization.data(withJSONObject: payload)

        URLSession.shared.dataTask(with: request) { data, response, _ in
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            let status = json?["status"] as? String
            let hasError = json?["error"] != nil
            if (200...299).contains(code) && !hasError && (status == nil || status == "STATUS_SUCCEEDED") {
                LibraryStore.shared.appendCachedTracks(validSongs, forPlaylistId: browseId)
                DispatchQueue.main.async { completion(true, validSongs.count, nil) }
            } else {
                let errMsg = ((json?["error"] as? [String: Any])?["message"] as? String) ?? "YouTube rejected the edit (HTTP \(code))."
                DispatchQueue.main.async { completion(false, 0, errMsg) }
            }
        }.resume()
    }

    private func fetchPlaylistPage(browseId: String, continuation: String?, accumulated: [Song], seenIds: Set<String>, pageCount: Int, completion: @escaping ([Song]) -> Void) {
        guard pageCount < 25 else {
            DispatchQueue.main.async { completion(accumulated) }
            return
        }
        var urlStr = "\(origin)/youtubei/v1/browse"
        if let cont = continuation, let enc = cont.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            urlStr += "?ctoken=\(enc)&continuation=\(enc)&type=next"
        }
        guard let url = URL(string: urlStr) else {
            DispatchQueue.main.async { completion(accumulated) }
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        addAuthHeaders(to: &request)

        var payload = webMusicContext
        if let cont = continuation {
            payload["continuation"] = cont
        } else {
            payload["browseId"] = browseId
        }
        request.httpBody = try? JSONSerialization.data(withJSONObject: payload)

        URLSession.shared.dataTask(with: request) { data, _, _ in
            guard let data = data, let json = try? JSONSerialization.jsonObject(with: data) else {
                DispatchQueue.main.async { completion(accumulated) }
                return
            }

            let pageSongs = self.parsePlaylistSongs(from: json)
            var nextAccumulated = accumulated
            var nextSeen = seenIds
            for s in pageSongs {
                if !nextSeen.contains(s.id) {
                    nextSeen.insert(s.id)
                    nextAccumulated.append(s)
                }
            }

            if let nextToken = self.findContinuationToken(in: json), nextToken != continuation {
                self.fetchPlaylistPage(
                    browseId: browseId,
                    continuation: nextToken,
                    accumulated: nextAccumulated,
                    seenIds: nextSeen,
                    pageCount: pageCount + 1,
                    completion: completion
                )
            } else {
                DispatchQueue.main.async { completion(nextAccumulated) }
            }
        }.resume()
    }

    private func findContinuationToken(in node: Any) -> String? {
        // Priority 1: Specifically look inside musicPlaylistShelfRenderer / musicPlaylistShelfContinuation / appendContinuationItemsAction
        if let specific = findSpecificPlaylistContinuation(in: node) {
            return specific
        }
        // Priority 2: General fallback
        return findAnyContinuationToken(in: node)
    }

    private func findSpecificPlaylistContinuation(in node: Any) -> String? {
        if let dict = node as? [String: Any] {
            if let shelf = dict["musicPlaylistShelfRenderer"] as? [String: Any] {
                if let tok = findAnyContinuationToken(in: shelf) { return tok }
            }
            if let shelfCont = dict["musicPlaylistShelfContinuation"] as? [String: Any] {
                if let tok = findAnyContinuationToken(in: shelfCont) { return tok }
            }
            if let appendAction = dict["appendContinuationItemsAction"] as? [String: Any] {
                if let tok = findAnyContinuationToken(in: appendAction) { return tok }
            }
            for (k, val) in dict {
                if k == "musicCarouselShelfRenderer" { continue } // skip unrelated suggestions
                if let found = findSpecificPlaylistContinuation(in: val) { return found }
            }
        } else if let arr = node as? [Any] {
            for item in arr {
                if let found = findSpecificPlaylistContinuation(in: item) { return found }
            }
        }
        return nil
    }

    private func findAnyContinuationToken(in node: Any) -> String? {
        if let dict = node as? [String: Any] {
            if let nextData = dict["nextContinuationData"] as? [String: Any],
               let token = nextData["continuation"] as? String, !token.isEmpty {
                return token
            }
            if let cmd = dict["continuationCommand"] as? [String: Any],
               let token = cmd["token"] as? String, !token.isEmpty {
                return token
            }
            for (k, val) in dict {
                if k == "musicCarouselShelfRenderer" { continue }
                if let found = findAnyContinuationToken(in: val) { return found }
            }
        } else if let arr = node as? [Any] {
            for item in arr {
                if let found = findAnyContinuationToken(in: item) { return found }
            }
        }
        return nil
    }

    // MARK: - Multi-Provider Word-Synced Lyrics Engine
    func fetchLyrics(song: Song, provider: String, completion: @escaping ([LyricLine]) -> Void) {
        switch provider {
        case "LRCLIB":
            fetchFromLRCLIB(song: song, fuzzyOnly: false, completion: completion)
        case "NetEase":
            fetchFromNetEase(song: song, completion: completion)
        case "Fuzzy":
            fetchFromLRCLIB(song: song, fuzzyOnly: true, completion: completion)
        default:
            fetchFromYouTubeNative(song: song, completion: completion)
        }
    }

    func searchAllLyricsProviders(query: String, song: Song, completion: @escaping ([LyricSearchResult]) -> Void) {
        var allResults: [LyricSearchResult] = []
        let group = DispatchGroup()

        group.enter()
        if let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let url = URL(string: "https://lrclib.net/api/search?q=\(encoded)") {
            var req = URLRequest(url: url)
            req.setValue("Freqa-iOS/2.2", forHTTPHeaderField: "User-Agent")
            URLSession.shared.dataTask(with: req) { data, _, _ in
                var localBatch: [LyricSearchResult] = []
                if let data = data,
                   let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
                    for item in arr.prefix(8) {
                        let title = item["trackName"] as? String ?? "Unknown"
                        let artist = item["artistName"] as? String ?? "Unknown"
                        let id = "\(item["id"] ?? UUID().uuidString)"
                        if let synced = item["syncedLyrics"] as? String, !synced.isEmpty {
                            let parsed = self.parseLRCWithWordSync(synced)
                            if !parsed.isEmpty {
                                localBatch.append(LyricSearchResult(id: id, title: title, artist: artist, provider: "LRCLIB Synced", isSynced: true, lines: parsed))
                            }
                        } else if let plain = item["plainLyrics"] as? String, !plain.isEmpty {
                            let lines = self.buildPlainWordLines(plain)
                            localBatch.append(LyricSearchResult(id: id, title: title, artist: artist, provider: "LRCLIB Plain", isSynced: false, lines: lines))
                        }
                    }
                }
                self.syncQueue.async {
                    allResults.append(contentsOf: localBatch)
                    group.leave()
                }
            }.resume()
        } else {
            group.leave()
        }

        group.enter()
        searchNetEaseCandidates(query: query) { netEaseResults in
            self.syncQueue.async {
                allResults.append(contentsOf: netEaseResults)
                group.leave()
            }
        }

        group.notify(queue: .main) {
            completion(allResults)
        }
    }

    private func cleanQueryText(_ input: String) -> String {
        var s = input
        s = s.replacingOccurrences(of: "\\s*\\([^)]*\\)", with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: "\\s*\\[[^\\]]*\\]", with: "", options: .regularExpression)
        let noisePatterns = [
            "\\s*-\\s*Topic$",
            "\\bVEVO\\b",
            "\\bOfficial\\s+(Music\\s+)?(Audio|Video)\\b",
            "\\bLyric(s)?\\s*Video\\b",
            "\\bLyrics\\b"
        ]
        for pattern in noisePatterns {
            s = s.replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
        }
        s = s.replacingOccurrences(of: "\\s{2,}", with: " ", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func estimatedTrackDurationSeconds(for song: Song) -> Double? {
        if HiddenPlayerManager.shared.currentSong?.id == song.id, HiddenPlayerManager.shared.duration > 15 {
            return HiddenPlayerManager.shared.duration
        }
        if let durStr = song.duration {
            let parts = durStr.split(separator: ":").compactMap { Double($0) }
            if parts.count == 2 { return parts[0] * 60.0 + parts[1] }
            if parts.count == 3 { return parts[0] * 3600.0 + parts[1] * 60.0 + parts[2] }
        }
        return nil
    }

    private func fetchFromLRCLIB(song: Song, fuzzyOnly: Bool, completion: @escaping ([LyricLine]) -> Void) {
        let titleClean = cleanQueryText(song.title)
        let artistClean = cleanQueryText(song.artist)
        let targetDuration = estimatedTrackDurationSeconds(for: song)

        // Step 1: Try LRCLIB exact-duration /api/get when we know artist & track duration
        if !fuzzyOnly,
           !artistClean.isEmpty,
           !artistClean.lowercased().contains("unknown"),
           artistClean != "Local File",
           let dur = targetDuration, dur > 15,
           let encTrack = titleClean.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let encArtist = artistClean.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let exactURL = URL(string: "https://lrclib.net/api/get?track_name=\(encTrack)&artist_name=\(encArtist)&duration=\(Int(round(dur)))") {
            var exactReq = URLRequest(url: exactURL)
            exactReq.timeoutInterval = 5.0
            exactReq.setValue("Freqa-iOS/3.1", forHTTPHeaderField: "User-Agent")

            URLSession.shared.dataTask(with: exactReq) { data, response, _ in
                if let http = response as? HTTPURLResponse, http.statusCode == 200,
                   let data = data,
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let syncedText = json["syncedLyrics"] as? String, !syncedText.isEmpty {
                    let parsed = self.parseLRCWithWordSync(syncedText)
                    if !parsed.isEmpty {
                        DispatchQueue.main.async { completion(parsed) }
                        return
                    }
                }
                self.searchLRCLIBScored(song: song, titleClean: titleClean, artistClean: artistClean, targetDuration: targetDuration, fuzzyOnly: fuzzyOnly, completion: completion)
            }.resume()
            return
        }

        searchLRCLIBScored(song: song, titleClean: titleClean, artistClean: artistClean, targetDuration: targetDuration, fuzzyOnly: fuzzyOnly, completion: completion)
    }

    private func searchLRCLIBScored(song: Song, titleClean: String, artistClean: String, targetDuration: Double?, fuzzyOnly: Bool, completion: @escaping ([LyricLine]) -> Void) {
        let query = (fuzzyOnly || artistClean.lowercased().contains("unknown") || artistClean == "Local File") ? titleClean : "\(titleClean) \(artistClean)"
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://lrclib.net/api/search?q=\(encoded)") else {
            DispatchQueue.main.async { completion([LyricLine(timeInSeconds: 0, text: "Invalid query.")]) }
            return
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 6.0
        request.setValue("Freqa-iOS/3.1", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: request) { data, _, _ in
            guard let data = data,
                  let results = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
                  !results.isEmpty else {
                self.fetchFromNetEase(song: song, completion: completion)
                return
            }

            // Score synced candidates by closest duration match + title/artist match, excluding instrumentals
            let syncedCandidates = results.filter {
                ($0["syncedLyrics"] as? String)?.isEmpty == false && ($0["instrumental"] as? Bool ?? false) == false
            }
            if !syncedCandidates.isEmpty {
                let lowerTitle = titleClean.lowercased()
                let lowerArtist = artistClean.lowercased()
                let primaryArtist = (lowerArtist.components(separatedBy: ",").first ?? lowerArtist).trimmingCharacters(in: .whitespaces)
                let best = syncedCandidates.min { a, b in
                    func score(_ item: [String: Any]) -> Double {
                        var penalty = 0.0
                        if let target = targetDuration, let candDur = item["duration"] as? Double, candDur > 10 {
                            penalty += abs(candDur - target) * 5.0
                        }
                        let t = (item["trackName"] as? String ?? "").lowercased()
                        let ar = (item["artistName"] as? String ?? "").lowercased()
                        if t != lowerTitle && !t.contains(lowerTitle) { penalty += 15.0 }
                        if !primaryArtist.isEmpty && !ar.contains(primaryArtist) && !lowerArtist.contains(ar) { penalty += 12.0 }
                        return penalty
                    }
                    return score(a) < score(b)
                }
                if let syncedText = best?["syncedLyrics"] as? String {
                    let parsed = self.parseLRCWithWordSync(syncedText)
                    if !parsed.isEmpty {
                        DispatchQueue.main.async { completion(parsed) }
                        return
                    }
                }
            }

            if let plainMatch = results.first(where: { ($0["plainLyrics"] as? String)?.isEmpty == false }),
               let plainText = plainMatch["plainLyrics"] as? String {
                let lines = self.buildPlainWordLines(plainText)
                DispatchQueue.main.async { completion(lines) }
                return
            }

            self.fetchFromNetEase(song: song, completion: completion)
        }.resume()
    }

    private func fetchFromNetEase(song: Song, completion: @escaping ([LyricLine]) -> Void) {
        let query = "\(cleanQueryText(song.title)) \(cleanQueryText(song.artist))"
        searchNetEaseCandidates(query: query) { results in
            if let first = results.first {
                DispatchQueue.main.async { completion(first.lines) }
            } else {
                self.fetchFromYouTubeNative(song: song, completion: completion)
            }
        }
    }

    private func searchNetEaseCandidates(query: String, completion: @escaping ([LyricSearchResult]) -> Void) {
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let searchUrl = URL(string: "https://music.163.com/api/search/get?s=\(encoded)&type=1&limit=3") else {
            completion([])
            return
        }

        var request = URLRequest(url: searchUrl)
        request.httpMethod = "POST"
        request.setValue("https://music.163.com", forHTTPHeaderField: "Referer")

        URLSession.shared.dataTask(with: request) { data, _, _ in
            guard let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let result = json["result"] as? [String: Any],
                  let songs = result["songs"] as? [[String: Any]], !songs.isEmpty else {
                completion([])
                return
            }

            var foundResults: [LyricSearchResult] = []
            let group = DispatchGroup()

            for s in songs.prefix(3) {
                guard let songId = s["id"] as? Int else { continue }
                let sTitle = s["name"] as? String ?? "Unknown"
                let sArtist = ((s["artists"] as? [[String: Any]])?.first?["name"] as? String) ?? "Artist"

                group.enter()
                if let lrcUrl = URL(string: "https://music.163.com/api/song/lyric?id=\(songId)&lv=1&kv=1&tv=-1") {
                    URLSession.shared.dataTask(with: lrcUrl) { lData, _, _ in
                        var matched: LyricSearchResult?
                        if let lData = lData,
                           let lJson = try? JSONSerialization.jsonObject(with: lData) as? [String: Any],
                           let lrcObj = lJson["lrc"] as? [String: Any],
                           let lrcText = lrcObj["lyric"] as? String {
                            let parsed = self.parseLRCWithWordSync(lrcText)
                            if !parsed.isEmpty {
                                matched = LyricSearchResult(id: "\(songId)", title: sTitle, artist: sArtist, provider: "NetEase Word-Sync", isSynced: true, lines: parsed)
                            }
                        }
                        self.syncQueue.async {
                            if let matched = matched {
                                foundResults.append(matched)
                            }
                            group.leave()
                        }
                    }.resume()
                } else {
                    group.leave()
                }
            }

            group.notify(queue: .main) {
                completion(foundResults)
            }
        }.resume()
    }

    private func parseLRCTimestamp(_ tagContent: String) -> Double? {
        let normalized = tagContent.replacingOccurrences(of: ",", with: ".")
        let parts = normalized.split(separator: ":")
        if parts.count == 2, let mins = Double(parts[0]), let secs = Double(parts[1]) {
            return (mins * 60.0) + secs
        }
        if parts.count == 3, let hrs = Double(parts[0]), let mins = Double(parts[1]), let secs = Double(parts[2]) {
            return (hrs * 3600.0) + (mins * 60.0) + secs
        }
        return nil
    }

    func parseLRCWithWordSync(_ lrcString: String) -> [LyricLine] {
        var rawLines: [(time: Double, text: String, inlineWords: [LyricWord])] = []
        let lines = lrcString.components(separatedBy: "\n")
        var lrcOffsetSeconds: Double = 0.0

        for line in lines {
            var remaining = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if remaining.lowercased().hasPrefix("[offset:"), let endIdx = remaining.firstIndex(of: "]") {
                let startIdx = remaining.index(remaining.startIndex, offsetBy: 8)
                let valStr = String(remaining[startIdx..<endIdx]).trimmingCharacters(in: .whitespaces)
                if let ms = Double(valStr) {
                    lrcOffsetSeconds = ms / 1000.0
                }
                continue
            }

            // Collect ALL leading [mm:ss.xx] timestamps (handles repeated chorus tags on one line)
            var timestamps: [Double] = []
            while remaining.hasPrefix("["), let bracketEnd = remaining.firstIndex(of: "]") {
                let inner = String(remaining[remaining.index(after: remaining.startIndex)..<bracketEnd])
                guard let parsedSec = parseLRCTimestamp(inner) else { break }
                timestamps.append(max(0.0, parsedSec - lrcOffsetSeconds))
                remaining = String(remaining[remaining.index(after: bracketEnd)...]).trimmingCharacters(in: .whitespaces)
            }
            guard !timestamps.isEmpty else { continue }

            var lyricText = remaining
            var inlineWords: [LyricWord] = []
            if lyricText.contains("<") && lyricText.contains(">") {
                let pattern = "<(\\d{1,2}:\\d{2}(?:[.,]\\d{1,3})?)>([^<]*)"
                if let regex = try? NSRegularExpression(pattern: pattern) {
                    let nsStr = lyricText as NSString
                    let matches = regex.matches(in: lyricText, range: NSRange(location: 0, length: nsStr.length))
                    var cleanWords: [String] = []
                    var wordStarts: [Double] = []

                    for match in matches {
                        if let t = parseLRCTimestamp(nsStr.substring(with: match.range(at: 1))) {
                            let wText = nsStr.substring(with: match.range(at: 2)).trimmingCharacters(in: .whitespaces)
                            if !wText.isEmpty {
                                wordStarts.append(max(0.0, t - lrcOffsetSeconds))
                                cleanWords.append(wText)
                            }
                        }
                    }
                    if !cleanWords.isEmpty {
                        lyricText = cleanWords.joined(separator: " ")
                        for i in 0..<cleanWords.count {
                            let st = wordStarts[i]
                            let et = (i + 1 < wordStarts.count) ? wordStarts[i + 1] : (st + 0.5)
                            inlineWords.append(LyricWord(startTime: st, endTime: et, text: cleanWords[i]))
                        }
                    }
                }
            }

            let displayText = lyricText.isEmpty ? "♪" : lyricText
            for ts in timestamps {
                let wordsForTs = (timestamps.count == 1) ? inlineWords : []
                rawLines.append((time: ts, text: displayText, inlineWords: wordsForTs))
            }
        }

        // Sort chronologically so repeated multi-timestamp chorus lines & out-of-order LRC blocks sync cleanly
        rawLines.sort { $0.time < $1.time }

        var finalLines: [LyricLine] = []
        for i in 0..<rawLines.count {
            let current = rawLines[i]
            let nextTime = (i + 1 < rawLines.count) ? rawLines[i + 1].time : (current.time + 4.5)
            let lineDuration = max(0.8, min(nextTime - current.time, 8.0))

            if !current.inlineWords.isEmpty {
                finalLines.append(LyricLine(timeInSeconds: current.time, duration: lineDuration, text: current.text, words: current.inlineWords, isSynced: true))
            } else {
                let tokens = current.text.split(separator: " ").map(String.init)
                let totalChars = max(1, tokens.reduce(0) { $0 + $1.count })
                var generatedWords: [LyricWord] = []
                var cursor = current.time
                let activeSpan = lineDuration * 0.88

                for token in tokens {
                    let fraction = Double(max(1, token.count)) / Double(totalChars)
                    let wordDur = activeSpan * fraction
                    generatedWords.append(LyricWord(startTime: cursor, endTime: cursor + wordDur, text: token))
                    cursor += wordDur
                }
                finalLines.append(LyricLine(timeInSeconds: current.time, duration: lineDuration, text: current.text, words: generatedWords, isSynced: true))
            }
        }
        return finalLines
    }

    private func buildPlainWordLines(_ plainText: String) -> [LyricLine] {
        return plainText.components(separatedBy: "\n").compactMap { rawLine in
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            return LyricLine(timeInSeconds: -1, duration: 0, text: trimmed, words: [], isSynced: false)
        }
    }

    private func fetchFromYouTubeNative(song: Song, completion: @escaping ([LyricLine]) -> Void) {
        guard !song.isLocalImport, let nextUrl = URL(string: "\(origin)/youtubei/v1/next") else {
            DispatchQueue.main.async {
                completion([LyricLine(timeInSeconds: 0, text: "Tap Search above to find lyrics from providers.")])
            }
            return
        }
        var request = URLRequest(url: nextUrl)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        addAuthHeaders(to: &request)

        var payload = webMusicContext
        payload["videoId"] = song.id
        request.httpBody = try? JSONSerialization.data(withJSONObject: payload)

        URLSession.shared.dataTask(with: request) { data, _, _ in
            guard let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data),
                  let lyricsBrowseId = self.findLyricsBrowseId(in: json) else {
                DispatchQueue.main.async {
                    completion([LyricLine(timeInSeconds: 0, text: "Tap the Search icon above to search lyrics providers.")])
                }
                return
            }

            guard let browseUrl = URL(string: "\(self.origin)/youtubei/v1/browse") else { return }
            var browseReq = URLRequest(url: browseUrl)
            browseReq.httpMethod = "POST"
            browseReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
            self.addAuthHeaders(to: &browseReq)

            var browsePayload = self.webMusicContext
            browsePayload["browseId"] = lyricsBrowseId
            browseReq.httpBody = try? JSONSerialization.data(withJSONObject: browsePayload)

            URLSession.shared.dataTask(with: browseReq) { bData, _, _ in
                guard let bData = bData,
                      let bJson = try? JSONSerialization.jsonObject(with: bData),
                      let rawLyrics = self.findDescriptionText(in: bJson) else {
                    DispatchQueue.main.async {
                        completion([LyricLine(timeInSeconds: 0, text: "Tap the Search icon above to search lyrics providers.")])
                    }
                    return
                }
                let lines = self.buildPlainWordLines(rawLyrics)
                DispatchQueue.main.async { completion(lines) }
            }.resume()
        }.resume()
    }

    private func findLyricsBrowseId(in node: Any) -> String? {
        if let dict = node as? [String: Any] {
            if let bid = dict["browseId"] as? String, bid.hasPrefix("MPLYt") { return bid }
            for val in dict.values { if let found = findLyricsBrowseId(in: val) { return found } }
        } else if let arr = node as? [Any] {
            for item in arr { if let found = findLyricsBrowseId(in: item) { return found } }
        }
        return nil
    }

    private func findDescriptionText(in node: Any) -> String? {
        if let dict = node as? [String: Any] {
            if let shelf = dict["musicDescriptionShelfRenderer"] as? [String: Any],
               let desc = shelf["description"] as? [String: Any],
               let runs = desc["runs"] as? [[String: Any]] {
                return runs.compactMap { $0["text"] as? String }.joined()
            }
            for val in dict.values { if let found = findDescriptionText(in: val) { return found } }
        } else if let arr = node as? [Any] {
            for item in arr { if let found = findDescriptionText(in: item) { return found } }
        }
        return nil
    }

    // MARK: - Parsers
    private func extractArtistAndAlbum(from runs: [[String: Any]]) -> (artist: String, album: String?) {
        let ignoredWords: Set<String> = ["song", "video", "album", "single", "ep", "•", "explicit", "views", "likes", "&", ","]
        var candidates: [String] = []
        var explicitAlbum: String?

        for run in runs {
            guard let text = (run["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty else { continue }
            let lower = text.lowercased()
            if ignoredWords.contains(lower) { continue }
            if lower.contains("views") || lower.contains("plays") || lower.contains("subscribers") { continue }
            if text.range(of: "^\\d{1,2}:\\d{2}(:\\d{2})?$", options: .regularExpression) != nil { continue }
            if text.range(of: "^\\d{4}$", options: .regularExpression) != nil { continue }

            // Check if navigation endpoint points to an album browseId (MPREb_...)
            if let nav = run["navigationEndpoint"] as? [String: Any],
               let browse = nav["browseEndpoint"] as? [String: Any],
               let bid = browse["browseId"] as? String,
               bid.hasPrefix("MPRE") {
                explicitAlbum = text
                continue
            }
            candidates.append(text)
        }
        let artist = candidates.first ?? "Unknown Artist"
        let album = explicitAlbum ?? (candidates.count > 1 ? candidates[1] : nil)
        return (artist, album)
    }

    private func parsePlaylistSongs(from json: Any) -> [Song] {
        // Prefer parsing strictly from musicPlaylistShelfRenderer / musicPlaylistShelfContinuation / appendContinuationItemsAction
        var scopedNodes: [Any] = []
        func collect(_ node: Any) {
            if let dict = node as? [String: Any] {
                if let shelf = dict["musicPlaylistShelfRenderer"] { scopedNodes.append(shelf); return }
                if let cont = dict["musicPlaylistShelfContinuation"] { scopedNodes.append(cont); return }
                if let act = dict["appendContinuationItemsAction"] { scopedNodes.append(act); return }
                for (k, v) in dict where k != "musicCarouselShelfRenderer" {
                    collect(v)
                }
            } else if let arr = node as? [Any] {
                for item in arr { collect(item) }
            }
        }
        collect(json)
        if !scopedNodes.isEmpty {
            let scoped = parseSongs(from: scopedNodes)
            if !scoped.isEmpty { return scoped }
        }
        return parseSongs(from: json)
    }

    private func parseSongs(from json: Any) -> [Song] {
        var songs: [Song] = []
        var seenIds = Set<String>()

        func search(_ node: Any) {
            if let dict = node as? [String: Any] {
                if let item = dict["musicResponsiveListItemRenderer"] as? [String: Any] ?? dict["musicTwoRowItemRenderer"] as? [String: Any] {
                    var videoId: String?
                    var title = "Unknown"
                    var artist = "Unknown Artist"
                    var album: String?
                    var duration: String?
                    var rawThumbUrl: String?

                    func findId(in subNode: Any) -> String? {
                        if let d = subNode as? [String: Any] {
                            if let vid = d["videoId"] as? String { return vid }
                            for v in d.values { if let res = findId(in: v) { return res } }
                        } else if let a = subNode as? [Any] {
                            for i in a { if let res = findId(in: i) { return res } }
                        }
                        return nil
                    }
                    videoId = findId(in: item)

                    if let fixedColumns = item["fixedColumns"] as? [[String: Any]] {
                        for col in fixedColumns {
                            if let runs = ((col["musicResponsiveListItemFixedColumnRenderer"] as? [String: Any])?["text"] as? [String: Any])?["runs"] as? [[String: Any]] {
                                for run in runs {
                                    if let txt = (run["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                                       txt.range(of: "^\\d{1,2}:\\d{2}(:\\d{2})?$", options: .regularExpression) != nil {
                                        duration = txt
                                        break
                                    }
                                }
                            }
                        }
                    }

                    if let flexColumns = item["flexColumns"] as? [[String: Any]] {
                        if flexColumns.count > 0,
                           let runs = ((flexColumns[0]["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any])?["text"] as? [String: Any])?["runs"] as? [[String: Any]],
                           let firstText = runs.first?["text"] as? String {
                            title = firstText
                        }
                        if flexColumns.count > 1,
                           let subtitleRuns = ((flexColumns[1]["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any])?["text"] as? [String: Any])?["runs"] as? [[String: Any]] {
                            let parsed = extractArtistAndAlbum(from: subtitleRuns)
                            artist = parsed.artist
                            album = parsed.album
                            if duration == nil {
                                duration = subtitleRuns.compactMap { $0["text"] as? String }.first {
                                    $0.trimmingCharacters(in: .whitespacesAndNewlines).range(of: "^\\d{1,2}:\\d{2}(:\\d{2})?$", options: .regularExpression) != nil
                                }?.trimmingCharacters(in: .whitespacesAndNewlines)
                            }
                        }
                        if album == nil && flexColumns.count > 2,
                           let albumRuns = ((flexColumns[2]["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any])?["text"] as? [String: Any])?["runs"] as? [[String: Any]],
                           let albumText = albumRuns.first?["text"] as? String, !albumText.isEmpty {
                            album = albumText
                        }
                    } else if let titleRuns = (item["title"] as? [String: Any])?["runs"] as? [[String: Any]],
                              let first = titleRuns.first?["text"] as? String {
                        title = first
                        if let subRuns = (item["subtitle"] as? [String: Any])?["runs"] as? [[String: Any]] {
                            let parsed = extractArtistAndAlbum(from: subRuns)
                            artist = parsed.artist
                            album = parsed.album
                        }
                    }

                    if let thumbnailObj = (item["thumbnail"] as? [String: Any])?["musicThumbnailRenderer"] as? [String: Any]
                        ?? (item["thumbnailRenderer"] as? [String: Any])?["musicThumbnailRenderer"] as? [String: Any]
                        ?? item["thumbnailRenderer"] as? [String: Any],
                       let thumbs = (thumbnailObj["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]],
                       let bestThumb = thumbs.last?["url"] as? String {
                        rawThumbUrl = bestThumb
                    }

                    if let vid = videoId, vid.count == 11, !seenIds.contains(vid) {
                        seenIds.insert(vid)
                        let downloaded = DownloadManager.shared.isSongDownloaded(vid)
                        let liked = LibraryStore.shared.isLiked(vid)
                        let coverUrl = safeCoverUrl(from: rawThumbUrl, videoId: vid, targetSize: 600)
                        songs.append(Song(id: vid, title: title, artist: artist, album: album, coverUrl: coverUrl, duration: duration, isDownloaded: downloaded, isLiked: liked, localFilePath: downloaded ? "\(vid).m4a" : nil))
                    }
                }
                for value in dict.values { search(value) }
            } else if let array = node as? [Any] {
                for item in array { search(item) }
            }
        }
        search(json)
        return songs
    }

    private func parsePlaylists(from json: Any) -> [Playlist] {
        var playlists: [Playlist] = []
        var seenIds = Set<String>()

        func search(_ node: Any) {
            if let dict = node as? [String: Any] {
                if let item = dict["musicTwoRowItemRenderer"] as? [String: Any] ?? dict["musicResponsiveListItemRenderer"] as? [String: Any] {
                    var browseId: String?
                    func findBrowseId(in subNode: Any) -> String? {
                        if let d = subNode as? [String: Any] {
                            if let bid = d["browseId"] as? String, (bid.hasPrefix("VL") || bid.hasPrefix("PL") || bid.hasPrefix("RD")) {
                                return bid
                            }
                            for v in d.values { if let res = findBrowseId(in: v) { return res } }
                        } else if let a = subNode as? [Any] {
                            for i in a { if let res = findBrowseId(in: i) { return res } }
                        }
                        return nil
                    }
                    browseId = findBrowseId(in: item)

                    var title = "Playlist"
                    var subtitle = "YouTube Music"
                    var coverUrl: String?

                    if let titleRuns = (item["title"] as? [String: Any])?["runs"] as? [[String: Any]],
                       let first = titleRuns.first?["text"] as? String {
                        title = first
                    } else if let flexColumns = item["flexColumns"] as? [[String: Any]],
                              flexColumns.count > 0,
                              let runs = ((flexColumns[0]["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any])?["text"] as? [String: Any])?["runs"] as? [[String: Any]],
                              let first = runs.first?["text"] as? String {
                        title = first
                    }

                    if let subRuns = (item["subtitle"] as? [String: Any])?["runs"] as? [[String: Any]] {
                        subtitle = subRuns.compactMap { $0["text"] as? String }.joined()
                    }
                    if let thumbnailObj = (item["thumbnailRenderer"] as? [String: Any])?["musicThumbnailRenderer"] as? [String: Any] ?? (item["thumbnail"] as? [String: Any])?["musicThumbnailRenderer"] as? [String: Any],
                       let thumbs = (thumbnailObj["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]],
                       let bestThumb = thumbs.last?["url"] as? String {
                        coverUrl = safeCoverUrl(from: bestThumb, videoId: nil, targetSize: 600)
                    }

                    if let bid = browseId, !seenIds.contains(bid) {
                        seenIds.insert(bid)
                        playlists.append(Playlist(id: bid, title: title, subtitle: subtitle, coverUrl: coverUrl, songs: []))
                    }
                }
                for value in dict.values { search(value) }
            } else if let array = node as? [Any] {
                for item in array { search(item) }
            }
        }
        search(json)
        return playlists
    }

    private func findCarousels(in node: Any, completion: (String, Any) -> Void) {
        if let dict = node as? [String: Any] {
            if let carousel = dict["musicCarouselShelfRenderer"] as? [String: Any] {
                var title = "Recommended"
                if let header = carousel["header"] as? [String: Any],
                   let titleRenderer = header["musicCarouselShelfBasicHeaderRenderer"] as? [String: Any],
                   let runs = (titleRenderer["title"] as? [String: Any])?["runs"] as? [[String: Any]],
                   let text = runs.first?["text"] as? String {
                    title = text
                }
                if let contents = carousel["contents"] {
                    completion(title, contents)
                }
            }
            for value in dict.values { findCarousels(in: value, completion: completion) }
        } else if let array = node as? [Any] {
            for item in array { findCarousels(in: item, completion: completion) }
        }
    }
}
