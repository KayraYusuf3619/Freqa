import UIKit

/// Flagship Search & Browse Tab:
/// Curated gradient genre cards with angled visual badges, pill-filtered results, and clean Recent Searches.
class SearchViewController: UIViewController, UISearchBarDelegate, UICollectionViewDelegate, UICollectionViewDataSource, UITableViewDelegate, UITableViewDataSource {

    private let searchController = UISearchController(searchResultsController: nil)
    private let filterPillBar = FreqaPillBar(items: ["Songs", "Playlists"], horizontalInset: 16)
    private var browseCollectionView: UICollectionView!
    private let resultsTableView = UITableView(frame: .zero, style: .plain)
    private let spinner = UIActivityIndicatorView(style: .medium)

    private var songResults: [Song] = []
    private var playlistResults: [Playlist] = []
    private var isShowingSearchResults = false
    private var activeResultTab: Int = 0

    private let categories: [BrowseCategory] = [
        BrowseCategory(title: "Pop Hits", query: "Top Pop Hits", colorHex: "E13300", iconName: "sparkles"),
        BrowseCategory(title: "Turkish Hits", query: "Türkçe Pop & Rap Hitleri", colorHex: "E8115B", iconName: "flame.fill"),
        BrowseCategory(title: "Rock", query: "Best Rock Anthems", colorHex: "BA5D07", iconName: "guitars.fill"),
        BrowseCategory(title: "Hip-Hop", query: "Hip Hop & Rap Hits", colorHex: "7B4EA3", iconName: "mic.fill"),
        BrowseCategory(title: "Electronic", query: "Electronic Dance EDM", colorHex: "1E3264", iconName: "waveform.path.ecg"),
        BrowseCategory(title: "Chill & Lo-Fi", query: "Lofi Chill Beats", colorHex: "0D73EC", iconName: "moon.stars.fill"),
        BrowseCategory(title: "Workout", query: "Gym Workout Motivation Music", colorHex: "148A08", iconName: "bolt.fill"),
        BrowseCategory(title: "Focus", query: "Deep Focus Study Music", colorHex: "503750", iconName: "brain.head.profile"),
        BrowseCategory(title: "Indie", query: "Indie Alternative Essentials", colorHex: "AF2896", iconName: "headphones"),
        BrowseCategory(title: "Metal", query: "Modern Metal & Hard Rock", colorHex: "3E6B80", iconName: "speaker.wave.3.fill"),
        BrowseCategory(title: "Jazz", query: "Smooth Jazz Classics", colorHex: "C84B00", iconName: "music.quarternote.3"),
        BrowseCategory(title: "R&B & Soul", query: "R&B Soul Hits", colorHex: "C81D77", iconName: "heart.fill")
    ]

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Search"
        view.backgroundColor = FreqaTheme.canvas
        navigationController?.navigationBar.prefersLargeTitles = true

