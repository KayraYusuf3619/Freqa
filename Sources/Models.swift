import Foundation

// MARK: - Core Music Models

struct Song: Codable, Equatable, Hashable {
    let id: String
    let title: String
    let artist: String
    var album: String?
    let coverUrl: String?
    var duration: String?
    var isDownloaded: Bool = false
    var isLiked: Bool = false
    var localFilePath: String?
    var isLocalImport: Bool = false
    var addedAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, title, artist, album, coverUrl, duration, isDownloaded, isLiked, localFilePath, isLocalImport, addedAt
    }

    init(
        id: String,
        title: String,
        artist: String,
        album: String? = nil,
        coverUrl: String?,
        duration: String? = nil,
        isDownloaded: Bool = false,
        isLiked: Bool = false,
        localFilePath: String? = nil,
        isLocalImport: Bool = false,
        addedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.coverUrl = coverUrl
        self.duration = duration
        self.isDownloaded = isDownloaded
        self.isLiked = isLiked
        self.localFilePath = localFilePath
        self.isLocalImport = isLocalImport
        self.addedAt = addedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        artist = try container.decode(String.self, forKey: .artist)
        album = try container.decodeIfPresent(String.self, forKey: .album)
        coverUrl = try container.decodeIfPresent(String.self, forKey: .coverUrl)
        duration = try container.decodeIfPresent(String.self, forKey: .duration)
        isDownloaded = try container.decodeIfPresent(Bool.self, forKey: .isDownloaded) ?? false
        isLiked = try container.decodeIfPresent(Bool.self, forKey: .isLiked) ?? false
        localFilePath = try container.decodeIfPresent(String.self, forKey: .localFilePath)
        isLocalImport = try container.decodeIfPresent(Bool.self, forKey: .isLocalImport) ?? false
        addedAt = try container.decodeIfPresent(Date.self, forKey: .addedAt)
    }

    var fallbackThumbnailUrl: String? {
        guard !isLocalImport, id.count == 11 else { return nil }
        return "https://i.ytimg.com/vi/\(id)/hqdefault.jpg"
    }

    static func == (lhs: Song, rhs: Song) -> Bool {
        return lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

struct Playlist: Codable, Equatable {
    let id: String
    var title: String
    var subtitle: String
    var coverUrl: String?
    var songs: [Song]
    var isLocal: Bool = false
    var createdAt: Date = Date()

    enum CodingKeys: String, CodingKey {
        case id, title, subtitle, coverUrl, songs, isLocal, createdAt
    }

    init(
        id: String,
        title: String,
        subtitle: String,
        coverUrl: String?,
        songs: [Song],
        isLocal: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.coverUrl = coverUrl
        self.songs = songs
        self.isLocal = isLocal
        self.createdAt = createdAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        subtitle = try container.decode(String.self, forKey: .subtitle)
        coverUrl = try container.decodeIfPresent(String.self, forKey: .coverUrl)
        songs = try container.decodeIfPresent([Song].self, forKey: .songs) ?? []
        isLocal = try container.decodeIfPresent(Bool.self, forKey: .isLocal) ?? false
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
    }

    static func == (lhs: Playlist, rhs: Playlist) -> Bool {
        return lhs.id == rhs.id
    }
}

struct LyricWord: Codable {
    let startTime: Double
    let endTime: Double
    let text: String
}

struct LyricLine: Codable {
    let timeInSeconds: Double
    let duration: Double
    let text: String
    var words: [LyricWord] = []
    var isSynced: Bool = true

    enum CodingKeys: String, CodingKey {
        case timeInSeconds, duration, text, words, isSynced
    }

    init(timeInSeconds: Double, duration: Double = 4.0, text: String, words: [LyricWord] = [], isSynced: Bool = true) {
        self.timeInSeconds = timeInSeconds
        self.duration = duration
        self.text = text
        self.words = words
        self.isSynced = isSynced
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        timeInSeconds = try container.decode(Double.self, forKey: .timeInSeconds)
        duration = try container.decodeIfPresent(Double.self, forKey: .duration) ?? 4.0
        text = try container.decode(String.self, forKey: .text)
        words = try container.decodeIfPresent([LyricWord].self, forKey: .words) ?? []
        isSynced = try container.decodeIfPresent(Bool.self, forKey: .isSynced) ?? (timeInSeconds >= 0)
    }
}

struct LyricSearchResult {
    let id: String
    let title: String
    let artist: String
    let provider: String
    let isSynced: Bool
    let lines: [LyricLine]
}

struct HomeFeedSection {
    let title: String
    let items: [Song]
}

struct ListeningEvent: Codable {
    let songId: String
    let title: String
    let artist: String
    let coverUrl: String?
    let listenedSeconds: Double
    let timestamp: Date
}

struct BrowseCategory {
    let title: String
    let query: String
    let colorHex: String
    let iconName: String
}

// MARK: - Playback Enums

enum RepeatMode: Int {
    case off = 0
    case all = 1
    case one = 2
}

enum ShuffleMode: Int {
    case off = 0
    case normal = 1
    case smart = 2
}

enum LibrarySortOption: Int, CaseIterable {
    case recent = 0
    case titleAZ = 1
    case artistAZ = 2
    case albumAZ = 3

    var title: String {
        switch self {
        case .recent: return "Default / Recently Added"
        case .titleAZ: return "Title (A–Z)"
        case .artistAZ: return "Artist (A–Z)"
        case .albumAZ: return "Album (A–Z)"
        }
    }
}

// MARK: - Typed Notifications

extension Notification.Name {
    static let nowPlayingUpdated = Notification.Name("NowPlayingUpdated")
    static let playbackStateChanged = Notification.Name("PlaybackStateChanged")
    static let timeUpdated = Notification.Name("TimeUpdated")
    static let shuffleStateChanged = Notification.Name("ShuffleStateChanged")
    static let repeatStateChanged = Notification.Name("RepeatStateChanged")
    static let queueUpdated = Notification.Name("QueueUpdated")
    static let streamURLResolved = Notification.Name("StreamURLResolved")
    static let downloadStarted = Notification.Name("DownloadStarted")
    static let downloadProgress = Notification.Name("DownloadProgress")
    static let downloadCompleted = Notification.Name("DownloadCompleted")
    static let downloadFailed = Notification.Name("DownloadFailed")
    static let youTubeLoginSuccess = Notification.Name("YouTubeLoginSuccess")
    static let libraryUpdated = Notification.Name("LibraryUpdated")
    static let likedSongsUpdated = Notification.Name("LikedSongsUpdated")
    static let sleepTimerUpdated = Notification.Name("SleepTimerUpdated")
    static let audioSettingsChanged = Notification.Name("AudioSettingsChanged")
}
