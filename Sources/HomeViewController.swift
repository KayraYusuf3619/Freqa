import UIKit

class HomeViewController: UIViewController, UICollectionViewDelegate, UICollectionViewDataSource {
    private enum HomeFilter: Int, CaseIterable {
        case all = 0
        case recent
        case liked
        case offline

        var title: String {
            switch self {
            case .all: return "All"
            case .recent: return "Recent"
            case .liked: return "Liked"
            case .offline: return "Offline"
            }
        }
    }

    var collectionView: UICollectionView!
    var feedSections: [HomeFeedSection] = []
    private var remoteSections: [HomeFeedSection] = []
    private let refreshControl = UIRefreshControl()

    private let ambientHeaderLayer = CAGradientLayer()
    private let filterScroll = UIScrollView()
    private let filterStack = UIStackView()
    private var filterButtons: [UIButton] = []
    private var activeFilter: HomeFilter = .all
    private var animatedIndexPaths: Set<IndexPath> = []

    override func viewDidLoad() {
        super.viewDidLoad()
        title = greetingTitle()
        view.backgroundColor = .systemBackground
        navigationController?.navigationBar.prefersLargeTitles = true

        setupAmbientHeader()

        let statsBtn = UIBarButtonItem(image: UIImage(systemName: "chart.bar.fill"), style: .plain, target: self, action: #selector(openWrappedStats))
        statsBtn.tintColor = .spotifyGreen
        let togetherBtn = UIBarButtonItem(image: UIImage(systemName: "person.2.wave.2.fill"), style: .plain, target: self, action: #selector(openFreqaTogether))
        togetherBtn.tintColor = .spotifyGreen
        let refreshBtn = UIBarButtonItem(barButtonSystemItem: .refresh, target: self, action: #selector(loadFeed))
        navigationItem.rightBarButtonItems = [refreshBtn, statsBtn, togetherBtn]

        setupFilterBar()
        setupCollectionView()
        loadFeed()

        NotificationCenter.default.addObserver(self, selector: #selector(rebuildCombinedSections), name: .libraryUpdated, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(rebuildCombinedSections), name: .likedSongsUpdated, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refreshPlayingIndicators), name: .nowPlayingUpdated, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refreshPlayingIndicators), name: .playbackStateChanged, object: nil)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        ambientHeaderLayer.frame = CGRect(x: 0, y: 0, width: view.bounds.width, height: 320)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        title = greetingTitle()
        rebuildCombinedSections()
    }

    private func setupAmbientHeader() {
        ambientHeaderLayer.colors = [
            UIColor.spotifyGreen.withAlphaComponent(0.22).cgColor,
            UIColor(hex: "123524").withAlphaComponent(0.08).cgColor,
            UIColor.clear.cgColor
        ]
        ambientHeaderLayer.locations = [0.0, 0.45, 1.0]
        ambientHeaderLayer.startPoint = CGPoint(x: 0.15, y: 0.0)
        ambientHeaderLayer.endPoint = CGPoint(x: 0.65, y: 1.0)
        view.layer.insertSublayer(ambientHeaderLayer, at: 0)

        let breathe = CABasicAnimation(keyPath: "opacity")
        breathe.fromValue = 0.72
        breathe.toValue = 1.0
        breathe.duration = 5.5
        breathe.autoreverses = true
        breathe.repeatCount = .infinity
        breathe.isRemovedOnCompletion = false
        ambientHeaderLayer.add(breathe, forKey: "homeAmbientBreathe")
    }

    private func setupFilterBar() {
        filterScroll.translatesAutoresizingMaskIntoConstraints = false
        filterScroll.showsHorizontalScrollIndicator = false
        filterScroll.alwaysBounceHorizontal = true
        view.addSubview(filterScroll)

        filterStack.translatesAutoresizingMaskIntoConstraints = false
        filterStack.axis = .horizontal
        filterStack.spacing = 8
        filterStack.alignment = .center
        filterScroll.addSubview(filterStack)

        for filter in HomeFilter.allCases {
            let btn = UIButton(type: .system)
            btn.tag = filter.rawValue
            btn.setTitle(filter.title, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 13, weight: .bold)
            btn.layer.cornerRadius = 16
            btn.layer.cornerCurve = .continuous
            btn.contentEdgeInsets = UIEdgeInsets(top: 7, left: 16, bottom: 7, right: 16)
            btn.addTarget(self, action: #selector(filterPillTapped(_:)), for: .touchUpInside)
            filterStack.addArrangedSubview(btn)
            filterButtons.append(btn)
        }
        updateFilterPillAppearance(animated: false)

        NSLayoutConstraint.activate([
            filterScroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 4),
            filterScroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            filterScroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            filterScroll.heightAnchor.constraint(equalToConstant: 40),

            filterStack.topAnchor.constraint(equalTo: filterScroll.topAnchor),
            filterStack.bottomAnchor.constraint(equalTo: filterScroll.bottomAnchor),
            filterStack.leadingAnchor.constraint(equalTo: filterScroll.leadingAnchor, constant: 16),
            filterStack.trailingAnchor.constraint(equalTo: filterScroll.trailingAnchor, constant: -16),
            filterStack.heightAnchor.constraint(equalTo: filterScroll.heightAnchor)
        ])
    }

    @objc private func filterPillTapped(_ sender: UIButton) {
        guard let selected = HomeFilter(rawValue: sender.tag) else { return }
        FreqaHaptics.select()
        activeFilter = selected
        sender.transform = CGAffineTransform(scaleX: 0.90, y: 0.90)
        FreqaSpring.bouncy { sender.transform = .identity }
        updateFilterPillAppearance(animated: true)
        animatedIndexPaths.removeAll()
        rebuildCombinedSections()
    }

    private func updateFilterPillAppearance(animated: Bool) {
        let apply = {
            for btn in self.filterButtons {
                let isSelected = (btn.tag == self.activeFilter.rawValue)
                btn.backgroundColor = isSelected ? .spotifyGreen : UIColor.secondarySystemFill
                btn.setTitleColor(isSelected ? .black : .label, for: .normal)
            }
        }
        if animated {
            FreqaSpring.snappy(apply)
        } else {
            apply()
        }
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
        FreqaHaptics.light()
        let vc = FreqaTogetherViewController()
        let nav = UINavigationController(rootViewController: vc)
        present(nav, animated: true)
    }

    @objc private func openWrappedStats() {
        FreqaHaptics.light()
        let statsVC = StatsViewController()
        navigationController?.pushViewController(statsVC, animated: true)
    }

    private func isQuickGridSection(_ sectionIndex: Int) -> Bool {
        return activeFilter == .all && sectionIndex == 0 && feedSections.indices.contains(0) && feedSections[0].title == "Jump Back In" && feedSections[0].items.count >= 2
    }

    private func isFeaturedSection(_ sectionIndex: Int) -> Bool {
        let firstRemoteIdx = isQuickGridSection(0) ? 1 : 0
        return activeFilter == .all && sectionIndex == firstRemoteIdx
    }

    private func setupCollectionView() {
        let layout = UICollectionViewCompositionalLayout { [weak self] sectionIndex, _ in
            guard let self = self else { return nil }

            let headerSize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0), heightDimension: .estimated(34))
            let header = NSCollectionLayoutBoundarySupplementaryItem(layoutSize: headerSize, elementKind: UICollectionView.elementKindSectionHeader, alignment: .top)

            // 1. Spotify-style 2-column compact Quick-Access Grid for "Jump Back In"
            if self.isQuickGridSection(sectionIndex) {
                let itemSize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(0.5), heightDimension: .absolute(60))
                let item = NSCollectionLayoutItem(layoutSize: itemSize)
                item.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4)

                let groupSize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0), heightDimension: .absolute(60))
                let group = NSCollectionLayoutGroup.horizontal(layoutSize: groupSize, subitem: item, count: 2)

                let section = NSCollectionLayoutSection(group: group)
                section.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 12, bottom: 18, trailing: 12)
                section.boundarySupplementaryItems = [header]
                return section
            }

            // 2. Featured Larger Editorial Cards
            let cardWidth: CGFloat = self.isFeaturedSection(sectionIndex) ? 168 : 142
            let cardHeight: CGFloat = self.isFeaturedSection(sectionIndex) ? 216 : 188

            let itemSize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0), heightDimension: .fractionalHeight(1.0))
            let item = NSCollectionLayoutItem(layoutSize: itemSize)
            item.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 6, bottom: 0, trailing: 6)

            let groupSize = NSCollectionLayoutSize(widthDimension: .absolute(cardWidth), heightDimension: .absolute(cardHeight))
            let group = NSCollectionLayoutGroup.horizontal(layoutSize: groupSize, subitems: [item])

            let section = NSCollectionLayoutSection(group: group)
            section.orthogonalScrollingBehavior = .continuousGroupLeadingBoundary
            section.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 10, bottom: 20, trailing: 10)
            section.boundarySupplementaryItems = [header]
            return section
        }

        collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        collectionView.backgroundColor = .clear
        collectionView.delegate = self
        collectionView.dataSource = self

        refreshControl.tintColor = .spotifyGreen
        refreshControl.addTarget(self, action: #selector(loadFeed), for: .valueChanged)
        collectionView.refreshControl = refreshControl

        collectionView.register(HomeSongCell.self, forCellWithReuseIdentifier: "HomeSongCell")
        collectionView.register(HomeQuickGridCell.self, forCellWithReuseIdentifier: "HomeQuickGridCell")
        collectionView.register(SectionHeaderView.self, forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader, withReuseIdentifier: "SectionHeaderView")

        collectionView.contentInset = UIEdgeInsets(top: 4, left: 0, bottom: 96, right: 0)
        view.addSubview(collectionView)

        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: filterScroll.bottomAnchor, constant: 6),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    @objc private func refreshPlayingIndicators() {
        for cell in collectionView.visibleCells {
            if let quick = cell as? HomeQuickGridCell {
                quick.refreshPlayingState()
            } else if let card = cell as? HomeSongCell {
                card.refreshPlayingState()
            }
        }
    }

    @objc private func rebuildCombinedSections() {
        var combined: [HomeFeedSection] = []
        let recent = LibraryStore.shared.recentlyPlayed
        let liked = LibraryStore.shared.likedSongs
        let downloaded = DownloadManager.shared.getDownloadedSongs()

        switch activeFilter {
        case .all:
            if !recent.isEmpty {
                combined.append(HomeFeedSection(title: "Jump Back In", items: Array(recent.prefix(6))))
            }
            if !liked.isEmpty {
                combined.append(HomeFeedSection(title: "Your Liked Songs", items: Array(liked.prefix(15))))
            }
            combined.append(contentsOf: remoteSections)
        case .recent:
            if !recent.isEmpty {
                combined.append(HomeFeedSection(title: "Recently Played", items: Array(recent.prefix(24))))
            }
        case .liked:
            if !liked.isEmpty {
                combined.append(HomeFeedSection(title: "Your Liked Songs", items: Array(liked.prefix(30))))
            }
        case .offline:
            if !downloaded.isEmpty {
                combined.append(HomeFeedSection(title: "Downloaded for Offline", items: downloaded))
            }
        }

        feedSections = combined
        UIView.transition(with: collectionView, duration: 0.24, options: .transitionCrossDissolve) {
            self.collectionView.reloadData()
        }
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
        let song = feedSections[indexPath.section].items[indexPath.item]
        if isQuickGridSection(indexPath.section) {
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "HomeQuickGridCell", for: indexPath) as! HomeQuickGridCell
            cell.configure(with: song)
            return cell
        }
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "HomeSongCell", for: indexPath) as! HomeSongCell
        cell.configure(with: song, isFeatured: isFeaturedSection(indexPath.section))
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        guard !animatedIndexPaths.contains(indexPath) else { return }
        animatedIndexPaths.insert(indexPath)
        cell.alpha = 0
        cell.transform = CGAffineTransform(translationX: 0, y: 14).scaledBy(x: 0.96, y: 0.96)
        let delay = min(0.24, Double(indexPath.item % 6) * 0.035)
        FreqaSpring.fluid({
            cell.alpha = 1
            cell.transform = .identity
        }, delay: delay)
    }

    func collectionView(_ collectionView: UICollectionView, viewForSupplementaryElementOfKind kind: String, at indexPath: IndexPath) -> UICollectionReusableView {
        let header = collectionView.dequeueReusableSupplementaryView(ofKind: kind, withReuseIdentifier: "SectionHeaderView", for: indexPath) as! SectionHeaderView
        header.titleLabel.text = feedSections[indexPath.section].title
        return header
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        FreqaHaptics.light()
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
                    DownloadManager.shared.requestDownload(song: song, from: self)
                }
            }
            return UIMenu(title: song.title, children: [likeAction, playNextAction, queueAction, radioAction, playlistAction, downloadAction])
        }
    }
}

