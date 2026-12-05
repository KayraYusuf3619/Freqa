import UIKit

/// Reusable flagship action sheets, playlist pickers, toast feedback, artist hero page, sleep timer, and playback speed menus.
final class SongContextMenu {

    static func presentSongOptions(for song: Song, from presenter: UIViewController, sourceView: UIView? = nil) {
        let sheet = UIAlertController(title: song.title, message: song.artist, preferredStyle: .actionSheet)

        let isLiked = LibraryStore.shared.isLiked(song.id)
        sheet.addAction(UIAlertAction(title: isLiked ? "Remove from Liked Songs" : "Add to Liked Songs", style: .default) { _ in
            LibraryStore.shared.toggleLike(song)
            FreqaHaptics.light()
        })

        sheet.addAction(UIAlertAction(title: "Add to Playlist...", style: .default) { _ in
            presentPlaylistPicker(for: song, from: presenter)
        })

        sheet.addAction(UIAlertAction(title: "Play Next", style: .default) { _ in
            HiddenPlayerManager.shared.playNext(song)
            showToast("Playing next: \(song.title)", in: presenter)
        })

        sheet.addAction(UIAlertAction(title: "Add to Queue", style: .default) { _ in
            HiddenPlayerManager.shared.addToQueue(song)
            showToast("Added to queue", in: presenter)
        })

        sheet.addAction(UIAlertAction(title: "Go to Song Radio", style: .default) { _ in
            showToast("Starting \(song.title) Radio...", in: presenter)
            HiddenPlayerManager.shared.startSongRadio(from: song)
        })

        if !song.artist.isEmpty && song.artist != "Unknown Artist" && song.artist != "Local File" {
            sheet.addAction(UIAlertAction(title: "Go to Artist (\(song.artist))", style: .default) { _ in
                let artistVC = ArtistViewController(artistName: song.artist)
                if let nav = presenter.navigationController {
                    nav.pushViewController(artistVC, animated: true)
                } else {
                    let nav = UINavigationController(rootViewController: artistVC)
                    presenter.present(nav, animated: true)
                }
            })
        }

        if !song.isLocalImport {
            if DownloadManager.shared.isSongDownloaded(song.id) {
                sheet.addAction(UIAlertAction(title: "Remove Download", style: .destructive) { _ in
                    DownloadManager.shared.deleteDownload(for: song)
                    showToast("Download removed", in: presenter)
                })
            } else {
                sheet.addAction(UIAlertAction(title: "Download Offline", style: .default) { _ in
                    DownloadManager.shared.requestDownload(song: song, from: presenter, sourceView: sourceView) { fmt in
                        showToast("Downloading \(song.title) (\(fmt.shortLabel))...", in: presenter)
                    }
                })
            }
        }

        if !song.isLocalImport {
            sheet.addAction(UIAlertAction(title: "Share Song", style: .default) { _ in
                let shareText = "Listen to \(song.title) by \(song.artist) on YouTube Music: https://music.youtube.com/watch?v=\(song.id)"
                let activity = UIActivityViewController(activityItems: [shareText], applicationActivities: nil)
                if let pop = activity.popoverPresentationController {
                    pop.sourceView = sourceView ?? presenter.view
                }
                presenter.present(activity, animated: true)
            })
        }

        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))

        if let pop = sheet.popoverPresentationController {
            pop.sourceView = sourceView ?? presenter.view
            pop.sourceRect = sourceView?.bounds ?? CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 1, height: 1)
        }
        presenter.present(sheet, animated: true)
    }

    static func presentPlaylistPicker(for song: Song, from presenter: UIViewController) {
        let sheet = UIAlertController(title: "Add to Playlist", message: song.title, preferredStyle: .actionSheet)

        sheet.addAction(UIAlertAction(title: "+ New Playlist", style: .default) { _ in
            presentCreatePlaylistAlert(from: presenter, initialSong: song)
        })

        for pl in LibraryStore.shared.customPlaylists {
            sheet.addAction(UIAlertAction(title: "\(pl.title) (\(pl.songs.count))", style: .default) { _ in
                LibraryStore.shared.addSong(song, toPlaylist: pl.id)
                showToast("Added to \(pl.title)", in: presenter)
            })
        }

        if UserDefaults.standard.string(forKey: "YTCookies") != nil {
            let ytEditable = LibraryStore.shared.cachedYTPlaylists.filter { YouTubeManager.editablePlaylistId(from: $0.id) != nil }
            for pl in ytEditable {
                sheet.addAction(UIAlertAction(title: "YT • \(pl.title)", style: .default) { _ in
                    YouTubeManager.shared.addSongs([song], toYouTubePlaylist: pl.id) { ok, _, err in
                        if ok {
                            showToast("Added to \(pl.title) (YouTube Music)", in: presenter)
                        } else {
                            showToast(err ?? "Could not add to YouTube playlist", in: presenter)
                        }
                    }
                })
            }
        }

        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = presenter.view
        }
        presenter.present(sheet, animated: true)
    }

    static func presentBulkPlaylistPicker(for songs: [Song], from presenter: UIViewController, onCompleted: (() -> Void)? = nil) {
        guard !songs.isEmpty else { return }
        let sheet = UIAlertController(
            title: "Add \(songs.count) Tracks to Playlist",
            message: "Choose an existing playlist or create a new Offline Playlist.",
            preferredStyle: .actionSheet
        )

        sheet.addAction(UIAlertAction(title: "+ Create New Playlist (\(songs.count) tracks)", style: .default) { _ in
            let alert = UIAlertController(title: "New Playlist", message: "Name your playlist for these \(songs.count) tracks.", preferredStyle: .alert)
            alert.addTextField { tf in
                tf.placeholder = "Offline Mix"
                tf.autocapitalizationType = .words
            }
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            alert.addAction(UIAlertAction(title: "Create", style: .default) { _ in
                let name = alert.textFields?.first?.text ?? ""
                let pl = LibraryStore.shared.createPlaylist(title: name, subtitle: "\(songs.count) tracks", initialSongs: songs)
                showToast("Created \"\(pl.title)\" (\(songs.count) tracks)", in: presenter)
                onCompleted?()
            })
            presenter.present(alert, animated: true)
        })

        for pl in LibraryStore.shared.customPlaylists {
            sheet.addAction(UIAlertAction(title: "\(pl.title) (\(pl.songs.count))", style: .default) { _ in
                let added = LibraryStore.shared.addSongs(songs, toPlaylist: pl.id)
                showToast(added > 0 ? "Added \(added) track(s) to \(pl.title)" : "Already in \(pl.title)", in: presenter)
                onCompleted?()
            })
        }

        if UserDefaults.standard.string(forKey: "YTCookies") != nil {
            let ytEditable = LibraryStore.shared.cachedYTPlaylists.filter { YouTubeManager.editablePlaylistId(from: $0.id) != nil }
            for pl in ytEditable {
                sheet.addAction(UIAlertAction(title: "YT • \(pl.title)", style: .default) { _ in
                    YouTubeManager.shared.addSongs(songs, toYouTubePlaylist: pl.id) { ok, count, err in
                        if ok {
                            showToast("Added \(count) track(s) to \(pl.title) (YouTube Music)", in: presenter)
                            onCompleted?()
                        } else {
                            showToast(err ?? "Could not add to YouTube playlist", in: presenter)
                        }
                    }
                })
            }
        }

        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = presenter.view
            pop.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.maxY - 80, width: 1, height: 1)
        }
        presenter.present(sheet, animated: true)
    }

    static func presentCreatePlaylistAlert(from presenter: UIViewController, initialSong: Song? = nil, completion: ((Playlist) -> Void)? = nil) {
        let alert = UIAlertController(title: "New Playlist", message: "Give your playlist a name.", preferredStyle: .alert)
        alert.addTextField { tf in
            tf.placeholder = "My Playlist"
            tf.autocapitalizationType = .words
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Create", style: .default) { _ in
            let name = alert.textFields?.first?.text ?? ""
            let initial = initialSong != nil ? [initialSong!] : []
            let pl = LibraryStore.shared.createPlaylist(title: name, subtitle: "\(initial.count) songs", initialSongs: initial)
            showToast("Created \"\(pl.title)\"", in: presenter)
            completion?(pl)
        })
        presenter.present(alert, animated: true)
    }

    static func presentSleepTimerSheet(from presenter: UIViewController, sourceView: UIView? = nil) {
        let current = AudioSettingsManager.shared.sleepTimerRemainingText
        let msg = current != nil ? "Active: \(current!)" : "Stop audio automatically after:"
        let sheet = UIAlertController(title: "Sleep Timer", message: msg, preferredStyle: .actionSheet)

        let options: [SleepTimerOption] = [.minutes(5), .minutes(10), .minutes(15), .minutes(30), .minutes(45), .minutes(60), .endOfTrack]
        for opt in options {
            sheet.addAction(UIAlertAction(title: opt.label, style: .default) { _ in
                AudioSettingsManager.shared.setSleepTimer(opt)
                showToast("Sleep timer: \(opt.label)", in: presenter)
            })
        }

        if AudioSettingsManager.shared.isSleepTimerActive {
            sheet.addAction(UIAlertAction(title: "Turn Off Timer", style: .destructive) { _ in
                AudioSettingsManager.shared.cancelSleepTimer()
                showToast("Sleep timer off", in: presenter)
            })
        }

        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = sourceView ?? presenter.view
        }
        presenter.present(sheet, animated: true)
    }

    static func presentPlaybackSpeedSheet(from presenter: UIViewController, sourceView: UIView? = nil) {
        let currentSpeed = AudioSettingsManager.shared.playbackSpeed
        let sheet = UIAlertController(title: "Playback Speed", message: String(format: "Current: %.2gx", currentSpeed), preferredStyle: .actionSheet)
        let speeds: [Float] = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0]
        for spd in speeds {
            let label = spd == 1.0 ? "1.0x (Normal)" : String(format: "%.2gx", spd)
            let title = abs(spd - currentSpeed) < 0.01 ? "✓ \(label)" : label
            sheet.addAction(UIAlertAction(title: title, style: .default) { _ in
                AudioSettingsManager.shared.playbackSpeed = spd
                showToast("Speed: \(label)", in: presenter)
            })
        }
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = sourceView ?? presenter.view
        }
        presenter.present(sheet, animated: true)
    }

    /// Spotify-style crisp inverted floating pill toast with tactile spring entrance
    static func showToast(_ message: String, in presenter: UIViewController) {
        DispatchQueue.main.async {
            let container = UIView()
            container.translatesAutoresizingMaskIntoConstraints = false
            container.backgroundColor = FreqaTheme.textPrimary
            container.layer.cornerRadius = 20
            container.layer.cornerCurve = .continuous
            container.layer.shadowColor = UIColor.black.cgColor
            container.layer.shadowOpacity = 0.32
            container.layer.shadowOffset = CGSize(width: 0, height: 8)
            container.layer.shadowRadius = 16
            container.alpha = 0
            container.transform = CGAffineTransform(translationX: 0, y: 14).scaledBy(x: 0.94, y: 0.94)

            let dot = UIView()
            dot.translatesAutoresizingMaskIntoConstraints = false
            dot.backgroundColor = FreqaTheme.accent
            dot.layer.cornerRadius = 3.5
            dot.widthAnchor.constraint(equalToConstant: 7).isActive = true
            dot.heightAnchor.constraint(equalToConstant: 7).isActive = true

            let label = UILabel()
            label.text = message
            label.font = .systemFont(ofSize: 13.5, weight: .bold)
            label.textColor = FreqaTheme.canvas
            label.numberOfLines = 1
            label.lineBreakMode = .byTruncatingTail

            let stack = UIStackView(arrangedSubviews: [dot, label])
            stack.translatesAutoresizingMaskIntoConstraints = false
            stack.axis = .horizontal
            stack.alignment = .center
            stack.spacing = 8
            container.addSubview(stack)

            let hostView = presenter.view.window ?? presenter.view!
            hostView.addSubview(container)

            NSLayoutConstraint.activate([
                stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 10),
                stack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -10),
                stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
                stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -18),

                container.centerXAnchor.constraint(equalTo: hostView.centerXAnchor),
                container.bottomAnchor.constraint(equalTo: hostView.safeAreaLayoutGuide.bottomAnchor, constant: -122),
                container.widthAnchor.constraint(lessThanOrEqualTo: hostView.widthAnchor, constant: -36)
            ])

            FreqaSpring.snappy {
                container.alpha = 1.0
                container.transform = .identity
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                UIView.animate(withDuration: 0.24, animations: {
                    container.alpha = 0
                    container.transform = CGAffineTransform(translationX: 0, y: 10)
                }) { _ in
                    container.removeFromSuperview()
                }
            }
        }
    }
}

