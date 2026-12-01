import Foundation
import WebKit
import UIKit
import AVFoundation

class DownloadManager: NSObject, URLSessionDownloadDelegate {
    static let shared = DownloadManager()

    private let registryKey = "OfflineSongsRegistry"
    private var cachedSongs: [Song] = []
    private var downloadedIdSet: Set<String> = []
    private let cacheLock = NSLock()
    private let transcodeQueue = DispatchQueue(label: "com.freqa.download.transcode", qos: .userInitiated)

    private lazy var downloadSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.httpMaximumConnectionsPerHost = 4
        return URLSession(configuration: config, delegate: self, delegateQueue: .main)
    }()

    private var activeDownloads: [URLSessionTask: Song] = [:]
    private var requestedFormats: [String: DownloadAudioFormat] = [:]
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
        let eligible = songs.filter { !isSongDownloaded($0.id) && !isDownloading($0.id) && !$0.isLocalImport }
        guard !eligible.isEmpty else {
            SongContextMenu.showToast("All songs already downloaded", in: presenter)
            return
        }
        if let defaultFmt = AudioSettingsManager.shared.defaultDownloadFormat {
            downloadPlaylist(eligible, format: defaultFmt)
            SongContextMenu.showToast("Downloading \(eligible.count) songs (\(defaultFmt.shortLabel))...", in: presenter)
            return
        }
        presentFormatPicker(title: "Download Playlist (\(eligible.count) songs)", message: "Choose audio format for this playlist", from: presenter, sourceView: sourceView) { [weak self] chosen in
            self?.downloadPlaylist(eligible, format: chosen)
            SongContextMenu.showToast("Downloading \(eligible.count) songs (\(chosen.shortLabel))...", in: presenter)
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
    func download(song: Song, format: DownloadAudioFormat? = nil) {
        guard !song.isLocalImport, !isSongDownloaded(song.id), !isDownloading(song.id) else { return }
        let chosenFormat = format ?? AudioSettingsManager.shared.defaultDownloadFormat ?? .m4a
        requestedFormats[song.id] = chosenFormat
        activeDownloadSongIds.insert(song.id)
        NotificationCenter.default.post(name: .downloadStarted, object: song.id)

        if HiddenPlayerManager.shared.currentSong?.id == song.id,
           let liveStreamURL = HiddenPlayerManager.shared.currentStreamURL {
            startDownloadTask(for: song, streamURL: liveStreamURL)
            return
        }

        if HiddenPlayerManager.shared.currentSong?.id == song.id {
            pendingSongWaitingForStream = song
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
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

    func downloadPlaylist(_ songs: [Song], format: DownloadAudioFormat? = nil) {
        let chosenFormat = format ?? AudioSettingsManager.shared.defaultDownloadFormat ?? .m4a
        for song in songs where !isSongDownloaded(song.id) && !isDownloading(song.id) && !song.isLocalImport {
            download(song: song, format: chosenFormat)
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
            let preferredItags: [Int] = AudioSettingsManager.shared.audioQuality == "Low" ? [139, 140, 18] : [141, 140, 18]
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
            self.requestedFormats.removeValue(forKey: songId)
            NotificationCenter.default.post(name: .downloadFailed, object: songId)
        }
    }

    // MARK: - Native Audio Transcoding (FLAC / WAV / ALAC) & Custom Folder Export
    private func transcodeAudio(from sourceURL: URL, to destinationURL: URL, format: DownloadAudioFormat) throws {
        if FileManager.default.fileExists(atPath: destinationURL.path) {
            try FileManager.default.removeItem(at: destinationURL)
        }
        let inputFile = try AVAudioFile(forReading: sourceURL)
        let processingFormat = inputFile.processingFormat
        let sampleRate = processingFormat.sampleRate
        let channels = processingFormat.channelCount

        let outputSettings: [String: Any]
        switch format {
        case .flac:
            outputSettings = [
                AVFormatIDKey: kAudioFormatFLAC,
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: channels
            ]
        case .wav:
            outputSettings = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: channels,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false
            ]
        case .alac:
            outputSettings = [
                AVFormatIDKey: kAudioFormatAppleLossless,
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: channels,
                AVEncoderBitDepthHintKey: 16
            ]
        case .m4a:
            try FileManager.default.copyItem(at: sourceURL, to: destinationURL)
            return
        }

        let outputFile = try AVAudioFile(forWriting: destinationURL, settings: outputSettings, commonFormat: processingFormat.commonFormat, interleaved: processingFormat.isInterleaved)
        let bufferCapacity: AVAudioFrameCount = 32768
        guard let buffer = AVAudioPCMBuffer(pcmFormat: processingFormat, frameCapacity: bufferCapacity) else {
            throw NSError(domain: "FreqaDownload", code: -1, userInfo: nil)
        }

        while inputFile.framePosition < inputFile.length {
            try inputFile.read(into: buffer)
            if buffer.frameLength == 0 { break }
            try outputFile.write(from: buffer)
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
        let targetFormat = requestedFormats.removeValue(forKey: song.id) ?? .m4a

        // Move temp file immediately before URLSession deletes `location` upon return
        let tempRawURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(song.id)_raw.m4a")
        do {
            if FileManager.default.fileExists(atPath: tempRawURL.path) {
                try FileManager.default.removeItem(at: tempRawURL)
            }
            try FileManager.default.moveItem(at: location, to: tempRawURL)
        } catch {
            failDownload(songId: song.id)
            return
        }

        let ext = targetFormat.fileExtension
        let finalFileName = targetFormat == .alac ? "\(song.id)_alac.m4a" : "\(song.id).\(ext)"
        let destinationURL = getDocumentsDirectory().appendingPathComponent(finalFileName)

        transcodeQueue.async { [weak self] in
            guard let self = self else { return }
            do {
                if FileManager.default.fileExists(atPath: destinationURL.path) {
                    try FileManager.default.removeItem(at: destinationURL)
                }
                if targetFormat == .m4a {
                    try FileManager.default.moveItem(at: tempRawURL, to: destinationURL)
                } else {
                    try self.transcodeAudio(from: tempRawURL, to: destinationURL, format: targetFormat)
                    try? FileManager.default.removeItem(at: tempRawURL)
                }

                // Export clean named copy to user's chosen Files folder if configured
                self.exportToCustomFolderIfConfigured(fileURL: destinationURL, song: song, format: targetFormat)

                DispatchQueue.main.async {
                    self.activeDownloadSongIds.remove(song.id)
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
                }
            } catch {
                try? FileManager.default.removeItem(at: tempRawURL)
                self.failDownload(songId: song.id)
            }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard error != nil, let song = activeDownloads[task] else { return }
        activeDownloads[task] = nil
        failDownload(songId: song.id)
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