/// Spotify-style 2-column compact quick-access tile for Home top grid
class HomeQuickGridCell: UICollectionViewCell {
    private let coverImageView = UIImageView()
    private let titleLabel = UILabel()
    private let eqView = AnimatedEqualizerView()
    private var songId: String?

    override var isHighlighted: Bool {
        didSet {
            FreqaSpring.snappy {
                self.contentView.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.95, y: 0.95) : .identity
                self.contentView.alpha = self.isHighlighted ? 0.82 : 1.0
            }
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.backgroundColor = .secondarySystemFill
        contentView.layer.cornerRadius = 10
        contentView.layer.cornerCurve = .continuous
        contentView.clipsToBounds = true

        coverImageView.translatesAutoresizingMaskIntoConstraints = false
        coverImageView.contentMode = .scaleAspectFill
        coverImageView.clipsToBounds = true
        coverImageView.backgroundColor = .tertiarySystemFill
        contentView.addSubview(coverImageView)

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = .systemFont(ofSize: 12.5, weight: .bold)
        titleLabel.numberOfLines = 2
        contentView.addSubview(titleLabel)

        eqView.translatesAutoresizingMaskIntoConstraints = false
        eqView.barColor = .spotifyGreen
        eqView.isHidden = true
        contentView.addSubview(eqView)

        NSLayoutConstraint.activate([
            coverImageView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            coverImageView.topAnchor.constraint(equalTo: contentView.topAnchor),
            coverImageView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            coverImageView.widthAnchor.constraint(equalTo: coverImageView.heightAnchor),

            titleLabel.leadingAnchor.constraint(equalTo: coverImageView.trailingAnchor, constant: 8),
            titleLabel.trailingAnchor.constraint(equalTo: eqView.leadingAnchor, constant: -6),
            titleLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),

            eqView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -10),
            eqView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            eqView.widthAnchor.constraint(equalToConstant: 14),
            eqView.heightAnchor.constraint(equalToConstant: 14)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func prepareForReuse() {
        super.prepareForReuse()
        ImageLoader.shared.cancelLoad(for: coverImageView)
        coverImageView.image = nil
        eqView.setAnimating(false)
        eqView.isHidden = true
        songId = nil
    }

    func configure(with song: Song) {
        songId = song.id
        titleLabel.text = song.title
        refreshPlayingState()
        ImageLoader.shared.load(song: song, size: 160, into: coverImageView, placeholder: UIImage(systemName: "music.note"))
    }

    func refreshPlayingState() {
        let isCurrent = (songId != nil && HiddenPlayerManager.shared.currentSong?.id == songId)
        titleLabel.textColor = isCurrent ? .spotifyGreen : .label
        eqView.isHidden = !isCurrent
        eqView.setAnimating(isCurrent && HiddenPlayerManager.shared.isPlaying)
    }
}

/// Editorial square album card with tactile spring highlight & Now Playing live equalizer badge
class HomeSongCell: UICollectionViewCell {
    let coverShadow = UIView()
    let coverImageView = UIImageView()
    let playingBadge = UIView()
    let eqView = AnimatedEqualizerView()
    let titleLabel = UILabel()
    let artistLabel = UILabel()
    private var songId: String?

