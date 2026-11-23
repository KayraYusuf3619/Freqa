import UIKit

class MainTabBarController: UITabBarController {

    let playerBar = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
    let coverImageView = UIImageView()
    let nowPlayingLabel = UILabel()
    let artistLabel = UILabel()
    let likeButton = UIButton(type: .system)
    let playPauseButton = UIButton(type: .system)
    let progressView = UIProgressView(progressViewStyle: .bar)

    var currentPlayingSong: Song?

    override func viewDidLoad() {
        super.viewDidLoad()
        setupTabs()
        setupGlobalPlayerBar()
        setupObservers()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private func setupTabs() {
        let homeVC = HomeViewController()
        let homeNav = UINavigationController(rootViewController: homeVC)
        homeNav.tabBarItem = UITabBarItem(title: "Home", image: UIImage(systemName: "house"), selectedImage: UIImage(systemName: "house.fill"))

        let searchVC = SearchViewController()
        let searchNav = UINavigationController(rootViewController: searchVC)
        searchNav.tabBarItem = UITabBarItem(title: "Search", image: UIImage(systemName: "magnifyingglass"), selectedImage: UIImage(systemName: "magnifyingglass.circle.fill"))

        let libraryVC = LibraryViewController()
        let libraryNav = UINavigationController(rootViewController: libraryVC)
        libraryNav.tabBarItem = UITabBarItem(title: "Your Library", image: UIImage(systemName: "play.square.stack"), selectedImage: UIImage(systemName: "play.square.stack.fill"))

        let settingsVC = SettingsViewController()
        let settingsNav = UINavigationController(rootViewController: settingsVC)
        settingsNav.tabBarItem = UITabBarItem(title: "Settings", image: UIImage(systemName: "gearshape"), selectedImage: UIImage(systemName: "gearshape.fill"))

        viewControllers = [homeNav, searchNav, libraryNav, settingsNav]
        tabBar.tintColor = .spotifyGreen
    }

    private func setupGlobalPlayerBar() {
        playerBar.translatesAutoresizingMaskIntoConstraints = false
        playerBar.isHidden = true
        playerBar.layer.cornerRadius = 12
        playerBar.layer.cornerCurve = .continuous
        playerBar.clipsToBounds = true
        view.addSubview(playerBar)

        let tapGesture = UITapGestureRecognizer(target: self, action: #selector(expandPlayer))
        playerBar.contentView.addGestureRecognizer(tapGesture)
        playerBar.contentView.isUserInteractionEnabled = true

        // Spotify-style swipe left/right on mini-player to skip tracks
        let swipeLeft = UISwipeGestureRecognizer(target: self, action: #selector(handleMiniSwipeLeft))
        swipeLeft.direction = .left
        playerBar.contentView.addGestureRecognizer(swipeLeft)

        let swipeRight = UISwipeGestureRecognizer(target: self, action: #selector(handleMiniSwipeRight))
        swipeRight.direction = .right
        playerBar.contentView.addGestureRecognizer(swipeRight)

        coverImageView.translatesAutoresizingMaskIntoConstraints = false
        coverImageView.contentMode = .scaleAspectFill
        coverImageView.layer.cornerRadius = 6
        coverImageView.clipsToBounds = true
        coverImageView.backgroundColor = .systemGray5
        playerBar.contentView.addSubview(coverImageView)

        nowPlayingLabel.translatesAutoresizingMaskIntoConstraints = false
        nowPlayingLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        nowPlayingLabel.text = "Not Playing"

        artistLabel.translatesAutoresizingMaskIntoConstraints = false
        artistLabel.font = .systemFont(ofSize: 12, weight: .regular)
        artistLabel.textColor = .secondaryLabel
        artistLabel.text = ""

        let textStack = UIStackView(arrangedSubviews: [nowPlayingLabel, artistLabel])
        textStack.translatesAutoresizingMaskIntoConstraints = false
        textStack.axis = .vertical
        textStack.spacing = 1
        playerBar.contentView.addSubview(textStack)

        likeButton.translatesAutoresizingMaskIntoConstraints = false
        likeButton.setImage(UIImage(systemName: "heart"), for: .normal)
        likeButton.tintColor = .secondaryLabel
        likeButton.addTarget(self, action: #selector(toggleLike), for: .touchUpInside)
        playerBar.contentView.addSubview(likeButton)

        playPauseButton.translatesAutoresizingMaskIntoConstraints = false
        playPauseButton.setImage(UIImage(systemName: "pause.fill"), for: .normal)
        playPauseButton.tintColor = .label
        playPauseButton.addTarget(self, action: #selector(togglePlayPause), for: .touchUpInside)
        playerBar.contentView.addSubview(playPauseButton)

        progressView.translatesAutoresizingMaskIntoConstraints = false
        progressView.tintColor = .spotifyGreen
        progressView.trackTintColor = UIColor.label.withAlphaComponent(0.1)
        progressView.progress = 0.0
        playerBar.contentView.addSubview(progressView)

        NSLayoutConstraint.activate([
            playerBar.bottomAnchor.constraint(equalTo: tabBar.topAnchor, constant: -8),
            playerBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),
            playerBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8),
            playerBar.heightAnchor.constraint(equalToConstant: 58),

            coverImageView.leadingAnchor.constraint(equalTo: playerBar.contentView.leadingAnchor, constant: 8),
            coverImageView.centerYAnchor.constraint(equalTo: playerBar.contentView.centerYAnchor),
            coverImageView.widthAnchor.constraint(equalToConstant: 42),
            coverImageView.heightAnchor.constraint(equalToConstant: 42),

            textStack.leadingAnchor.constraint(equalTo: coverImageView.trailingAnchor, constant: 10),
            textStack.centerYAnchor.constraint(equalTo: playerBar.contentView.centerYAnchor),
            textStack.trailingAnchor.constraint(equalTo: likeButton.leadingAnchor, constant: -6),

            likeButton.trailingAnchor.constraint(equalTo: playPauseButton.leadingAnchor, constant: -2),
            likeButton.centerYAnchor.constraint(equalTo: playerBar.contentView.centerYAnchor),
            likeButton.widthAnchor.constraint(equalToConstant: 38),
            likeButton.heightAnchor.constraint(equalToConstant: 38),

            playPauseButton.trailingAnchor.constraint(equalTo: playerBar.contentView.trailingAnchor, constant: -8),
            playPauseButton.centerYAnchor.constraint(equalTo: playerBar.contentView.centerYAnchor),
            playPauseButton.widthAnchor.constraint(equalToConstant: 40),
            playPauseButton.heightAnchor.constraint(equalToConstant: 40),

            progressView.bottomAnchor.constraint(equalTo: playerBar.contentView.bottomAnchor),
            progressView.leadingAnchor.constraint(equalTo: playerBar.contentView.leadingAnchor),
            progressView.trailingAnchor.constraint(equalTo: playerBar.contentView.trailingAnchor),
            progressView.heightAnchor.constraint(equalToConstant: 2.5)
        ])
    }

    private func setupObservers() {
        NotificationCenter.default.addObserver(self, selector: #selector(handleSongChange), name: .nowPlayingUpdated, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(updatePlayButtonUI), name: .playbackStateChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(updateProgressUI), name: .timeUpdated, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(updateLikeButtonUI), name: .likedSongsUpdated, object: nil)
    }

    @objc private func handleSongChange(_ notification: Notification) {
        guard let song = notification.object as? Song else { return }
        currentPlayingSong = song
        playerBar.isHidden = false
        nowPlayingLabel.text = song.title
        artistLabel.text = song.artist
        progressView.progress = 0.0
        updatePlayButtonUI()
        updateLikeButtonUI()
        ImageLoader.shared.load(
            urlString: song.coverUrl,
            size: 120,
            into: coverImageView,
            placeholder: UIImage(systemName: "music.note")
        )
    }

    @objc private func updatePlayButtonUI() {
        let iconName = HiddenPlayerManager.shared.isPlaying ? "pause.fill" : "play.fill"
        playPauseButton.setImage(UIImage(systemName: iconName), for: .normal)
    }

    @objc private func updateLikeButtonUI() {
        guard let song = currentPlayingSong else { return }
        let liked = LibraryStore.shared.isLiked(song.id)
        likeButton.setImage(UIImage(systemName: liked ? "heart.fill" : "heart"), for: .normal)
        likeButton.tintColor = liked ? .spotifyGreen : .secondaryLabel
    }

    @objc private func updateProgressUI(_ notification: Notification) {
        guard let timeData = notification.userInfo as? [String: Double],
              let currentTime = timeData["currentTime"],
              let duration = timeData["duration"],
              duration > 0 else { return }
        let progress = Float(min(1.0, max(0.0, currentTime / duration)))
        progressView.setProgress(progress, animated: false)
    }

    @objc private func toggleLike() {
        guard let song = currentPlayingSong else { return }
        LibraryStore.shared.toggleLike(song)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        updateLikeButtonUI()
    }

    @objc private func togglePlayPause() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if HiddenPlayerManager.shared.isPlaying {
            HiddenPlayerManager.shared.pause()
        } else {
            HiddenPlayerManager.shared.resume()
        }
    }

    @objc private func handleMiniSwipeLeft() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        HiddenPlayerManager.shared.skipNext()
    }

    @objc private func handleMiniSwipeRight() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        HiddenPlayerManager.shared.skipPrevious()
    }

    @objc private func expandPlayer() {
        guard let song = currentPlayingSong else { return }
        let playerVC = PlayerViewController()
        playerVC.song = song
        playerVC.modalPresentationStyle = .pageSheet
        present(playerVC, animated: true)
    }
}
