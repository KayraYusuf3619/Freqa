import Foundation
import AVFoundation
import UIKit

/// Persistent local store for Spotify-style library features:
/// Liked Songs, Custom Playlists, Recently Played, Listening Stats (Wrapped),
/// Followed Artists, Recent Searches, and Local Audio Files.
final class LibraryStore {
    static let shared = LibraryStore()

    private let fileManager = FileManager.default
    private let queue = DispatchQueue(label: "com.freqa.librarystore", qos: .userInitiated)

    private(set) var likedSongs: [Song] = []
    private(set) var customPlaylists: [Playlist] = []
    private(set) var cachedYTPlaylists: [Playlist] = []
    private(set) var recentlyPlayed: [Song] = []
    private(set) var listeningHistory: [ListeningEvent] = []
    private(set) var followedArtists: [String] = []
    private(set) var recentSearches: [String] = []
    private(set) var localImportedSongs: [Song] = []

    private init() {
        loadAll()
    }

    private var storeDirectory: URL {
        let docs = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("FreqaStore", isDirectory: true)
        if !fileManager.fileExists(atPath: dir.path) {
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    var localAudioDirectory: URL {
        let docs = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("LocalAudio", isDirectory: true)
        if !fileManager.fileExists(atPath: dir.path) {
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    private func fileURL(_ name: String) -> URL {
        return storeDirectory.appendingPathComponent(name)
    }

    private func loadAll() {
        likedSongs = decode([Song].self, from: "liked_songs.json") ?? []
        customPlaylists = decode([Playlist].self, from: "custom_playlists.json") ?? []
        cachedYTPlaylists = decode([Playlist].self, from: "cached_yt_playlists.json") ?? []
        recentlyPlayed = decode([Song].self, from: "recently_played.json") ?? []
        listeningHistory = decode([ListeningEvent].self, from: "listening_history.json") ?? []
        followedArtists = decode([String].self, from: "followed_artists.json") ?? []
        recentSearches = decode([String].self, from: "recent_searches.json") ?? []
        localImportedSongs = decode([Song].self, from: "local_imported_songs.json") ?? []
    }

    private func decode<T: Decodable>(_ type: T.Type, from filename: String) -> T? {
        let url = fileURL(filename)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func persist<T: Encodable>(_ value: T, to filename: String) {
        let url = fileURL(filename)
        queue.async {
            if let data = try? JSONEncoder().encode(value) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    // MARK: - Liked Songs
    func isLiked(_ songId: String) -> Bool {
        return likedSongs.contains(where: { $0.id == songId })
    }

    @discardableResult
    func toggleLike(_ song: Song) -> Bool {
        var updated = song
        if let index = likedSongs.firstIndex(where: { $0.id == song.id }) {
            likedSongs.remove(at: index)
            persist(likedSongs, to: "liked_songs.json")
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .likedSongsUpdated, object: song.id)
                NotificationCenter.default.post(name: .libraryUpdated, object: nil)
            }
            return false
        } else {
            updated.isLiked = true
            updated.addedAt = Date()
            likedSongs.insert(updated, at: 0)
            persist(likedSongs, to: "liked_songs.json")
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .likedSongsUpdated, object: song.id)
                NotificationCenter.default.post(name: .libraryUpdated, object: nil)
            }
            return true
        }
    }

    func removeLikedSongs(ids: Set<String>) {
        guard !ids.isEmpty else { return }
        let before = likedSongs.count
        likedSongs.removeAll { ids.contains($0.id) }
        guard likedSongs.count != before else { return }
        persist(likedSongs, to: "liked_songs.json")
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .likedSongsUpdated, object: nil)
            NotificationCenter.default.post(name: .libraryUpdated, object: nil)
        }
    }

    // MARK: - Custom Playlists
    @discardableResult
    func createPlaylist(title: String, subtitle: String = "Custom Playlist", initialSongs: [Song] = [], coverUrl: String? = nil) -> Playlist {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalTitle = trimmed.isEmpty ? "My Playlist #\(customPlaylists.count + 1)" : trimmed
        let playlist = Playlist(
            id: "LOCAL_\(UUID().uuidString)",
            title: finalTitle,
            subtitle: subtitle,
            coverUrl: coverUrl ?? initialSongs.first?.coverUrl,
            songs: initialSongs,
            isLocal: true,
            createdAt: Date()
        )
        customPlaylists.insert(playlist, at: 0)
        persist(customPlaylists, to: "custom_playlists.json")
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .libraryUpdated, object: nil)
        }
        return playlist
    }

    func renamePlaylist(id: String, newTitle: String) {
        guard let idx = customPlaylists.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        customPlaylists[idx].title = trimmed
        persist(customPlaylists, to: "custom_playlists.json")
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .libraryUpdated, object: nil)
        }
    }

    func deletePlaylist(id: String) {
        customPlaylists.removeAll { $0.id == id }
        persist(customPlaylists, to: "custom_playlists.json")
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .libraryUpdated, object: nil)
        }
    }

    func addSong(_ song: Song, toPlaylist playlistId: String) {
        guard let idx = customPlaylists.firstIndex(where: { $0.id == playlistId }) else { return }
        if !customPlaylists[idx].songs.contains(where: { $0.id == song.id }) {
            var copy = song
            copy.addedAt = Date()
            customPlaylists[idx].songs.append(copy)
            if customPlaylists[idx].coverUrl == nil {
                customPlaylists[idx].coverUrl = song.coverUrl
            }
            customPlaylists[idx].subtitle = "\(customPlaylists[idx].songs.count) songs"
            persist(customPlaylists, to: "custom_playlists.json")
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .libraryUpdated, object: nil)
            }
        }
    }

    func removeSong(at songIndex: Int, fromPlaylist playlistId: String) {
        guard let idx = customPlaylists.firstIndex(where: { $0.id == playlistId }),
              songIndex >= 0, songIndex < customPlaylists[idx].songs.count else { return }
        customPlaylists[idx].songs.remove(at: songIndex)
        customPlaylists[idx].coverUrl = customPlaylists[idx].songs.first?.coverUrl
        customPlaylists[idx].subtitle = "\(customPlaylists[idx].songs.count) songs"
        persist(customPlaylists, to: "custom_playlists.json")
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .libraryUpdated, object: nil)
        }
    }

    func moveSong(inPlaylist playlistId: String, from sourceIndex: Int, to destinationIndex: Int) {
        guard let idx = customPlaylists.firstIndex(where: { $0.id == playlistId }),
              sourceIndex >= 0, sourceIndex < customPlaylists[idx].songs.count,
              destinationIndex >= 0, destinationIndex < customPlaylists[idx].songs.count else { return }
        let moved = customPlaylists[idx].songs.remove(at: sourceIndex)
        customPlaylists[idx].songs.insert(moved, at: destinationIndex)
        persist(customPlaylists, to: "custom_playlists.json")
    }

    func addSongs(_ songs: [Song], toPlaylist playlistId: String) -> Int {
        guard let idx = customPlaylists.firstIndex(where: { $0.id == playlistId }) else { return 0 }
        var added = 0
        for song in songs {
            if !customPlaylists[idx].songs.contains(where: { $0.id == song.id }) {
                var copy = song
                copy.addedAt = Date()
                customPlaylists[idx].songs.append(copy)
                if customPlaylists[idx].coverUrl == nil {
                    customPlaylists[idx].coverUrl = song.coverUrl
                }
                added += 1
            }
        }
        if added > 0 {
            customPlaylists[idx].subtitle = "\(customPlaylists[idx].songs.count) songs"
            persist(customPlaylists, to: "custom_playlists.json")
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .libraryUpdated, object: nil)
            }
        }
        return added
    }

    // MARK: - Offline Playlist Cache & Offline Availability
    func cacheYTPlaylists(_ playlists: [Playlist]) {
        guard !playlists.isEmpty else { return }
        cachedYTPlaylists = playlists
        persist(playlists, to: "cached_yt_playlists.json")
    }

    private func playlistTracksCacheFilename(for playlistId: String) -> String {
        let safe = playlistId.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_")
        return "yt_tracks_\(safe).json"
    }

    func cacheTracks(_ songs: [Song], forPlaylistId playlistId: String) {
        guard !songs.isEmpty else { return }
        persist(songs, to: playlistTracksCacheFilename(for: playlistId))
    }

    func cachedTracks(forPlaylistId playlistId: String) -> [Song] {
        return decode([Song].self, from: playlistTracksCacheFilename(for: playlistId)) ?? []
    }

    func appendCachedTracks(_ newSongs: [Song], forPlaylistId playlistId: String) {
        guard !newSongs.isEmpty else { return }
        var existing = cachedTracks(forPlaylistId: playlistId)
        for song in newSongs where !existing.contains(where: { $0.id == song.id }) {
            existing.append(song)
        }
        persist(existing, to: playlistTracksCacheFilename(for: playlistId))
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .libraryUpdated, object: nil)
        }
    }

    /// Returns all playlists (custom + cached YouTube) that contain at least one downloaded/local track,
    /// with their `.songs` pre-filtered to offline-playable tracks.
    func offlinePlayablePlaylists(ytPlaylists: [Playlist]) -> [Playlist] {
        let downloadedIds = Set(DownloadManager.shared.getDownloadedSongs().map { $0.id })
        let localIds = Set(localImportedSongs.map { $0.id })
        let availableIds = downloadedIds.union(localIds)

        var results: [Playlist] = []
        var seen = Set<String>()

        for pl in customPlaylists {
            seen.insert(pl.id)
            let offlineSongs = pl.songs.filter { availableIds.contains($0.id) || $0.isLocalImport }
            if !offlineSongs.isEmpty {
                var copy = pl
                copy.songs = offlineSongs
                copy.subtitle = "Offline • \(offlineSongs.count) track\(offlineSongs.count == 1 ? "" : "s")"
                results.append(copy)
            }
        }

        let ytSource = ytPlaylists.isEmpty ? cachedYTPlaylists : ytPlaylists
        for pl in ytSource where !seen.contains(pl.id) {
            seen.insert(pl.id)
            let cached = cachedTracks(forPlaylistId: pl.id)
            let offlineSongs = cached.filter { availableIds.contains($0.id) }
            if !offlineSongs.isEmpty {
                var copy = pl
                copy.songs = offlineSongs
                copy.subtitle = "Offline • \(offlineSongs.count) of \(cached.count) tracks"
                results.append(copy)
            }
        }
        return results
    }

    func playlist(byId id: String) -> Playlist? {
        return customPlaylists.first(where: { $0.id == id })
    }

    // MARK: - Recently Played & Listening Stats (Wrapped)
    func recordPlay(song: Song, listenedSeconds: Double = 30.0) {
        guard !AudioSettingsManager.shared.isPrivateSession else { return }

        recentlyPlayed.removeAll { $0.id == song.id }
        recentlyPlayed.insert(song, at: 0)
        if recentlyPlayed.count > 40 {
            recentlyPlayed = Array(recentlyPlayed.prefix(40))
        }
        persist(recentlyPlayed, to: "recently_played.json")

        let event = ListeningEvent(
            songId: song.id,
            title: song.title,
            artist: song.artist,
            coverUrl: song.coverUrl,
            listenedSeconds: max(5.0, listenedSeconds),
            timestamp: Date()
        )
        listeningHistory.append(event)
        if listeningHistory.count > 5000 {
            listeningHistory = Array(listeningHistory.suffix(5000))
        }
        persist(listeningHistory, to: "listening_history.json")

        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .libraryUpdated, object: nil)
        }
    }

    func totalListeningMinutes() -> Int {
        let totalSecs = listeningHistory.reduce(0.0) { $0 + $1.listenedSeconds }
        return Int(totalSecs / 60.0)
    }

    func topSongs(limit: Int = 10) -> [(song: Song, plays: Int)] {
        var counts: [String: (event: ListeningEvent, count: Int)] = [:]
        for ev in listeningHistory {
            if let existing = counts[ev.songId] {
                counts[ev.songId] = (ev, existing.count + 1)
            } else {
                counts[ev.songId] = (ev, 1)
            }
        }
        return counts.values
            .sorted { $0.count > $1.count }
            .prefix(limit)
            .map { entry in
                let s = Song(
                    id: entry.event.songId,
                    title: entry.event.title,
                    artist: entry.event.artist,
                    coverUrl: entry.event.coverUrl,
                    isDownloaded: DownloadManager.shared.isSongDownloaded(entry.event.songId),
                    isLiked: isLiked(entry.event.songId)
                )
                return (song: s, plays: entry.count)
            }
    }

    func topArtists(limit: Int = 10) -> [(artist: String, plays: Int)] {
        var counts: [String: Int] = [:]
        for ev in listeningHistory where !ev.artist.isEmpty && ev.artist != "Unknown Artist" {
            counts[ev.artist, default: 0] += 1
        }
        return counts
            .sorted { $0.value > $1.value }
            .prefix(limit)
            .map { ($0.key, $0.value) }
    }

    func peakListeningPeriod() -> String {
        guard !listeningHistory.isEmpty else { return "Not enough data yet" }
        var buckets = ["Morning (6AM–12PM)": 0, "Afternoon (12PM–6PM)": 0, "Evening (6PM–12AM)": 0, "Late Night (12AM–6AM)": 0]
        let cal = Calendar.current
        for ev in listeningHistory {
            let hour = cal.component(.hour, from: ev.timestamp)
            if hour >= 6 && hour < 12 { buckets["Morning (6AM–12PM)", default: 0] += 1 }
            else if hour >= 12 && hour < 18 { buckets["Afternoon (12PM–6PM)", default: 0] += 1 }
            else if hour >= 18 { buckets["Evening (6PM–12AM)", default: 0] += 1 }
            else { buckets["Late Night (12AM–6AM)", default: 0] += 1 }
        }
        return buckets.max(by: { $0.value < $1.value })?.key ?? "Evening (6PM–12AM)"
    }

    func clearListeningHistory() {
        listeningHistory.removeAll()
        recentlyPlayed.removeAll()
        persist(listeningHistory, to: "listening_history.json")
        persist(recentlyPlayed, to: "recently_played.json")
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .libraryUpdated, object: nil)
        }
    }

    // MARK: - Followed Artists
    func isFollowingArtist(_ artist: String) -> Bool {
        return followedArtists.contains(where: { $0.caseInsensitiveCompare(artist) == .orderedSame })
    }

    @discardableResult
    func toggleFollowArtist(_ artist: String) -> Bool {
        let trimmed = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if let idx = followedArtists.firstIndex(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            followedArtists.remove(at: idx)
            persist(followedArtists, to: "followed_artists.json")
            DispatchQueue.main.async { NotificationCenter.default.post(name: .libraryUpdated, object: nil) }
            return false
        } else {
            followedArtists.insert(trimmed, at: 0)
            persist(followedArtists, to: "followed_artists.json")
            DispatchQueue.main.async { NotificationCenter.default.post(name: .libraryUpdated, object: nil) }
            return true
        }
    }

    // MARK: - Recent Searches
    func addRecentSearch(_ query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        recentSearches.removeAll { $0.caseInsensitiveCompare(trimmed) == .orderedSame }
        recentSearches.insert(trimmed, at: 0)
        if recentSearches.count > 15 {
            recentSearches = Array(recentSearches.prefix(15))
        }
        persist(recentSearches, to: "recent_searches.json")
    }

    func removeRecentSearch(at index: Int) {
        guard index >= 0 && index < recentSearches.count else { return }
        recentSearches.remove(at: index)
        persist(recentSearches, to: "recent_searches.json")
    }

    func clearRecentSearches() {
        recentSearches.removeAll()
        persist(recentSearches, to: "recent_searches.json")
    }

    // MARK: - Local Audio Files Import (Spotify Local Files)
    func importLocalAudioFile(from sourceURL: URL) -> Song? {
        let accessed = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if accessed { sourceURL.stopAccessingSecurityScopedResource() }
        }

        let ext = sourceURL.pathExtension.isEmpty ? "m4a" : sourceURL.pathExtension
        let songId = "LOCALFILE_\(UUID().uuidString.prefix(12))"
        let destFilename = "\(songId).\(ext)"
        let destURL = localAudioDirectory.appendingPathComponent(destFilename)

        do {
            if fileManager.fileExists(atPath: destURL.path) {
                try fileManager.removeItem(at: destURL)
            }
            try fileManager.copyItem(at: sourceURL, to: destURL)
        } catch {
            print("Local import copy failed: \(error)")
            return nil
        }

        // Extract ID3 / AVAsset metadata
        let asset = AVURLAsset(url: destURL)
        var title = sourceURL.deletingPathExtension().lastPathComponent
        var artist = "Local File"
        for item in asset.commonMetadata {
            if item.commonKey == .commonKeyTitle, let val = item.stringValue, !val.isEmpty {
                title = val
            } else if item.commonKey == .commonKeyArtist, let val = item.stringValue, !val.isEmpty {
                artist = val
            }
        }

        let durSeconds = CMTimeGetSeconds(asset.duration)
        var durText: String? = nil
        if !durSeconds.isNaN && durSeconds > 0 {
            durText = String(format: "%d:%02d", Int(durSeconds) / 60, Int(durSeconds) % 60)
        }

        let song = Song(
            id: songId,
            title: title,
            artist: artist,
            coverUrl: nil,
            duration: durText,
            isDownloaded: true,
            isLiked: false,
            localFilePath: "LocalAudio/\(destFilename)",
            isLocalImport: true,
            addedAt: Date()
        )

        localImportedSongs.insert(song, at: 0)
        persist(localImportedSongs, to: "local_imported_songs.json")
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .libraryUpdated, object: nil)
        }
        return song
    }

    func localImportedFileURL(for songId: String) -> URL? {
        guard let song = localImportedSongs.first(where: { $0.id == songId }),
              let relPath = song.localFilePath else { return nil }
        let docs = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = docs.appendingPathComponent(relPath)
        return fileManager.fileExists(atPath: url.path) ? url : nil
    }

    func deleteLocalImportedSong(_ song: Song) {
        deleteLocalImportedSongs(ids: [song.id])
    }

    func deleteLocalImportedSongs(ids: Set<String>) {
        guard !ids.isEmpty else { return }
        let docs = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        for song in localImportedSongs where ids.contains(song.id) {
            if let relPath = song.localFilePath {
                try? fileManager.removeItem(at: docs.appendingPathComponent(relPath))
            }
        }
        let before = localImportedSongs.count
        localImportedSongs.removeAll { ids.contains($0.id) }
        guard localImportedSongs.count != before else { return }
        persist(localImportedSongs, to: "local_imported_songs.json")
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .libraryUpdated, object: nil)
        }
    }


    // MARK: - Custom Playlist Cover Photos
    private var playlistCoversDirectory: URL {
        let docs = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("PlaylistCovers", isDirectory: true)
        if !fileManager.fileExists(atPath: dir.path) {
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    private func coverFileURL(forPlaylistId id: String) -> URL {
        let safe = id.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_")
        return playlistCoversDirectory.appendingPathComponent("\(safe).jpg")
    }

    func customCoverImage(forPlaylistId id: String) -> UIImage? {
        let url = coverFileURL(forPlaylistId: id)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    func setCustomCover(_ image: UIImage, forPlaylistId id: String) {
        let url = coverFileURL(forPlaylistId: id)
        if let jpeg = image.jpegData(compressionQuality: 0.85) {
            try? jpeg.write(to: url, options: .atomic)
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .libraryUpdated, object: nil)
            }
        }
    }

    func removeCustomCover(forPlaylistId id: String) {
        let url = coverFileURL(forPlaylistId: id)
        try? fileManager.removeItem(at: url)
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .libraryUpdated, object: nil)
        }
    }

    // MARK: - Persistent Sort Preferences (Library + Per-Playlist)
    var librarySortOption: LibrarySortOption {
        get {
            let raw = UserDefaults.standard.integer(forKey: "Freqa_LibrarySortOption")
            return LibrarySortOption(rawValue: raw) ?? .recent
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: "Freqa_LibrarySortOption")
        }
    }

    func sortOption(forPlaylistId playlistId: String) -> LibrarySortOption {
        let key = "Freqa_PlaylistSort_\(playlistId)"
        guard UserDefaults.standard.object(forKey: key) != nil else { return .recent }
        let raw = UserDefaults.standard.integer(forKey: key)
        return LibrarySortOption(rawValue: raw) ?? .recent
    }

    func setSortOption(_ option: LibrarySortOption, forPlaylistId playlistId: String) {
        UserDefaults.standard.set(option.rawValue, forKey: "Freqa_PlaylistSort_\(playlistId)")
    }

    // MARK: - Per-Song Lyrics Sync Offset
    func lyricsSyncOffset(forSongId songId: String) -> Double {
        let key = "Freqa_LyricOffset_\(songId)"
        guard UserDefaults.standard.object(forKey: key) != nil else { return 0.0 }
        return UserDefaults.standard.double(forKey: key)
    }

    func setLyricsSyncOffset(_ offset: Double, forSongId songId: String) {
        let key = "Freqa_LyricOffset_\(songId)"
        let rounded = Double(round(offset * 10) / 10)
        if abs(rounded) < 0.05 {
            UserDefaults.standard.removeObject(forKey: key)
        } else {
            UserDefaults.standard.set(rounded, forKey: key)
        }
    }

    // MARK: - Sorting Helper
    func sortSongs(_ songs: [Song], by option: LibrarySortOption) -> [Song] {
        switch option {
        case .recent:
            return songs
        case .titleAZ:
            return songs.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .artistAZ:
            return songs.sorted { $0.artist.localizedCaseInsensitiveCompare($1.artist) == .orderedAscending }
        case .albumAZ:
            return songs.sorted {
                let a = ($0.album?.isEmpty == false) ? $0.album! : $0.title
                let b = ($1.album?.isEmpty == false) ? $1.album! : $1.title
                return a.localizedCaseInsensitiveCompare(b) == .orderedAscending
            }
        }
    }
}
