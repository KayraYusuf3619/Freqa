import UIKit
import UniformTypeIdentifiers
import PhotosUI

class LibraryViewController: UIViewController, UITableViewDelegate, UITableViewDataSource, UISearchResultsUpdating, UIDocumentPickerDelegate, PHPickerViewControllerDelegate {
    let searchController = UISearchController(searchResultsController: nil)
    let segmentedControl = UISegmentedControl(items: ["Liked", "Playlists", "Downloads", "Local", "Artists"])
    let tableView = UITableView(frame: .zero, style: .plain)

    // Active Downloads Pause / Stop Bar (shown on Downloads tab when downloads are active or paused)
    private let downloadStatusBar = UIView()
    private let downloadStatusLabel = UILabel()
    private let downloadPauseButton = UIButton(type: .system)
    private let downloadStopButton = UIButton(type: .system)
    private var downloadBarHeightConstraint: NSLayoutConstraint!

    private var editingCoverPlaylistId: String?

    var downloadedSongs: [Song] = []
    var ytPlaylists: [Playlist] = []
    var sortOption: LibrarySortOption = .recent
    var filterText: String = ""

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Your Library"
        view.backgroundColor = .systemBackground
        navigationController?.navigationBar.prefersLargeTitles = true

        setupNavButtons()
        setupSearch()
        setupUI()

        NotificationCenter.default.addObserver(self, selector: #selector(reloadAllData), name: .downloadCompleted, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(updateDownloadStatusBar), name: DownloadManager.queueStateChangedNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleLoginSuccess), name: .youTubeLoginSuccess, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(reloadAllData), name: .libraryUpdated, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(reloadAllData), name: .likedSongsUpdated, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(reloadAllData), name: .nowPlayingUpdated, object: nil)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        reloadAllData()
        updateDownloadStatusBar()
        if ytPlaylists.isEmpty {
            loadPlaylists()
        }
    }

