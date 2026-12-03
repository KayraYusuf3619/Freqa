import UIKit
import UniformTypeIdentifiers
import PhotosUI

class LibraryViewController: UIViewController, UITableViewDelegate, UITableViewDataSource, UISearchResultsUpdating, UIDocumentPickerDelegate, PHPickerViewControllerDelegate {
    private enum LibraryTab: Int {
        case liked = 0
        case playlists = 1
        case offlinePlaylists = 2
        case downloads = 3
        case local = 4
        case artists = 5
    }

    let searchController = UISearchController(searchResultsController: nil)
    private let filterPillBar = FreqaPillBar(items: ["Liked", "Playlists", "Offline", "Downloads", "Local", "Artists"], horizontalInset: 16)
    private var selectedSegmentIndex: Int = 0
    private let sortBarButton = UIButton(type: .system)
    private let selectAllButton = UIButton(type: .system)
    private let countMetaLabel = UILabel()
    private let selectModeButton = UIButton(type: .system)
    let tableView = UITableView(frame: .zero, style: .plain)

    // Multi-Select State & Floating Bulk Action Bar
    private var isMultiSelectMode = false
    private var selectedSongIds = Set<String>()
    private let bulkBar = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterialDark))
    private let bulkPlaylistBtn = UIButton(type: .system)
    private let bulkQueueBtn = UIButton(type: .system)
    private let bulkDownloadBtn = UIButton(type: .system)
    private let bulkDeleteBtn = UIButton(type: .system)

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

    // Thread-safe / layout-safe UI snapshots read exclusively by UITableViewDataSource
    private var displayedSongs: [Song] = []
    private var displayedPlaylists: [Playlist] = []
    private var displayedArtists: [String] = []

    private var activeTab: LibraryTab {
        return LibraryTab(rawValue: selectedSegmentIndex) ?? .liked
    }

    private var supportsMultiSelect: Bool {
        switch activeTab {
        case .liked, .downloads, .local: return true
        case .playlists, .offlinePlaylists, .artists: return false
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Your Library"
        view.backgroundColor = FreqaTheme.canvas
        navigationController?.navigationBar.prefersLargeTitles = true
        sortOption = LibraryStore.shared.librarySortOption
        ytPlaylists = LibraryStore.shared.cachedYTPlaylists

        setupNavButtons()
        setupSearch()
        setupUI()
        setupBulkActionBar()
        downloadedSongs = DownloadManager.shared.getDownloadedSongs()
        reloadTableAndEmptyState()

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
        loadPlaylists()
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
                self.selectedSegmentIndex = LibraryTab.playlists.rawValue
                self.filterPillBar.select(index: self.selectedSegmentIndex, animated: true, notify: false)
                self.exitMultiSelect()
                self.reloadTableAndEmptyState()
            }
        })
        sheet.addAction(UIAlertAction(title: "Create Offline Playlist from Downloads", style: .default) { [weak self] _ in
            guard let self = self else { return }
            self.selectedSegmentIndex = LibraryTab.downloads.rawValue
            self.filterPillBar.select(index: self.selectedSegmentIndex, animated: true, notify: false)
            self.reloadTableAndEmptyState()
            if self.filteredDownloads().isEmpty {
                SongContextMenu.showToast("Download tracks first to build an Offline Playlist", in: self)
            } else {
                self.enterMultiSelect()
                SongContextMenu.showToast("Select tracks (or tap Select All) → + Playlist", in: self)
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
            selectedSegmentIndex = LibraryTab.local.rawValue
            filterPillBar.select(index: selectedSegmentIndex, animated: true, notify: false)
            exitMultiSelect()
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
            self.exitMultiSelect()
            if idx == LibraryTab.playlists.rawValue || idx == LibraryTab.offlinePlaylists.rawValue {
                if self.ytPlaylists.isEmpty { self.loadPlaylists() }
            }
            self.reloadTableAndEmptyState()
        }
        view.addSubview(filterPillBar)

        // Sort + Select All / Select Utility Strip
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

        selectAllButton.translatesAutoresizingMaskIntoConstraints = false
        selectAllButton.tintColor = FreqaTheme.accent
        selectAllButton.setTitleColor(FreqaTheme.accent, for: .normal)
        selectAllButton.titleLabel?.font = FreqaType.caption(12.5)
        selectAllButton.setTitle("Select All", for: .normal)
        selectAllButton.isHidden = true
        selectAllButton.addTarget(self, action: #selector(toggleSelectAllTapped), for: .touchUpInside)
        utilityStrip.addSubview(selectAllButton)

        countMetaLabel.translatesAutoresizingMaskIntoConstraints = false
        countMetaLabel.font = FreqaType.caption(12)
        countMetaLabel.textColor = FreqaTheme.textSecondary
        utilityStrip.addSubview(countMetaLabel)

        selectModeButton.translatesAutoresizingMaskIntoConstraints = false
        selectModeButton.setTitle("Select", for: .normal)
        selectModeButton.titleLabel?.font = FreqaType.caption(12.5)
        selectModeButton.tintColor = FreqaTheme.accent
        selectModeButton.setTitleColor(FreqaTheme.accent, for: .normal)
        selectModeButton.backgroundColor = FreqaTheme.accentSoft
        selectModeButton.layer.cornerRadius = 11
        selectModeButton.contentEdgeInsets = UIEdgeInsets(top: 3, left: 10, bottom: 3, right: 10)
        selectModeButton.addTarget(self, action: #selector(toggleMultiSelectMode), for: .touchUpInside)
        utilityStrip.addSubview(selectModeButton)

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
        FreqaTheme.configureTableView(tableView, bottomInset: 150)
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
            utilityStrip.heightAnchor.constraint(equalToConstant: 28),

            sortBarButton.leadingAnchor.constraint(equalTo: utilityStrip.leadingAnchor),
            sortBarButton.centerYAnchor.constraint(equalTo: utilityStrip.centerYAnchor),

            selectAllButton.leadingAnchor.constraint(equalTo: utilityStrip.leadingAnchor),
            selectAllButton.centerYAnchor.constraint(equalTo: utilityStrip.centerYAnchor),

            selectModeButton.trailingAnchor.constraint(equalTo: utilityStrip.trailingAnchor),
            selectModeButton.centerYAnchor.constraint(equalTo: utilityStrip.centerYAnchor),

            countMetaLabel.trailingAnchor.constraint(equalTo: selectModeButton.leadingAnchor, constant: -10),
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

    // MARK: - Floating Bulk Action Toolbar (Multi-Select)
    private func setupBulkActionBar() {
        bulkBar.translatesAutoresizingMaskIntoConstraints = false
        bulkBar.layer.cornerRadius = 18
        bulkBar.layer.cornerCurve = .continuous
        bulkBar.layer.borderWidth = 0.5
        bulkBar.layer.borderColor = UIColor.white.withAlphaComponent(0.16).cgColor
        bulkBar.clipsToBounds = true
        bulkBar.isHidden = true
        bulkBar.alpha = 0
        view.addSubview(bulkBar)

        styleBulkButton(bulkPlaylistBtn, icon: "plus.rectangle.on.folder", title: "Playlist", tint: FreqaTheme.accent, action: #selector(bulkAddToPlaylistTapped))
        styleBulkButton(bulkQueueBtn, icon: "text.badge.plus", title: "Queue", tint: .white, action: #selector(bulkAddToQueueTapped))
        styleBulkButton(bulkDownloadBtn, icon: "arrow.down.circle", title: "Download", tint: FreqaTheme.accent, action: #selector(bulkDownloadTapped))
        styleBulkButton(bulkDeleteBtn, icon: "trash", title: "Remove", tint: FreqaTheme.danger, action: #selector(bulkDeleteTapped))

        let stack = UIStackView(arrangedSubviews: [bulkPlaylistBtn, bulkQueueBtn, bulkDownloadBtn, bulkDeleteBtn])
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .horizontal
        stack.distribution = .fillEqually
        stack.spacing = 6
        bulkBar.contentView.addSubview(stack)

        NSLayoutConstraint.activate([
            bulkBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            bulkBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            bulkBar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -74),
            bulkBar.heightAnchor.constraint(equalToConstant: 56),

            stack.topAnchor.constraint(equalTo: bulkBar.contentView.topAnchor, constant: 6),
            stack.bottomAnchor.constraint(equalTo: bulkBar.contentView.bottomAnchor, constant: -6),
            stack.leadingAnchor.constraint(equalTo: bulkBar.contentView.leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: bulkBar.contentView.trailingAnchor, constant: -8)
        ])
    }

    private func styleBulkButton(_ btn: UIButton, icon: String, title: String, tint: UIColor, action: Selector) {
        let cfg = UIImage.SymbolConfiguration(pointSize: 13.5, weight: .bold)
        btn.setImage(UIImage(systemName: icon, withConfiguration: cfg), for: .normal)
        btn.setTitle(" \(title)", for: .normal)
        btn.tintColor = tint
        btn.setTitleColor(tint, for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: 12.5, weight: .bold)
        btn.titleLabel?.adjustsFontSizeToFitWidth = true
        btn.titleLabel?.minimumScaleFactor = 0.78
        btn.addTarget(self, action: action, for: .touchUpInside)
    }

    func selectLibraryTab(index: Int) {
        selectedSegmentIndex = index
        filterPillBar.select(index: index, animated: false, notify: false)
        exitMultiSelect()
        reloadTableAndEmptyState()
    }

    func currentSelectableSongs() -> [Song] {
        return supportsMultiSelect ? displayedSongs : []
    }

    func currentSelectedSongs() -> [Song] {
        return displayedSongs.filter { selectedSongIds.contains($0.id) }
    }

    @objc private func toggleMultiSelectMode() {
        FreqaHaptics.select()
        if isMultiSelectMode {
            exitMultiSelect()
        } else {
            enterMultiSelect()
        }
    }

    func enterMultiSelect() {
        guard supportsMultiSelect, !currentSelectableSongs().isEmpty else { return }
        isMultiSelectMode = true
        selectedSongIds.removeAll()
        updateMultiSelectChrome()
        tableView.reloadData()
    }

    func exitMultiSelect() {
        guard isMultiSelectMode else { return }
        isMultiSelectMode = false
        selectedSongIds.removeAll()
        updateMultiSelectChrome()
        tableView.reloadData()
    }

    @objc func toggleSelectAllTapped() {
        FreqaHaptics.select()
        let all = currentSelectableSongs()
        if selectedSongIds.count == all.count && !all.isEmpty {
            selectedSongIds.removeAll()
        } else {
            selectedSongIds = Set(all.map { $0.id })
        }
        updateMultiSelectChrome()
        tableView.reloadData()
    }

    private func updateMultiSelectChrome() {
        let songs = currentSelectableSongs()
        let canSelect = supportsMultiSelect && !songs.isEmpty
        selectModeButton.isHidden = !canSelect

        sortBarButton.isHidden = isMultiSelectMode
        selectAllButton.isHidden = !isMultiSelectMode

        if isMultiSelectMode {
            let allSelected = !songs.isEmpty && selectedSongIds.count == songs.count
            selectAllButton.setTitle(allSelected ? "Deselect All" : "Select All (\(songs.count))", for: .normal)
            selectModeButton.setTitle("Done", for: .normal)
            countMetaLabel.text = "\(selectedSongIds.count) selected"
            bulkDownloadBtn.isHidden = (activeTab == .downloads || activeTab == .local)

            let hasSelection = !selectedSongIds.isEmpty
            [bulkPlaylistBtn, bulkQueueBtn, bulkDownloadBtn, bulkDeleteBtn].forEach {
                $0.isEnabled = hasSelection
                $0.alpha = hasSelection ? 1.0 : 0.40
            }

            if bulkBar.isHidden {
                bulkBar.isHidden = false
                bulkBar.transform = CGAffineTransform(translationX: 0, y: 24)
                FreqaSpring.snappy {
                    self.bulkBar.alpha = 1.0
                    self.bulkBar.transform = .identity
                }
            }
        } else {
            selectModeButton.setTitle("Select", for: .normal)
            if !bulkBar.isHidden {
                FreqaSpring.snappy({
                    self.bulkBar.alpha = 0
                    self.bulkBar.transform = CGAffineTransform(translationX: 0, y: 20)
                }) { _ in
                    self.bulkBar.isHidden = true
                }
            }
        }
    }

    @objc private func bulkAddToPlaylistTapped() {
        let picked = currentSelectedSongs()
        guard !picked.isEmpty else { return }
        FreqaHaptics.light()
        SongContextMenu.presentBulkPlaylistPicker(for: picked, from: self) { [weak self] in
            self?.exitMultiSelect()
        }
    }

    @objc private func bulkAddToQueueTapped() {
        let picked = currentSelectedSongs()
        guard !picked.isEmpty else { return }
        FreqaHaptics.light()
        for s in picked {
            HiddenPlayerManager.shared.addToQueue(s)
        }
        SongContextMenu.showToast("Added \(picked.count) tracks to queue", in: self)
        exitMultiSelect()
    }

    @objc private func bulkDownloadTapped() {
        let picked = currentSelectedSongs()
        guard !picked.isEmpty else { return }
        FreqaHaptics.light()
        DownloadManager.shared.requestDownloadPlaylist(picked, from: self, sourceView: bulkDownloadBtn)
        exitMultiSelect()
    }

    @objc private func bulkDeleteTapped() {
        let picked = currentSelectedSongs()
        guard !picked.isEmpty else { return }
        FreqaHaptics.medium()

        let actionName: String
        switch activeTab {
        case .downloads: actionName = "Delete \(picked.count) Downloaded Tracks"
        case .liked: actionName = "Remove \(picked.count) Tracks from Liked Songs"
        case .local: actionName = "Delete \(picked.count) Local Audio Files"
        default: return
        }

        let alert = UIAlertController(title: actionName + "?", message: "This action cannot be undone.", preferredStyle: .actionSheet)
        alert.addAction(UIAlertAction(title: actionName, style: .destructive) { [weak self] _ in
            self?.performBulkDelete(songs: picked)
        })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = alert.popoverPresentationController {
            pop.sourceView = bulkDeleteBtn
            pop.sourceRect = bulkDeleteBtn.bounds
        }
        present(alert, animated: true)
    }

    func performBulkDelete(songs picked: [Song]) {
        guard !picked.isEmpty else { return }
        let ids = Set(picked.map { $0.id })

        // Exit multi-select mode cleanly before mutating backing stores or posting notifications
        isMultiSelectMode = false
        selectedSongIds.removeAll()
        updateMultiSelectChrome()

        switch activeTab {
        case .downloads:
            DownloadManager.shared.deleteDownloads(for: picked)
        case .liked:
            LibraryStore.shared.removeLikedSongs(ids: ids)
        case .local:
            LibraryStore.shared.deleteLocalImportedSongs(ids: ids)
        default:
            break
        }

        reloadAllData()
        SongContextMenu.showToast("Removed \(picked.count) track(s)", in: self)
    }

    @objc private func updateDownloadStatusBar() {
        let active = DownloadManager.shared.activeAndQueuedCount
        let paused = DownloadManager.shared.isDownloadQueuePaused
        let shouldShow = active > 0
        let targetHeight: CGFloat = shouldShow ? 44 : 0
        let heightChanged = downloadBarHeightConstraint.constant != targetHeight

        downloadBarHeightConstraint.constant = targetHeight
        downloadStatusBar.isHidden = !shouldShow
        if shouldShow {
            downloadStatusLabel.text = paused ? "Downloads Paused (\(active) left)" : "Downloading \(active) track(s)..."
            downloadPauseButton.setTitle(paused ? "Resume" : "Pause", for: .normal)
        }
        if heightChanged {
            UIView.animate(withDuration: 0.22) { self.view.layoutIfNeeded() }
        }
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

    @objc func reloadAllData() {
        downloadedSongs = DownloadManager.shared.getDownloadedSongs()
        reloadTableAndEmptyState()
        setupNavButtons()
        updateDownloadStatusBar()
    }

    func reloadTableAndEmptyState() {
        let count: Int
        let emptySpec: (String, String, String)?
        let unit: String
        switch activeTab {
        case .liked:
            displayedSongs = filteredLikedSongs()
            displayedPlaylists = []
            displayedArtists = []
            count = displayedSongs.count
            unit = "tracks"
            emptySpec = count == 0 ? ("heart", "No Liked Songs Yet", "Tap the heart icon on any song to build your favorites.") : nil
        case .playlists:
            displayedPlaylists = filteredPlaylists()
            displayedSongs = []
            displayedArtists = []
            count = displayedPlaylists.count
            unit = "playlists"
            emptySpec = count == 0 ? ("music.note.list", "No Playlists Yet", "Tap '+' above to create a playlist or 'Sign In' to sync YouTube Music.") : nil
        case .offlinePlaylists:
            displayedPlaylists = filteredOfflinePlaylists()
            displayedSongs = []
            displayedArtists = []
            count = displayedPlaylists.count
            unit = "offline playlists"
            emptySpec = count == 0 ? ("icloud.slash", "No Offline Playlists Yet", "Download songs from a playlist, or tap '+' → Create Offline Playlist from Downloads.") : nil
        case .downloads:
            displayedSongs = filteredDownloads()
            displayedPlaylists = []
            displayedArtists = []
            count = displayedSongs.count
            unit = "tracks"
            emptySpec = count == 0 ? ("arrow.down.circle", "No Offline Downloads", "Download tracks or playlists to listen completely offline.") : nil
        case .local:
            displayedSongs = filteredLocalFiles()
            displayedPlaylists = []
            displayedArtists = []
            count = displayedSongs.count
            unit = "tracks"
            emptySpec = count == 0 ? ("folder.badge.plus", "No Local Audio Files", "Tap '+' above to import MP3, M4A, WAV, or FLAC files.") : nil
        case .artists:
            displayedArtists = filteredArtists()
            displayedSongs = []
            displayedPlaylists = []
            count = displayedArtists.count
            unit = "artists"
            emptySpec = count == 0 ? ("person.crop.circle", "No Followed Artists", "Open any artist page and tap Follow to keep them here.") : nil
        }

        if isMultiSelectMode && displayedSongs.isEmpty {
            isMultiSelectMode = false
            selectedSongIds.removeAll()
        }
        if !isMultiSelectMode {
            countMetaLabel.text = "\(count) \(unit)"
        }
        updateMultiSelectChrome()

        if let spec = emptySpec {
            tableView.backgroundView = FreqaEmptyStateView(icon: spec.0, title: spec.1, subtitle: spec.2)
        } else {
            tableView.backgroundView = nil
        }
        tableView.reloadData()
    }

    private func loadPlaylists() {
        YouTubeManager.shared.fetchUserPlaylists { [weak self] fetched in
            guard let self = self else { return }
            if !fetched.isEmpty {
                self.ytPlaylists = fetched
                LibraryStore.shared.cacheYTPlaylists(fetched)
            } else if self.ytPlaylists.isEmpty {
                self.ytPlaylists = LibraryStore.shared.cachedYTPlaylists
            }
            if self.activeTab == .playlists || self.activeTab == .offlinePlaylists {
                self.reloadTableAndEmptyState()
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
        let ytSource = ytPlaylists.isEmpty ? LibraryStore.shared.cachedYTPlaylists : ytPlaylists
        var all = LibraryStore.shared.customPlaylists + ytSource
        if sortOption == .titleAZ || sortOption == .albumAZ {
            all.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        }
        guard !filterText.isEmpty else { return all }
        return all.filter { $0.title.localizedCaseInsensitiveContains(filterText) || $0.subtitle.localizedCaseInsensitiveContains(filterText) }
    }

    private func filteredOfflinePlaylists() -> [Playlist] {
        var all = LibraryStore.shared.offlinePlayablePlaylists(ytPlaylists: ytPlaylists)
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
        switch activeTab {
        case .liked, .downloads, .local: return displayedSongs.count
        case .playlists, .offlinePlaylists: return displayedPlaylists.count
        case .artists: return displayedArtists.count
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let currentId = HiddenPlayerManager.shared.currentSong?.id

        switch activeTab {
        case .liked, .downloads, .local:
            guard indexPath.row < displayedSongs.count else { return UITableViewCell() }
            let song = displayedSongs[indexPath.row]
            let cell = tableView.dequeueReusableCell(withIdentifier: SongRowCell.reuseId, for: indexPath) as! SongRowCell
            cell.configure(
                with: song,
                isNowPlaying: song.id == currentId,
                isMultiSelectMode: isMultiSelectMode,
                isMultiSelected: selectedSongIds.contains(song.id)
            ) { [weak self] in
                guard let self = self else { return }
                SongContextMenu.presentSongOptions(for: song, from: self)
            }
            return cell

        case .playlists, .offlinePlaylists:
            guard indexPath.row < displayedPlaylists.count else { return UITableViewCell() }
            let pl = displayedPlaylists[indexPath.row]
            let cell = tableView.dequeueReusableCell(withIdentifier: PlaylistRowCell.reuseId, for: indexPath) as! PlaylistRowCell
            cell.configure(with: pl) { [weak self] in
                self?.presentPlaylistCoverOptions(for: pl)
            }
            return cell

        case .artists:
            guard indexPath.row < displayedArtists.count else { return UITableViewCell() }
            let artistName = displayedArtists[indexPath.row]
            let cell = tableView.dequeueReusableCell(withIdentifier: ArtistLibraryRowCell.reuseId, for: indexPath) as! ArtistLibraryRowCell
            cell.configure(artistName: artistName)
            return cell
        }
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)

        if isMultiSelectMode && supportsMultiSelect {
            guard indexPath.row < displayedSongs.count else { return }
            let song = displayedSongs[indexPath.row]
            FreqaHaptics.select()
            if selectedSongIds.contains(song.id) {
                selectedSongIds.remove(song.id)
            } else {
                selectedSongIds.insert(song.id)
            }
            updateMultiSelectChrome()
            tableView.reloadRows(at: [indexPath], with: .none)
            return
        }

        FreqaHaptics.light()
        switch activeTab {
        case .liked:
            guard indexPath.row < displayedSongs.count else { return }
            HiddenPlayerManager.shared.play(song: displayedSongs[indexPath.row], inQueue: displayedSongs, contextName: "Liked Songs")
        case .playlists:
            guard indexPath.row < displayedPlaylists.count else { return }
            let detailVC = PlaylistDetailViewController()
            detailVC.playlist = displayedPlaylists[indexPath.row]
            navigationController?.pushViewController(detailVC, animated: true)
        case .offlinePlaylists:
            guard indexPath.row < displayedPlaylists.count else { return }
            let detailVC = PlaylistDetailViewController()
            detailVC.playlist = displayedPlaylists[indexPath.row]
            detailVC.offlineOnlyMode = true
            navigationController?.pushViewController(detailVC, animated: true)
        case .downloads:
            guard indexPath.row < displayedSongs.count else { return }
            HiddenPlayerManager.shared.play(song: displayedSongs[indexPath.row], inQueue: displayedSongs, contextName: "Offline Downloads")
        case .local:
            guard indexPath.row < displayedSongs.count else { return }
            HiddenPlayerManager.shared.play(song: displayedSongs[indexPath.row], inQueue: displayedSongs, contextName: "Local Files")
        case .artists:
            guard indexPath.row < displayedArtists.count else { return }
            let artistVC = ArtistViewController(artistName: displayedArtists[indexPath.row])
            navigationController?.pushViewController(artistVC, animated: true)
        }
    }

    func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        return !isMultiSelectMode
    }

    func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        guard editingStyle == .delete else { return }
        switch activeTab {
        case .liked:
            guard indexPath.row < displayedSongs.count else { return }
            LibraryStore.shared.toggleLike(displayedSongs[indexPath.row])
        case .playlists, .offlinePlaylists:
            guard indexPath.row < displayedPlaylists.count, displayedPlaylists[indexPath.row].isLocal else { return }
            LibraryStore.shared.deletePlaylist(id: displayedPlaylists[indexPath.row].id)
        case .downloads:
            guard indexPath.row < displayedSongs.count else { return }
            DownloadManager.shared.deleteDownload(for: displayedSongs[indexPath.row])
            reloadAllData()
        case .local:
            guard indexPath.row < displayedSongs.count else { return }
            LibraryStore.shared.deleteLocalImportedSong(displayedSongs[indexPath.row])
        case .artists:
            guard indexPath.row < displayedArtists.count else { return }
            LibraryStore.shared.toggleFollowArtist(displayedArtists[indexPath.row])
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
        if playlist.subtitle.hasPrefix("Offline") {
            subtitleLabel.text = playlist.subtitle
            subtitleLabel.textColor = FreqaTheme.accent
        } else {
            subtitleLabel.text = playlist.isLocal ? "Playlist • \(playlist.songs.count) tracks" : playlist.subtitle
            subtitleLabel.textColor = FreqaTheme.textSecondary
        }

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

// MARK: - Editorial Spotify-Style Playlist Detail Hero Screen (Full-Bleed Top Gradient + Offline Filter + Multi-Select)

class PlaylistDetailViewController: UIViewController, UITableViewDelegate, UITableViewDataSource, PHPickerViewControllerDelegate {
    var playlist: Playlist?
    var offlineOnlyMode: Bool = false
    private var originalSongs: [Song] = []
    var songs: [Song] = []
    private var sortOption: LibrarySortOption = .recent
    let tableView = UITableView()

    // Multi-Select inside Playlist
    private var isMultiSelectMode = false
    private var selectedSongIds = Set<String>()
    private let bulkBar = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterialDark))
    private let bulkSelectAllBtn = UIButton(type: .system)
    private let bulkPlaylistBtn = UIButton(type: .system)
    private let bulkDownloadBtn = UIButton(type: .system)
    private let bulkQueueBtn = UIButton(type: .system)

    private let heroBackdropView = UIView()
    private let heroWashLayer = CAGradientLayer()
    private var heroBackdropTopConstraint: NSLayoutConstraint!
    private let headerCoverImageView = UIImageView()
    private let headerTitleLabel = UILabel()
    private let headerCountLabel = UILabel()
    private let downloadButton = UIButton(type: .system)
    private let offlineToggleButton = UIButton(type: .system)
    private let playFabButton = UIButton(type: .system)

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.title = ""
        view.backgroundColor = FreqaTheme.canvas
        navigationItem.largeTitleDisplayMode = .never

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
        setupPlaylistBulkBar()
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
        let selectBtn = UIBarButtonItem(title: isMultiSelectMode ? "Done" : "Select", style: .plain, target: self, action: #selector(togglePlaylistMultiSelect))
        selectBtn.tintColor = isMultiSelectMode ? FreqaTheme.accent : FreqaTheme.textPrimary
        items.append(selectBtn)

        let sortBtn = UIBarButtonItem(image: UIImage(systemName: "arrow.up.arrow.down"), style: .plain, target: self, action: #selector(sortPlaylistTapped))
        items.append(sortBtn)

        if playlist?.isLocal == true && !isMultiSelectMode {
            let editBtn = UIBarButtonItem(title: tableView.isEditing ? "Done" : "Edit", style: .plain, target: self, action: #selector(toggleEditMode))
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
            pop.barButtonItem = navigationItem.rightBarButtonItems?.last
        }
        present(sheet, animated: true)
    }

    private func applySort() {
        let base: [Song]
        if offlineOnlyMode {
            base = originalSongs.filter { DownloadManager.shared.isSongDownloaded($0.id) || $0.isLocalImport }
        } else {
            base = originalSongs
        }
        songs = LibraryStore.shared.sortSongs(base, by: sortOption)
        let source = playlist?.isLocal == true ? "Custom Playlist" : "YouTube Music"
        let offlineTag = offlineOnlyMode ? " • Offline Only" : ""
        headerCountLabel.text = "\(source)\(offlineTag) • \(songs.count) tracks"
        updateOfflineToggleAppearance()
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

        downloadButton.translatesAutoresizingMaskIntoConstraints = false
        downloadButton.addTarget(self, action: #selector(downloadAllTapped), for: .touchUpInside)
        header.addSubview(downloadButton)

        offlineToggleButton.translatesAutoresizingMaskIntoConstraints = false
        offlineToggleButton.titleLabel?.font = FreqaType.caption(12)
        offlineToggleButton.layer.cornerRadius = 13
        offlineToggleButton.contentEdgeInsets = UIEdgeInsets(top: 4, left: 10, bottom: 4, right: 10)
        offlineToggleButton.addTarget(self, action: #selector(toggleOfflineFilter), for: .touchUpInside)
        header.addSubview(offlineToggleButton)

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

            offlineToggleButton.centerYAnchor.constraint(equalTo: downloadButton.centerYAnchor),
            offlineToggleButton.leadingAnchor.constraint(equalTo: downloadButton.trailingAnchor, constant: 10),
            offlineToggleButton.heightAnchor.constraint(equalToConstant: 28),

            playFabButton.centerYAnchor.constraint(equalTo: downloadButton.centerYAnchor),
            playFabButton.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -16),
            playFabButton.widthAnchor.constraint(equalToConstant: 52),
            playFabButton.heightAnchor.constraint(equalToConstant: 52),

            shuffleBtn.centerYAnchor.constraint(equalTo: playFabButton.centerYAnchor),
            shuffleBtn.trailingAnchor.constraint(equalTo: playFabButton.leadingAnchor, constant: -14),
            shuffleBtn.widthAnchor.constraint(equalToConstant: 38),
            shuffleBtn.heightAnchor.constraint(equalToConstant: 38)
        ])

        updateOfflineToggleAppearance()
        refreshHeaderCover()
        updateDownloadButtonState()

        tableView.frame = view.bounds
        tableView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        tableView.delegate = self
        tableView.dataSource = self
        tableView.register(SongRowCell.self, forCellReuseIdentifier: SongRowCell.reuseId)
        tableView.rowHeight = 64
        tableView.tableHeaderView = header
        FreqaTheme.configureTableView(tableView, bottomInset: 150)
        view.addSubview(tableView)
    }

    private func setupPlaylistBulkBar() {
        bulkBar.translatesAutoresizingMaskIntoConstraints = false
        bulkBar.layer.cornerRadius = 18
        bulkBar.layer.cornerCurve = .continuous
        bulkBar.layer.borderWidth = 0.5
        bulkBar.layer.borderColor = UIColor.white.withAlphaComponent(0.16).cgColor
        bulkBar.clipsToBounds = true
        bulkBar.isHidden = true
        bulkBar.alpha = 0
        view.addSubview(bulkBar)

        let cfg = UIImage.SymbolConfiguration(pointSize: 13, weight: .bold)
        func style(_ btn: UIButton, icon: String, title: String, tint: UIColor, action: Selector) {
            btn.setImage(UIImage(systemName: icon, withConfiguration: cfg), for: .normal)
            btn.setTitle(" \(title)", for: .normal)
            btn.tintColor = tint
            btn.setTitleColor(tint, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 12, weight: .bold)
            btn.titleLabel?.adjustsFontSizeToFitWidth = true
            btn.titleLabel?.minimumScaleFactor = 0.76
            btn.addTarget(self, action: action, for: .touchUpInside)
        }

        style(bulkSelectAllBtn, icon: "checkmark.circle", title: "All", tint: FreqaTheme.accent, action: #selector(playlistSelectAllTapped))
        style(bulkPlaylistBtn, icon: "plus.rectangle.on.folder", title: "Playlist", tint: .white, action: #selector(playlistBulkAddTapped))
        style(bulkDownloadBtn, icon: "arrow.down.circle", title: "Download", tint: FreqaTheme.accent, action: #selector(playlistBulkDownloadTapped))
        style(bulkQueueBtn, icon: "text.badge.plus", title: "Queue", tint: .white, action: #selector(playlistBulkQueueTapped))

        let stack = UIStackView(arrangedSubviews: [bulkSelectAllBtn, bulkPlaylistBtn, bulkDownloadBtn, bulkQueueBtn])
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .horizontal
        stack.distribution = .fillEqually
        stack.spacing = 4
        bulkBar.contentView.addSubview(stack)

        NSLayoutConstraint.activate([
            bulkBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            bulkBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            bulkBar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -74),
            bulkBar.heightAnchor.constraint(equalToConstant: 56),

            stack.topAnchor.constraint(equalTo: bulkBar.contentView.topAnchor, constant: 6),
            stack.bottomAnchor.constraint(equalTo: bulkBar.contentView.bottomAnchor, constant: -6),
            stack.leadingAnchor.constraint(equalTo: bulkBar.contentView.leadingAnchor, constant: 6),
            stack.trailingAnchor.constraint(equalTo: bulkBar.contentView.trailingAnchor, constant: -6)
        ])
    }

    @objc private func togglePlaylistMultiSelect() {
        FreqaHaptics.select()
        isMultiSelectMode.toggle()
        selectedSongIds.removeAll()
        if isMultiSelectMode && tableView.isEditing {
            tableView.setEditing(false, animated: true)
        }
        setupNavActions()
        updatePlaylistBulkChrome()
        tableView.reloadData()
    }

    @objc private func playlistSelectAllTapped() {
        FreqaHaptics.select()
        if selectedSongIds.count == songs.count && !songs.isEmpty {
            selectedSongIds.removeAll()
        } else {
            selectedSongIds = Set(songs.map { $0.id })
        }
        updatePlaylistBulkChrome()
        tableView.reloadData()
    }

    private func updatePlaylistBulkChrome() {
        let allSelected = !songs.isEmpty && selectedSongIds.count == songs.count
        bulkSelectAllBtn.setTitle(allSelected ? " None" : " All", for: .normal)
        let hasAny = !selectedSongIds.isEmpty
        [bulkPlaylistBtn, bulkDownloadBtn, bulkQueueBtn].forEach {
            $0.isEnabled = hasAny
            $0.alpha = hasAny ? 1.0 : 0.40
        }
        if isMultiSelectMode {
            if bulkBar.isHidden {
                bulkBar.isHidden = false
                bulkBar.transform = CGAffineTransform(translationX: 0, y: 24)
                FreqaSpring.snappy {
                    self.bulkBar.alpha = 1.0
                    self.bulkBar.transform = .identity
                }
            }
        } else if !bulkBar.isHidden {
            FreqaSpring.snappy({
                self.bulkBar.alpha = 0
                self.bulkBar.transform = CGAffineTransform(translationX: 0, y: 20)
            }) { _ in
                self.bulkBar.isHidden = true
            }
        }
    }

    @objc private func playlistBulkAddTapped() {
        let picked = songs.filter { selectedSongIds.contains($0.id) }
        guard !picked.isEmpty else { return }
        FreqaHaptics.light()
        SongContextMenu.presentBulkPlaylistPicker(for: picked, from: self) { [weak self] in
            self?.isMultiSelectMode = false
            self?.selectedSongIds.removeAll()
            self?.setupNavActions()
            self?.updatePlaylistBulkChrome()
            self?.tableView.reloadData()
        }
    }

    @objc private func playlistBulkDownloadTapped() {
        let picked = songs.filter { selectedSongIds.contains($0.id) }
        guard !picked.isEmpty else { return }
        FreqaHaptics.light()
        DownloadManager.shared.requestDownloadPlaylist(picked, from: self, sourceView: bulkDownloadBtn)
        togglePlaylistMultiSelect()
    }

    @objc private func playlistBulkQueueTapped() {
        let picked = songs.filter { selectedSongIds.contains($0.id) }
        guard !picked.isEmpty else { return }
        FreqaHaptics.light()
        for s in picked { HiddenPlayerManager.shared.addToQueue(s) }
        SongContextMenu.showToast("Added \(picked.count) tracks to queue", in: self)
        togglePlaylistMultiSelect()
    }

    @objc private func toggleOfflineFilter() {
        FreqaHaptics.select()
        offlineOnlyMode.toggle()
        applySort()
    }

    private func updateOfflineToggleAppearance() {
        offlineToggleButton.setTitle(offlineOnlyMode ? "Offline Only ✓" : "Offline Only", for: .normal)
        offlineToggleButton.backgroundColor = offlineOnlyMode ? FreqaTheme.accent : FreqaTheme.surfaceElevated.withAlphaComponent(0.75)
        offlineToggleButton.setTitleColor(offlineOnlyMode ? .black : FreqaTheme.textPrimary, for: .normal)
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
            HiddenPlayerManager.shared.prefetchStreamURLs(for: Array(self.songs.prefix(2)))
            return
        }

        // Instant offline-first load from cached tracks on disk!
        let cached = LibraryStore.shared.cachedTracks(forPlaylistId: pl.id)
        if !cached.isEmpty {
            self.originalSongs = cached
            self.applySort()
        } else if !pl.songs.isEmpty {
            self.originalSongs = pl.songs
            self.applySort()
        }

        YouTubeManager.shared.fetchPlaylistSongs(browseId: pl.id) { [weak self] fetched in
            guard let self = self, !fetched.isEmpty else { return }
            LibraryStore.shared.cacheTracks(fetched, forPlaylistId: pl.id)
            self.originalSongs = fetched
            self.applySort()
            HiddenPlayerManager.shared.prefetchStreamURLs(for: Array(self.songs.prefix(2)))
        }
    }

    @objc private func reloadTable() {
        updateDownloadButtonState()
        if offlineOnlyMode {
            applySort()
        } else {
            tableView.reloadData()
        }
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
        setupNavActions()
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return songs.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard indexPath.row < songs.count else { return UITableViewCell() }
        let cell = tableView.dequeueReusableCell(withIdentifier: SongRowCell.reuseId, for: indexPath) as! SongRowCell
        let song = songs[indexPath.row]
        let isNowPlaying = HiddenPlayerManager.shared.currentSong?.id == song.id
        cell.configure(
            with: song,
            isNowPlaying: isNowPlaying,
            isMultiSelectMode: isMultiSelectMode,
            isMultiSelected: selectedSongIds.contains(song.id)
        ) { [weak self] in
            guard let self = self else { return }
            SongContextMenu.presentSongOptions(for: song, from: self)
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.row < songs.count else { return }
        let song = songs[indexPath.row]
        if isMultiSelectMode {
            FreqaHaptics.select()
            if selectedSongIds.contains(song.id) {
                selectedSongIds.remove(song.id)
            } else {
                selectedSongIds.insert(song.id)
            }
            updatePlaylistBulkChrome()
            tableView.reloadRows(at: [indexPath], with: .none)
            return
        }
        FreqaHaptics.light()
        HiddenPlayerManager.shared.play(song: song, inQueue: songs, contextName: playlist?.title ?? "Playlist")
    }

    func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        return !isMultiSelectMode && playlist?.isLocal == true && sortOption == .recent && !offlineOnlyMode
    }

    func tableView(_ tableView: UITableView, canMoveRowAt indexPath: IndexPath) -> Bool {
        return !isMultiSelectMode && playlist?.isLocal == true && sortOption == .recent && !offlineOnlyMode
    }

    func tableView(_ tableView: UITableView, moveRowAt sourceIndexPath: IndexPath, to destinationIndexPath: IndexPath) {
        guard let pl = playlist, pl.isLocal, sortOption == .recent, !offlineOnlyMode else { return }
        LibraryStore.shared.moveSong(inPlaylist: pl.id, from: sourceIndexPath.row, to: destinationIndexPath.row)
        let moved = originalSongs.remove(at: sourceIndexPath.row)
        originalSongs.insert(moved, at: destinationIndexPath.row)
        songs = originalSongs
    }

    func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        guard let pl = playlist, pl.isLocal, sortOption == .recent, !offlineOnlyMode, editingStyle == .delete else { return }
        LibraryStore.shared.removeSong(at: indexPath.row, fromPlaylist: pl.id)
    }
}