// MARK: - Editorial Spotify-Style Artist Hero Page

class ArtistViewController: UIViewController, UITableViewDelegate, UITableViewDataSource {
    private let artistName: String
    private var songs: [Song] = []
    private let tableView = UITableView(frame: .zero, style: .plain)

    private let heroBackdropView = UIView()
    private let heroWashLayer = CAGradientLayer()
    private var heroBackdropTopConstraint: NSLayoutConstraint!
    private let heroArtworkView = UIImageView()
    private let metaSubtitleLabel = UILabel()
    private let followButton = UIButton(type: .system)
    private let shuffleButton = UIButton(type: .system)
    private let playFabButton = UIButton(type: .system)
    private let spinner = UIActivityIndicatorView(style: .medium)

    init(artistName: String) {
        self.artistName = artistName
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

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

        if navigationController?.viewControllers.first == self {
            navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .close, target: self, action: #selector(closeSelf))
        }
        setupHeroBackdrop()
        setupHeaderAndTable()
        loadArtistSongs()
        NotificationCenter.default.addObserver(self, selector: #selector(refreshNowPlaying), name: .nowPlayingUpdated, object: nil)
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
            heroBackdropView.heightAnchor.constraint(equalToConstant: 410)
        ])
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func closeSelf() { dismiss(animated: true) }
    @objc private func refreshNowPlaying() { tableView.reloadData() }

