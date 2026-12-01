import UIKit

/// Dedicated Spotify-style Search & Browse Tab:
/// Colorful Genre/Mood cards, Recent Searches history, and instant Song/Playlist results.
class SearchViewController: UIViewController, UISearchBarDelegate, UICollectionViewDelegate, UICollectionViewDataSource, UITableViewDelegate, UITableViewDataSource {

    private let searchController = UISearchController(searchResultsController: nil)
    private let filterSegment = UISegmentedControl(items: ["Songs", "Playlists"])
    private var browseCollectionView: UICollectionView!
    private let resultsTableView = UITableView(frame: .zero, style: .plain)
    private let spinner = UIActivityIndicatorView(style: .medium)

    private var songResults: [Song] = []
    private var playlistResults: [Playlist] = []
    private var isShowingSearchResults = false

    private let categories: [BrowseCategory] = [
        BrowseCategory(title: "Pop Hits", query: "Top Pop Hits", colorHex: "E13300", iconName: "sparkles"),
        BrowseCategory(title: "Turkish Hits", query: "Türkçe Pop & Rap Hitleri", colorHex: "E8115B", iconName: "flame.fill"),
        BrowseCategory(title: "Rock", query: "Best Rock Anthems", colorHex: "BA5D07", iconName: "guitars.fill"),
        BrowseCategory(title: "Hip-Hop", query: "Hip Hop & Rap Hits", colorHex: "8D67AB", iconName: "mic.fill"),
        BrowseCategory(title: "Electronic", query: "Electronic Dance EDM", colorHex: "1E3264", iconName: "waveform.path.ecg"),
        BrowseCategory(title: "Chill & Lo-Fi", query: "Lofi Chill Beats", colorHex: "0D73EC", iconName: "moon.stars.fill"),
        BrowseCategory(title: "Workout", query: "Gym Workout Motivation Music", colorHex: "148A08", iconName: "bolt.fill"),
        BrowseCategory(title: "Focus", query: "Deep Focus Study Music", colorHex: "503750", iconName: "brain.head.profile"),
        BrowseCategory(title: "Indie", query: "Indie Alternative Essentials", colorHex: "AF2896", iconName: "headphones"),
        BrowseCategory(title: "Metal", query: "Modern Metal & Hard Rock", colorHex: "477D95", iconName: "speaker.wave.3.fill"),
        BrowseCategory(title: "Jazz", query: "Smooth Jazz Classics", colorHex: "D84000", iconName: "music.quarternote.3"),
        BrowseCategory(title: "R&B & Soul", query: "R&B Soul Hits", colorHex: "DC148C", iconName: "heart.fill")
    ]

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Search"
        view.backgroundColor = .systemBackground
        navigationController?.navigationBar.prefersLargeTitles = true

