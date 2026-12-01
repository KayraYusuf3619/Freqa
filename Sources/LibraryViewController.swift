import UIKit
import UniformTypeIdentifiers

class LibraryViewController: UIViewController, UITableViewDelegate, UITableViewDataSource, UISearchResultsUpdating, UIDocumentPickerDelegate {
    let searchController = UISearchController(searchResultsController: nil)
    let segmentedControl = UISegmentedControl(items: ["Liked", "Playlists", "Downloads", "Local", "Artists"])
    let tableView = UITableView(frame: .zero, style: .plain)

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

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.delegate = self
        tableView.dataSource = self
        tableView.register(SongRowCell.self, forCellReuseIdentifier: SongRowCell.reuseId)
        tableView.rowHeight = 64
        tableView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 90, right: 0)
        view.addSubview(tableView)

        let safeArea = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            segmentedControl.topAnchor.constraint(equalTo: safeArea.topAnchor, constant: 6),
            segmentedControl.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            segmentedControl.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),

            tableView.topAnchor.constraint(equalTo: segmentedControl.bottomAnchor, constant: 8),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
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
            let cell = tableView.dequeueReusableCell(withIdentifier: "PlaylistCell") ?? UITableViewCell(style: .subtitle, reuseIdentifier: "PlaylistCell")
            cell.textLabel?.text = pl.title
            cell.textLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
            cell.detailTextLabel?.text = pl.isLocal ? "Custom • \(pl.songs.count) songs" : pl.subtitle
            cell.detailTextLabel?.textColor = .secondaryLabel
            cell.imageView?.image = UIImage(systemName: pl.isLocal ? "rectangle.stack.badge.plus" : "music.note.list")
            cell.imageView?.tintColor = pl.isLocal ? .spotifyGreen : .systemPink
            cell.accessoryType = .disclosureIndicator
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

// MARK: - Playlist Detail (Album Covers on Left + Sort by Default/Title/Artist/Album + Shuffle + Download All)
class PlaylistDetailViewController: UIViewController, UITableViewDelegate, UITableViewDataSource {
    var playlist: Playlist?
    private var originalSongs: [Song] = []
    var songs: [Song] = []
    private var sortOption: LibrarySortOption = .recent
    let tableView = UITableView()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = playlist?.title ?? "Playlist"
        view.backgroundColor = .systemBackground

        setupNavActions()
        setupTableAndHeader()
        loadSongs()

        NotificationCenter.default.addObserver(self, selector: #selector(loadSongs), name: .libraryUpdated, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(reloadTable), name: .downloadCompleted, object: nil)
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
        tableView.reloadData()
    }

    private func setupTableAndHeader() {
        let header = UIView(frame: CGRect(x: 0, y: 0, width: view.bounds.width, height: 76))
        let playBtn = UIButton(type: .system)
        playBtn.setTitle("  Play", for: .normal)
        playBtn.setImage(UIImage(systemName: "play.fill"), for: .normal)
        playBtn.backgroundColor = .spotifyGreen
        playBtn.tintColor = .black
        playBtn.setTitleColor(.black, for: .normal)
        playBtn.titleLabel?.font = .systemFont(ofSize: 15, weight: .bold)
        playBtn.layer.cornerRadius = 20
        playBtn.addTarget(self, action: #selector(playAllTapped), for: .touchUpInside)

        let shuffleBtn = UIButton(type: .system)
        shuffleBtn.setTitle("  Shuffle", for: .normal)
        shuffleBtn.setImage(UIImage(systemName: "shuffle"), for: .normal)
        shuffleBtn.backgroundColor = .secondarySystemFill
        shuffleBtn.tintColor = .label
        shuffleBtn.titleLabel?.font = .systemFont(ofSize: 15, weight: .bold)
        shuffleBtn.layer.cornerRadius = 20
        shuffleBtn.addTarget(self, action: #selector(shuffleAllTapped), for: .touchUpInside)

        let dlBtn = UIButton(type: .system)
        dlBtn.setTitle("  Download", for: .normal)
        dlBtn.setImage(UIImage(systemName: "arrow.down.circle.fill"), for: .normal)
        dlBtn.backgroundColor = .secondarySystemFill
        dlBtn.tintColor = .spotifyGreen
        dlBtn.setTitleColor(.label, for: .normal)
        dlBtn.titleLabel?.font = .systemFont(ofSize: 14, weight: .bold)
        dlBtn.layer.cornerRadius = 20
        dlBtn.addTarget(self, action: #selector(downloadAllTapped), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [playBtn, shuffleBtn, dlBtn])
        stack.axis = .horizontal
        stack.distribution = .fillEqually
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -16),
            stack.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            stack.heightAnchor.constraint(equalToConstant: 42)
        ])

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

    @objc private func loadSongs() {
        guard let pl = playlist else { return }
        if pl.isLocal, let updated = LibraryStore.shared.playlist(byId: pl.id) {
            self.playlist = updated
            self.originalSongs = updated.songs
            self.applySort()
            return
        }
        YouTubeManager.shared.fetchPlaylistSongs(browseId: pl.id) { [weak self] fetched in
            self?.originalSongs = fetched
            self?.applySort()
        }
    }

    @objc private func reloadTable() { tableView.reloadData() }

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
        DownloadManager.shared.requestDownloadPlaylist(songs, from: self)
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
