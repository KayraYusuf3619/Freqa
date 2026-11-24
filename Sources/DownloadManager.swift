import Foundation
import WebKit
import UIKit

class DownloadManager: NSObject, URLSessionDownloadDelegate {
    static let shared = DownloadManager()

    private let registryKey = "OfflineSongsRegistry"
    private var cachedSongs: [Song] = []
    private var downloadedIdSet: Set<String> = []
    private let cacheLock = NSLock()

    private lazy var downloadSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.httpMaximumConnectionsPerHost = 3
        return URLSession(configuration: config, delegate: self, delegateQueue: .main)
    }()

    private var activeDownloads: [URLSessionTask: Song] = [:]
    private var activeDownloadSongIds: Set<String> = []
    private var pendingSongWaitingForStream: Song?

    var onProgressUpdate: ((String, Double) -> Void)?
    var onDownloadComplete: ((Song) -> Void)?

    override init() {
        super.init()
        reloadCacheFromDisk()
        NotificationCenter.default.addObserver(self, selector: #selector(handleStreamResolved(_:)), name: .streamURLResolved, object: nil)
    }

    private func getDocumentsDirectory() -> URL {
        return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    private func offlineArtworkDirectory() -> URL {
        let dir = getDocumentsDirectory().appendingPathComponent("OfflineArtwork", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    private func offlineLyricsDirectory() -> URL {
        let dir = getDocumentsDirectory().appendingPathComponent("OfflineLyrics", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    // MARK: - Offline Artwork & Lyrics Storage
    func localArtworkImage(for songId: String) -> UIImage? {
        let url = offlineArtworkDirectory().appendingPathComponent("\(songId).jpg")
        guard let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    func localLyrics(for songId: String) -> [LyricLine]? {
        let url = offlineLyricsDirectory().appendingPathComponent("\(songId).json")
        guard let data = try? Data(contentsOf: url),
              let lines = try? JSONDecoder().decode([LyricLine].self, from: data),
              !lines.isEmpty else { return nil }
        return lines
    }

    func saveOfflineLyrics(_ lines: [LyricLine], for songId: String) {
        guard !lines.isEmpty else { return }
        let url = offlineLyricsDirectory().appendingPathComponent("\(songId).json")
        if let data = try? JSONEncoder().encode(lines) {
            try? data.write(to: url, options: .atomic)
        }
    }

    private func cacheOfflineMetadata(for song: Song) {
        // 1. Automatically save album cover artwork offline
        let artURL = offlineArtworkDirectory().appendingPathComponent("\(song.id).jpg")
        ImageLoader.shared.fetchImage(song: song, size: 600) { image in
            if let image = image, let jpeg = image.jpegData(compressionQuality: 0.85) {
                try? jpeg.write(to: artURL, options: .atomic)
            }
        }

        // 2. Automatically fetch and save synced lyrics offline
        YouTubeManager.shared.fetchLyrics(song: song, provider: "LRCLIB") { [weak self] lines in
            guard lines.count > 1 else { return }
            self?.saveOfflineLyrics(lines, for: song.id)
        }
    }

    private func reloadCacheFromDisk() {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        guard let data = UserDefaults.standard.data(forKey: registryKey),
              let songs = try? JSONDecoder().decode([Song].self, from: data) else {
            cachedSongs = []
            downloadedIdSet = []
            return
        }
        let validSongs = songs.filter { song in
            guard let path = song.localFilePath else { return false }
            let fileURL = getDocumentsDirectory().appendingPathComponent(path)
            if let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
               let size = attrs[.size] as? UInt64, size > 15_000 {
                return true
            }
            return false
        }
        cachedSongs = validSongs
        downloadedIdSet = Set(validSongs.map { $0.id })
    }

    // MARK: - Database Functions
    func getDownloadedSongs() -> [Song] {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return cachedSongs
    }

    func isSongDownloaded(_ songId: String) -> Bool {
        if LibraryStore.shared.localImportedFileURL(for: songId) != nil {
            return true
        }
        cacheLock.lock()
        let exists = downloadedIdSet.contains(songId)
        cacheLock.unlock()
        return exists
    }

    func isDownloading(_ songId: String) -> Bool {
        return activeDownloadSongIds.contains(songId) || pendingSongWaitingForStream?.id == songId
    }

    func localFileURL(for songId: String) -> URL? {
        if let localImport = LibraryStore.shared.localImportedFileURL(for: songId) {
            return localImport
        }
        cacheLock.lock()
        let song = cachedSongs.first(where: { $0.id == songId })
        cacheLock.unlock()

        guard let path = song?.localFilePath else { return nil }
        let fileURL = getDocumentsDirectory().appendingPathComponent(path)
        return FileManager.default.fileExists(atPath: fileURL.path) ? fileURL : nil
    }

    func totalDownloadsSizeFormatted() -> String {
        let songs = getDownloadedSongs()
        var totalBytes: UInt64 = 0
        for song in songs {
            if let path = song.localFilePath {
                let url = getDocumentsDirectory().appendingPathComponent(path)
                if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
                   let size = attrs[.size] as? UInt64 {
                    totalBytes += size
                }
            }
        }
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: Int64(totalBytes))
    }

    private func saveRegistry(_ songs: [Song]) {
        cacheLock.lock()
        cachedSongs = songs
        downloadedIdSet = Set(songs.map { $0.id })
        cacheLock.unlock()

        if let data = try? JSONEncoder().encode(songs) {
            UserDefaults.standard.set(data, forKey: registryKey)
        }
    }

    // MARK: - Download Execution
    func download(song: Song) {
        guard !song.isLocalImport, !isSongDownloaded(song.id), !isDownloading(song.id) else { return }
        activeDownloadSongIds.insert(song.id)
        NotificationCenter.default.post(name: .downloadStarted, object: song.id)

        if HiddenPlayerManager.shared.currentSong?.id == song.id,
           let liveStreamURL = HiddenPlayerManager.shared.currentStreamURL {
            startDownloadTask(for: song, streamURL: liveStreamURL)
            return
        }

        if HiddenPlayerManager.shared.currentSong?.id == song.id {
            pendingSongWaitingForStream = song
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) { [weak self] in
                guard let self = self, self.pendingSongWaitingForStream?.id == song.id else { return }
                self.pendingSongWaitingForStream = nil
                if let liveURL = HiddenPlayerManager.shared.currentStreamURL,
                   HiddenPlayerManager.shared.currentSong?.id == song.id {
                    self.startDownloadTask(for: song, streamURL: liveURL)
                } else {
                    self.resolveFallbackStream(for: song)
                }
            }
        } else {
            resolveFallbackStream(for: song)
        }
    }

    func downloadPlaylist(_ songs: [Song]) {
        for song in songs where !isSongDownloaded(song.id) && !isDownloading(song.id) && !song.isLocalImport {
            download(song: song)
        }
    }

    @objc private func handleStreamResolved(_ notification: Notification) {
        guard let url = notification.object as? URL,
              let pending = pendingSongWaitingForStream,
              HiddenPlayerManager.shared.currentSong?.id == pending.id else { return }
        pendingSongWaitingForStream = nil
        startDownloadTask(for: pending, streamURL: url)
    }

    private func startDownloadTask(for song: Song, streamURL: URL) {
        WKWebsiteDataStore.default().httpCookieStore.getAllCookies { [weak self] cookies in
            guard let self = self else { return }
            var request = URLRequest(url: streamURL)
            request.setValue(HiddenPlayerManager.shared.currentStreamUserAgent, forHTTPHeaderField: "User-Agent")
            request.setValue("https://m.youtube.com", forHTTPHeaderField: "Origin")
            request.setValue("https://m.youtube.com/", forHTTPHeaderField: "Referer")

            let ytCookies = cookies.filter { $0.domain.contains("youtube.com") || $0.domain.contains("googlevideo.com") }
            if !ytCookies.isEmpty {
                let cookieHeader = ytCookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
                request.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
            }

            DispatchQueue.main.async {
                let task = self.downloadSession.downloadTask(with: request)
                self.activeDownloads[task] = song
                task.resume()
            }
        }
    }

    private func resolveFallbackStream(for song: Song) {
        guard let url = URL(string: "https://www.youtube.com/youtubei/v1/player?prettyPrint=false") else {
            failDownload(songId: song.id)
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let ua = "com.google.ios.youtube/19.45.4 (iPhone16,2; U; CPU iOS 17_5_1 like Mac OS X;)"
        request.setValue(ua, forHTTPHeaderField: "User-Agent")

        let payload: [String: Any] = [
            "videoId": song.id,
            "context": [
                "client": [
                    "clientName": "IOS",
                    "clientVersion": "19.45.4",
                    "deviceMake": "Apple",
                    "deviceModel": "iPhone16,2",
                    "osName": "iPhone",
                    "osVersion": "17.5.1.21F90",
                    "hl": "en",
                    "gl": "US"
                ]
            ],
            "contentCheckOk": true,
            "racyCheckOk": true
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: payload)

        URLSession.shared.dataTask(with: request) { [weak self] data, _, _ in
            guard let self = self,
                  let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let streamingData = json["streamingData"] as? [String: Any] else {
                self?.failDownload(songId: song.id)
                return
            }

            let formats = (streamingData["adaptiveFormats"] as? [[String: Any]] ?? []) + (streamingData["formats"] as? [[String: Any]] ?? [])
            let preferredItags: [Int] = AudioSettingsManager.shared.audioQuality == "Low" ? [139, 140, 18] : [140, 141, 18]
            var matchedURL: URL?
            for itag in preferredItags {
                if let match = formats.first(where: { ($0["itag"] as? Int) == itag }),
                   let urlStr = match["url"] as? String,
                   let streamURL = URL(string: urlStr) {
                    matchedURL = streamURL
                    break
                }
            }

            if let streamURL = matchedURL {
                var dlReq = URLRequest(url: streamURL)
                dlReq.setValue(ua, forHTTPHeaderField: "User-Agent")
                DispatchQueue.main.async {
                    let task = self.downloadSession.downloadTask(with: dlReq)
                    self.activeDownloads[task] = song
                    task.resume()
                }
            } else {
                self.failDownload(songId: song.id)
            }
        }.resume()
    }

    private func failDownload(songId: String) {
        DispatchQueue.main.async {
            self.activeDownloadSongIds.remove(songId)
            NotificationCenter.default.post(name: .downloadFailed, object: songId)
        }
    }

    // MARK: - URLSessionDownloadDelegate
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let song = activeDownloads[downloadTask], totalBytesExpectedToWrite > 0 else { return }
        let progress = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        onProgressUpdate?(song.id, progress)
        NotificationCenter.default.post(
            name: .downloadProgress,
            object: nil,
            userInfo: ["songId": song.id, "progress": progress]
        )
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard var song = activeDownloads[downloadTask] else { return }
        activeDownloads[downloadTask] = nil
        activeDownloadSongIds.remove(song.id)

        let fileName = "\(song.id).m4a"
        let destinationURL = getDocumentsDirectory().appendingPathComponent(fileName)

        do {
            if FileManager.default.fileExists(atPath: destinationURL.path) {
                try FileManager.default.removeItem(at: destinationURL)
            }
            try FileManager.default.moveItem(at: location, to: destinationURL)

            song.isDownloaded = true
            song.localFilePath = fileName
            song.addedAt = Date()

            var currentSongs = getDownloadedSongs()
            currentSongs.removeAll { $0.id == song.id }
            currentSongs.insert(song, at: 0)
            saveRegistry(currentSongs)

            // Automatically save album artwork & synced lyrics to device for offline use
            cacheOfflineMetadata(for: song)

            onDownloadComplete?(song)
            NotificationCenter.default.post(name: .downloadCompleted, object: song)
        } catch {
            NotificationCenter.default.post(name: .downloadFailed, object: song.id)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard error != nil, let song = activeDownloads[task] else { return }
        activeDownloads[task] = nil
        activeDownloadSongIds.remove(song.id)
        NotificationCenter.default.post(name: .downloadFailed, object: song.id)
    }

    func deleteDownload(for song: Song) {
        var songs = getDownloadedSongs()
        if let index = songs.firstIndex(where: { $0.id == song.id }) {
            let fileName = songs[index].localFilePath ?? "\(song.id).m4a"
            try? FileManager.default.removeItem(at: getDocumentsDirectory().appendingPathComponent(fileName))
            try? FileManager.default.removeItem(at: offlineArtworkDirectory().appendingPathComponent("\(song.id).jpg"))
            try? FileManager.default.removeItem(at: offlineLyricsDirectory().appendingPathComponent("\(song.id).json"))
            songs.remove(at: index)
            saveRegistry(songs)
            NotificationCenter.default.post(name: .downloadCompleted, object: nil)
        }
    }

    func deleteAllDownloads() {
        let songs = getDownloadedSongs()
        for song in songs {
            let fileName = song.localFilePath ?? "\(song.id).m4a"
            try? FileManager.default.removeItem(at: getDocumentsDirectory().appendingPathComponent(fileName))
            try? FileManager.default.removeItem(at: offlineArtworkDirectory().appendingPathComponent("\(song.id).jpg"))
            try? FileManager.default.removeItem(at: offlineLyricsDirectory().appendingPathComponent("\(song.id).json"))
        }
        saveRegistry([])
        NotificationCenter.default.post(name: .downloadCompleted, object: nil)
    }
}