    private func setupHeaderAndTable() {
        let header = UIView(frame: CGRect(x: 0, y: 0, width: view.bounds.width, height: 292))
        header.backgroundColor = .clear

        let avatarShadow = UIView()
        avatarShadow.translatesAutoresizingMaskIntoConstraints = false
        avatarShadow.layer.shadowColor = UIColor.black.cgColor
        avatarShadow.layer.shadowOpacity = 0.45
        avatarShadow.layer.shadowOffset = CGSize(width: 0, height: 10)
        avatarShadow.layer.shadowRadius = 18
        header.addSubview(avatarShadow)

        heroArtworkView.translatesAutoresizingMaskIntoConstraints = false
        heroArtworkView.contentMode = .scaleAspectFill
        heroArtworkView.layer.cornerRadius = 56
        heroArtworkView.clipsToBounds = true
        heroArtworkView.backgroundColor = FreqaTheme.surfaceElevated
        heroArtworkView.layer.borderWidth = 1.0
        heroArtworkView.layer.borderColor = UIColor.white.withAlphaComponent(0.16).cgColor
        heroArtworkView.image = UIImage(systemName: "person.fill")
        heroArtworkView.tintColor = FreqaTheme.textTertiary
        avatarShadow.addSubview(heroArtworkView)

        let nameLabel = UILabel()
        nameLabel.text = artistName
        nameLabel.font = FreqaType.display(30)
        nameLabel.textColor = FreqaTheme.textPrimary
        nameLabel.numberOfLines = 2
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(nameLabel)

        metaSubtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        metaSubtitleLabel.text = "Artist"
        metaSubtitleLabel.font = FreqaType.subtitle(13)
        metaSubtitleLabel.textColor = FreqaTheme.textSecondary
        header.addSubview(metaSubtitleLabel)

        followButton.translatesAutoresizingMaskIntoConstraints = false
        followButton.layer.cornerRadius = 16
        followButton.layer.cornerCurve = .continuous
        followButton.layer.borderWidth = 1.0
        followButton.titleLabel?.font = FreqaType.chip(13)
        followButton.contentEdgeInsets = UIEdgeInsets(top: 6, left: 16, bottom: 6, right: 16)
        followButton.addTarget(self, action: #selector(toggleFollow), for: .touchUpInside)
        header.addSubview(followButton)

        let shuffleCfg = UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold)
        shuffleButton.translatesAutoresizingMaskIntoConstraints = false
        shuffleButton.setImage(UIImage(systemName: "shuffle", withConfiguration: shuffleCfg), for: .normal)
        shuffleButton.tintColor = FreqaTheme.textSecondary
        shuffleButton.addTarget(self, action: #selector(shufflePlayTapped), for: .touchUpInside)
        header.addSubview(shuffleButton)

        let playCfg = UIImage.SymbolConfiguration(pointSize: 20, weight: .bold)
        playFabButton.translatesAutoresizingMaskIntoConstraints = false
        playFabButton.setImage(UIImage(systemName: "play.fill", withConfiguration: playCfg), for: .normal)
        playFabButton.backgroundColor = FreqaTheme.accent
        playFabButton.tintColor = .black
        playFabButton.layer.cornerRadius = 26
        playFabButton.layer.shadowColor = FreqaTheme.accent.cgColor
        playFabButton.layer.shadowOpacity = 0.32
        playFabButton.layer.shadowOffset = CGSize(width: 0, height: 6)
        playFabButton.layer.shadowRadius = 12
        playFabButton.addTarget(self, action: #selector(playTopTapped), for: .touchUpInside)
        header.addSubview(playFabButton)

        let popularLabel = UILabel()
        popularLabel.translatesAutoresizingMaskIntoConstraints = false
        popularLabel.text = "Popular"
        popularLabel.font = FreqaType.sectionTitle(18)
        popularLabel.textColor = FreqaTheme.textPrimary
        header.addSubview(popularLabel)

        NSLayoutConstraint.activate([
            avatarShadow.topAnchor.constraint(equalTo: header.topAnchor, constant: 12),
            avatarShadow.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 16),
            avatarShadow.widthAnchor.constraint(equalToConstant: 112),
            avatarShadow.heightAnchor.constraint(equalToConstant: 112),

            heroArtworkView.topAnchor.constraint(equalTo: avatarShadow.topAnchor),
            heroArtworkView.bottomAnchor.constraint(equalTo: avatarShadow.bottomAnchor),
            heroArtworkView.leadingAnchor.constraint(equalTo: avatarShadow.leadingAnchor),
            heroArtworkView.trailingAnchor.constraint(equalTo: avatarShadow.trailingAnchor),

            nameLabel.topAnchor.constraint(equalTo: avatarShadow.bottomAnchor, constant: 14),
            nameLabel.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 16),
            nameLabel.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -16),

            metaSubtitleLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 4),
            metaSubtitleLabel.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 16),

