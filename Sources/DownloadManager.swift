import Foundation
import WebKit
import UIKit
import AVFoundation

class DownloadManager: NSObject, URLSessionDownloadDelegate {
    static let shared = DownloadManager()
    static let queueStateChangedNotification = Notification.Name("FreqaDownloadQueueStateChanged")

    private let registryKey = "OfflineSongsRegistry"
    private var cachedSongs: [Song] = []
    private var downloadedIdSet: Set<String> = []
    private let cacheLock = NSLock()
    private let transcodeQueue = DispatchQueue(label: "com.freqa.download.transcode", qos: .userInitiated)
    private let hlsQueue = DispatchQueue(label: "com.freqa.download.hls", qos: .userInitiated)

    private lazy var downloadSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.httpMaximumConnectionsPerHost = 2
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 240
        return URLSession(configuration: config, delegate: self, delegateQueue: .main)
    }()

    private lazy var segmentSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.httpMaximumConnectionsPerHost = 4
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 120
        return URLSession(configuration: config)
    }()

    // Managed concurrent queue (2 active downloads at a time)
    private let maxConcurrentDownloads = 2
    private var queuedItems: [(song: Song, format: DownloadAudioFormat)] = []
    private var activeDownloads: [URLSessionTask: (song: Song, stream: ResolvedAudioStream)] = [:]
    private var activeResolveIds: Set<String> = []
    private var activeCustomDownloadIds: Set<String> = []
    private var requestedFormats: [String: DownloadAudioFormat] = [:]
    private var retryCounts: [String: Int] = [:]
    private var activeDownloadSongIds: Set<String> = []
    private(set) var isDownloadQueuePaused: Bool = false
    private(set) var batchCompletedCount: Int = 0
    private(set) var batchFailedCount: Int = 0

    var activeAndQueuedCount: Int {
        return activeDownloadSongIds.count
    }

    var onProgressUpdate: ((String, Double) -> Void)?
    var onDownloadComplete: ((Song) -> Void)?

    override init() {
        super.init()
        reloadCacheFromDisk()
    }

    private func notifyQueueStateChanged() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: DownloadManager.queueStateChangedNotification, object: nil)
        }
    }

    // MARK: - Pause / Resume / Cancel All Controls
    func pauseDownloads() {
        isDownloadQueuePaused = true
        for task in activeDownloads.keys {
            task.suspend()
        }
        notifyQueueStateChanged()
    }

    func resumeDownloads() {
        isDownloadQueuePaused = false
        for task in activeDownloads.keys {
            task.resume()
        }
        pumpDownloadQueue()
        notifyQueueStateChanged()
    }

    func cancelAllDownloads() {
        isDownloadQueuePaused = false
        queuedItems.removeAll()
        let tasks = Array(activeDownloads.keys)
        activeDownloads.removeAll()
        activeResolveIds.removeAll()
        activeCustomDownloadIds.removeAll()
        activeDownloadSongIds.removeAll()
        requestedFormats.removeAll()
        retryCounts.removeAll()
        batchCompletedCount = 0
        batchFailedCount = 0
        for task in tasks {
            task.cancel()
        }
        notifyQueueStateChanged()
        NotificationCenter.default.post(name: .downloadCompleted, object: nil)
    }

    func presentDownloadControlsSheet(from presenter: UIViewController, sourceView: UIView? = nil) {
        let count = activeAndQueuedCount
        let statusMsg = isDownloadQueuePaused
            ? "\(count) download(s) paused (\(batchCompletedCount) finished)."
            : "\(count) download(s) remaining (\(batchCompletedCount) finished)."
        let sheet = UIAlertController(title: "Manage Downloads", message: statusMsg, preferredStyle: .actionSheet)
        if isDownloadQueuePaused {
            sheet.addAction(UIAlertAction(title: "Resume Downloads", style: .default) { _ in
                self.resumeDownloads()
                SongContextMenu.showToast("Downloads resumed", in: presenter)
            })
        } else {
            sheet.addAction(UIAlertAction(title: "Pause Downloads", style: .default) { _ in
                self.pauseDownloads()
                SongContextMenu.showToast("Downloads paused", in: presenter)
            })
        }
        sheet.addAction(UIAlertAction(title: "Stop & Cancel All Downloads", style: .destructive) { _ in
            self.cancelAllDownloads()
            SongContextMenu.showToast("All downloads stopped", in: presenter)
        })
        sheet.addAction(UIAlertAction(title: "Close", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = sourceView ?? presenter.view
            pop.sourceRect = sourceView?.bounds ?? CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 1, height: 1)
        }
        presenter.present(sheet, animated: true)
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

    // MARK: - Interactive Format Prompt Helpers
    func requestDownload(song: Song, from presenter: UIViewController, sourceView: UIView? = nil, onStarted: ((DownloadAudioFormat) -> Void)? = nil) {
        guard !song.isLocalImport, !isSongDownloaded(song.id), !isDownloading(song.id) else { return }
        if let defaultFmt = AudioSettingsManager.shared.defaultDownloadFormat {
            download(song: song, format: defaultFmt)
            onStarted?(defaultFmt)
            return
        }
        presentFormatPicker(title: "Download Format", message: song.title, from: presenter, sourceView: sourceView) { [weak self] chosen in
            self?.download(song: song, format: chosen)
            onStarted?(chosen)
        }
    }

    func requestDownloadPlaylist(_ songs: [Song], from presenter: UIViewController, sourceView: UIView? = nil) {
        if activeAndQueuedCount > 0 {
            presentDownloadControlsSheet(from: presenter, sourceView: sourceView)
            return
        }
        var uniqueSongs: [Song] = []
        var seen = Set<String>()
        for s in songs where !s.isLocalImport {
            if !seen.contains(s.id) {
                seen.insert(s.id)
                uniqueSongs.append(s)
            }
        }
        let alreadySaved = uniqueSongs.filter { isSongDownloaded($0.id) }.count
        let eligible = uniqueSongs.filter { !isSongDownloaded($0.id) && !isDownloading($0.id) }
        guard !eligible.isEmpty else {
            SongContextMenu.showToast("All \(uniqueSongs.count) songs already downloaded", in: presenter)
            return
        }

        let summaryText = alreadySaved > 0
            ? "Downloading \(eligible.count) new songs (\(alreadySaved) already saved)..."
            : "Downloading \(eligible.count) songs..."

        if let defaultFmt = AudioSettingsManager.shared.defaultDownloadFormat {
            downloadPlaylist(eligible, format: defaultFmt)
            SongContextMenu.showToast("\(summaryText) (\(defaultFmt.shortLabel))", in: presenter)
            return
        }
        let msg = alreadySaved > 0
            ? "\(eligible.count) new songs to download (\(alreadySaved) already saved)"
            : "Choose audio format for all \(eligible.count) songs"
        presentFormatPicker(title: "Download Playlist", message: msg, from: presenter, sourceView: sourceView) { [weak self] chosen in
            self?.downloadPlaylist(eligible, format: chosen)
            SongContextMenu.showToast("\(summaryText) (\(chosen.shortLabel))", in: presenter)
        }
    }

    private func presentFormatPicker(title: String, message: String?, from presenter: UIViewController, sourceView: UIView?, onChosen: @escaping (DownloadAudioFormat) -> Void) {
        let sheet = UIAlertController(title: title, message: message, preferredStyle: .actionSheet)
        for fmt in DownloadAudioFormat.allCases {
            sheet.addAction(UIAlertAction(title: fmt.displayTitle, style: .default) { _ in
                onChosen(fmt)
            })
        }
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = sourceView ?? presenter.view
            pop.sourceRect = sourceView?.bounds ?? CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 1, height: 1)
        }
        presenter.present(sheet, animated: true)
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
        let artURL = offlineArtworkDirectory().appendingPathComponent("\(song.id).jpg")
        ImageLoader.shared.fetchImage(song: song, size: 600) { image in
            if let image = image, let jpeg = image.jpegData(compressionQuality: 0.85) {
                try? jpeg.write(to: artURL, options: .atomic)
            }
        }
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
               let size = attrs[.size] as? UInt64, size > 25_000 {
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
        return activeDownloadSongIds.contains(songId)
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

    // MARK: - Managed Queue Download Execution
    func download(song: Song, format: DownloadAudioFormat? = nil) {
        guard !song.isLocalImport, !isSongDownloaded(song.id), !isDownloading(song.id) else { return }
        if activeDownloadSongIds.isEmpty {
            batchCompletedCount = 0
            batchFailedCount = 0
        }
        let chosenFormat = format ?? AudioSettingsManager.shared.defaultDownloadFormat ?? .m4a
        requestedFormats[song.id] = chosenFormat
        retryCounts[song.id] = 0
        activeDownloadSongIds.insert(song.id)
        queuedItems.append((song: song, format: chosenFormat))
        NotificationCenter.default.post(name: .downloadStarted, object: song.id)
        notifyQueueStateChanged()
        pumpDownloadQueue()
    }

    func downloadPlaylist(_ songs: [Song], format: DownloadAudioFormat? = nil) {
        let chosenFormat = format ?? AudioSettingsManager.shared.defaultDownloadFormat ?? .m4a
        isDownloadQueuePaused = false
        if activeDownloadSongIds.isEmpty {
            batchCompletedCount = 0
            batchFailedCount = 0
        }
        for song in songs where !isSongDownloaded(song.id) && !isDownloading(song.id) && !song.isLocalImport {
            requestedFormats[song.id] = chosenFormat
            retryCounts[song.id] = 0
            activeDownloadSongIds.insert(song.id)
            queuedItems.append((song: song, format: chosenFormat))
        }
        notifyQueueStateChanged()
        pumpDownloadQueue()
    }

    private func pumpDownloadQueue() {
        guard !isDownloadQueuePaused else { return }
        while (activeDownloads.count + activeResolveIds.count + activeCustomDownloadIds.count) < maxConcurrentDownloads, !queuedItems.isEmpty {
            let next = queuedItems.removeFirst()
            beginSingleDownload(song: next.song)
        }
    }

    private func beginSingleDownload(song: Song) {
        guard activeDownloadSongIds.contains(song.id) else { return }

        // 1. Instant reuse if currently playing song has a verified stream + full headers!
        let attempt = retryCounts[song.id] ?? 0
        if attempt == 0,
           HiddenPlayerManager.shared.currentSong?.id == song.id,
           let liveURL = HiddenPlayerManager.shared.currentStreamURL {
            let headers = HiddenPlayerManager.shared.currentStreamHeaders.isEmpty
                ? ["User-Agent": HiddenPlayerManager.shared.currentStreamUserAgent]
                : HiddenPlayerManager.shared.currentStreamHeaders
            let isHLS = liveURL.absoluteString.contains(".m3u8") || liveURL.absoluteString.contains("hls_")
            let stream = ResolvedAudioStream(
                videoId: song.id,
                url: liveURL,
                headers: headers,
                contentLength: 0,
                isHLS: isHLS,
                isAudioOnly: liveURL.absoluteString.contains("mime=audio"),
                sourceName: "LIVE_PLAYER",
                resolvedAt: Date()
            )
            executeDownload(for: song, stream: stream)
            return
        }

        // 2. Resolve verified stream via StreamResolver (verified InnerTube + warm BotGuard WebView fallback!)
        activeResolveIds.insert(song.id)
        if attempt > 0 {
            StreamResolver.shared.invalidateCache(for: song.id)
        }
        StreamResolver.shared.resolveStream(for: song.id, preferNonHLS: true, priority: .download, allowWebView: true) { [weak self] resolved in
            guard let self = self else { return }
            DispatchQueue.main.async {
                self.activeResolveIds.remove(song.id)
                guard self.activeDownloadSongIds.contains(song.id) else {
                    self.pumpDownloadQueue()
                    return
                }
                guard let stream = resolved else {
                    self.retryOrFailDownload(for: song)
                    return
                }
                self.executeDownload(for: song, stream: stream)
            }
        }
    }

    private func executeDownload(for song: Song, stream: ResolvedAudioStream) {
        guard activeDownloadSongIds.contains(song.id) else { return }
        if stream.isHLS {
            downloadHLSStream(for: song, stream: stream)
            return
        }
        startDirectDownloadTask(for: song, stream: stream)
    }

    private func startDirectDownloadTask(for song: Song, stream: ResolvedAudioStream) {
        DispatchQueue.main.async {
            guard self.activeDownloadSongIds.contains(song.id) else { return }
            var request = URLRequest(url: stream.url)
            for (k, v) in stream.headers {
                request.setValue(v, forHTTPHeaderField: k)
            }
            // Supply open-ended Range header so YouTube's googlevideo.com accepts partial/full transfers cleanly
            if request.value(forHTTPHeaderField: "Range") == nil {
                request.setValue("bytes=0-", forHTTPHeaderField: "Range")
            }
            let task = self.downloadSession.downloadTask(with: request)
            self.activeDownloads[task] = (song: song, stream: stream)
            if !self.isDownloadQueuePaused {
                task.resume()
            }
        }
    }

    // MARK: - Chunked Range Fallback + HLS (.m3u8) Audio Downloader

    private func downloadHLSStream(for song: Song, stream: ResolvedAudioStream) {
        activeCustomDownloadIds.insert(song.id)
        hlsQueue.async { [weak self] in
            guard let self = self else { return }
            self.fetchText(url: stream.url, headers: stream.headers) { masterText in
                guard let masterText = masterText else {
                    self.finishCustomDownloadFailure(for: song)
                    return
                }

                // Pick audio-only playlist if present, otherwise lowest-bandwidth variant
                let mediaURL = self.pickMediaPlaylistURL(from: masterText, baseURL: stream.url) ?? stream.url
                let processMediaPlaylist: (String?) -> Void = { mediaText in
                    guard let mediaText = mediaText else {
                        self.finishCustomDownloadFailure(for: song)
                        return
                    }
                    let segments = self.parseSegmentURLs(from: mediaText, baseURL: mediaURL)
                    guard !segments.isEmpty else {
                        self.finishCustomDownloadFailure(for: song)
                        return
                    }
                    let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(song.id)_hls_\(UUID().uuidString.prefix(6)).ts")
                    FileManager.default.createFile(atPath: tempURL.path, contents: nil)
                    guard let handle = try? FileHandle(forWritingTo: tempURL) else {
                        self.finishCustomDownloadFailure(for: song)
                        return
                    }

                    self.downloadSegmentsSequentially(
                        song: song,
                        segments: segments,
                        headers: stream.headers,
                        index: 0,
                        fileHandle: handle,
                        tempURL: tempURL,
                        stream: stream
                    )
                }

                if mediaURL == stream.url && masterText.contains("#EXTINF:") {
                    processMediaPlaylist(masterText)
                } else {
                    self.fetchText(url: mediaURL, headers: stream.headers, completion: processMediaPlaylist)
                }
            }
        }
    }

    private func downloadSegmentsSequentially(
        song: Song,
        segments: [URL],
        headers: [String: String],
        index: Int,
        fileHandle: FileHandle,
        tempURL: URL,
        stream: ResolvedAudioStream
    ) {
        guard activeDownloadSongIds.contains(song.id) else {
            try? fileHandle.close()
            try? FileManager.default.removeItem(at: tempURL)
            DispatchQueue.main.async {
                self.activeCustomDownloadIds.remove(song.id)
                self.pumpDownloadQueue()
            }
            return
        }

        if index >= segments.count {
            try? fileHandle.close()
            let size = (try? FileManager.default.attributesOfItem(atPath: tempURL.path)[.size] as? UInt64) ?? 0
            DispatchQueue.main.async {
                self.activeCustomDownloadIds.remove(song.id)
                if size > 25_000 {
                    self.finalizeDownloadedTempFile(tempRawURL: tempURL, song: song, stream: stream)
                } else {
                    try? FileManager.default.removeItem(at: tempURL)
                    self.retryOrFailDownload(for: song)
                }
            }
            return
        }

        var req = URLRequest(url: segments[index])
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }

        segmentSession.dataTask(with: req) { [weak self] data, response, error in
            guard let self = self else { return }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 200
            guard error == nil, (200...299).contains(status), let data = data, !data.isEmpty else {
                try? fileHandle.close()
                try? FileManager.default.removeItem(at: tempURL)
                self.finishCustomDownloadFailure(for: song)
                return
            }
            fileHandle.write(data)
            let progress = Double(index + 1) / Double(segments.count)
            DispatchQueue.main.async {
                self.onProgressUpdate?(song.id, progress)
                NotificationCenter.default.post(name: .downloadProgress, object: nil, userInfo: ["songId": song.id, "progress": progress])
            }
            self.downloadSegmentsSequentially(
                song: song,
                segments: segments,
                headers: headers,
                index: index + 1,
                fileHandle: fileHandle,
                tempURL: tempURL,
                stream: stream
            )
        }.resume()
    }

    private func finishCustomDownloadFailure(for song: Song) {
        DispatchQueue.main.async {
            self.activeCustomDownloadIds.remove(song.id)
            self.retryOrFailDownload(for: song)
        }
    }

    private func fetchText(url: URL, headers: [String: String], completion: @escaping (String?) -> Void) {
        var req = URLRequest(url: url)
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        segmentSession.dataTask(with: req) { data, response, error in
            let code = (response as? HTTPURLResponse)?.statusCode ?? 200
            guard error == nil, (200...299).contains(code), let data = data, let text = String(data: data, encoding: .utf8) else {
                completion(nil)
                return
            }
            completion(text)
        }.resume()
    }

    private func pickMediaPlaylistURL(from master: String, baseURL: URL) -> URL? {
        let lines = master.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        // 1. Prefer dedicated AUDIO rendition
        for line in lines where line.hasPrefix("#EXT-X-MEDIA:") && line.contains("TYPE=AUDIO") {
            if let uriRange = line.range(of: "URI=\""),
               let endQuote = line[uriRange.upperBound...].firstIndex(of: "\"") {
                let raw = String(line[uriRange.upperBound..<endQuote])
                if let resolved = URL(string: raw, relativeTo: baseURL)?.absoluteURL {
                    return resolved
                }
            }
        }
        // 2. Fallback: lowest-bandwidth stream variant
        var candidates: [(bw: Int, url: URL)] = []
        var pendingBW: Int?
        for line in lines {
            if line.hasPrefix("#EXT-X-STREAM-INF:") {
                if let bwRange = line.range(of: "BANDWIDTH=") {
                    let tail = line[bwRange.upperBound...]
                    let digits = tail.prefix { $0.isNumber }
                    pendingBW = Int(digits) ?? 999_999
                } else {
                    pendingBW = 999_999
                }
            } else if let bw = pendingBW, !line.isEmpty, !line.hasPrefix("#") {
                if let u = URL(string: line, relativeTo: baseURL)?.absoluteURL {
                    candidates.append((bw, u))
                }
                pendingBW = nil
            }
        }
        return candidates.sorted { $0.bw < $1.bw }.first?.url
    }

    private func parseSegmentURLs(from playlist: String, baseURL: URL) -> [URL] {
        var urls: [URL] = []
        let lines = playlist.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        for line in lines {
            if line.hasPrefix("#EXT-X-MAP:"),
               let uriRange = line.range(of: "URI=\""),
               let endQuote = line[uriRange.upperBound...].firstIndex(of: "\"") {
                let raw = String(line[uriRange.upperBound..<endQuote])
                if let u = URL(string: raw, relativeTo: baseURL)?.absoluteURL {
                    urls.append(u)
                }
            } else if !line.isEmpty && !line.hasPrefix("#") {
                if let u = URL(string: line, relativeTo: baseURL)?.absoluteURL {
                    urls.append(u)
                }
            }
        }
        return urls
    }

    private func retryOrFailDownload(for song: Song) {
        DispatchQueue.main.async {
            self.activeResolveIds.remove(song.id)
            guard self.activeDownloadSongIds.contains(song.id) else {
                self.pumpDownloadQueue()
                return
            }
            let nextAttempt = (self.retryCounts[song.id] ?? 0) + 1
            if nextAttempt <= 2 {
                self.retryCounts[song.id] = nextAttempt
                StreamResolver.shared.invalidateCache(for: song.id)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                    guard let self = self, self.activeDownloadSongIds.contains(song.id), !self.isDownloadQueuePaused else { return }
                    self.beginSingleDownload(song: song)
                }
            } else {
                self.failDownload(songId: song.id)
            }
        }
    }

    private func failDownload(songId: String) {
        DispatchQueue.main.async {
            self.activeResolveIds.remove(songId)
            self.activeCustomDownloadIds.remove(songId)
            self.activeDownloadSongIds.remove(songId)
            self.requestedFormats.removeValue(forKey: songId)
            self.retryCounts.removeValue(forKey: songId)
            self.batchFailedCount += 1
            NotificationCenter.default.post(name: .downloadFailed, object: songId)
            self.notifyQueueStateChanged()
            self.pumpDownloadQueue()
        }
    }

    // MARK: - Universal Audio Extraction & Transcoding (M4A / FLAC / WAV / ALAC)

    private func extractCleanM4AIfNeeded(from sourceURL: URL, to destinationURL: URL, isAudioOnly: Bool, completion: @escaping (Bool) -> Void) {
        if isAudioOnly {
            do {
                if FileManager.default.fileExists(atPath: destinationURL.path) {
                    try FileManager.default.removeItem(at: destinationURL)
                }
                try FileManager.default.moveItem(at: sourceURL, to: destinationURL)
                completion(true)
            } catch {
                completion(false)
            }
            return
        }

        // Strip video track from muxed MP4/TS into compact pure M4A audio!
        let asset = AVURLAsset(url: sourceURL)
        guard let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            // Fallback: keep raw playable file
            try? FileManager.default.removeItem(at: destinationURL)
            let ok = (try? FileManager.default.moveItem(at: sourceURL, to: destinationURL)) != nil
            completion(ok)
            return
        }
        try? FileManager.default.removeItem(at: destinationURL)
        exporter.outputURL = destinationURL
        exporter.outputFileType = .m4a
        exporter.exportAsynchronously {
            if exporter.status == .completed {
                try? FileManager.default.removeItem(at: sourceURL)
                completion(true)
            } else {
                // Fallback: move raw container directly (still playable by AVPlayer!)
                try? FileManager.default.removeItem(at: destinationURL)
                let ok = (try? FileManager.default.moveItem(at: sourceURL, to: destinationURL)) != nil
                completion(ok)
            }
        }
    }

    private func transcodeAudio(from sourceURL: URL, to destinationURL: URL, format: DownloadAudioFormat) throws {
        if FileManager.default.fileExists(atPath: destinationURL.path) {
            try FileManager.default.removeItem(at: destinationURL)
        }
        if format == .m4a {
            try FileManager.default.copyItem(at: sourceURL, to: destinationURL)
            return
        }

        let asset = AVURLAsset(url: sourceURL)
        guard let audioTrack = asset.tracks(withMediaType: .audio).first else {
            throw NSError(domain: "FreqaDownload", code: -2, userInfo: [NSLocalizedDescriptionKey: "No audio track found"])
        }

        let reader = try AVAssetReader(asset: asset)
        let pcmSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 44100.0,
            AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ]
        let readerOutput = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: pcmSettings)
        reader.add(readerOutput)
        guard reader.startReading() else {
            throw reader.error ?? NSError(domain: "FreqaDownload", code: -3, userInfo: nil)
        }

        let outputSettings: [String: Any]
        switch format {
        case .flac:
            outputSettings = [
                AVFormatIDKey: kAudioFormatFLAC,
                AVSampleRateKey: 44100.0,
                AVNumberOfChannelsKey: 2
            ]
        case .wav:
            outputSettings = pcmSettings
        case .alac:
            outputSettings = [
                AVFormatIDKey: kAudioFormatAppleLossless,
                AVSampleRateKey: 44100.0,
                AVNumberOfChannelsKey: 2,
                AVEncoderBitDepthHintKey: 16
            ]
        case .m4a:
            return
        }

        guard let pcmFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 44100.0, channels: 2, interleaved: true) else {
            throw NSError(domain: "FreqaDownload", code: -4, userInfo: nil)
        }
        let outputFile = try AVAudioFile(forWriting: destinationURL, settings: outputSettings, commonFormat: .pcmFormatInt16, interleaved: true)

        while reader.status == .reading {
            guard let sampleBuffer = readerOutput.copyNextSampleBuffer() else { break }
            guard let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else { continue }
            let byteCount = CMBlockBufferGetDataLength(blockBuffer)
            let frameCount = AVAudioFrameCount(byteCount / 4)
            guard frameCount > 0,
                  let pcmBuffer = AVAudioPCMBuffer(pcmFormat: pcmFormat, frameCapacity: frameCount) else { continue }
            pcmBuffer.frameLength = frameCount
            if let dst = pcmBuffer.int16ChannelData?[0] {
                CMBlockBufferCopyDataBytes(blockBuffer, atOffset: 0, dataLength: byteCount, destination: dst)
                try outputFile.write(from: pcmBuffer)
            }
        }
    }

    private func sanitizedFilename(for song: Song, ext: String) -> String {
        let raw = "\(song.artist) - \(song.title)"
        let invalid = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        let clean = raw.components(separatedBy: invalid).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        let base = clean.isEmpty ? song.id : String(clean.prefix(80))
        return "\(base).\(ext)"
    }

    private func exportToCustomFolderIfConfigured(fileURL: URL, song: Song, format: DownloadAudioFormat) {
        guard let folderURL = AudioSettingsManager.shared.resolveCustomDownloadFolderURL() else { return }
        let accessed = folderURL.startAccessingSecurityScopedResource()
        defer { if accessed { folderURL.stopAccessingSecurityScopedResource() } }
        let targetName = sanitizedFilename(for: song, ext: format.fileExtension)
        let targetURL = folderURL.appendingPathComponent(targetName)
        try? FileManager.default.removeItem(at: targetURL)
        try? FileManager.default.copyItem(at: fileURL, to: targetURL)
    }

    private func finalizeDownloadedTempFile(tempRawURL: URL, song originalSong: Song, stream: ResolvedAudioStream) {
        var song = originalSong
        let targetFormat = requestedFormats[song.id] ?? .m4a
        let ext = targetFormat.fileExtension
        let finalFileName = targetFormat == .alac ? "\(song.id)_alac.m4a" : "\(song.id).\(ext)"
        let destinationURL = getDocumentsDirectory().appendingPathComponent(finalFileName)

        let finishSuccess = {
            self.exportToCustomFolderIfConfigured(fileURL: destinationURL, song: song, format: targetFormat)
            DispatchQueue.main.async {
                self.activeDownloadSongIds.remove(song.id)
                self.requestedFormats.removeValue(forKey: song.id)
                self.retryCounts.removeValue(forKey: song.id)
                self.batchCompletedCount += 1

                song.isDownloaded = true
                song.localFilePath = finalFileName
                song.addedAt = Date()

                var currentSongs = self.getDownloadedSongs()
                currentSongs.removeAll { $0.id == song.id }
                currentSongs.insert(song, at: 0)
                self.saveRegistry(currentSongs)

                self.cacheOfflineMetadata(for: song)
                self.onDownloadComplete?(song)
                NotificationCenter.default.post(name: .downloadCompleted, object: song)
                self.notifyQueueStateChanged()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                    self?.pumpDownloadQueue()
                }
            }
        }

        transcodeQueue.async { [weak self] in
            guard let self = self else { return }
            if targetFormat == .m4a {
                self.extractCleanM4AIfNeeded(from: tempRawURL, to: destinationURL, isAudioOnly: stream.isAudioOnly) { ok in
                    if ok {
                        finishSuccess()
                    } else {
                        try? FileManager.default.removeItem(at: tempRawURL)
                        self.retryOrFailDownload(for: song)
                    }
                }
            } else {
                do {
                    try self.transcodeAudio(from: tempRawURL, to: destinationURL, format: targetFormat)
                    try? FileManager.default.removeItem(at: tempRawURL)
                    finishSuccess()
                } catch {
                    try? FileManager.default.removeItem(at: tempRawURL)
                    self.retryOrFailDownload(for: song)
                }
            }
        }
    }

    // MARK: - URLSessionDownloadDelegate
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let entry = activeDownloads[downloadTask], totalBytesExpectedToWrite > 0 else { return }
        let progress = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        onProgressUpdate?(entry.song.id, progress)
        NotificationCenter.default.post(
            name: .downloadProgress,
            object: nil,
            userInfo: ["songId": entry.song.id, "progress": progress]
        )
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let entry = activeDownloads[downloadTask] else { return }
        activeDownloads[downloadTask] = nil
        let song = entry.song
        let stream = entry.stream

        let statusCode = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 200
        let fileSize = (try? FileManager.default.attributesOfItem(atPath: location.path)[.size] as? UInt64) ?? 0
        if !(200...299).contains(statusCode) || fileSize < 25_000 {
            retryOrFailDownload(for: song)
            return
        }

        let rawExt = stream.isAudioOnly ? "m4a" : "mp4"
        let tempRawURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(song.id)_raw_\(UUID().uuidString.prefix(6)).\(rawExt)")
        do {
            try FileManager.default.moveItem(at: location, to: tempRawURL)
        } catch {
            retryOrFailDownload(for: song)
            return
        }

        finalizeDownloadedTempFile(tempRawURL: tempRawURL, song: song, stream: stream)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error = error, let entry = activeDownloads[task] else { return }
        activeDownloads[task] = nil
        if (error as NSError).code == NSURLErrorCancelled {
            return
        }
        retryOrFailDownload(for: entry.song)
    }

    func deleteDownload(for song: Song) {
        deleteDownloads(for: [song])
    }

    func deleteDownloads(for songsToDelete: [Song]) {
        let idsToDelete = Set(songsToDelete.map { $0.id })
        guard !idsToDelete.isEmpty else { return }

        var songs = getDownloadedSongs()
        let beforeCount = songs.count
        for song in songs where idsToDelete.contains(song.id) {
            let fileName = song.localFilePath ?? "\(song.id).m4a"
            try? FileManager.default.removeItem(at: getDocumentsDirectory().appendingPathComponent(fileName))
            try? FileManager.default.removeItem(at: offlineArtworkDirectory().appendingPathComponent("\(song.id).jpg"))
            try? FileManager.default.removeItem(at: offlineLyricsDirectory().appendingPathComponent("\(song.id).json"))
        }
        songs.removeAll { idsToDelete.contains($0.id) }
        guard songs.count != beforeCount else { return }

        saveRegistry(songs)
        if Thread.isMainThread {
            NotificationCenter.default.post(name: .downloadCompleted, object: nil)
        } else {
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .downloadCompleted, object: nil)
            }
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

    func setDownloadedRegistryForTesting(_ songs: [Song]) {
        saveRegistry(songs)
    }
}
