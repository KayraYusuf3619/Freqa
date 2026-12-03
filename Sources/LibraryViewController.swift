import UIKit
import UniformTypeIdentifiers
import PhotosUI

class LibraryViewController: UIViewController, UITableViewDelegate, UITableViewDataSource, UISearchResultsUpdating, UIDocumentPickerDelegate, PHPickerViewControllerDelegate {
    let searchController = UISearchController(searchResultsController: nil)
    private let filterPillBar = FreqaPillBar(items: ["Liked", "Playlists", "Downloads", "Local", "Artists"], horizontalInset: 16)
    private var selectedSegmentIndex: Int = 0
    private let sortBarButton = UIButton(type: .system)
    private let countMetaLabel = UILabel()
    let tableView = UITableView(frame: .zero, style: .plain)

    // Active Downloads Pause / Stop Bar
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
        view.backgroundColor = FreqaTheme.canvas
        navigationController?.navigationBar.prefersLargeTitles = true
        sortOption = LibraryStore.shared.librarySortOption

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
        let createBtn = UIBarButtonItem(
            image: UIImage(systemName: "plus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .bold)),
            style: .plain,
            target: self,
            action: #selector(addButtonTapped)
        )
        createBtn.tintColor = FreqaTheme.textPrimary
        navigationItem.rightBarButtonItem = createBtn

        let isLoggedIn = UserDefaults.standard.string(forKey: "YTCookies") != nil
        let ytBtn = UIBarButtonItem(title: isLoggedIn ? "YT Synced" : "Sign In", style: .plain, target: self, action: #selector(openLogin))
        ytBtn.tintColor = isLoggedIn ? FreqaTheme.accent : FreqaTheme.textSecondary
        navigationItem.leftBarButtonItem = ytBtn
    }

    @objc private func addButtonTapped() {
        FreqaHaptics.light()
        let sheet = UIAlertController(title: "Add to Library", message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "Create New Playlist", style: .default) { [weak self] _ in
            guard let self = self else { return }
            SongContextMenu.presentCreatePlaylistAlert(from: self) { _ in
                self.selectedSegmentIndex = 1
                self.filterPillBar.select(index: 1, animated: true, notify: false)
                self.reloadTableAndEmptyState()
            }
        })
        sheet.addAction(UIAlertAction(title: "Import Local Audio Files (MP3/M4A/WAV/FLAC)", style: .default) { [weak self] _ in
            self?.presentAudioDocumentPicker()
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.barButtonItem = navigationItem.rightBarButtonItem
        }
        present(sheet, animated: true)
    }

    @objc private func sortButtonTapped() {
        FreqaHaptics.light()
        let sheet = UIAlertController(title: "Sort By", message: nil, preferredStyle: .actionSheet)
        for opt in LibrarySortOption.allCases {
            let prefix = opt == sortOption ? "✓ " : ""
            sheet.addAction(UIAlertAction(title: "\(prefix)\(opt.title)", style: .default) { [weak self] _ in
                self?.sortOption = opt
                LibraryStore.shared.librarySortOption = opt
                self?.updateSortBarLabel()
                self?.reloadTableAndEmptyState()
            })
        }
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = sortBarButton
            pop.sourceRect = sortBarButton.bounds
        }
        present(sheet, animated: true)
    }

    private func updateSortBarLabel() {
        let shortTitle: String
        switch sortOption {
        case .recent: shortTitle = "Recently added"
        case .titleAZ: shortTitle = "Title (A–Z)"
        case .artistAZ: shortTitle = "Artist (A–Z)"
        case .albumAZ: shortTitle = "Album (A–Z)"
        }
        let cfg = UIImage.SymbolConfiguration(pointSize: 12, weight: .bold)
        sortBarButton.setImage(UIImage(systemName: "arrow.up.arrow.down", withConfiguration: cfg), for: .normal)
        sortBarButton.setTitle("  \(shortTitle)", for: .normal)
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
            selectedSegmentIndex = 3
            filterPillBar.select(index: 3, animated: true, notify: false)
            reloadTableAndEmptyState()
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
        searchController.searchBar.placeholder = "Filter your library"
        searchController.searchBar.tintColor = FreqaTheme.accent
        searchController.obscuresBackgroundDuringPresentation = false
        navigationItem.searchController = searchController
        navigationItem.hidesSearchBarWhenScrolling = false
    }

    func updateSearchResults(for searchController: UISearchController) {
        filterText = searchController.searchBar.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        reloadTableAndEmptyState()
    }

