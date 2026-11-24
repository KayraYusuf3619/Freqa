import UIKit

class HomeViewController: UIViewController, UICollectionViewDelegate, UICollectionViewDataSource {
    var collectionView: UICollectionView!
    var feedSections: [HomeFeedSection] = []
    private var remoteSections: [HomeFeedSection] = []
    private let refreshControl = UIRefreshControl()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = greetingTitle()
        view.backgroundColor = .systemBackground
        navigationController?.navigationBar.prefersLargeTitles = true

        let statsBtn = UIBarButtonItem(image: UIImage(systemName: "chart.bar.fill"), style: .plain, target: self, action: #selector(openWrappedStats))
        statsBtn.tintColor = .spotifyGreen
        let togetherBtn = UIBarButtonItem(image: UIImage(systemName: "person.2.wave.2.fill"), style: .plain, target: self, action: #selector(openFreqaTogether))
        togetherBtn.tintColor = .spotifyGreen
        let refreshBtn = UIBarButtonItem(barButtonSystemItem: .refresh, target: self, action: #selector(loadFeed))
        navigationItem.rightBarButtonItems = [refreshBtn, statsBtn, togetherBtn]

        setupCollectionView()
        loadFeed()

        NotificationCenter.default.addObserver(self, selector: #selector(rebuildCombinedSections), name: .libraryUpdated, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(rebuildCombinedSections), name: .likedSongsUpdated, object: nil)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        title = greetingTitle()
        rebuildCombinedSections()
    }

    private func greetingTitle() -> String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return "Good morning"
        case 12..<18: return "Good afternoon"
        default: return "Good evening"
        }
    }

    @objc private func openFreqaTogether() {
        let vc = FreqaTogetherViewController()
        let nav = UINavigationController(rootViewController: vc)
        present(nav, animated: true)
    }

    @objc private func openWrappedStats() {
        let statsVC = StatsViewController()
        navigationController?.pushViewController(statsVC, animated: true)
    }

    private func setupCollectionView() {
        let layout = UICollectionViewCompositionalLayout { _, _ in
            let itemSize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0), heightDimension: .fractionalHeight(1.0))
            let item = NSCollectionLayoutItem(layoutSize: itemSize)
            item.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 6, bottom: 0, trailing: 6)

            let groupSize = NSCollectionLayoutSize(widthDimension: .absolute(132), heightDimension: .absolute(174))
            let group = NSCollectionLayoutGroup.horizontal(layoutSize: groupSize, subitems: [item])

