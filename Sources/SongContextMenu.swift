import UIKit

/// Reusable Spotify-style action sheets, playlist pickers, artist view, sleep timer, and playback speed menus.
final class SongContextMenu {

    static func presentSongOptions(for song: Song, from presenter: UIViewController, sourceView: UIView? = nil) {
        let sheet = UIAlertController(title: song.title, message: song.artist, preferredStyle: .actionSheet)

        // 1. Like / Unlike
        let isLiked = LibraryStore.shared.isLiked(song.id)
        sheet.addAction(UIAlertAction(title: isLiked ? "Remove from Liked Songs" : "Add to Liked Songs", style: .default) { _ in
            LibraryStore.shared.toggleLike(song)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        })

        // 2. Add to Playlist
        sheet.addAction(UIAlertAction(title: "Add to Playlist...", style: .default) { _ in
            presentPlaylistPicker(for: song, from: presenter)
        })

        // 3. Play Next / Add to Queue
        sheet.addAction(UIAlertAction(title: "Play Next", style: .default) { _ in
            HiddenPlayerManager.shared.playNext(song)
            showToast("Playing next: \(song.title)", in: presenter)
        })

        sheet.addAction(UIAlertAction(title: "Add to Queue", style: .default) { _ in
            HiddenPlayerManager.shared.addToQueue(song)
            showToast("Added to queue", in: presenter)
        })

        // 4. Song Radio
        sheet.addAction(UIAlertAction(title: "Go to Song Radio", style: .default) { _ in
            showToast("Starting \(song.title) Radio...", in: presenter)
            HiddenPlayerManager.shared.startSongRadio(from: song)
        })

        // 5. View Artist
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

        // 6. Download / Delete Download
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

        // 7. Share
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

        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = presenter.view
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

    static func showToast(_ message: String, in presenter: UIViewController) {
        DispatchQueue.main.async {
            let toast = UILabel()
            toast.text = "  \(message)  "
            toast.font = .systemFont(ofSize: 13, weight: .semibold)
            toast.textColor = .white
            toast.backgroundColor = UIColor.black.withAlphaComponent(0.84)
            toast.textAlignment = .center
            toast.layer.cornerRadius = 16
            toast.clipsToBounds = true
            toast.alpha = 0
            toast.translatesAutoresizingMaskIntoConstraints = false

            let hostView = presenter.view.window ?? presenter.view!
            hostView.addSubview(toast)
            NSLayoutConstraint.activate([
                toast.centerXAnchor.constraint(equalTo: hostView.centerXAnchor),
                toast.bottomAnchor.constraint(equalTo: hostView.safeAreaLayoutGuide.bottomAnchor, constant: -115),
                toast.heightAnchor.constraint(equalToConstant: 34),
                toast.widthAnchor.constraint(lessThanOrEqualTo: hostView.widthAnchor, constant: -40)
            ])

            UIView.animate(withDuration: 0.22) { toast.alpha = 1.0 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                UIView.animate(withDuration: 0.25, animations: { toast.alpha = 0 }) { _ in
                    toast.removeFromSuperview()
                }
            }
        }
    }
}

// MARK: - Spotify-style Artist Page
class ArtistViewController: UIViewController, UITableViewDelegate, UITableViewDataSource {
    private let artistName: String
    private var songs: [Song] = []
    private let tableView = UITableView(frame: .zero, style: .plain)
    private let followButton = UIButton(type: .system)
    private let shufflePlayButton = UIButton(type: .system)
    private let spinner = UIActivityIndicatorView(style: .medium)

    init(artistName: String) {
        self.artistName = artistName
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = artistName
        view.backgroundColor = .systemBackground
        if navigationController?.viewControllers.first == self {
            navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .close, target: self, action: #selector(closeSelf))
        }
        setupHeaderAndTable()
        loadArtistSongs()
    }

    @objc private func closeSelf() { dismiss(animated: true) }