    private func setupUI() {
        filterPillBar.translatesAutoresizingMaskIntoConstraints = false
        filterPillBar.onSelectionChanged = { [weak self] idx in
            guard let self = self else { return }
            self.selectedSegmentIndex = idx
            if idx == 1 && self.ytPlaylists.isEmpty {
                self.loadPlaylists()
            }
            self.reloadTableAndEmptyState()
        }
        view.addSubview(filterPillBar)

        // Spotify-style Sort & Count Sub-header Strip
        let utilityStrip = UIView()
        utilityStrip.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(utilityStrip)

        sortBarButton.translatesAutoresizingMaskIntoConstraints = false
        sortBarButton.tintColor = FreqaTheme.textPrimary
        sortBarButton.setTitleColor(FreqaTheme.textPrimary, for: .normal)
        sortBarButton.titleLabel?.font = FreqaType.caption(12.5)
        sortBarButton.addTarget(self, action: #selector(sortButtonTapped), for: .touchUpInside)
        updateSortBarLabel()
        utilityStrip.addSubview(sortBarButton)

        countMetaLabel.translatesAutoresizingMaskIntoConstraints = false
        countMetaLabel.font = FreqaType.caption(12)
        countMetaLabel.textColor = FreqaTheme.textSecondary
        utilityStrip.addSubview(countMetaLabel)

        // Active Downloads Control Bar
        downloadStatusBar.translatesAutoresizingMaskIntoConstraints = false
        downloadStatusBar.backgroundColor = FreqaTheme.surfaceElevated
        downloadStatusBar.layer.cornerRadius = 12
        downloadStatusBar.layer.cornerCurve = .continuous
        downloadStatusBar.layer.borderWidth = 0.5
        downloadStatusBar.layer.borderColor = FreqaTheme.hairline.cgColor
        downloadStatusBar.clipsToBounds = true
        view.addSubview(downloadStatusBar)

        downloadStatusLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        downloadStatusLabel.textColor = FreqaTheme.textPrimary

        downloadPauseButton.setTitle("Pause", for: .normal)
        downloadPauseButton.tintColor = FreqaTheme.accent
        downloadPauseButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .bold)
        downloadPauseButton.addTarget(self, action: #selector(togglePauseDownloads), for: .touchUpInside)

        downloadStopButton.setTitle("Stop", for: .normal)
        downloadStopButton.tintColor = FreqaTheme.danger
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
        tableView.register(ArtistLibraryRowCell.self, forCellReuseIdentifier: ArtistLibraryRowCell.reuseId)
        tableView.rowHeight = 68
        FreqaTheme.configureTableView(tableView, bottomInset: 112)
        view.addSubview(tableView)

        downloadBarHeightConstraint = downloadStatusBar.heightAnchor.constraint(equalToConstant: 0)

        let safeArea = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            filterPillBar.topAnchor.constraint(equalTo: safeArea.topAnchor, constant: 6),
            filterPillBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            filterPillBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            filterPillBar.heightAnchor.constraint(equalToConstant: 38),

            utilityStrip.topAnchor.constraint(equalTo: filterPillBar.bottomAnchor, constant: 6),
            utilityStrip.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            utilityStrip.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            utilityStrip.heightAnchor.constraint(equalToConstant: 26),

            sortBarButton.leadingAnchor.constraint(equalTo: utilityStrip.leadingAnchor),
            sortBarButton.centerYAnchor.constraint(equalTo: utilityStrip.centerYAnchor),

            countMetaLabel.trailingAnchor.constraint(equalTo: utilityStrip.trailingAnchor),
            countMetaLabel.centerYAnchor.constraint(equalTo: utilityStrip.centerYAnchor),

            downloadStatusBar.topAnchor.constraint(equalTo: utilityStrip.bottomAnchor, constant: 6),
            downloadStatusBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            downloadStatusBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            downloadBarHeightConstraint,

            dlBarStack.leadingAnchor.constraint(equalTo: downloadStatusBar.leadingAnchor, constant: 14),
            dlBarStack.trailingAnchor.constraint(equalTo: downloadStatusBar.trailingAnchor, constant: -14),
            dlBarStack.centerYAnchor.constraint(equalTo: downloadStatusBar.centerYAnchor),

            tableView.topAnchor.constraint(equalTo: downloadStatusBar.bottomAnchor, constant: 4),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    @objc private func updateDownloadStatusBar() {
        let active = DownloadManager.shared.activeAndQueuedCount
        let paused = DownloadManager.shared.isDownloadQueuePaused
        let shouldShow = active > 0
        downloadBarHeightConstraint.constant = shouldShow ? 44 : 0
        downloadStatusBar.isHidden = !shouldShow
        if shouldShow {
            downloadStatusLabel.text = paused ? "Downloads Paused (\(active) left)" : "Downloading \(active) track(s)..."
            downloadPauseButton.setTitle(paused ? "Resume" : "Pause", for: .normal)
        }
        UIView.animate(withDuration: 0.22) { self.view.layoutIfNeeded() }
    }

    @objc private func togglePauseDownloads() {
        FreqaHaptics.light()
        if DownloadManager.shared.isDownloadQueuePaused {
            DownloadManager.shared.resumeDownloads()
        } else {
            DownloadManager.shared.pauseDownloads()
        }
        updateDownloadStatusBar()
    }

    @objc private func stopAllDownloadsTapped() {
        FreqaHaptics.medium()
        DownloadManager.shared.cancelAllDownloads()
        updateDownloadStatusBar()
        SongContextMenu.showToast("All downloads stopped", in: self)
    }

    @objc private func reloadAllData() {
        downloadedSongs = DownloadManager.shared.getDownloadedSongs()
        setupNavButtons()
        updateDownloadStatusBar()
        reloadTableAndEmptyState()
    }

    private func reloadTableAndEmptyState() {
        let count: Int
        let emptySpec: (String, String, String)?
        switch selectedSegmentIndex {
        case 0:
            count = filteredLikedSongs().count
            emptySpec = count == 0 ? ("heart", "No Liked Songs Yet", "Tap the heart icon on any song to build your favorites.") : nil
        case 1:
            count = filteredPlaylists().count
            emptySpec = count == 0 ? ("music.note.list", "No Playlists Yet", "Tap '+' above to create a playlist or 'Sign In' to sync YouTube Music.") : nil
        case 2:
            count = filteredDownloads().count
            emptySpec = count == 0 ? ("arrow.down.circle", "No Offline Downloads", "Download tracks or playlists to listen completely offline.") : nil
        case 3:
            count = filteredLocalFiles().count
            emptySpec = count == 0 ? ("folder.badge.plus", "No Local Audio Files", "Tap '+' above to import MP3, M4A, WAV, or FLAC files.") : nil
        default:
            count = filteredArtists().count
            emptySpec = count == 0 ? ("person.crop.circle", "No Followed Artists", "Open any artist page and tap Follow to keep them here.") : nil
        }

        let unit = selectedSegmentIndex == 1 ? "playlists" : (selectedSegmentIndex == 4 ? "artists" : "tracks")
        countMetaLabel.text = "\(count) \(unit)"

        if let spec = emptySpec {
            tableView.backgroundView = FreqaEmptyStateView(icon: spec.0, title: spec.1, subtitle: spec.2)
        } else {
            tableView.backgroundView = nil
        }
        tableView.reloadData()
    }

    private func loadPlaylists() {
        YouTubeManager.shared.fetchUserPlaylists { [weak self] fetched in
            self?.ytPlaylists = fetched
            if self?.selectedSegmentIndex == 1 {
                self?.reloadTableAndEmptyState()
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
        switch selectedSegmentIndex {
        case 0: return filteredLikedSongs().count
        case 1: return filteredPlaylists().count
        case 2: return filteredDownloads().count
        case 3: return filteredLocalFiles().count
        default: return filteredArtists().count
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let currentId = HiddenPlayerManager.shared.currentSong?.id

        switch selectedSegmentIndex {
        case 0:
            let song = filteredLikedSongs()[indexPath.row]
            let cell = tableView.dequeueReusableCell(withIdentifier: SongRowCell.reuseId, for: indexPath) as! SongRowCell
            cell.configure(with: song, isNowPlaying: song.id == currentId) { [weak self] in
                guard let self = self else { return }
                SongContextMenu.presentSongOptions(for: song, from: self)
            }
            return cell

        case 1:
            let pl = filteredPlaylists()[indexPath.row]
            let cell = tableView.dequeueReusableCell(withIdentifier: PlaylistRowCell.reuseId, for: indexPath) as! PlaylistRowCell
            cell.configure(with: pl) { [weak self] in
                self?.presentPlaylistCoverOptions(for: pl)
            }
            return cell

        case 2:
            let song = filteredDownloads()[indexPath.row]
            let cell = tableView.dequeueReusableCell(withIdentifier: SongRowCell.reuseId, for: indexPath) as! SongRowCell
            cell.configure(with: song, isNowPlaying: song.id == currentId) { [weak self] in
                guard let self = self else { return }
                SongContextMenu.presentSongOptions(for: song, from: self)
            }
            return cell

        case 3:
            let song = filteredLocalFiles()[indexPath.row]
            let cell = tableView.dequeueReusableCell(withIdentifier: SongRowCell.reuseId, for: indexPath) as! SongRowCell
            cell.configure(with: song, isNowPlaying: song.id == currentId) { [weak self] in
                guard let self = self else { return }
                SongContextMenu.presentSongOptions(for: song, from: self)
            }
            return cell

        default:
            let artistName = filteredArtists()[indexPath.row]
            let cell = tableView.dequeueReusableCell(withIdentifier: ArtistLibraryRowCell.reuseId, for: indexPath) as! ArtistLibraryRowCell
            cell.configure(artistName: artistName)
            return cell
        }
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        FreqaHaptics.light()
        switch selectedSegmentIndex {
        case 0:
            let items = filteredLikedSongs()
            guard indexPath.row < items.count else { return }
            HiddenPlayerManager.shared.play(song: items[indexPath.row], inQueue: items, contextName: "Liked Songs")
        case 1:
            let items = filteredPlaylists()
            guard indexPath.row < items.count else { return }
            let detailVC = PlaylistDetailViewController()
            detailVC.playlist = items[indexPath.row]
            navigationController?.pushViewController(detailVC, animated: true)
        case 2:
            let items = filteredDownloads()
            guard indexPath.row < items.count else { return }
            HiddenPlayerManager.shared.play(song: items[indexPath.row], inQueue: items, contextName: "Offline Downloads")
        case 3:
            let items = filteredLocalFiles()
            guard indexPath.row < items.count else { return }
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
        switch selectedSegmentIndex {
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

// MARK: - Editorial Artist Row for Library

private class ArtistLibraryRowCell: UITableViewCell {
    static let reuseId = "ArtistLibraryRowCell"
    private let avatarView = UIImageView()
    private let nameLabel = UILabel()
    private let subLabel = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        contentView.backgroundColor = .clear
        selectionStyle = .none
        accessoryType = .disclosureIndicator

        avatarView.translatesAutoresizingMaskIntoConstraints = false
        avatarView.backgroundColor = FreqaTheme.surfaceElevated
        avatarView.layer.cornerRadius = 25
        avatarView.layer.borderWidth = 0.5
        avatarView.layer.borderColor = FreqaTheme.hairline.cgColor
        avatarView.clipsToBounds = true
        avatarView.contentMode = .center
        avatarView.tintColor = FreqaTheme.accent
        avatarView.image = UIImage(systemName: "person.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 20, weight: .semibold))
        contentView.addSubview(avatarView)

        nameLabel.font = FreqaType.rowTitle(15.5)
        nameLabel.textColor = FreqaTheme.textPrimary

        subLabel.font = FreqaType.subtitle(12.5)
        subLabel.textColor = FreqaTheme.textSecondary
        subLabel.text = "Artist"

        let stack = UIStackView(arrangedSubviews: [nameLabel, subLabel])
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .vertical
        stack.spacing = 3
        contentView.addSubview(stack)

        NSLayoutConstraint.activate([
            avatarView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            avatarView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            avatarView.widthAnchor.constraint(equalToConstant: 50),
            avatarView.heightAnchor.constraint(equalToConstant: 50),

            stack.leadingAnchor.constraint(equalTo: avatarView.trailingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            stack.centerYAnchor.constraint(equalTo: contentView.centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(artistName: String) {
        nameLabel.text = artistName
    }
}

// MARK: - Playlist Row Cell with YouTube Music / Custom Cover Artwork

class PlaylistRowCell: UITableViewCell {
    static let reuseId = "PlaylistRowCell"

    private let highlightBackdrop = UIView()
    private let coverView = UIImageView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let editCoverButton = UIButton(type: .system)
    var onEditCover: (() -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        contentView.backgroundColor = .clear
        selectionStyle = .none
        accessoryType = .disclosureIndicator

        highlightBackdrop.translatesAutoresizingMaskIntoConstraints = false
        highlightBackdrop.backgroundColor = FreqaTheme.surfaceHighlight
        highlightBackdrop.layer.cornerRadius = 10
        highlightBackdrop.layer.cornerCurve = .continuous
        highlightBackdrop.alpha = 0
        contentView.addSubview(highlightBackdrop)

        coverView.translatesAutoresizingMaskIntoConstraints = false
        FreqaTheme.styleArtworkImageView(coverView, radius: FreqaTheme.tileRadius)
        coverView.tintColor = FreqaTheme.accent
        contentView.addSubview(coverView)

        titleLabel.font = FreqaType.rowTitle(15.5)
        titleLabel.textColor = FreqaTheme.textPrimary
        titleLabel.numberOfLines = 1

        subtitleLabel.font = FreqaType.subtitle(12.5)
        subtitleLabel.textColor = FreqaTheme.textSecondary
        subtitleLabel.numberOfLines = 1

        let textStack = UIStackView(arrangedSubviews: [titleLabel, subtitleLabel])
        textStack.translatesAutoresizingMaskIntoConstraints = false
        textStack.axis = .vertical
        textStack.spacing = 3
        contentView.addSubview(textStack)

        editCoverButton.translatesAutoresizingMaskIntoConstraints = false
        editCoverButton.setImage(UIImage(systemName: "photo.badge.plus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .medium)), for: .normal)
        editCoverButton.tintColor = FreqaTheme.textSecondary
        editCoverButton.addTarget(self, action: #selector(editCoverTapped), for: .touchUpInside)
        contentView.addSubview(editCoverButton)

        NSLayoutConstraint.activate([
            highlightBackdrop.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 2),
            highlightBackdrop.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -2),
            highlightBackdrop.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 8),
            highlightBackdrop.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -8),

            coverView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            coverView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            coverView.widthAnchor.constraint(equalToConstant: 54),
            coverView.heightAnchor.constraint(equalToConstant: 54),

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

    override func setHighlighted(_ highlighted: Bool, animated: Bool) {
        super.setHighlighted(highlighted, animated: animated)
        FreqaSpring.snappy {
            self.highlightBackdrop.alpha = highlighted ? 0.85 : 0
            self.contentView.transform = highlighted ? CGAffineTransform(scaleX: 0.98, y: 0.98) : .identity
        }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        ImageLoader.shared.cancelLoad(for: coverView)
        coverView.image = nil
        highlightBackdrop.alpha = 0
        contentView.transform = .identity
        onEditCover = nil
    }

    func configure(with playlist: Playlist, onEditCover: @escaping () -> Void) {
        self.onEditCover = onEditCover
        titleLabel.text = playlist.title
        subtitleLabel.text = playlist.isLocal ? "Playlist • \(playlist.songs.count) tracks" : playlist.subtitle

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

// MARK: - Editorial Spotify-Style Playlist Detail Hero Screen

class PlaylistDetailViewController: UIViewController, UITableViewDelegate, UITableViewDataSource, PHPickerViewControllerDelegate {
    var playlist: Playlist?
    private var originalSongs: [Song] = []
    var songs: [Song] = []
    private var sortOption: LibrarySortOption = .recent
    let tableView = UITableView()

    private let heroBackdropView = UIView()
    private let heroWashLayer = CAGradientLayer()
    private var heroBackdropTopConstraint: NSLayoutConstraint!
    private let headerCoverImageView = UIImageView()
    private let headerTitleLabel = UILabel()
    private let headerCountLabel = UILabel()
    private let downloadButton = UIButton(type: .system)
    private let playFabButton = UIButton(type: .system)

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.title = ""
        view.backgroundColor = FreqaTheme.canvas
        navigationItem.largeTitleDisplayMode = .never

        // Transparent scroll-edge navigation bar so hero artwork color flows seamlessly behind status bar & Dynamic Island!
        let transparentBar = UINavigationBarAppearance()
        transparentBar.configureWithTransparentBackground()
        transparentBar.backgroundColor = .clear
        transparentBar.shadowColor = .clear
        transparentBar.titleTextAttributes = [.foregroundColor: FreqaTheme.textPrimary, .font: UIFont.systemFont(ofSize: 17, weight: .bold)]
        navigationItem.scrollEdgeAppearance = transparentBar

        if let plId = playlist?.id {
            sortOption = LibraryStore.shared.sortOption(forPlaylistId: plId)
        }

        setupNavActions()
        setupHeroBackdrop()
        setupTableAndHeader()
        loadSongs()

        NotificationCenter.default.addObserver(self, selector: #selector(loadSongs), name: .libraryUpdated, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(reloadTable), name: .downloadCompleted, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(updateDownloadButtonState), name: DownloadManager.queueStateChangedNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(reloadTable), name: .nowPlayingUpdated, object: nil)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        heroWashLayer.frame = heroBackdropView.bounds
    }

    private func setupHeroBackdrop() {
        heroBackdropView.translatesAutoresizingMaskIntoConstraints = false
        heroBackdropView.isUserInteractionEnabled = false
        view.addSubview(heroBackdropView)

        heroWashLayer.colors = [
            ArtworkPalette.fallback.vibrant.withAlphaComponent(0.92).cgColor,
            ArtworkPalette.fallback.deep.withAlphaComponent(0.55).cgColor,
            FreqaTheme.canvas.cgColor
        ]
        heroWashLayer.locations = [0.0, 0.56, 1.0]
        heroBackdropView.layer.addSublayer(heroWashLayer)

        heroBackdropTopConstraint = heroBackdropView.topAnchor.constraint(equalTo: view.topAnchor)
        NSLayoutConstraint.activate([
            heroBackdropTopConstraint,
            heroBackdropView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            heroBackdropView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            heroBackdropView.heightAnchor.constraint(equalToConstant: 470)
        ])
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private func setupNavActions() {
        var items: [UIBarButtonItem] = []
        let sortBtn = UIBarButtonItem(image: UIImage(systemName: "arrow.up.arrow.down"), style: .plain, target: self, action: #selector(sortPlaylistTapped))
        items.append(sortBtn)

        if playlist?.isLocal == true {
            let editBtn = UIBarButtonItem(title: "Edit", style: .plain, target: self, action: #selector(toggleEditMode))
            items.append(editBtn)
        }
        navigationItem.rightBarButtonItems = items
    }

    @objc private func sortPlaylistTapped() {
        FreqaHaptics.light()
        let sheet = UIAlertController(title: "Sort Playlist", message: nil, preferredStyle: .actionSheet)
        for opt in LibrarySortOption.allCases {
            let prefix = opt == sortOption ? "✓ " : ""
            sheet.addAction(UIAlertAction(title: "\(prefix)\(opt.title)", style: .default) { [weak self] _ in
                guard let self = self else { return }
                self.sortOption = opt
                if let plId = self.playlist?.id {
                    LibraryStore.shared.setSortOption(opt, forPlaylistId: plId)
                }
                self.applySort()
            })
        }
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.barButtonItem = navigationItem.rightBarButtonItems?.first
        }
        present(sheet, animated: true)
    }

    private func applySort() {
        songs = LibraryStore.shared.sortSongs(originalSongs, by: sortOption)
        let source = playlist?.isLocal == true ? "Custom Playlist" : "YouTube Music"
        headerCountLabel.text = "\(source) • \(songs.count) tracks"
        refreshHeaderCover()
        tableView.reloadData()
    }

    private func setupTableAndHeader() {
        let header = UIView(frame: CGRect(x: 0, y: 0, width: view.bounds.width, height: 356))
        header.backgroundColor = .clear

        let coverShadow = UIView()
        coverShadow.translatesAutoresizingMaskIntoConstraints = false
        coverShadow.layer.shadowColor = UIColor.black.cgColor
        coverShadow.layer.shadowOpacity = 0.50
        coverShadow.layer.shadowOffset = CGSize(width: 0, height: 14)
        coverShadow.layer.shadowRadius = 24
        header.addSubview(coverShadow)

        headerCoverImageView.translatesAutoresizingMaskIntoConstraints = false
        FreqaTheme.styleArtworkImageView(headerCoverImageView, radius: 10)
        headerCoverImageView.isUserInteractionEnabled = true
        headerCoverImageView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(changePlaylistCoverTapped)))
        coverShadow.addSubview(headerCoverImageView)

        let camBadge = UIImageView(image: UIImage(systemName: "camera.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .bold)))
        camBadge.translatesAutoresizingMaskIntoConstraints = false
        camBadge.tintColor = .white
        camBadge.backgroundColor = UIColor.black.withAlphaComponent(0.65)
        camBadge.contentMode = .center
        camBadge.layer.cornerRadius = 13
        camBadge.clipsToBounds = true
        headerCoverImageView.addSubview(camBadge)

        headerTitleLabel.translatesAutoresizingMaskIntoConstraints = false
        headerTitleLabel.text = playlist?.title ?? "Playlist"
        headerTitleLabel.font = FreqaType.display(24)
        headerTitleLabel.textColor = FreqaTheme.textPrimary
        headerTitleLabel.numberOfLines = 2
        header.addSubview(headerTitleLabel)

        headerCountLabel.translatesAutoresizingMaskIntoConstraints = false
        headerCountLabel.text = "Loading tracks..."
        headerCountLabel.font = FreqaType.subtitle(13)
        headerCountLabel.textColor = FreqaTheme.textSecondary
        header.addSubview(headerCountLabel)

        // Spotify-style Action Row: Left utility icons (Download, Edit Cover) + Right Shuffle & Play FAB
        downloadButton.translatesAutoresizingMaskIntoConstraints = false
        downloadButton.addTarget(self, action: #selector(downloadAllTapped), for: .touchUpInside)
        header.addSubview(downloadButton)

        let coverBtn = UIButton(type: .system)
        coverBtn.translatesAutoresizingMaskIntoConstraints = false
        coverBtn.setImage(UIImage(systemName: "photo.badge.plus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold)), for: .normal)
        coverBtn.tintColor = FreqaTheme.textSecondary
        coverBtn.addTarget(self, action: #selector(changePlaylistCoverTapped), for: .touchUpInside)
        header.addSubview(coverBtn)

        let shuffleBtn = UIButton(type: .system)
        shuffleBtn.translatesAutoresizingMaskIntoConstraints = false
        shuffleBtn.setImage(UIImage(systemName: "shuffle", withConfiguration: UIImage.SymbolConfiguration(pointSize: 19, weight: .semibold)), for: .normal)
        shuffleBtn.tintColor = FreqaTheme.textSecondary
        shuffleBtn.addTarget(self, action: #selector(shuffleAllTapped), for: .touchUpInside)
        header.addSubview(shuffleBtn)

        playFabButton.translatesAutoresizingMaskIntoConstraints = false
        playFabButton.setImage(UIImage(systemName: "play.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 21, weight: .bold)), for: .normal)
        playFabButton.backgroundColor = FreqaTheme.accent
        playFabButton.tintColor = .black
        playFabButton.layer.cornerRadius = 26
        playFabButton.layer.shadowColor = FreqaTheme.accent.cgColor
        playFabButton.layer.shadowOpacity = 0.34
        playFabButton.layer.shadowOffset = CGSize(width: 0, height: 6)
        playFabButton.layer.shadowRadius = 12
        playFabButton.addTarget(self, action: #selector(playAllTapped), for: .touchUpInside)
        header.addSubview(playFabButton)

        NSLayoutConstraint.activate([
            coverShadow.topAnchor.constraint(equalTo: header.topAnchor, constant: 12),
            coverShadow.centerXAnchor.constraint(equalTo: header.centerXAnchor),
            coverShadow.widthAnchor.constraint(equalToConstant: 196),
            coverShadow.heightAnchor.constraint(equalToConstant: 196),

            headerCoverImageView.topAnchor.constraint(equalTo: coverShadow.topAnchor),
            headerCoverImageView.bottomAnchor.constraint(equalTo: coverShadow.bottomAnchor),
            headerCoverImageView.leadingAnchor.constraint(equalTo: coverShadow.leadingAnchor),
            headerCoverImageView.trailingAnchor.constraint(equalTo: coverShadow.trailingAnchor),

            camBadge.trailingAnchor.constraint(equalTo: headerCoverImageView.trailingAnchor, constant: -8),
            camBadge.bottomAnchor.constraint(equalTo: headerCoverImageView.bottomAnchor, constant: -8),
            camBadge.widthAnchor.constraint(equalToConstant: 26),
            camBadge.heightAnchor.constraint(equalToConstant: 26),

            headerTitleLabel.topAnchor.constraint(equalTo: coverShadow.bottomAnchor, constant: 18),
            headerTitleLabel.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 16),
            headerTitleLabel.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -16),

            headerCountLabel.topAnchor.constraint(equalTo: headerTitleLabel.bottomAnchor, constant: 4),
            headerCountLabel.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 16),
            headerCountLabel.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -16),

            downloadButton.topAnchor.constraint(equalTo: headerCountLabel.bottomAnchor, constant: 16),
            downloadButton.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 16),
            downloadButton.heightAnchor.constraint(equalToConstant: 36),

            coverBtn.centerYAnchor.constraint(equalTo: downloadButton.centerYAnchor),
            coverBtn.leadingAnchor.constraint(equalTo: downloadButton.trailingAnchor, constant: 14),
            coverBtn.widthAnchor.constraint(equalToConstant: 36),
            coverBtn.heightAnchor.constraint(equalToConstant: 36),

            playFabButton.centerYAnchor.constraint(equalTo: downloadButton.centerYAnchor),
            playFabButton.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -16),
            playFabButton.widthAnchor.constraint(equalToConstant: 52),
            playFabButton.heightAnchor.constraint(equalToConstant: 52),

            shuffleBtn.centerYAnchor.constraint(equalTo: playFabButton.centerYAnchor),
            shuffleBtn.trailingAnchor.constraint(equalTo: playFabButton.leadingAnchor, constant: -14),
            shuffleBtn.widthAnchor.constraint(equalToConstant: 38),
            shuffleBtn.heightAnchor.constraint(equalToConstant: 38)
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
        FreqaTheme.configureTableView(tableView, bottomInset: 112)
        view.addSubview(tableView)
    }

    private func applyHeroPalette(from image: UIImage?, key: String?) {
        ArtworkPaletteCache.shared.extract(from: image, cacheKey: key) { [weak self] palette in
            guard let self = self else { return }
            let newColors = [
                palette.vibrant.withAlphaComponent(0.95).cgColor,
                palette.deep.withAlphaComponent(0.58).cgColor,
                FreqaTheme.canvas.cgColor
            ]
            let anim = CABasicAnimation(keyPath: "colors")
            anim.fromValue = self.heroWashLayer.colors
            anim.toValue = newColors
            anim.duration = 0.45
            self.heroWashLayer.add(anim, forKey: "heroShift")
            self.heroWashLayer.colors = newColors
        }
    }

    private func refreshHeaderCover() {
        guard let pl = playlist else { return }
        if let custom = LibraryStore.shared.customCoverImage(forPlaylistId: pl.id) {
            headerCoverImageView.image = custom
            applyHeroPalette(from: custom, key: nil)
        } else if let urlStr = pl.coverUrl, !urlStr.isEmpty {
            ImageLoader.shared.fetchImage(urlString: urlStr, size: 400) { [weak self] img in
                self?.headerCoverImageView.image = img ?? UIImage(systemName: "music.note.list")
                self?.applyHeroPalette(from: img, key: "pl_\(pl.id)")
            }
        } else if let first = songs.first {
            ImageLoader.shared.fetchImage(song: first, size: 400) { [weak self] img in
                self?.headerCoverImageView.image = img ?? UIImage(systemName: "music.note.list")
                self?.applyHeroPalette(from: img, key: first.id)
            }
        } else {
            headerCoverImageView.image = UIImage(systemName: "music.note.list")
        }
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        let scrolled = scrollView.contentOffset.y + scrollView.adjustedContentInset.top
        // Keep top edge pinned during rubber-band overscroll, smoothly parallax upward while scrolling down
        heroBackdropTopConstraint.constant = min(0, -scrolled * 0.78)
        heroBackdropView.alpha = max(0.0, min(1.0, 1.0 - (scrolled / 340.0)))
        navigationItem.title = scrolled > 210 ? (playlist?.title ?? "Playlist") : ""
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
        let cfg = UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold)
        downloadButton.titleLabel?.font = FreqaType.caption(12.5)
        if active > 0 {
            downloadButton.setTitle(paused ? " Paused (\(active))" : " Stop (\(active))", for: .normal)
            downloadButton.setImage(UIImage(systemName: paused ? "play.circle.fill" : "stop.circle.fill", withConfiguration: cfg), for: .normal)
            downloadButton.tintColor = paused ? FreqaTheme.warning : FreqaTheme.danger
        } else {
            downloadButton.setTitle(" Download", for: .normal)
            downloadButton.setImage(UIImage(systemName: "arrow.down.circle", withConfiguration: cfg), for: .normal)
            downloadButton.tintColor = FreqaTheme.textSecondary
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
        FreqaHaptics.medium()
        playFabButton.transform = CGAffineTransform(scaleX: 0.90, y: 0.90)
        FreqaSpring.bouncy { self.playFabButton.transform = .identity }
        HiddenPlayerManager.shared.play(song: first, inQueue: songs, contextName: playlist?.title ?? "Playlist")
    }

    @objc private func shuffleAllTapped() {
        guard !songs.isEmpty else { return }
        FreqaHaptics.light()
        let shuffled = songs.shuffled()
        HiddenPlayerManager.shared.play(song: shuffled[0], inQueue: shuffled, contextName: playlist?.title ?? "Playlist")
    }

    @objc private func downloadAllTapped() {
        guard !songs.isEmpty else { return }
        DownloadManager.shared.requestDownloadPlaylist(songs, from: self, sourceView: downloadButton)
    }

    @objc private func toggleEditMode() {
        tableView.setEditing(!tableView.isEditing, animated: true)
        if let items = navigationItem.rightBarButtonItems, items.count > 1 {
            items[1].title = tableView.isEditing ? "Done" : "Edit"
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
        FreqaHaptics.light()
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
