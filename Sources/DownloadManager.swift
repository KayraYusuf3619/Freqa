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

    private lazy var downloadSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.httpMaximumConnectionsPerHost = 2
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 180
        return URLSession(configuration: config, delegate: self, delegateQueue: .main)
    }()

    private lazy var resolveSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.httpMaximumConnectionsPerHost = 3
        config.timeoutIntervalForRequest = 10
        config.urlCache = nil
        return URLSession(configuration: config)
    }()

    // Managed concurrent queue (2 active downloads at a time with gentle pacing so bulk playlists never get 403-throttled)
    private let maxConcurrentDownloads = 2
    private var queuedItems: [(song: Song, format: DownloadAudioFormat)] = []
    private var activeDownloads: [URLSessionTask: Song] = [:]
    private var activeResolveIds: Set<String> = []
    private var requestedFormats: [String: DownloadAudioFormat] = [:]
    private var clientAttemptIndex: [String: Int] = [:]
    private var activeDownloadSongIds: Set<String> = []
    private var pendingSongWaitingForStream: Song?
    private(set) var isDownloadQueuePaused: Bool = false
    private(set) var batchCompletedCount: Int = 0
    private(set) var batchFailedCount: Int = 0

    var activeAndQueuedCount: Int {
        return activeDownloadSongIds.count
    }

    var onProgressUpdate: ((String, Double) -> Void)?
    var onDownloadComplete: ((Song) -> Void)?

    private struct InnerTubeClient {
        let name: String
        let ua: String
        let clientDict: [String: Any]
    }

    private let resolveClients: [InnerTubeClient] = [
        InnerTubeClient(
            name: "ANDROID_VR",
            ua: "com.google.android.apps.youtube.vr.oculus/1.65.10 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip",
            clientDict: [
                "clientName": "ANDROID_VR",
                "clientVersion": "1.65.10",
                "deviceMake": "Oculus",
                "deviceModel": "Quest 3",
                "osName": "Android",
                "osVersion": "12L",
                "hl": "en",
                "gl": "US"
            ]
        ),
        InnerTubeClient(
            name: "IOS_20",
            ua: "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)",
            clientDict: [
                "clientName": "IOS",
                "clientVersion": "20.10.4",
                "deviceMake": "Apple",
                "deviceModel": "iPhone16,2",
                "osName": "iPhone",
                "osVersion": "18.3.2.22D82",
                "hl": "en",
                "gl": "US"
            ]
        ),
        InnerTubeClient(
            name: "IOS_19",
            ua: "com.google.ios.youtube/19.45.4 (iPhone16,2; U; CPU iOS 17_5_1 like Mac OS X;)",
            clientDict: [
                "clientName": "IOS",
                "clientVersion": "19.45.4",
                "deviceMake": "Apple",
                "deviceModel": "iPhone16,2",
                "osName": "iPhone",
                "osVersion": "17.5.1.21F90",
                "hl": "en",
                "gl": "US"
            ]
        ),
        InnerTubeClient(
            name: "TV_EMBED",
            ua: "Mozilla/5.0 (ChromiumStylePlatform) Cobalt/Version",
            clientDict: [
                "clientName": "TVHTML5_SIMPLY_EMBEDDED_PLAYER",
                "clientVersion": "2.0",
                "hl": "en",
                "gl": "US"
            ]
        )
    ]

    override init() {
        super.init()
        reloadCacheFromDisk()
        NotificationCenter.default.addObserver(self, selector: #selector(handleStreamResolved(_:)), name: .streamURLResolved, object: nil)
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
        pendingSongWaitingForStream = nil
        let tasks = Array(activeDownloads.keys)
        activeDownloads.removeAll()
        activeResolveIds.removeAll()
        activeDownloadSongIds.removeAll()
        requestedFormats.removeAll()
        clientAttemptIndex.removeAll()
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

    // MARK: - Managed Queue Download Execution
    func download(song: Song, format: DownloadAudioFormat? = nil) {
        guard !song.isLocalImport, !isSongDownloaded(song.id), !isDownloading(song.id) else { return }
        if activeDownloadSongIds.isEmpty {
            batchCompletedCount = 0
            batchFailedCount = 0
        }
        let chosenFormat = format ?? AudioSettingsManager.shared.defaultDownloadFormat ?? .m4a
        requestedFormats[song.id] = chosenFormat
        clientAttemptIndex[song.id] = 0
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
            clientAttemptIndex[song.id] = 0
            activeDownloadSongIds.insert(song.id)
            queuedItems.append((song: song, format: chosenFormat))
        }
        notifyQueueStateChanged()
        pumpDownloadQueue()
    }

    private func pumpDownloadQueue() {
        guard !isDownloadQueuePaused else { return }
        while (activeDownloads.count + activeResolveIds.count) < maxConcurrentDownloads, !queuedItems.isEmpty {
            let next = queuedItems.removeFirst()
            beginSingleDownload(song: next.song)
        }
    }

    private func beginSingleDownload(song: Song) {
        guard activeDownloadSongIds.contains(song.id) else { return }
        let attempt = clientAttemptIndex[song.id] ?? 0
        if attempt == 0,
           HiddenPlayerManager.shared.currentSong?.id == song.id,
           let liveStreamURL = HiddenPlayerManager.shared.currentStreamURL {
            startDownloadTask(for: song, streamURL: liveStreamURL, userAgent: HiddenPlayerManager.shared.currentStreamUserAgent)
            return
        }
        activeResolveIds.insert(song.id)
        resolveStreamWithClient(for: song, clientIndex: attempt)
    }

    private func retryOrFailDownload(for song: Song) {
        DispatchQueue.main.async {
            self.activeResolveIds.remove(song.id)
            guard self.activeDownloadSongIds.contains(song.id) else {
                self.pumpDownloadQueue()
                return
            }
            let nextAttempt = (self.clientAttemptIndex[song.id] ?? 0) + 1
            if nextAttempt < self.resolveClients.count {
                self.clientAttemptIndex[song.id] = nextAttempt
                // Gentle 0.45s backoff before trying the next InnerTube client
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
                    guard let self = self, self.activeDownloadSongIds.contains(song.id), !self.isDownloadQueuePaused else { return }
                    self.activeResolveIds.insert(song.id)
                    self.resolveStreamWithClient(for: song, clientIndex: nextAttempt)
                }
            } else {
                self.failDownload(songId: song.id)
            }
        }
    }

    @objc private func handleStreamResolved(_ notification: Notification) {
        guard let url = notification.object as? URL,
              let pending = pendingSongWaitingForStream,
              HiddenPlayerManager.shared.currentSong?.id == pending.id else { return }
        pendingSongWaitingForStream = nil
        startDownloadTask(for: pending, streamURL: url, userAgent: HiddenPlayerManager.shared.currentStreamUserAgent)
    }

    private func startDownloadTask(for song: Song, streamURL: URL, userAgent: String) {
        DispatchQueue.main.async {
            guard self.activeDownloadSongIds.contains(song.id) else { return }
            var request = URLRequest(url: streamURL)
            request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            let task = self.downloadSession.downloadTask(with: request)
            self.activeDownloads[task] = song
            if !self.isDownloadQueuePaused {
                task.resume()
            }
        }
    }

    private func resolveStreamWithClient(for song: Song, clientIndex: Int) {
        guard clientIndex < resolveClients.count,
              let url = URL(string: "https://www.youtube.com/youtubei/v1/player?prettyPrint=false") else {
            failDownload(songId: song.id)
            return
        }
        let client = resolveClients[clientIndex]
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 10.0
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(client.ua, forHTTPHeaderField: "User-Agent")

        let payload: [String: Any] = [
            "videoId": song.id,
            "context": ["client": client.clientDict],
            "contentCheckOk": true,
            "racyCheckOk": true
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: payload)

        resolveSession.dataTask(with: request) { [weak self] data, _, _ in
            guard let self = self else { return }
            DispatchQueue.main.async {
                self.activeResolveIds.remove(song.id)
                guard self.activeDownloadSongIds.contains(song.id) else {
                    self.pumpDownloadQueue()
                    return
                }
                guard let data = data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let streamingData = json["streamingData"] as? [String: Any] else {
                    self.retryOrFailDownload(for: song)
                    return
                }

                let adaptive = streamingData["adaptiveFormats"] as? [[String: Any]] ?? []
                let muxed = streamingData["formats"] as? [[String: Any]] ?? []
                let allFormats = adaptive + muxed
                let preferredItags: [Int] = AudioSettingsManager.shared.audioQuality == "Low" ? [139, 140, 18] : [140, 141, 139, 18]

                var matchedURL: URL?
                for itag in preferredItags {
                    if let match = allFormats.first(where: { ($0["itag"] as? Int) == itag }),
                       let urlStr = match["url"] as? String,
                       let streamURL = URL(string: urlStr) {
                        matchedURL = streamURL
                        break
                    }
                }
                // Fallback: any direct audio/mp4 format with a URL
                if matchedURL == nil {
                    if let anyAudio = adaptive.first(where: {
                        let mime = ($0["mimeType"] as? String ?? "").lowercased()
                        return mime.contains("audio/mp4") && ($0["url"] as? String)?.isEmpty == false
                    }),
                       let urlStr = anyAudio["url"] as? String,
                       let streamURL = URL(string: urlStr) {
                        matchedURL = streamURL
                    }
                }

                if let streamURL = matchedURL {
                    self.startDownloadTask(for: song, streamURL: streamURL, userAgent: client.ua)
                } else {
                    self.retryOrFailDownload(for: song)
                }
            }
        }.resume()
    }

    private func failDownload(songId: String) {
        DispatchQueue.main.async {
            self.activeResolveIds.remove(songId)
            self.activeDownloadSongIds.remove(songId)
            self.requestedFormats.removeValue(forKey: songId)
            self.clientAttemptIndex.removeValue(forKey: songId)
            self.batchFailedCount += 1
            NotificationCenter.default.post(name: .downloadFailed, object: songId)
            self.notifyQueueStateChanged()
            self.pumpDownloadQueue()
        }
    }

    // MARK: - Universal AVAssetReader Audio Transcoding (FLAC / WAV / ALAC) & Custom Folder Export
    private func transcodeAudio(from sourceURL: URL, to destinationURL: URL, format: DownloadAudioFormat) throws {
        if FileManager.default.fileExists(atPath: destinationURL.path) {
            try FileManager.default.removeItem(at: destinationURL)
        }
        if format == .m4a {
            try FileManager.default.copyItem(at: sourceURL, to: destinationURL)
            return
        }

        // First extract pure audio PCM via AVAssetReader (works even on muxed itag 18 MP4 video+audio files!)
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
            let frameCount = AVAudioFrameCount(byteCount / 4) // 2 channels * 2 bytes (Int16)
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

        // Strict HTTP status + minimum file size validation (prevents 403/empty files from silently skipping or corrupting!)
        let statusCode = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 200
        let fileSize = (try? FileManager.default.attributesOfItem(atPath: location.path)[.size] as? UInt64) ?? 0
        if !(200...299).contains(statusCode) || fileSize < 25_000 {
            retryOrFailDownload(for: song)
            return
        }

        let targetFormat = requestedFormats[song.id] ?? .m4a
        let tempRawURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(song.id)_raw_\(UUID().uuidString.prefix(6)).m4a")
        do {
            try FileManager.default.moveItem(at: location, to: tempRawURL)
        } catch {
            retryOrFailDownload(for: song)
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

                self.exportToCustomFolderIfConfigured(fileURL: destinationURL, song: song, format: targetFormat)

                DispatchQueue.main.async {
                    self.activeDownloadSongIds.remove(song.id)
                    self.requestedFormats.removeValue(forKey: song.id)
                    self.clientAttemptIndex.removeValue(forKey: song.id)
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
                    // Small pacing delay before launching next track so YouTube doesn't throttle bulk queues
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                        self?.pumpDownloadQueue()
                    }
                }
            } catch {
                try? FileManager.default.removeItem(at: tempRawURL)
                self.retryOrFailDownload(for: song)
            }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error = error, let song = activeDownloads[task] else { return }
        activeDownloads[task] = nil
        if (error as NSError).code == NSURLErrorCancelled {
            return
        }
        retryOrFailDownload(for: song)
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