            let section = NSCollectionLayoutSection(group: group)
            section.orthogonalScrollingBehavior = .continuous
            section.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 10, bottom: 16, trailing: 10)

            let headerSize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0), heightDimension: .estimated(30))
            let header = NSCollectionLayoutBoundarySupplementaryItem(layoutSize: headerSize, elementKind: UICollectionView.elementKindSectionHeader, alignment: .top)
            section.boundarySupplementaryItems = [header]

            return section
        }

        collectionView = UICollectionView(frame: view.bounds, collectionViewLayout: layout)
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        collectionView.backgroundColor = .clear
        collectionView.delegate = self
        collectionView.dataSource = self

        refreshControl.tintColor = .spotifyGreen
        refreshControl.addTarget(self, action: #selector(loadFeed), for: .valueChanged)
        collectionView.refreshControl = refreshControl

        collectionView.register(HomeSongCell.self, forCellWithReuseIdentifier: "HomeSongCell")
        collectionView.register(SectionHeaderView.self, forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader, withReuseIdentifier: "SectionHeaderView")

        collectionView.contentInset = UIEdgeInsets(top: 4, left: 0, bottom: 90, right: 0)
        view.addSubview(collectionView)
    }

    @objc private func rebuildCombinedSections() {
        var combined: [HomeFeedSection] = []

        let recent = LibraryStore.shared.recentlyPlayed
        if !recent.isEmpty {
            combined.append(HomeFeedSection(title: "Jump Back In", items: Array(recent.prefix(15))))
        }

        let liked = LibraryStore.shared.likedSongs
        if !liked.isEmpty {
            combined.append(HomeFeedSection(title: "Your Liked Songs", items: Array(liked.prefix(15))))
        }

        combined.append(contentsOf: remoteSections)
        feedSections = combined
        collectionView?.reloadData()
    }

    @objc private func loadFeed() {
        YouTubeManager.shared.fetchHomeFeed { [weak self] sections in
            self?.refreshControl.endRefreshing()
            if sections.isEmpty {
                self?.buildFallbackFeed()
            } else {
                self?.remoteSections = sections
                self?.rebuildCombinedSections()
            }
        }
    }

    private func buildFallbackFeed() {
        let queries = ["Trending Hits", "Three Days Grace & Skillet", "Nirvana & Linkin Park", "Tame Impala Essentials"]
        let group = DispatchGroup()
        var fallbackSections: [HomeFeedSection] = []

        for query in queries {
            group.enter()
            YouTubeManager.shared.searchMusic(query: query) { songs in
                if !songs.isEmpty {
                    fallbackSections.append(HomeFeedSection(title: query, items: songs))
                }
                group.leave()
            }
        }

        group.notify(queue: .main) { [weak self] in
            guard let self = self else { return }
            self.remoteSections = fallbackSections.sorted { a, b in
                (queries.firstIndex(of: a.title) ?? 0) < (queries.firstIndex(of: b.title) ?? 0)
            }
            self.rebuildCombinedSections()
        }
    }

    func numberOfSections(in collectionView: UICollectionView) -> Int {
        return feedSections.count
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        return feedSections[section].items.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "HomeSongCell", for: indexPath) as! HomeSongCell
        let song = feedSections[indexPath.section].items[indexPath.item]
        cell.configure(with: song)
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, viewForSupplementaryElementOfKind kind: String, at indexPath: IndexPath) -> UICollectionReusableView {
        let header = collectionView.dequeueReusableSupplementaryView(ofKind: kind, withReuseIdentifier: "SectionHeaderView", for: indexPath) as! SectionHeaderView
        header.titleLabel.text = feedSections[indexPath.section].title
        return header
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        let section = feedSections[indexPath.section]
        let song = section.items[indexPath.item]
        HiddenPlayerManager.shared.play(song: song, inQueue: section.items, contextName: section.title)
    }

    func collectionView(_ collectionView: UICollectionView, contextMenuConfigurationForItemAt indexPath: IndexPath, point: CGPoint) -> UIContextMenuConfiguration? {
        let song = feedSections[indexPath.section].items[indexPath.item]
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            guard let self = self else { return nil }
            let isLiked = LibraryStore.shared.isLiked(song.id)
            let likeAction = UIAction(title: isLiked ? "Unlike" : "Like Song", image: UIImage(systemName: isLiked ? "heart.slash" : "heart.fill")) { _ in
                LibraryStore.shared.toggleLike(song)
            }
            let playNextAction = UIAction(title: "Play Next", image: UIImage(systemName: "text.insert")) { _ in
                HiddenPlayerManager.shared.playNext(song)
                SongContextMenu.showToast("Playing next", in: self)
            }
            let queueAction = UIAction(title: "Add to Queue", image: UIImage(systemName: "text.badge.plus")) { _ in
                HiddenPlayerManager.shared.addToQueue(song)
                SongContextMenu.showToast("Added to queue", in: self)
            }
            let radioAction = UIAction(title: "Go to Song Radio", image: UIImage(systemName: "dot.radiowaves.left.and.right")) { _ in
                HiddenPlayerManager.shared.startSongRadio(from: song)
            }
            let playlistAction = UIAction(title: "Add to Playlist", image: UIImage(systemName: "plus.rectangle.on.folder")) { _ in
                SongContextMenu.presentPlaylistPicker(for: song, from: self)
            }
            let downloadAction = UIAction(title: DownloadManager.shared.isSongDownloaded(song.id) ? "Remove Download" : "Download", image: UIImage(systemName: "arrow.down.circle")) { _ in
                if DownloadManager.shared.isSongDownloaded(song.id) {
                    DownloadManager.shared.deleteDownload(for: song)
                } else {
                    DownloadManager.shared.download(song: song)
                }
            }
            return UIMenu(title: song.title, children: [likeAction, playNextAction, queueAction, radioAction, playlistAction, downloadAction])
        }
    }
}

class HomeSongCell: UICollectionViewCell {
    let coverImageView = UIImageView()
    let titleLabel = UILabel()
    let artistLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)

        coverImageView.translatesAutoresizingMaskIntoConstraints = false
        coverImageView.contentMode = .scaleAspectFill
        coverImageView.layer.cornerRadius = 10
        coverImageView.layer.cornerCurve = .continuous
        coverImageView.clipsToBounds = true
        coverImageView.backgroundColor = .systemGray6
        contentView.addSubview(coverImageView)

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        titleLabel.numberOfLines = 1
        contentView.addSubview(titleLabel)

        artistLabel.translatesAutoresizingMaskIntoConstraints = false
        artistLabel.font = .systemFont(ofSize: 11, weight: .regular)
        artistLabel.textColor = .secondaryLabel
        artistLabel.numberOfLines = 1
        contentView.addSubview(artistLabel)

        NSLayoutConstraint.activate([
            coverImageView.topAnchor.constraint(equalTo: contentView.topAnchor),
            coverImageView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            coverImageView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            coverImageView.heightAnchor.constraint(equalTo: coverImageView.widthAnchor),

            titleLabel.topAnchor.constraint(equalTo: coverImageView.bottomAnchor, constant: 6),
            titleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            titleLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),

            artistLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),
            artistLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            artistLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func prepareForReuse() {
        super.prepareForReuse()
        ImageLoader.shared.cancelLoad(for: coverImageView)
        coverImageView.image = nil
    }

    func configure(with song: Song) {
        titleLabel.text = song.title
        artistLabel.text = song.artist
        ImageLoader.shared.load(
            song: song,
            size: 300,
            into: coverImageView,
            placeholder: UIImage(systemName: "music.note")
        )
    }
}

class SectionHeaderView: UICollectionReusableView {
    let titleLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = .systemFont(ofSize: 20, weight: .bold)
        addSubview(titleLabel)

        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            titleLabel.topAnchor.constraint(equalTo: topAnchor),
            titleLabel.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}