        setupSearchController()
        setupBrowseGrid()
        setupResultsTable()
    }

    private func setupSearchController() {
        searchController.searchBar.placeholder = "What do you want to listen to?"
        searchController.searchBar.delegate = self
        searchController.obscuresBackgroundDuringPresentation = false
        navigationItem.searchController = searchController
        navigationItem.hidesSearchBarWhenScrolling = false
    }

    private func setupBrowseGrid() {
        let layout = UICollectionViewCompositionalLayout { _, _ in
            let itemSize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(0.5), heightDimension: .absolute(96))
            let item = NSCollectionLayoutItem(layoutSize: itemSize)
            item.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 6)

            let groupSize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0), heightDimension: .absolute(96))
            let group = NSCollectionLayoutGroup.horizontal(layoutSize: groupSize, subitems: [item, item])

            let section = NSCollectionLayoutSection(group: group)
            section.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 10, bottom: 90, trailing: 10)
            return section
        }

        browseCollectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        browseCollectionView.translatesAutoresizingMaskIntoConstraints = false
        browseCollectionView.backgroundColor = .clear
        browseCollectionView.delegate = self
        browseCollectionView.dataSource = self
        browseCollectionView.register(BrowseCategoryCell.self, forCellWithReuseIdentifier: "BrowseCategoryCell")
        view.addSubview(browseCollectionView)

        NSLayoutConstraint.activate([
            browseCollectionView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            browseCollectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            browseCollectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            browseCollectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    private func setupResultsTable() {
        filterSegment.translatesAutoresizingMaskIntoConstraints = false
        filterSegment.selectedSegmentIndex = 0
        filterSegment.isHidden = true
        filterSegment.addTarget(self, action: #selector(filterChanged), for: .valueChanged)
        view.addSubview(filterSegment)

        resultsTableView.translatesAutoresizingMaskIntoConstraints = false
        resultsTableView.isHidden = true
        resultsTableView.delegate = self
        resultsTableView.dataSource = self
        resultsTableView.register(SongRowCell.self, forCellReuseIdentifier: SongRowCell.reuseId)
        resultsTableView.rowHeight = 64
        resultsTableView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 90, right: 0)
        view.addSubview(resultsTableView)

        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.hidesWhenStopped = true
        view.addSubview(spinner)

        NSLayoutConstraint.activate([
            filterSegment.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            filterSegment.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            filterSegment.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),

            resultsTableView.topAnchor.constraint(equalTo: filterSegment.bottomAnchor, constant: 8),
            resultsTableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            resultsTableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            resultsTableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])
    }

    @objc private func filterChanged() {
        resultsTableView.reloadData()
    }

    private func performSearch(query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        LibraryStore.shared.addRecentSearch(trimmed)

        isShowingSearchResults = true
        browseCollectionView.isHidden = true
        filterSegment.isHidden = false
        resultsTableView.isHidden = false
        spinner.startAnimating()

        YouTubeManager.shared.searchAll(query: trimmed) { [weak self] songs, playlists in
            self?.spinner.stopAnimating()
            self?.songResults = songs
            self?.playlistResults = playlists
            self?.resultsTableView.reloadData()
            HiddenPlayerManager.shared.prefetchStreamURLs(for: Array(songs.prefix(3)))
        }
    }

    // MARK: - UISearchBarDelegate
    func searchBarTextDidBeginEditing(_ searchBar: UISearchBar) {
        if !isShowingSearchResults && !LibraryStore.shared.recentSearches.isEmpty {
            browseCollectionView.isHidden = true
            filterSegment.isHidden = true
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
        filterSegment.isHidden = true
        resultsTableView.isHidden = true
    }

    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        if searchText.isEmpty {
            isShowingSearchResults = false
            if LibraryStore.shared.recentSearches.isEmpty {
                browseCollectionView.isHidden = false
                filterSegment.isHidden = true
                resultsTableView.isHidden = true
            } else {
                browseCollectionView.isHidden = true
                filterSegment.isHidden = true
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

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        let cat = categories[indexPath.item]
        searchController.searchBar.text = cat.title
        performSearch(query: cat.query)
    }

    // MARK: - Results & Recent Searches Table
    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        if !isShowingSearchResults {
            return LibraryStore.shared.recentSearches.isEmpty ? nil : "Recent Searches"
        }
        return nil
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if !isShowingSearchResults {
            return LibraryStore.shared.recentSearches.count
        }
        return filterSegment.selectedSegmentIndex == 0 ? songResults.count : playlistResults.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if !isShowingSearchResults {
            let cell = tableView.dequeueReusableCell(withIdentifier: "RecentSearchCell") ?? UITableViewCell(style: .default, reuseIdentifier: "RecentSearchCell")
            cell.textLabel?.text = LibraryStore.shared.recentSearches[indexPath.row]
            cell.imageView?.image = UIImage(systemName: "clock.arrow.circlepath")
            cell.imageView?.tintColor = .secondaryLabel
            cell.accessoryType = .disclosureIndicator
            return cell
        }

        let cell = tableView.dequeueReusableCell(withIdentifier: "SearchResultCell") ?? UITableViewCell(style: .subtitle, reuseIdentifier: "SearchResultCell")
        if filterSegment.selectedSegmentIndex == 0 {
            let song = songResults[indexPath.row]
            let rowCell = tableView.dequeueReusableCell(withIdentifier: SongRowCell.reuseId, for: indexPath) as! SongRowCell
            rowCell.configure(with: song, isNowPlaying: HiddenPlayerManager.shared.currentSong?.id == song.id) { [weak self] in
                guard let self = self else { return }
                SongContextMenu.presentSongOptions(for: song, from: self)
            }
            return rowCell
        } else {
            let pl = playlistResults[indexPath.row]
            cell.textLabel?.text = pl.title
            cell.textLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
            cell.detailTextLabel?.text = pl.subtitle
            cell.detailTextLabel?.textColor = .secondaryLabel
            cell.imageView?.image = UIImage(systemName: "music.note.list")
            cell.imageView?.tintColor = .spotifyGreen
            cell.accessoryType = .disclosureIndicator
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if !isShowingSearchResults {
            let query = LibraryStore.shared.recentSearches[indexPath.row]
            searchController.searchBar.text = query
            performSearch(query: query)
            return
        }

        if filterSegment.selectedSegmentIndex == 0 {
            let song = songResults[indexPath.row]
            HiddenPlayerManager.shared.play(song: song, inQueue: songResults, contextName: "Search Results")
        } else {
            let pl = playlistResults[indexPath.row]
            let detailVC = PlaylistDetailViewController()
            detailVC.playlist = pl
            navigationController?.pushViewController(detailVC, animated: true)
        }
    }

    func tableView(_ tableView: UITableView, accessoryButtonTappedForRowWith indexPath: IndexPath) {
        guard isShowingSearchResults && filterSegment.selectedSegmentIndex == 0 else { return }
        SongContextMenu.presentSongOptions(for: songResults[indexPath.row], from: self)
    }

    func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        if !isShowingSearchResults && editingStyle == .delete {
            LibraryStore.shared.removeRecentSearch(at: indexPath.row)
            tableView.reloadData()
        }
    }
}

class BrowseCategoryCell: UICollectionViewCell {
    private let titleLabel = UILabel()
    private let iconView = UIImageView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.layer.cornerRadius = 12
        contentView.layer.cornerCurve = .continuous
        contentView.clipsToBounds = true

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = .systemFont(ofSize: 16, weight: .heavy)
        titleLabel.textColor = .white
        titleLabel.numberOfLines = 2
        contentView.addSubview(titleLabel)

        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.tintColor = UIColor.white.withAlphaComponent(0.28)
        iconView.contentMode = .scaleAspectFit
        iconView.transform = CGAffineTransform(rotationAngle: 0.25)
        contentView.addSubview(iconView)

        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12),
            titleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 12),
            titleLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -42),

            iconView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -8),
            iconView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -6),
            iconView.widthAnchor.constraint(equalToConstant: 44),
            iconView.heightAnchor.constraint(equalToConstant: 44)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(with category: BrowseCategory) {
        contentView.backgroundColor = UIColor(hex: category.colorHex)
        titleLabel.text = category.title
        iconView.image = UIImage(systemName: category.iconName)
    }
}