            followButton.topAnchor.constraint(equalTo: metaSubtitleLabel.bottomAnchor, constant: 14),
            followButton.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 16),
            followButton.heightAnchor.constraint(equalToConstant: 32),

            playFabButton.centerYAnchor.constraint(equalTo: followButton.centerYAnchor),
            playFabButton.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -16),
            playFabButton.widthAnchor.constraint(equalToConstant: 52),
            playFabButton.heightAnchor.constraint(equalToConstant: 52),

            shuffleButton.centerYAnchor.constraint(equalTo: playFabButton.centerYAnchor),
            shuffleButton.trailingAnchor.constraint(equalTo: playFabButton.leadingAnchor, constant: -14),
            shuffleButton.widthAnchor.constraint(equalToConstant: 38),
            shuffleButton.heightAnchor.constraint(equalToConstant: 38),

            popularLabel.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 16),
            popularLabel.bottomAnchor.constraint(equalTo: header.bottomAnchor, constant: -8)
        ])

        updateFollowButton()

        tableView.frame = view.bounds
        tableView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        tableView.delegate = self
        tableView.dataSource = self
        tableView.register(SongRowCell.self, forCellReuseIdentifier: SongRowCell.reuseId)
        tableView.rowHeight = 64
        tableView.tableHeaderView = header
        FreqaTheme.configureTableView(tableView)
        view.addSubview(tableView)

        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.color = FreqaTheme.accent
        spinner.hidesWhenStopped = true
        view.addSubview(spinner)
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: 80)
        ])
    }

    private func updateFollowButton() {
        let following = LibraryStore.shared.isFollowingArtist(artistName)
        followButton.setTitle(following ? "Following" : "Follow", for: .normal)
        followButton.setTitleColor(following ? FreqaTheme.accent : FreqaTheme.textPrimary, for: .normal)
        followButton.backgroundColor = following ? FreqaTheme.accentSoft : .clear
        followButton.layer.borderColor = (following ? FreqaTheme.accent : FreqaTheme.textSecondary.withAlphaComponent(0.5)).cgColor
    }

    @objc private func toggleFollow() {
        LibraryStore.shared.toggleFollowArtist(artistName)
        FreqaHaptics.light()
        followButton.transform = CGAffineTransform(scaleX: 0.92, y: 0.92)
        FreqaSpring.bouncy { self.followButton.transform = .identity }
        updateFollowButton()
    }

    @objc private func playTopTapped() {
        guard let first = songs.first else { return }
        FreqaHaptics.medium()
        playFabButton.transform = CGAffineTransform(scaleX: 0.90, y: 0.90)
        FreqaSpring.bouncy { self.playFabButton.transform = .identity }
        HiddenPlayerManager.shared.play(song: first, inQueue: songs, contextName: artistName)
    }

    @objc private func shufflePlayTapped() {
        guard !songs.isEmpty else { return }
        FreqaHaptics.light()
        let shuffled = songs.shuffled()
        HiddenPlayerManager.shared.play(song: shuffled[0], inQueue: shuffled, contextName: artistName)
    }

    private func loadArtistSongs() {
        spinner.startAnimating()
        YouTubeManager.shared.searchMusic(query: "\(artistName) top songs") { [weak self] fetched in
            guard let self = self else { return }
            self.spinner.stopAnimating()
            self.songs = fetched
            let plays = LibraryStore.shared.listeningHistory.filter { $0.artist.caseInsensitiveCompare(self.artistName) == .orderedSame }.count
            self.metaSubtitleLabel.text = plays > 0 ? "\(fetched.count) top tracks • \(plays) plays on Freqa" : "\(fetched.count) top tracks"
            self.tableView.reloadData()

            if let first = fetched.first {
                ImageLoader.shared.fetchImage(song: first, size: 400) { [weak self] img in
                    guard let self = self, let img = img else { return }
                    UIView.transition(with: self.heroArtworkView, duration: 0.3, options: .transitionCrossDissolve) {
                        self.heroArtworkView.image = img
                    }
                    ArtworkPaletteCache.shared.extract(from: img, cacheKey: "artist_\(self.artistName)") { [weak self] palette in
                        guard let self = self else { return }
                        self.heroWashLayer.colors = [
                            palette.vibrant.withAlphaComponent(0.85).cgColor,
                            palette.deep.withAlphaComponent(0.55).cgColor,
                            FreqaTheme.canvas.cgColor
                        ]
                    }
                }
            }
        }
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        let scrolled = scrollView.contentOffset.y + scrollView.adjustedContentInset.top
        heroBackdropTopConstraint.constant = min(0, -scrolled * 0.78)
        heroBackdropView.alpha = max(0.0, min(1.0, 1.0 - (scrolled / 300.0)))
        navigationItem.title = scrolled > 150 ? artistName : ""
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return songs.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: SongRowCell.reuseId, for: indexPath) as! SongRowCell
        let song = songs[indexPath.row]
        cell.configure(with: song, isNowPlaying: HiddenPlayerManager.shared.currentSong?.id == song.id, trackNumber: indexPath.row + 1) { [weak self] in
            guard let self = self else { return }
            SongContextMenu.presentSongOptions(for: song, from: self)
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        FreqaHaptics.light()
        HiddenPlayerManager.shared.play(song: songs[indexPath.row], inQueue: songs, contextName: artistName)
    }
}