        setupSearchController()
        setupBrowseGrid()
        setupResultsTable()
    }

    private func setupSearchController() {
        searchController.searchBar.placeholder = "What do you want to listen to?"
        searchController.searchBar.delegate = self
        searchController.searchBar.tintColor = FreqaTheme.accent
        searchController.obscuresBackgroundDuringPresentation = false
        navigationItem.searchController = searchController
        navigationItem.hidesSearchBarWhenScrolling = false
    }

    private func setupBrowseGrid() {
        let layout = UICollectionViewCompositionalLayout { _, _ in
            let headerSize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0), heightDimension: .estimated(36))
            let header = NSCollectionLayoutBoundarySupplementaryItem(layoutSize: headerSize, elementKind: UICollectionView.elementKindSectionHeader, alignment: .top)

            let itemSize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(0.5), heightDimension: .absolute(104))
            let item = NSCollectionLayoutItem(layoutSize: itemSize)
            item.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 6)

            let groupSize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0), heightDimension: .absolute(104))
            let group = NSCollectionLayoutGroup.horizontal(layoutSize: groupSize, subitem: item, count: 2)

            let section = NSCollectionLayoutSection(group: group)
            section.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 10, bottom: 112, trailing: 10)
            section.boundarySupplementaryItems = [header]
            return section
        }

        browseCollectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        browseCollectionView.translatesAutoresizingMaskIntoConstraints = false
        browseCollectionView.backgroundColor = .clear
        browseCollectionView.showsVerticalScrollIndicator = false
        browseCollectionView.delegate = self
        browseCollectionView.dataSource = self
        browseCollectionView.register(BrowseCategoryCell.self, forCellWithReuseIdentifier: "BrowseCategoryCell")
        browseCollectionView.register(SectionHeaderView.self, forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader, withReuseIdentifier: "BrowseHeader")
        view.addSubview(browseCollectionView)

        NSLayoutConstraint.activate([
            browseCollectionView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            browseCollectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            browseCollectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            browseCollectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    private func setupResultsTable() {
        filterPillBar.translatesAutoresizingMaskIntoConstraints = false
        filterPillBar.isHidden = true
        filterPillBar.onSelectionChanged = { [weak self] idx in
            self?.activeResultTab = idx
            self?.resultsTableView.reloadData()
        }
        view.addSubview(filterPillBar)

        resultsTableView.translatesAutoresizingMaskIntoConstraints = false
        resultsTableView.isHidden = true
        resultsTableView.delegate = self
        resultsTableView.dataSource = self
        resultsTableView.register(SongRowCell.self, forCellReuseIdentifier: SongRowCell.reuseId)
        resultsTableView.register(SearchPlaylistCell.self, forCellReuseIdentifier: SearchPlaylistCell.reuseId)
        resultsTableView.rowHeight = 66
        FreqaTheme.configureTableView(resultsTableView, bottomInset: 112)
        view.addSubview(resultsTableView)

        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.color = FreqaTheme.accent
        spinner.hidesWhenStopped = true
        view.addSubview(spinner)

        NSLayoutConstraint.activate([
            filterPillBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 6),
            filterPillBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            filterPillBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            filterPillBar.heightAnchor.constraint(equalToConstant: 38),

            resultsTableView.topAnchor.constraint(equalTo: filterPillBar.bottomAnchor, constant: 8),
            resultsTableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            resultsTableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            resultsTableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])
    }

    private func performSearch(query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        LibraryStore.shared.addRecentSearch(trimmed)

        isShowingSearchResults = true
        browseCollectionView.isHidden = true
        filterPillBar.isHidden = false
        resultsTableView.isHidden = false
        resultsTableView.backgroundView = nil
        spinner.startAnimating()

        YouTubeManager.shared.searchAll(query: trimmed) { [weak self] songs, playlists in
            guard let self = self else { return }
            self.spinner.stopAnimating()
            self.songResults = songs
            self.playlistResults = playlists
            self.resultsTableView.reloadData()
            HiddenPlayerManager.shared.prefetchStreamURLs(for: Array(songs.prefix(3)))
        }
    }

    // MARK: - UISearchBarDelegate
    func searchBarTextDidBeginEditing(_ searchBar: UISearchBar) {
        if !isShowingSearchResults && !LibraryStore.shared.recentSearches.isEmpty {
            browseCollectionView.isHidden = true
            filterPillBar.isHidden = true
            resultsTableView.isHidden = false
            resultsTableView.reloadData()
        }
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        guard let q = searchBar.text, !q.isEmpty else { return }
        searchBar.resignFirstResponder()
        performSearch(query: q)
    }

    func searchBarCancelButtonClicked(_ searchBar: UISearchBar) {
        isShowingSearchResults = false
        songResults.removeAll()
        playlistResults.removeAll()
        browseCollectionView.isHidden = false
        filterPillBar.isHidden = true
        resultsTableView.isHidden = true
    }

    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        if searchText.isEmpty {
            isShowingSearchResults = false
            if LibraryStore.shared.recentSearches.isEmpty {
                browseCollectionView.isHidden = false
                filterPillBar.isHidden = true
                resultsTableView.isHidden = true
            } else {
                browseCollectionView.isHidden = true
                filterPillBar.isHidden = true
                resultsTableView.isHidden = false
                resultsTableView.reloadData()
            }
        }
    }

    // MARK: - Browse Grid
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        return categories.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "BrowseCategoryCell", for: indexPath) as! BrowseCategoryCell
        cell.configure(with: categories[indexPath.item])
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, viewForSupplementaryElementOfKind kind: String, at indexPath: IndexPath) -> UICollectionReusableView {
        let header = collectionView.dequeueReusableSupplementaryView(ofKind: kind, withReuseIdentifier: "BrowseHeader", for: indexPath) as! SectionHeaderView
        header.configure(title: "Browse all")
        return header
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        FreqaHaptics.light()
        let cat = categories[indexPath.item]
        searchController.searchBar.text = cat.title
        performSearch(query: cat.query)
    }

    // MARK: - Results & Recent Searches Table
    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        guard !isShowingSearchResults, !LibraryStore.shared.recentSearches.isEmpty else { return nil }
        let header = UIView()
        header.backgroundColor = FreqaTheme.canvas

        let lbl = UILabel()
        lbl.translatesAutoresizingMaskIntoConstraints = false
        lbl.text = "Recent searches"
        lbl.font = FreqaType.sectionTitle(18)
        lbl.textColor = FreqaTheme.textPrimary
        header.addSubview(lbl)

        NSLayoutConstraint.activate([
            lbl.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 16),
            lbl.bottomAnchor.constraint(equalTo: header.bottomAnchor, constant: -6),
            lbl.topAnchor.constraint(equalTo: header.topAnchor, constant: 8)
        ])
        return header
    }

    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        return (!isShowingSearchResults && !LibraryStore.shared.recentSearches.isEmpty) ? 38 : 0
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if !isShowingSearchResults {
            return LibraryStore.shared.recentSearches.count
        }
        return activeResultTab == 0 ? songResults.count : playlistResults.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if !isShowingSearchResults {
            let cell = tableView.dequeueReusableCell(withIdentifier: "RecentSearchCell") ?? UITableViewCell(style: .default, reuseIdentifier: "RecentSearchCell")
            cell.backgroundColor = .clear
            cell.contentView.backgroundColor = .clear
            cell.textLabel?.text = LibraryStore.shared.recentSearches[indexPath.row]
            cell.textLabel?.font = FreqaType.rowTitle(15)
            cell.textLabel?.textColor = FreqaTheme.textPrimary
            cell.imageView?.image = UIImage(systemName: "clock.arrow.circlepath")
            cell.imageView?.tintColor = FreqaTheme.textSecondary
            cell.accessoryType = .disclosureIndicator
            return cell
        }

        if activeResultTab == 0 {
            let song = songResults[indexPath.row]
            let rowCell = tableView.dequeueReusableCell(withIdentifier: SongRowCell.reuseId, for: indexPath) as! SongRowCell
            rowCell.configure(with: song, isNowPlaying: HiddenPlayerManager.shared.currentSong?.id == song.id) { [weak self] in
                guard let self = self else { return }
                SongContextMenu.presentSongOptions(for: song, from: self)
            }
            return rowCell
        } else {
            let pl = playlistResults[indexPath.row]
            let plCell = tableView.dequeueReusableCell(withIdentifier: SearchPlaylistCell.reuseId, for: indexPath) as! SearchPlaylistCell
            plCell.configure(with: pl)
            return plCell
        }
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        FreqaHaptics.light()
        if !isShowingSearchResults {
            let query = LibraryStore.shared.recentSearches[indexPath.row]
            searchController.searchBar.text = query
            performSearch(query: query)
            return
        }

        if activeResultTab == 0 {
            let song = songResults[indexPath.row]
            HiddenPlayerManager.shared.play(song: song, inQueue: songResults, contextName: "Search Results")
        } else {
            let pl = playlistResults[indexPath.row]
            let detailVC = PlaylistDetailViewController()
            detailVC.playlist = pl
            navigationController?.pushViewController(detailVC, animated: true)
        }
    }

    func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        if !isShowingSearchResults && editingStyle == .delete {
            LibraryStore.shared.removeRecentSearch(at: indexPath.row)
            tableView.reloadData()
        }
    }
}

