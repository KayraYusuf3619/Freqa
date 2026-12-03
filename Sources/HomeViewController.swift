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

    // Dynamic ambient header wash synced to active / featured artwork
    private let ambientHeaderLayer = CAGradientLayer()

    // Spotify-style compact inline header: Brand Badge + Filter Pills + Utility Buttons
    private let topBarContainer = UIView()
    private let pillBar = FreqaPillBar(items: HomeFilter.allCases.map { $0.title }, horizontalInset: 0)
    private let togetherButton = UIButton(type: .system)
    private let statsButton = UIButton(type: .system)

    private var activeFilter: HomeFilter = .all
    private var animatedIndexPaths: Set<IndexPath> = []

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.title = ""
        view.backgroundColor = FreqaTheme.canvas

        setupAmbientHeader()
        setupTopBar()
        setupCollectionView()
        loadFeed()

        NotificationCenter.default.addObserver(self, selector: #selector(rebuildCombinedSections), name: .libraryUpdated, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(rebuildCombinedSections), name: .likedSongsUpdated, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleNowPlayingChanged), name: .nowPlayingUpdated, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refreshPlayingIndicators), name: .playbackStateChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(updateTogetherBadge), name: FreqaTogetherManager.stateChangedNotification, object: nil)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        ambientHeaderLayer.frame = CGRect(x: 0, y: 0, width: view.bounds.width, height: 340)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
        rebuildCombinedSections()
        updateTogetherBadge()
        syncAmbientWashFromCurrentTrack()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if navigationController?.topViewController !== self {
            navigationController?.setNavigationBarHidden(false, animated: animated)
        }
    }

    private func setupAmbientHeader() {
        ambientHeaderLayer.colors = [
            ArtworkPalette.fallback.vibrant.withAlphaComponent(0.45).cgColor,
            ArtworkPalette.fallback.deep.withAlphaComponent(0.18).cgColor,
            UIColor.clear.cgColor
        ]
        ambientHeaderLayer.locations = [0.0, 0.45, 1.0]
        ambientHeaderLayer.startPoint = CGPoint(x: 0.15, y: 0.0)
        ambientHeaderLayer.endPoint = CGPoint(x: 0.65, y: 1.0)
        view.layer.insertSublayer(ambientHeaderLayer, at: 0)
    }

    private func applyAmbientPalette(_ palette: ArtworkPalette) {
        let newColors = [
            palette.vibrant.withAlphaComponent(0.46).cgColor,
            palette.deep.withAlphaComponent(0.18).cgColor,
            UIColor.clear.cgColor
        ]
        let anim = CABasicAnimation(keyPath: "colors")
        anim.fromValue = ambientHeaderLayer.colors
        anim.toValue = newColors
        anim.duration = 0.7
        ambientHeaderLayer.add(anim, forKey: "homeAmbientShift")
        ambientHeaderLayer.colors = newColors
    }

    private func syncAmbientWashFromCurrentTrack() {
        let targetSong = HiddenPlayerManager.shared.currentSong ?? LibraryStore.shared.recentlyPlayed.first
        guard let song = targetSong else { return }
        if let cached = ArtworkPaletteCache.shared.cachedPalette(forKey: song.id) {
            applyAmbientPalette(cached)
            return
        }
        ImageLoader.shared.fetchImage(song: song, size: 120) { [weak self] img in
            ArtworkPaletteCache.shared.extract(from: img, cacheKey: song.id) { [weak self] palette in
                self?.applyAmbientPalette(palette)
            }
        }
    }

    private func setupTopBar() {
        topBarContainer.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(topBarContainer)

        let brandBadge = FreqaArtworkFactory.brandAvatarView(size: 32)
        let brandTap = UITapGestureRecognizer(target: self, action: #selector(openWrappedStats))
        brandBadge.addGestureRecognizer(brandTap)
        topBarContainer.addSubview(brandBadge)

        pillBar.translatesAutoresizingMaskIntoConstraints = false
        pillBar.onSelectionChanged = { [weak self] index in
            guard let self = self, let filter = HomeFilter(rawValue: index) else { return }
            self.activeFilter = filter
            self.animatedIndexPaths.removeAll()
            self.rebuildCombinedSections()
        }
        topBarContainer.addSubview(pillBar)

        styleHeaderIconButton(togetherButton, icon: "person.2.wave.2.fill", action: #selector(openFreqaTogether))
        styleHeaderIconButton(statsButton, icon: "chart.bar.fill", action: #selector(openWrappedStats))
        topBarContainer.addSubview(togetherButton)
        topBarContainer.addSubview(statsButton)

        NSLayoutConstraint.activate([
            topBarContainer.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            topBarContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            topBarContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            topBarContainer.heightAnchor.constraint(equalToConstant: 40),

            brandBadge.leadingAnchor.constraint(equalTo: topBarContainer.leadingAnchor),
            brandBadge.centerYAnchor.constraint(equalTo: topBarContainer.centerYAnchor),

            statsButton.trailingAnchor.constraint(equalTo: topBarContainer.trailingAnchor),
            statsButton.centerYAnchor.constraint(equalTo: topBarContainer.centerYAnchor),
            statsButton.widthAnchor.constraint(equalToConstant: 34),
            statsButton.heightAnchor.constraint(equalToConstant: 34),

            togetherButton.trailingAnchor.constraint(equalTo: statsButton.leadingAnchor, constant: -8),
            togetherButton.centerYAnchor.constraint(equalTo: topBarContainer.centerYAnchor),
            togetherButton.widthAnchor.constraint(equalToConstant: 34),
            togetherButton.heightAnchor.constraint(equalToConstant: 34),

            pillBar.leadingAnchor.constraint(equalTo: brandBadge.trailingAnchor, constant: 10),
            pillBar.trailingAnchor.constraint(equalTo: togetherButton.leadingAnchor, constant: -8),
            pillBar.topAnchor.constraint(equalTo: topBarContainer.topAnchor),
            pillBar.bottomAnchor.constraint(equalTo: topBarContainer.bottomAnchor)
        ])
    }

    private func styleHeaderIconButton(_ button: UIButton, icon: String, action: Selector) {
        button.translatesAutoresizingMaskIntoConstraints = false
        let cfg = UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        button.setImage(UIImage(systemName: icon, withConfiguration: cfg), for: .normal)
        button.tintColor = FreqaTheme.textPrimary
        button.backgroundColor = FreqaTheme.surfaceElevated
        button.layer.cornerRadius = 17
        button.layer.borderWidth = 0.5
        button.layer.borderColor = FreqaTheme.hairline.cgColor
        button.addTarget(self, action: action, for: .touchUpInside)
    }

    @objc private func updateTogetherBadge() {
        let active = FreqaTogetherManager.shared.isActive
        togetherButton.tintColor = active ? FreqaTheme.accent : FreqaTheme.textPrimary
        togetherButton.backgroundColor = active ? FreqaTheme.accentSoft : FreqaTheme.surfaceElevated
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
        return activeFilter == .all && sectionIndex == 0 && feedSections.indices.contains(0) && feedSections[0].title == greetingTitle() && feedSections[0].items.count >= 2
    }

    private func isFeaturedSection(_ sectionIndex: Int) -> Bool {
        let firstRemoteIdx = isQuickGridSection(0) ? 1 : 0
        return activeFilter == .all && sectionIndex == firstRemoteIdx
    }

    private func setupCollectionView() {
        let layout = UICollectionViewCompositionalLayout { [weak self] sectionIndex, _ in
            guard let self = self else { return nil }

            let headerSize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0), heightDimension: .estimated(38))
            let header = NSCollectionLayoutBoundarySupplementaryItem(layoutSize: headerSize, elementKind: UICollectionView.elementKindSectionHeader, alignment: .top)

            // 1. Spotify Encore 2-column compact Quick-Access Grid
            if self.isQuickGridSection(sectionIndex) {
                let itemSize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(0.5), heightDimension: .absolute(58))
                let item = NSCollectionLayoutItem(layoutSize: itemSize)
                item.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4)

                let groupSize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0), heightDimension: .absolute(58))
                let group = NSCollectionLayoutGroup.horizontal(layoutSize: groupSize, subitem: item, count: 2)

                let section = NSCollectionLayoutSection(group: group)
                section.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 12, bottom: 22, trailing: 12)
                section.boundarySupplementaryItems = [header]
                return section
            }

            // 2. Editorial Horizontal Carousels (Featured Hero + Standard Shelves)
            let isFeat = self.isFeaturedSection(sectionIndex)
            let cardWidth: CGFloat = isFeat ? 164 : 146
            let cardHeight: CGFloat = isFeat ? 216 : 196

            let itemSize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0), heightDimension: .fractionalHeight(1.0))
            let item = NSCollectionLayoutItem(layoutSize: itemSize)
            item.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 6, bottom: 0, trailing: 6)

            let groupSize = NSCollectionLayoutSize(widthDimension: .absolute(cardWidth), heightDimension: .absolute(cardHeight))
            let group = NSCollectionLayoutGroup.horizontal(layoutSize: groupSize, subitems: [item])

            let section = NSCollectionLayoutSection(group: group)
            section.orthogonalScrollingBehavior = .continuousGroupLeadingBoundary
            section.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 10, bottom: 24, trailing: 10)
            section.boundarySupplementaryItems = [header]
            return section
        }

        collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        collectionView.backgroundColor = .clear
        collectionView.showsVerticalScrollIndicator = false
        collectionView.delegate = self
        collectionView.dataSource = self

        refreshControl.tintColor = FreqaTheme.accent
        refreshControl.addTarget(self, action: #selector(loadFeed), for: .valueChanged)
        collectionView.refreshControl = refreshControl

        collectionView.register(HomeSongCell.self, forCellWithReuseIdentifier: "HomeSongCell")
        collectionView.register(HomeQuickGridCell.self, forCellWithReuseIdentifier: "HomeQuickGridCell")
        collectionView.register(SectionHeaderView.self, forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader, withReuseIdentifier: "SectionHeaderView")

        collectionView.contentInset = UIEdgeInsets(top: 6, left: 0, bottom: 112, right: 0)
        view.addSubview(collectionView)

        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: topBarContainer.bottomAnchor, constant: 6),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    @objc private func handleNowPlayingChanged() {
        refreshPlayingIndicators()
        syncAmbientWashFromCurrentTrack()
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
                combined.append(HomeFeedSection(title: greetingTitle(), items: Array(recent.prefix(8))))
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
        if combined.isEmpty {
            let emptyMsg: (String, String, String)
            switch activeFilter {
            case .recent: emptyMsg = ("clock.arrow.circlepath", "No Recent Plays", "Songs you listen to will appear right here.")
            case .liked: emptyMsg = ("heart", "No Liked Songs Yet", "Tap the heart on any track to save it to your collection.")
            case .offline: emptyMsg = ("arrow.down.circle", "No Offline Downloads", "Download tracks or playlists to listen anywhere without Wi-Fi.")
            case .all: emptyMsg = ("music.note", "Loading Your Mix", "Pull down to refresh your personalized recommendations.")
            }
            collectionView.backgroundView = FreqaEmptyStateView(icon: emptyMsg.0, title: emptyMsg.1, subtitle: emptyMsg.2)
        } else {
            collectionView.backgroundView = nil
        }

        UIView.transition(with: collectionView, duration: 0.22, options: .transitionCrossDissolve) {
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
        cell.transform = CGAffineTransform(translationX: 0, y: 12).scaledBy(x: 0.97, y: 0.97)
        let delay = min(0.22, Double(indexPath.item % 6) * 0.03)
        FreqaSpring.fluid({
            cell.alpha = 1
            cell.transform = .identity
        }, delay: delay)
    }

    func collectionView(_ collectionView: UICollectionView, viewForSupplementaryElementOfKind kind: String, at indexPath: IndexPath) -> UICollectionReusableView {
        let header = collectionView.dequeueReusableSupplementaryView(ofKind: kind, withReuseIdentifier: "SectionHeaderView", for: indexPath) as! SectionHeaderView
        let isGreeting = isQuickGridSection(indexPath.section)
        header.configure(title: feedSections[indexPath.section].title, isPrimaryGreeting: isGreeting)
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

/// Spotify Encore-inspired 2-column compact quick-access tile for Home top grid
class HomeQuickGridCell: UICollectionViewCell {
    private let coverImageView = UIImageView()
    private let titleLabel = UILabel()
    private let eqView = AnimatedEqualizerView()
    private var songId: String?

    override var isHighlighted: Bool {
        didSet {
            FreqaSpring.snappy {
                self.contentView.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.96, y: 0.96) : .identity
                self.contentView.backgroundColor = self.isHighlighted ? FreqaTheme.surfaceHighlight : FreqaTheme.surfaceElevated
            }
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.backgroundColor = FreqaTheme.surfaceElevated
        contentView.layer.cornerRadius = FreqaTheme.tileRadius
        contentView.layer.cornerCurve = .continuous
        contentView.layer.borderWidth = 0.5
        contentView.layer.borderColor = FreqaTheme.hairline.cgColor
        contentView.clipsToBounds = true

        coverImageView.translatesAutoresizingMaskIntoConstraints = false
        coverImageView.contentMode = .scaleAspectFill
        coverImageView.clipsToBounds = true
        coverImageView.backgroundColor = FreqaTheme.surface
        coverImageView.tintColor = FreqaTheme.textTertiary
        contentView.addSubview(coverImageView)

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = .systemFont(ofSize: 12.5, weight: .bold)
        titleLabel.numberOfLines = 2
        contentView.addSubview(titleLabel)

        eqView.translatesAutoresizingMaskIntoConstraints = false
        eqView.barColor = FreqaTheme.accent
        eqView.isHidden = true
        contentView.addSubview(eqView)

        NSLayoutConstraint.activate([
            coverImageView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            coverImageView.topAnchor.constraint(equalTo: contentView.topAnchor),
            coverImageView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            coverImageView.widthAnchor.constraint(equalTo: coverImageView.heightAnchor),

            titleLabel.leadingAnchor.constraint(equalTo: coverImageView.trailingAnchor, constant: 9),
            titleLabel.trailingAnchor.constraint(equalTo: eqView.leadingAnchor, constant: -6),
            titleLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),

            eqView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -8),
            eqView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            eqView.widthAnchor.constraint(equalToConstant: 13),
            eqView.heightAnchor.constraint(equalToConstant: 13)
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
        titleLabel.textColor = isCurrent ? FreqaTheme.accent : FreqaTheme.textPrimary
        eqView.isHidden = !isCurrent
        eqView.setAnimating(isCurrent && HiddenPlayerManager.shared.isPlaying)
    }
}

/// Editorial square album card with crisp Encore geometry, hairline stroke, & active equalizer badge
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
                self.contentView.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.95, y: 0.95) : .identity
                self.coverImageView.alpha = self.isHighlighted ? 0.84 : 1.0
            }
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)

        coverShadow.translatesAutoresizingMaskIntoConstraints = false
        coverShadow.layer.shadowColor = UIColor.black.cgColor
        coverShadow.layer.shadowOpacity = 0.28
        coverShadow.layer.shadowOffset = CGSize(width: 0, height: 6)
        coverShadow.layer.shadowRadius = 10
        contentView.addSubview(coverShadow)

        coverImageView.translatesAutoresizingMaskIntoConstraints = false
        FreqaTheme.styleArtworkImageView(coverImageView, radius: FreqaTheme.coverRadius)
        coverImageView.tintColor = FreqaTheme.textTertiary
        coverShadow.addSubview(coverImageView)

        playingBadge.translatesAutoresizingMaskIntoConstraints = false
        playingBadge.backgroundColor = UIColor.black.withAlphaComponent(0.76)
        playingBadge.layer.cornerRadius = 14
        playingBadge.layer.borderWidth = 0.5
        playingBadge.layer.borderColor = FreqaTheme.accent.withAlphaComponent(0.55).cgColor
        playingBadge.isHidden = true
        coverImageView.addSubview(playingBadge)

        eqView.translatesAutoresizingMaskIntoConstraints = false
        eqView.barColor = FreqaTheme.accent
        playingBadge.addSubview(eqView)

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = FreqaType.cardTitle(13.5)
        titleLabel.textColor = FreqaTheme.textPrimary
        titleLabel.numberOfLines = 1
        contentView.addSubview(titleLabel)

        artistLabel.translatesAutoresizingMaskIntoConstraints = false
        artistLabel.font = FreqaType.subtitle(12)
        artistLabel.textColor = FreqaTheme.textSecondary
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
            playingBadge.widthAnchor.constraint(equalToConstant: 28),
            playingBadge.heightAnchor.constraint(equalToConstant: 28),

            eqView.centerXAnchor.constraint(equalTo: playingBadge.centerXAnchor),
            eqView.centerYAnchor.constraint(equalTo: playingBadge.centerYAnchor),
            eqView.widthAnchor.constraint(equalToConstant: 12),
            eqView.heightAnchor.constraint(equalToConstant: 12),

            titleLabel.topAnchor.constraint(equalTo: coverShadow.bottomAnchor, constant: 9),
            titleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 1),
            titleLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -1),

            artistLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),
            artistLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 1),
            artistLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -1)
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
        titleLabel.font = FreqaType.cardTitle(isFeatured ? 14.5 : 13.5)
        artistLabel.text = song.artist
        coverImageView.layer.cornerRadius = isFeatured ? 10 : FreqaTheme.coverRadius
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
        titleLabel.textColor = isCurrent ? FreqaTheme.accent : FreqaTheme.textPrimary
        playingBadge.isHidden = !isCurrent
        eqView.setAnimating(isCurrent && HiddenPlayerManager.shared.isPlaying)
    }
}

class SectionHeaderView: UICollectionReusableView {
    let titleLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = FreqaType.sectionTitle(21)
        titleLabel.textColor = FreqaTheme.textPrimary
        addSubview(titleLabel)

        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            titleLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(title: String, isPrimaryGreeting: Bool = false) {
        titleLabel.text = title
        titleLabel.font = isPrimaryGreeting ? FreqaType.display(24) : FreqaType.sectionTitle(21)
    }
}