    private func setupHeaderAndTable() {
        let header = UIView(frame: CGRect(x: 0, y: 0, width: view.bounds.width, height: 140))

        let nameLabel = UILabel()
        nameLabel.text = artistName
        nameLabel.font = .systemFont(ofSize: 28, weight: .heavy)
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(nameLabel)

        followButton.translatesAutoresizingMaskIntoConstraints = false
        followButton.layer.cornerRadius = 18
        followButton.layer.borderWidth = 1
        followButton.titleLabel?.font = .systemFont(ofSize: 14, weight: .bold)
        followButton.addTarget(self, action: #selector(toggleFollow), for: .touchUpInside)
        header.addSubview(followButton)

        shufflePlayButton.translatesAutoresizingMaskIntoConstraints = false
        shufflePlayButton.setTitle("  Shuffle Play", for: .normal)
        shufflePlayButton.setImage(UIImage(systemName: "play.fill"), for: .normal)
        shufflePlayButton.backgroundColor = .spotifyGreen
        shufflePlayButton.tintColor = .black
        shufflePlayButton.setTitleColor(.black, for: .normal)
        shufflePlayButton.layer.cornerRadius = 18
        shufflePlayButton.titleLabel?.font = .systemFont(ofSize: 14, weight: .bold)
        shufflePlayButton.addTarget(self, action: #selector(shufflePlayTapped), for: .touchUpInside)
        header.addSubview(shufflePlayButton)

        NSLayoutConstraint.activate([
            nameLabel.topAnchor.constraint(equalTo: header.topAnchor, constant: 20),
            nameLabel.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 16),
            nameLabel.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -16),

            followButton.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 16),
            followButton.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 16),
            followButton.widthAnchor.constraint(equalToConstant: 118),
            followButton.heightAnchor.constraint(equalToConstant: 36),

            shufflePlayButton.centerYAnchor.constraint(equalTo: followButton.centerYAnchor),
            shufflePlayButton.leadingAnchor.constraint(equalTo: followButton.trailingAnchor, constant: 12),
            shufflePlayButton.widthAnchor.constraint(equalToConstant: 144),
            shufflePlayButton.heightAnchor.constraint(equalToConstant: 36)
        ])

        updateFollowButton()

        tableView.frame = view.bounds
        tableView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        tableView.delegate = self
        tableView.dataSource = self
        tableView.tableHeaderView = header
        tableView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 90, right: 0)
        view.addSubview(tableView)

        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.hidesWhenStopped = true
        view.addSubview(spinner)
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])
    }

    private func updateFollowButton() {
        let following = LibraryStore.shared.isFollowingArtist(artistName)
        followButton.setTitle(following ? "Following" : "Follow", for: .normal)
        followButton.setTitleColor(following ? .spotifyGreen : .label, for: .normal)
        followButton.layer.borderColor = (following ? UIColor.spotifyGreen : UIColor.secondaryLabel).cgColor
    }

    @objc private func toggleFollow() {
        LibraryStore.shared.toggleFollowArtist(artistName)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        updateFollowButton()
    }

    @objc private func shufflePlayTapped() {
        guard !songs.isEmpty else { return }
        let shuffled = songs.shuffled()
        HiddenPlayerManager.shared.play(song: shuffled[0], inQueue: shuffled, contextName: artistName)
    }

    private func loadArtistSongs() {
        spinner.startAnimating()
        YouTubeManager.shared.searchMusic(query: "\(artistName) top songs") { [weak self] fetched in
            self?.spinner.stopAnimating()
            self?.songs = fetched
            self?.tableView.reloadData()
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return songs.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "ArtistSongCell") ?? UITableViewCell(style: .subtitle, reuseIdentifier: "ArtistSongCell")
        let song = songs[indexPath.row]
        cell.textLabel?.text = "\(indexPath.row + 1).  \(song.title)"
        cell.textLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        cell.detailTextLabel?.text = song.artist
        cell.detailTextLabel?.textColor = .secondaryLabel
        cell.accessoryType = .detailButton
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        HiddenPlayerManager.shared.play(song: songs[indexPath.row], inQueue: songs, contextName: artistName)
    }

    func tableView(_ tableView: UITableView, accessoryButtonTappedForRowWith indexPath: IndexPath) {
        SongContextMenu.presentSongOptions(for: songs[indexPath.row], from: self)
    }
}