    override var isHighlighted: Bool {
        didSet {
            FreqaSpring.snappy {
                self.contentView.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.94, y: 0.94) : .identity
                self.coverImageView.alpha = self.isHighlighted ? 0.85 : 1.0
            }
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)

        coverShadow.translatesAutoresizingMaskIntoConstraints = false
        coverShadow.layer.shadowColor = UIColor.black.cgColor
        coverShadow.layer.shadowOpacity = 0.24
        coverShadow.layer.shadowOffset = CGSize(width: 0, height: 6)
        coverShadow.layer.shadowRadius = 10
        contentView.addSubview(coverShadow)

        coverImageView.translatesAutoresizingMaskIntoConstraints = false
        coverImageView.contentMode = .scaleAspectFill
        coverImageView.layer.cornerRadius = 12
        coverImageView.layer.cornerCurve = .continuous
        coverImageView.clipsToBounds = true
        coverImageView.backgroundColor = .systemGray6
        coverShadow.addSubview(coverImageView)

        playingBadge.translatesAutoresizingMaskIntoConstraints = false
        playingBadge.backgroundColor = UIColor.black.withAlphaComponent(0.72)
        playingBadge.layer.cornerRadius = 13
        playingBadge.isHidden = true
        coverImageView.addSubview(playingBadge)