    private func setupNavButtons() {
        let createBtn = UIBarButtonItem(barButtonSystemItem: .add, target: self, action: #selector(addButtonTapped))
        createBtn.tintColor = .spotifyGreen
        let sortBtn = UIBarButtonItem(image: UIImage(systemName: "arrow.up.arrow.down"), style: .plain, target: self, action: #selector(sortButtonTapped))
        navigationItem.rightBarButtonItems = [createBtn, sortBtn]

        let isLoggedIn = UserDefaults.standard.string(forKey: "YTCookies") != nil
        navigationItem.leftBarButtonItem = UIBarButtonItem(title: isLoggedIn ? "YT ✓" : "Sign In", style: .plain, target: self, action: #selector(openLogin))
    }

    @objc private func addButtonTapped() {
        let sheet = UIAlertController(title: "Add to Library", message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "Create New Playlist", style: .default) { [weak self] _ in
            guard let self = self else { return }
            SongContextMenu.presentCreatePlaylistAlert(from: self) { _ in
                self.segmentedControl.selectedSegmentIndex = 1
                self.tableView.reloadData()
            }
        })
        sheet.addAction(UIAlertAction(title: "Import Local Audio Files (MP3/M4A/WAV/FLAC)", style: .default) { [weak self] _ in
            self?.presentAudioDocumentPicker()
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.barButtonItem = navigationItem.rightBarButtonItems?.first
        }
        present(sheet, animated: true)
    }

    @objc private func sortButtonTapped() {
        let sheet = UIAlertController(title: "Sort By", message: nil, preferredStyle: .actionSheet)
        for opt in LibrarySortOption.allCases {
            let prefix = opt == sortOption ? "✓ " : ""
            sheet.addAction(UIAlertAction(title: "\(prefix)\(opt.title)", style: .default) { [weak self] _ in
                self?.sortOption = opt
                self?.tableView.reloadData()
            })
        }
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.barButtonItem = navigationItem.rightBarButtonItems?.last
        }
        present(sheet, animated: true)
    }

    private func presentAudioDocumentPicker() {
        let types: [UTType] = [.audio, .mp3, .mpeg4Audio, .wav]
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        picker.allowsMultipleSelection = true
        picker.delegate = self
        present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        var importedCount = 0
        for url in urls {
            if LibraryStore.shared.importLocalAudioFile(from: url) != nil {
                importedCount += 1
            }
        }
        if importedCount > 0 {
            segmentedControl.selectedSegmentIndex = 3
            tableView.reloadData()
            SongContextMenu.showToast("Imported \(importedCount) local track(s)", in: self)
        }
    }

    // MARK: - Playlist Cover Photo Picker
    private func presentPlaylistCoverOptions(for playlist: Playlist) {
        let sheet = UIAlertController(title: playlist.title, message: "Customize playlist cover photo", preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "Choose Photo from Library", style: .default) { [weak self] _ in
            guard let self = self else { return }
            self.editingCoverPlaylistId = playlist.id
            var config = PHPickerConfiguration()
            config.filter = .images
            config.selectionLimit = 1
            let picker = PHPickerViewController(configuration: config)
            picker.delegate = self
            self.present(picker, animated: true)
        })
        if LibraryStore.shared.customCoverImage(forPlaylistId: playlist.id) != nil {
            sheet.addAction(UIAlertAction(title: "Reset to Original Cover", style: .destructive) { [weak self] _ in
                LibraryStore.shared.removeCustomCover(forPlaylistId: playlist.id)
                self?.tableView.reloadData()
                if let self = self { SongContextMenu.showToast("Cover reset", in: self) }
            })
        }
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        present(sheet, animated: true)
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard let plId = editingCoverPlaylistId,
              let provider = results.first?.itemProvider,
              provider.canLoadObject(ofClass: UIImage.self) else { return }
        editingCoverPlaylistId = nil
        provider.loadObject(ofClass: UIImage.self) { [weak self] obj, _ in
            guard let image = obj as? UIImage else { return }
            DispatchQueue.main.async {
                LibraryStore.shared.setCustomCover(image, forPlaylistId: plId)
                self?.tableView.reloadData()
                if let self = self { SongContextMenu.showToast("Playlist cover updated", in: self) }
            }
        }
    }

    @objc private func openLogin() {
        let loginVC = LoginViewController()
        loginVC.modalPresentationStyle = .pageSheet
        present(loginVC, animated: true)
    }

    @objc private func handleLoginSuccess() {
        setupNavButtons()
        loadPlaylists()
    }

    private func setupSearch() {
        searchController.searchResultsUpdater = self
        searchController.searchBar.placeholder = "Filter your library..."
        searchController.obscuresBackgroundDuringPresentation = false
        navigationItem.searchController = searchController
        navigationItem.hidesSearchBarWhenScrolling = false
    }

    func updateSearchResults(for searchController: UISearchController) {
        filterText = searchController.searchBar.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        tableView.reloadData()
    }

    private func setupUI() {
        segmentedControl.translatesAutoresizingMaskIntoConstraints = false
        segmentedControl.selectedSegmentIndex = 0
        segmentedControl.addTarget(self, action: #selector(segmentChanged), for: .valueChanged)
        view.addSubview(segmentedControl)

        // Active Downloads Control Bar
        downloadStatusBar.translatesAutoresizingMaskIntoConstraints = false
        downloadStatusBar.backgroundColor = .secondarySystemFill
        downloadStatusBar.layer.cornerRadius = 12
        downloadStatusBar.layer.cornerCurve = .continuous
        downloadStatusBar.clipsToBounds = true
        view.addSubview(downloadStatusBar)

        downloadStatusLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        downloadStatusLabel.textColor = .label

        downloadPauseButton.setTitle("Pause", for: .normal)
        downloadPauseButton.tintColor = .spotifyGreen
        downloadPauseButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .bold)
        downloadPauseButton.addTarget(self, action: #selector(togglePauseDownloads), for: .touchUpInside)

        downloadStopButton.setTitle("Stop", for: .normal)
        downloadStopButton.tintColor = .systemRed
        downloadStopButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .bold)
        downloadStopButton.addTarget(self, action: #selector(stopAllDownloadsTapped), for: .touchUpInside)

        let dlBarStack = UIStackView(arrangedSubviews: [downloadStatusLabel, UIView(), downloadPauseButton, downloadStopButton])
        dlBarStack.translatesAutoresizingMaskIntoConstraints = false
        dlBarStack.axis = .horizontal
        dlBarStack.spacing = 12
        dlBarStack.alignment = .center
        downloadStatusBar.addSubview(dlBarStack)

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.delegate = self
        tableView.dataSource = self
        tableView.register(SongRowCell.self, forCellReuseIdentifier: SongRowCell.reuseId)
        tableView.register(PlaylistRowCell.self, forCellReuseIdentifier: PlaylistRowCell.reuseId)
        tableView.rowHeight = 66
        tableView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 90, right: 0)
        view.addSubview(tableView)

        downloadBarHeightConstraint = downloadStatusBar.heightAnchor.constraint(equalToConstant: 0)

        let safeArea = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            segmentedControl.topAnchor.constraint(equalTo: safeArea.topAnchor, constant: 6),
            segmentedControl.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            segmentedControl.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),

            downloadStatusBar.topAnchor.constraint(equalTo: segmentedControl.bottomAnchor, constant: 8),
            downloadStatusBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            downloadStatusBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            downloadBarHeightConstraint,

            dlBarStack.leadingAnchor.constraint(equalTo: downloadStatusBar.leadingAnchor, constant: 14),
            dlBarStack.trailingAnchor.constraint(equalTo: downloadStatusBar.trailingAnchor, constant: -14),
            dlBarStack.centerYAnchor.constraint(equalTo: downloadStatusBar.centerYAnchor),

            tableView.topAnchor.constraint(equalTo: downloadStatusBar.bottomAnchor, constant: 6),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    @objc private func updateDownloadStatusBar() {
        let active = DownloadManager.shared.activeAndQueuedCount
        let paused = DownloadManager.shared.isDownloadQueuePaused
        let shouldShow = active > 0
        downloadBarHeightConstraint.constant = shouldShow ? 42 : 0
        downloadStatusBar.isHidden = !shouldShow
        if shouldShow {
            downloadStatusLabel.text = paused ? "Downloads Paused (\(active) left)" : "Downloading \(active) song(s)..."
            downloadPauseButton.setTitle(paused ? "Resume" : "Pause", for: .normal)
        }
        UIView.animate(withDuration: 0.22) { self.view.layoutIfNeeded() }
    }

    @objc private func togglePauseDownloads() {
        if DownloadManager.shared.isDownloadQueuePaused {
            DownloadManager.shared.resumeDownloads()
        } else {
            DownloadManager.shared.pauseDownloads()
        }
        updateDownloadStatusBar()
    }

    @objc private func stopAllDownloadsTapped() {
        DownloadManager.shared.cancelAllDownloads()
        updateDownloadStatusBar()
        SongContextMenu.showToast("All downloads stopped", in: self)
    }

    @objc private func segmentChanged() {
        if segmentedControl.selectedSegmentIndex == 1 && ytPlaylists.isEmpty {
            loadPlaylists()
        }
        tableView.reloadData()
    }

    @objc private func reloadAllData() {
        downloadedSongs = DownloadManager.shared.getDownloadedSongs()
        setupNavButtons()
        updateDownloadStatusBar()
        tableView.reloadData()
    }

    private func loadPlaylists() {
        YouTubeManager.shared.fetchUserPlaylists { [weak self] fetched in
            self?.ytPlaylists = fetched
            if self?.segmentedControl.selectedSegmentIndex == 1 {
                self?.tableView.reloadData()
            }
        }
    }

    // MARK: - Filtered & Sorted Data Sources
    private func filteredLikedSongs() -> [Song] {
        let base = LibraryStore.shared.sortSongs(LibraryStore.shared.likedSongs, by: sortOption)
        guard !filterText.isEmpty else { return base }
        return base.filter { $0.title.localizedCaseInsensitiveContains(filterText) || $0.artist.localizedCaseInsensitiveContains(filterText) || ($0.album?.localizedCaseInsensitiveContains(filterText) ?? false) }
    }

    private func filteredPlaylists() -> [Playlist] {
        var all = LibraryStore.shared.customPlaylists + ytPlaylists
        if sortOption == .titleAZ || sortOption == .albumAZ {
            all.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        }
        guard !filterText.isEmpty else { return all }
        return all.filter { $0.title.localizedCaseInsensitiveContains(filterText) || $0.subtitle.localizedCaseInsensitiveContains(filterText) }
    }

    private func filteredDownloads() -> [Song] {
        let base = LibraryStore.shared.sortSongs(downloadedSongs, by: sortOption)
        guard !filterText.isEmpty else { return base }
        return base.filter { $0.title.localizedCaseInsensitiveContains(filterText) || $0.artist.localizedCaseInsensitiveContains(filterText) || ($0.album?.localizedCaseInsensitiveContains(filterText) ?? false) }
    }

    private func filteredLocalFiles() -> [Song] {
        let base = LibraryStore.shared.sortSongs(LibraryStore.shared.localImportedSongs, by: sortOption)
        guard !filterText.isEmpty else { return base }
        return base.filter { $0.title.localizedCaseInsensitiveContains(filterText) || $0.artist.localizedCaseInsensitiveContains(filterText) }
    }

    private func filteredArtists() -> [String] {
        var base = LibraryStore.shared.followedArtists
        if sortOption == .artistAZ || sortOption == .titleAZ {
            base.sort { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        }
        guard !filterText.isEmpty else { return base }
        return base.filter { $0.localizedCaseInsensitiveContains(filterText) }
    }

    // MARK: - UITableViewDataSource
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch segmentedControl.selectedSegmentIndex {
        case 0: return max(1, filteredLikedSongs().count)
        case 1: return max(1, filteredPlaylists().count)
        case 2: return max(1, filteredDownloads().count)
        case 3: return max(1, filteredLocalFiles().count)
        default: return max(1, filteredArtists().count)
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let currentId = HiddenPlayerManager.shared.currentSong?.id

        switch segmentedControl.selectedSegmentIndex {
        case 0:
            let items = filteredLikedSongs()
            if !items.isEmpty {
                let song = items[indexPath.row]
                let cell = tableView.dequeueReusableCell(withIdentifier: SongRowCell.reuseId, for: indexPath) as! SongRowCell
                cell.configure(with: song, isNowPlaying: song.id == currentId) { [weak self] in
                    guard let self = self else { return }
                    SongContextMenu.presentSongOptions(for: song, from: self)
                }
                return cell
            }
            return makeEmptyCell(title: "No Liked Songs yet", subtitle: "Tap the heart icon on any song to save it here.", icon: "heart")

        case 1:
            let items = filteredPlaylists()
            if items.isEmpty {
                return makeEmptyCell(title: "No playlists yet", subtitle: "Tap '+' to create a playlist or 'Sign In' to sync YouTube.", icon: "music.note.list")
            }
            let pl = items[indexPath.row]
            let cell = tableView.dequeueReusableCell(withIdentifier: PlaylistRowCell.reuseId, for: indexPath) as! PlaylistRowCell
            cell.configure(with: pl) { [weak self] in
                self?.presentPlaylistCoverOptions(for: pl)
            }
            return cell

        case 2:
            let items = filteredDownloads()
            if !items.isEmpty {
                let song = items[indexPath.row]
                let cell = tableView.dequeueReusableCell(withIdentifier: SongRowCell.reuseId, for: indexPath) as! SongRowCell
                cell.configure(with: song, isNowPlaying: song.id == currentId) { [weak self] in
                    guard let self = self else { return }
                    SongContextMenu.presentSongOptions(for: song, from: self)
                }
                return cell
            }
            return makeEmptyCell(title: "No offline downloads yet", subtitle: "Tap Download in the player to listen without internet.", icon: "arrow.down.circle")

        case 3:
            let items = filteredLocalFiles()
            if !items.isEmpty {
                let song = items[indexPath.row]
                let cell = tableView.dequeueReusableCell(withIdentifier: SongRowCell.reuseId, for: indexPath) as! SongRowCell
                cell.configure(with: song, isNowPlaying: song.id == currentId) { [weak self] in
                    guard let self = self else { return }
                    SongContextMenu.presentSongOptions(for: song, from: self)
                }
                return cell
            }
            return makeEmptyCell(title: "No Local Audio Files", subtitle: "Tap '+' above to import MP3, M4A, WAV, or FLAC files.", icon: "folder.badge.plus")

        default:
            let items = filteredArtists()
            if items.isEmpty {
                return makeEmptyCell(title: "No Followed Artists yet", subtitle: "Open any artist from a song's menu and tap Follow.", icon: "person.crop.circle")
            }
            let cell = tableView.dequeueReusableCell(withIdentifier: "ArtistRowCell") ?? UITableViewCell(style: .subtitle, reuseIdentifier: "ArtistRowCell")
            cell.textLabel?.text = items[indexPath.row]
            cell.textLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
            cell.detailTextLabel?.text = "Followed Artist"
            cell.detailTextLabel?.textColor = .secondaryLabel
            cell.imageView?.image = UIImage(systemName: "person.crop.circle.fill")
            cell.imageView?.tintColor = .spotifyGreen
            cell.accessoryType = .disclosureIndicator
            return cell
        }
    }

    private func makeEmptyCell(title: String, subtitle: String, icon: String) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "EmptyLibCell") ?? UITableViewCell(style: .subtitle, reuseIdentifier: "EmptyLibCell")
        cell.textLabel?.text = title
        cell.textLabel?.textColor = .secondaryLabel
        cell.detailTextLabel?.text = subtitle
        cell.detailTextLabel?.textColor = .tertiaryLabel
        cell.imageView?.image = UIImage(systemName: icon)
        cell.imageView?.tintColor = .secondaryLabel
        cell.selectionStyle = .none
        cell.accessoryType = .none
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch segmentedControl.selectedSegmentIndex {
        case 0:
            let items = filteredLikedSongs()
            guard indexPath.row < items.count else { return }
            HiddenPlayerManager.shared.play(song: items[indexPath.row], inQueue: items, contextName: "Liked Songs")
        case 1:
            let items = filteredPlaylists()
            if items.isEmpty {
                SongContextMenu.presentCreatePlaylistAlert(from: self)
                return
            }
            let detailVC = PlaylistDetailViewController()
            detailVC.playlist = items[indexPath.row]
            navigationController?.pushViewController(detailVC, animated: true)
        case 2:
            let items = filteredDownloads()
            guard indexPath.row < items.count else { return }
            HiddenPlayerManager.shared.play(song: items[indexPath.row], inQueue: items, contextName: "Offline Downloads")
        case 3:
            let items = filteredLocalFiles()
            if items.isEmpty {
                presentAudioDocumentPicker()
                return
            }
            HiddenPlayerManager.shared.play(song: items[indexPath.row], inQueue: items, contextName: "Local Files")
        default:
            let items = filteredArtists()
            guard indexPath.row < items.count else { return }
            let artistVC = ArtistViewController(artistName: items[indexPath.row])
            navigationController?.pushViewController(artistVC, animated: true)
        }
    }