/// Editorial playlist search row with square artwork
private class SearchPlaylistCell: UITableViewCell {
    static let reuseId = "SearchPlaylistCell"
    private let coverView = UIImageView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        contentView.backgroundColor = .clear
        selectionStyle = .none
        accessoryType = .disclosureIndicator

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

        let stack = UIStackView(arrangedSubviews: [titleLabel, subtitleLabel])
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .vertical
        stack.spacing = 3
        contentView.addSubview(stack)

        NSLayoutConstraint.activate([
            coverView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            coverView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            coverView.widthAnchor.constraint(equalToConstant: 48),
            coverView.heightAnchor.constraint(equalToConstant: 48),

            stack.leadingAnchor.constraint(equalTo: coverView.trailingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),
            stack.centerYAnchor.constraint(equalTo: contentView.centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func prepareForReuse() {
        super.prepareForReuse()
        ImageLoader.shared.cancelLoad(for: coverView)
        coverView.image = nil
    }

    func configure(with playlist: Playlist) {
        titleLabel.text = playlist.title
        subtitleLabel.text = playlist.subtitle.isEmpty ? "Playlist" : playlist.subtitle
        if let url = playlist.coverUrl, !url.isEmpty {
            ImageLoader.shared.load(urlString: url, size: 160, into: coverView, placeholder: UIImage(systemName: "music.note.list"))
        } else {
            coverView.contentMode = .center
            coverView.image = UIImage(systemName: "music.note.list")
        }
    }
}

/// Spotify Encore-inspired Browse Genre Card with rich 2-tone gradient & angled floating badge tile
class BrowseCategoryCell: UICollectionViewCell {
    private let bgGradient = CAGradientLayer()
    private let titleLabel = UILabel()
    private let angledTile = UIView()
    private let iconView = UIImageView()

    override var isHighlighted: Bool {
        didSet {
            FreqaSpring.snappy {
                self.contentView.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.95, y: 0.95) : .identity
            }
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.layer.cornerRadius = 8
        contentView.layer.cornerCurve = .continuous
        contentView.clipsToBounds = true

        bgGradient.startPoint = CGPoint(x: 0.0, y: 0.0)
        bgGradient.endPoint = CGPoint(x: 1.0, y: 1.0)
        contentView.layer.insertSublayer(bgGradient, at: 0)

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = .systemFont(ofSize: 16, weight: .heavy)
        titleLabel.textColor = .white
        titleLabel.numberOfLines = 2
        contentView.addSubview(titleLabel)

        angledTile.translatesAutoresizingMaskIntoConstraints = false
        angledTile.backgroundColor = UIColor.black.withAlphaComponent(0.24)
        angledTile.layer.cornerRadius = 8
        angledTile.layer.cornerCurve = .continuous
        angledTile.layer.borderWidth = 0.5
        angledTile.layer.borderColor = UIColor.white.withAlphaComponent(0.22).cgColor
        angledTile.layer.shadowColor = UIColor.black.cgColor
        angledTile.layer.shadowOpacity = 0.35
        angledTile.layer.shadowOffset = CGSize(width: -2, height: 4)
        angledTile.layer.shadowRadius = 8
        angledTile.transform = CGAffineTransform(rotationAngle: 0.36)
        contentView.addSubview(angledTile)

        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.tintColor = UIColor.white.withAlphaComponent(0.92)
        iconView.contentMode = .scaleAspectFit
        angledTile.addSubview(iconView)

        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12),
            titleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 12),
            titleLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -56),

            angledTile.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: 8),
            angledTile.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: 6),
            angledTile.widthAnchor.constraint(equalToConstant: 62),
            angledTile.heightAnchor.constraint(equalToConstant: 62),

            iconView.centerXAnchor.constraint(equalTo: angledTile.centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: angledTile.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 26),
            iconView.heightAnchor.constraint(equalToConstant: 26)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        bgGradient.frame = contentView.bounds
    }

    func configure(with category: BrowseCategory) {
        let base = UIColor(hex: category.colorHex)
        let deeper = base.adjustedHSB(saturationRange: 0.55...0.92, brightnessRange: 0.28...0.48)
        bgGradient.colors = [base.cgColor, deeper.cgColor]
        titleLabel.text = category.title
        let cfg = UIImage.SymbolConfiguration(pointSize: 22, weight: .bold)
        iconView.image = UIImage(systemName: category.iconName, withConfiguration: cfg)
    }
}