        eqView.translatesAutoresizingMaskIntoConstraints = false
        eqView.barColor = .spotifyGreen
        playingBadge.addSubview(eqView)

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = .systemFont(ofSize: 13.5, weight: .semibold)
        titleLabel.numberOfLines = 1
        contentView.addSubview(titleLabel)

        artistLabel.translatesAutoresizingMaskIntoConstraints = false
        artistLabel.font = .systemFont(ofSize: 11.5, weight: .regular)
        artistLabel.textColor = .secondaryLabel
        artistLabel.numberOfLines = 1
        contentView.addSubview(artistLabel)

        NSLayoutConstraint.activate([
            coverShadow.topAnchor.constraint(equalTo: contentView.topAnchor),
            coverShadow.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            coverShadow.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            coverShadow.heightAnchor.constraint(equalTo: coverShadow.widthAnchor),

            coverImageView.topAnchor.constraint(equalTo: coverShadow.topAnchor),
            coverImageView.bottomAnchor.constraint(equalTo: coverShadow.bottomAnchor),
            coverImageView.leadingAnchor.constraint(equalTo: coverShadow.leadingAnchor),
            coverImageView.trailingAnchor.constraint(equalTo: coverShadow.trailingAnchor),

            playingBadge.trailingAnchor.constraint(equalTo: coverImageView.trailingAnchor, constant: -8),
            playingBadge.bottomAnchor.constraint(equalTo: coverImageView.bottomAnchor, constant: -8),
            playingBadge.widthAnchor.constraint(equalToConstant: 26),
            playingBadge.heightAnchor.constraint(equalToConstant: 26),

            eqView.centerXAnchor.constraint(equalTo: playingBadge.centerXAnchor),
            eqView.centerYAnchor.constraint(equalTo: playingBadge.centerYAnchor),
            eqView.widthAnchor.constraint(equalToConstant: 12),
            eqView.heightAnchor.constraint(equalToConstant: 12),

            titleLabel.topAnchor.constraint(equalTo: coverShadow.bottomAnchor, constant: 8),
            titleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 2),
            titleLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -2),

            artistLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),
            artistLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 2),
            artistLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -2)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func prepareForReuse() {
        super.prepareForReuse()
        ImageLoader.shared.cancelLoad(for: coverImageView)
        coverImageView.image = nil
        playingBadge.isHidden = true
        eqView.setAnimating(false)
        songId = nil
    }

    func configure(with song: Song, isFeatured: Bool = false) {
        songId = song.id
        titleLabel.text = song.title
        titleLabel.font = .systemFont(ofSize: isFeatured ? 14.5 : 13.5, weight: .semibold)
        artistLabel.text = song.artist
        coverImageView.layer.cornerRadius = isFeatured ? 14 : 11
        refreshPlayingState()
        ImageLoader.shared.load(
            song: song,
            size: isFeatured ? 400 : 300,
            into: coverImageView,
            placeholder: UIImage(systemName: "music.note")
        )
    }

    func refreshPlayingState() {
        let isCurrent = (songId != nil && HiddenPlayerManager.shared.currentSong?.id == songId)
        titleLabel.textColor = isCurrent ? .spotifyGreen : .label
        playingBadge.isHidden = !isCurrent
        eqView.setAnimating(isCurrent && HiddenPlayerManager.shared.isPlaying)
    }
}

class SectionHeaderView: UICollectionReusableView {
    let titleLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = .systemFont(ofSize: 21, weight: .heavy)
        addSubview(titleLabel)

        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            titleLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}