    func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        guard editingStyle == .delete else { return }
        switch segmentedControl.selectedSegmentIndex {
        case 0:
            let items = filteredLikedSongs()
            if indexPath.row < items.count { LibraryStore.shared.toggleLike(items[indexPath.row]) }
        case 1:
            let items = filteredPlaylists()
            if indexPath.row < items.count, items[indexPath.row].isLocal {
                LibraryStore.shared.deletePlaylist(id: items[indexPath.row].id)
            }
        case 2:
            let items = filteredDownloads()
            if indexPath.row < items.count {
                DownloadManager.shared.deleteDownload(for: items[indexPath.row])
                reloadAllData()
            }
        case 3:
            let items = filteredLocalFiles()
            if indexPath.row < items.count { LibraryStore.shared.deleteLocalImportedSong(items[indexPath.row]) }
        default:
            let items = filteredArtists()
            if indexPath.row < items.count { LibraryStore.shared.toggleFollowArtist(items[indexPath.row]) }
        }
    }
}

// MARK: - Playlist Row Cell with YouTube Music / Custom Cover Artwork
class PlaylistRowCell: UITableViewCell {
    static let reuseId = "PlaylistRowCell"

    private let coverView = UIImageView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let editCoverButton = UIButton(type: .system)
    var onEditCover: (() -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        accessoryType = .disclosureIndicator

        coverView.translatesAutoresizingMaskIntoConstraints = false
        coverView.contentMode = .scaleAspectFill
        coverView.layer.cornerRadius = 10
        coverView.layer.cornerCurve = .continuous
        coverView.clipsToBounds = true
        coverView.backgroundColor = .secondarySystemFill
        coverView.tintColor = .spotifyGreen
        contentView.addSubview(coverView)

        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        titleLabel.textColor = .label
        titleLabel.numberOfLines = 1

        subtitleLabel.font = .systemFont(ofSize: 12, weight: .regular)
        subtitleLabel.textColor = .secondaryLabel
        subtitleLabel.numberOfLines = 1

        let textStack = UIStackView(arrangedSubviews: [titleLabel, subtitleLabel])
        textStack.translatesAutoresizingMaskIntoConstraints = false
        textStack.axis = .vertical
        textStack.spacing = 3
        contentView.addSubview(textStack)

        editCoverButton.translatesAutoresizingMaskIntoConstraints = false
        editCoverButton.setImage(UIImage(systemName: "photo.badge.plus"), for: .normal)
        editCoverButton.tintColor = .secondaryLabel
        editCoverButton.addTarget(self, action: #selector(editCoverTapped), for: .touchUpInside)
        contentView.addSubview(editCoverButton)

        NSLayoutConstraint.activate([
            coverView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
            coverView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            coverView.widthAnchor.constraint(equalToConstant: 52),
            coverView.heightAnchor.constraint(equalToConstant: 52),

            textStack.leadingAnchor.constraint(equalTo: coverView.trailingAnchor, constant: 12),
            textStack.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            textStack.trailingAnchor.constraint(equalTo: editCoverButton.leadingAnchor, constant: -6),

            editCoverButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -4),
            editCoverButton.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            editCoverButton.widthAnchor.constraint(equalToConstant: 36),
            editCoverButton.heightAnchor.constraint(equalToConstant: 36)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func prepareForReuse() {
        super.prepareForReuse()
        ImageLoader.shared.cancelLoad(for: coverView)
        coverView.image = nil
        onEditCover = nil
    }

    func configure(with playlist: Playlist, onEditCover: @escaping () -> Void) {
        self.onEditCover = onEditCover
        titleLabel.text = playlist.title
        subtitleLabel.text = playlist.isLocal ? "Custom • \(playlist.songs.count) songs" : playlist.subtitle

        if let customImg = LibraryStore.shared.customCoverImage(forPlaylistId: playlist.id) {
            coverView.image = customImg
            coverView.contentMode = .scaleAspectFill
        } else if let urlStr = playlist.coverUrl, !urlStr.isEmpty {
            coverView.contentMode = .scaleAspectFill
            ImageLoader.shared.load(urlString: urlStr, size: 180, into: coverView, placeholder: UIImage(systemName: "music.note.list"))
        } else if let firstSong = playlist.songs.first {
            coverView.contentMode = .scaleAspectFill
            ImageLoader.shared.load(song: firstSong, size: 180, into: coverView, placeholder: UIImage(systemName: "music.note.list"))
        } else {
            coverView.contentMode = .center
            coverView.image = UIImage(systemName: playlist.isLocal ? "rectangle.stack.badge.plus" : "music.note.list")
        }
    }

    @objc private func editCoverTapped() {
        FreqaHaptics.light()
        onEditCover?()
    }
}

// MARK: - Playlist Detail (Cover Photo Editor + Sort + Shuffle + One-Tap Download / Stop)
class PlaylistDetailViewController: UIViewController, UITableViewDelegate, UITableViewDataSource, PHPickerViewControllerDelegate {
    var playlist: Playlist?
    private var originalSongs: [Song] = []
    var songs: [Song] = []
    private var sortOption: LibrarySortOption = .recent
    let tableView = UITableView()

    private let headerCoverImageView = UIImageView()
    private let headerTitleLabel = UILabel()
    private let headerCountLabel = UILabel()
    private let downloadButton = UIButton(type: .system)

    override func viewDidLoad() {
        super.viewDidLoad()
        title = playlist?.title ?? "Playlist"
        view.backgroundColor = .systemBackground

        setupNavActions()
        setupTableAndHeader()
        loadSongs()

        NotificationCenter.default.addObserver(self, selector: #selector(loadSongs), name: .libraryUpdated, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(reloadTable), name: .downloadCompleted, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(updateDownloadButtonState), name: DownloadManager.queueStateChangedNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(reloadTable), name: .nowPlayingUpdated, object: nil)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private func setupNavActions() {
        var items: [UIBarButtonItem] = []
        let sortBtn = UIBarButtonItem(image: UIImage(systemName: "arrow.up.arrow.down"), style: .plain, target: self, action: #selector(sortPlaylistTapped))
        let downloadAllBtn = UIBarButtonItem(image: UIImage(systemName: "arrow.down.circle"), style: .plain, target: self, action: #selector(downloadAllTapped))
        downloadAllBtn.tintColor = .spotifyGreen
        items.append(downloadAllBtn)
        items.append(sortBtn)

        if playlist?.isLocal == true {
            let editBtn = UIBarButtonItem(title: "Edit", style: .plain, target: self, action: #selector(toggleEditMode))
            items.append(editBtn)
        }
        navigationItem.rightBarButtonItems = items
    }

    @objc private func sortPlaylistTapped() {
        let sheet = UIAlertController(title: "Sort Playlist", message: nil, preferredStyle: .actionSheet)
        for opt in LibrarySortOption.allCases {
            let prefix = opt == sortOption ? "✓ " : ""
            sheet.addAction(UIAlertAction(title: "\(prefix)\(opt.title)", style: .default) { [weak self] _ in
                guard let self = self else { return }
                self.sortOption = opt
                self.applySort()
            })
        }
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.barButtonItem = navigationItem.rightBarButtonItems?[1]
        }
        present(sheet, animated: true)
    }

    private func applySort() {
        songs = LibraryStore.shared.sortSongs(originalSongs, by: sortOption)
        headerCountLabel.text = "\(songs.count) songs"
        refreshHeaderCover()
        tableView.reloadData()
    }

    private func setupTableAndHeader() {
        let header = UIView(frame: CGRect(x: 0, y: 0, width: view.bounds.width, height: 172))

        headerCoverImageView.translatesAutoresizingMaskIntoConstraints = false
        headerCoverImageView.contentMode = .scaleAspectFill
        headerCoverImageView.layer.cornerRadius = 14
        headerCoverImageView.layer.cornerCurve = .continuous
        headerCoverImageView.clipsToBounds = true
        headerCoverImageView.backgroundColor = .secondarySystemFill
        headerCoverImageView.isUserInteractionEnabled = true
        headerCoverImageView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(changePlaylistCoverTapped)))
        header.addSubview(headerCoverImageView)

        let camBadge = UIImageView(image: UIImage(systemName: "camera.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .bold)))
        camBadge.translatesAutoresizingMaskIntoConstraints = false
        camBadge.tintColor = .white
        camBadge.backgroundColor = UIColor.black.withAlphaComponent(0.65)
        camBadge.contentMode = .center
        camBadge.layer.cornerRadius = 12
        camBadge.clipsToBounds = true
        headerCoverImageView.addSubview(camBadge)

        headerTitleLabel.translatesAutoresizingMaskIntoConstraints = false
        headerTitleLabel.text = playlist?.title ?? "Playlist"
        headerTitleLabel.font = .systemFont(ofSize: 19, weight: .heavy)
        headerTitleLabel.numberOfLines = 2

        headerCountLabel.translatesAutoresizingMaskIntoConstraints = false
        headerCountLabel.text = "Loading songs..."
        headerCountLabel.font = .systemFont(ofSize: 13, weight: .medium)
        headerCountLabel.textColor = .secondaryLabel

        let editCoverHint = UIButton(type: .system)
        editCoverHint.setTitle("Change Cover", for: .normal)
        editCoverHint.tintColor = .spotifyGreen
        editCoverHint.titleLabel?.font = .systemFont(ofSize: 12, weight: .bold)
        editCoverHint.contentHorizontalAlignment = .leading
        editCoverHint.addTarget(self, action: #selector(changePlaylistCoverTapped), for: .touchUpInside)

        let metaStack = UIStackView(arrangedSubviews: [headerTitleLabel, headerCountLabel, editCoverHint])
        metaStack.translatesAutoresizingMaskIntoConstraints = false
        metaStack.axis = .vertical
        metaStack.spacing = 4
        header.addSubview(metaStack)

        let playBtn = UIButton(type: .system)
        playBtn.setTitle("  Play", for: .normal)
        playBtn.setImage(UIImage(systemName: "play.fill"), for: .normal)
        playBtn.backgroundColor = .spotifyGreen
        playBtn.tintColor = .black
        playBtn.setTitleColor(.black, for: .normal)
        playBtn.titleLabel?.font = .systemFont(ofSize: 14, weight: .bold)
        playBtn.layer.cornerRadius = 20
        playBtn.addTarget(self, action: #selector(playAllTapped), for: .touchUpInside)

        let shuffleBtn = UIButton(type: .system)
        shuffleBtn.setTitle("  Shuffle", for: .normal)
        shuffleBtn.setImage(UIImage(systemName: "shuffle"), for: .normal)
        shuffleBtn.backgroundColor = .secondarySystemFill
        shuffleBtn.tintColor = .label
        shuffleBtn.titleLabel?.font = .systemFont(ofSize: 14, weight: .bold)
        shuffleBtn.layer.cornerRadius = 20
        shuffleBtn.addTarget(self, action: #selector(shuffleAllTapped), for: .touchUpInside)

        downloadButton.setTitle("  Download", for: .normal)
        downloadButton.setImage(UIImage(systemName: "arrow.down.circle.fill"), for: .normal)
        downloadButton.backgroundColor = .secondarySystemFill
        downloadButton.tintColor = .spotifyGreen
        downloadButton.setTitleColor(.label, for: .normal)
        downloadButton.titleLabel?.font = .systemFont(ofSize: 13.5, weight: .bold)
        downloadButton.layer.cornerRadius = 20
        downloadButton.addTarget(self, action: #selector(downloadAllTapped), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [playBtn, shuffleBtn, downloadButton])
        stack.axis = .horizontal
        stack.distribution = .fillEqually
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(stack)

        NSLayoutConstraint.activate([
            headerCoverImageView.topAnchor.constraint(equalTo: header.topAnchor, constant: 12),
            headerCoverImageView.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 16),
            headerCoverImageView.widthAnchor.constraint(equalToConstant: 86),
            headerCoverImageView.heightAnchor.constraint(equalToConstant: 86),

            camBadge.trailingAnchor.constraint(equalTo: headerCoverImageView.trailingAnchor, constant: -5),
            camBadge.bottomAnchor.constraint(equalTo: headerCoverImageView.bottomAnchor, constant: -5),
            camBadge.widthAnchor.constraint(equalToConstant: 24),
            camBadge.heightAnchor.constraint(equalToConstant: 24),

            metaStack.leadingAnchor.constraint(equalTo: headerCoverImageView.trailingAnchor, constant: 14),
            metaStack.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -16),
            metaStack.centerYAnchor.constraint(equalTo: headerCoverImageView.centerYAnchor),

            stack.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: headerCoverImageView.bottomAnchor, constant: 16),
            stack.heightAnchor.constraint(equalToConstant: 42)
        ])

        refreshHeaderCover()
        updateDownloadButtonState()

        tableView.frame = view.bounds
        tableView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        tableView.delegate = self
        tableView.dataSource = self
        tableView.register(SongRowCell.self, forCellReuseIdentifier: SongRowCell.reuseId)
        tableView.rowHeight = 64
        tableView.tableHeaderView = header
        tableView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 90, right: 0)
        view.addSubview(tableView)
    }

    private func refreshHeaderCover() {
        guard let pl = playlist else { return }
        if let custom = LibraryStore.shared.customCoverImage(forPlaylistId: pl.id) {
            headerCoverImageView.image = custom
        } else if let urlStr = pl.coverUrl, !urlStr.isEmpty {
            ImageLoader.shared.load(urlString: urlStr, size: 300, into: headerCoverImageView, placeholder: UIImage(systemName: "music.note.list"))
        } else if let first = songs.first {
            ImageLoader.shared.load(song: first, size: 300, into: headerCoverImageView, placeholder: UIImage(systemName: "music.note.list"))
        } else {
            headerCoverImageView.image = UIImage(systemName: "music.note.list")
        }
    }

    @objc private func changePlaylistCoverTapped() {
        guard let pl = playlist else { return }
        let sheet = UIAlertController(title: "Playlist Cover", message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "Choose Photo from Library", style: .default) { [weak self] _ in
            var config = PHPickerConfiguration()
            config.filter = .images
            config.selectionLimit = 1
            let picker = PHPickerViewController(configuration: config)
            picker.delegate = self
            self?.present(picker, animated: true)
        })
        if LibraryStore.shared.customCoverImage(forPlaylistId: pl.id) != nil {
            sheet.addAction(UIAlertAction(title: "Reset to Original Cover", style: .destructive) { [weak self] _ in
                LibraryStore.shared.removeCustomCover(forPlaylistId: pl.id)
                self?.refreshHeaderCover()
            })
        }
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        present(sheet, animated: true)
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard let plId = playlist?.id,
              let provider = results.first?.itemProvider,
              provider.canLoadObject(ofClass: UIImage.self) else { return }
        provider.loadObject(ofClass: UIImage.self) { [weak self] obj, _ in
            guard let image = obj as? UIImage else { return }
            DispatchQueue.main.async {
                LibraryStore.shared.setCustomCover(image, forPlaylistId: plId)
                self?.refreshHeaderCover()
                if let self = self { SongContextMenu.showToast("Playlist cover updated", in: self) }
            }
        }
    }

    @objc private func updateDownloadButtonState() {
        let active = DownloadManager.shared.activeAndQueuedCount
        let paused = DownloadManager.shared.isDownloadQueuePaused
        if active > 0 {
            let label = paused ? " Paused (\(active))" : " Stop (\(active))"
            downloadButton.setTitle(label, for: .normal)
            downloadButton.setImage(UIImage(systemName: paused ? "play.circle.fill" : "stop.circle.fill"), for: .normal)
            downloadButton.tintColor = paused ? .systemOrange : .systemRed
        } else {
            downloadButton.setTitle("  Download", for: .normal)
            downloadButton.setImage(UIImage(systemName: "arrow.down.circle.fill"), for: .normal)
            downloadButton.tintColor = .spotifyGreen
        }
    }

    @objc private func loadSongs() {
        guard let pl = playlist else { return }
        if pl.isLocal, let updated = LibraryStore.shared.playlist(byId: pl.id) {
            self.playlist = updated
            self.originalSongs = updated.songs
            self.applySort()
            HiddenPlayerManager.shared.prefetchStreamURLs(for: Array(self.songs.prefix(3)))
            return
        }
        YouTubeManager.shared.fetchPlaylistSongs(browseId: pl.id) { [weak self] fetched in
            guard let self = self else { return }
            self.originalSongs = fetched
            self.applySort()
            HiddenPlayerManager.shared.prefetchStreamURLs(for: Array(self.songs.prefix(3)))
        }
    }

    @objc private func reloadTable() {
        updateDownloadButtonState()
        tableView.reloadData()
    }

    @objc private func playAllTapped() {
        guard let first = songs.first else { return }
        HiddenPlayerManager.shared.play(song: first, inQueue: songs, contextName: playlist?.title ?? "Playlist")
    }

    @objc private func shuffleAllTapped() {
        guard !songs.isEmpty else { return }
        let shuffled = songs.shuffled()
        HiddenPlayerManager.shared.play(song: shuffled[0], inQueue: shuffled, contextName: playlist?.title ?? "Playlist")
    }

    @objc private func downloadAllTapped() {
        guard !songs.isEmpty else { return }
        DownloadManager.shared.requestDownloadPlaylist(songs, from: self, sourceView: downloadButton)
    }

    @objc private func toggleEditMode() {
        tableView.setEditing(!tableView.isEditing, animated: true)
        if let items = navigationItem.rightBarButtonItems, items.count > 2 {
            items[2].title = tableView.isEditing ? "Done" : "Edit"
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return songs.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: SongRowCell.reuseId, for: indexPath) as! SongRowCell
        let song = songs[indexPath.row]
        let isNowPlaying = HiddenPlayerManager.shared.currentSong?.id == song.id
        cell.configure(with: song, isNowPlaying: isNowPlaying) { [weak self] in
            guard let self = self else { return }
            SongContextMenu.presentSongOptions(for: song, from: self)
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let song = songs[indexPath.row]
        HiddenPlayerManager.shared.play(song: song, inQueue: songs, contextName: playlist?.title ?? "Playlist")
    }

    func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        return playlist?.isLocal == true && sortOption == .recent
    }

    func tableView(_ tableView: UITableView, canMoveRowAt indexPath: IndexPath) -> Bool {
        return playlist?.isLocal == true && sortOption == .recent
    }

    func tableView(_ tableView: UITableView, moveRowAt sourceIndexPath: IndexPath, to destinationIndexPath: IndexPath) {
        guard let pl = playlist, pl.isLocal, sortOption == .recent else { return }
        LibraryStore.shared.moveSong(inPlaylist: pl.id, from: sourceIndexPath.row, to: destinationIndexPath.row)
        let moved = originalSongs.remove(at: sourceIndexPath.row)
        originalSongs.insert(moved, at: destinationIndexPath.row)
        songs = originalSongs
    }

    func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        guard let pl = playlist, pl.isLocal, sortOption == .recent, editingStyle == .delete else { return }
        LibraryStore.shared.removeSong(at: indexPath.row, fromPlaylist: pl.id)
    }
}
