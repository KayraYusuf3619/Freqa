import UIKit

class MainTabBarController: UITabBarController {

    let playerBar = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
    let coverImageView = UIImageView()
    let nowPlayingLabel = UILabel()
    let artistLabel = UILabel()
    let likeButton = UIButton(type: .system)
    let playPauseButton = UIButton(type: .system)
    let progressView = UIProgressView(progressViewStyle: .bar)

    // No / Low Connection Floating Banner
    private let connectionBanner = UIView()
    private let connectionIcon = UIImageView()
    private let connectionLabel = UILabel()

    var currentPlayingSong: Song?

    override func viewDidLoad() {
        super.viewDidLoad()
        setupTabs()
        setupGlobalPlayerBar()
        setupConnectionBanner()
        setupObservers()
        updateConnectionBanner()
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

    private func setupConnectionBanner() {
        connectionBanner.translatesAutoresizingMaskIntoConstraints = false
        connectionBanner.layer.cornerRadius = 16
        connectionBanner.layer.cornerCurve = .continuous
        connectionBanner.isHidden = true
        connectionBanner.alpha = 0
        view.addSubview(connectionBanner)

        connectionIcon.translatesAutoresizingMaskIntoConstraints = false
        connectionIcon.tintColor = .white
        connectionIcon.contentMode = .scaleAspectFit

        connectionLabel.translatesAutoresizingMaskIntoConstraints = false
        connectionLabel.font = .systemFont(ofSize: 12, weight: .bold)
        connectionLabel.textColor = .white

        let stack = UIStackView(arrangedSubviews: [connectionIcon, connectionLabel])
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .horizontal
        stack.spacing = 6
        stack.alignment = .center
        connectionBanner.addSubview(stack)

        NSLayoutConstraint.activate([
            connectionBanner.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 6),
            connectionBanner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            connectionBanner.heightAnchor.constraint(equalToConstant: 32),

            connectionIcon.widthAnchor.constraint(equalToConstant: 15),
            connectionIcon.heightAnchor.constraint(equalToConstant: 15),

            stack.leadingAnchor.constraint(equalTo: connectionBanner.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: connectionBanner.trailingAnchor, constant: -14),
            stack.centerYAnchor.constraint(equalTo: connectionBanner.centerYAnchor)
        ])
    }

    @objc private func updateConnectionBanner() {
        let status = NetworkMonitor.shared.currentStatus
        switch status {
        case .offline:
            connectionBanner.backgroundColor = UIColor.systemRed.withAlphaComponent(0.92)
            connectionIcon.image = UIImage(systemName: "wifi.slash")
            connectionLabel.text = "No Internet Connection • Offline Mode"
            showBanner(true)
        case .constrained:
            connectionBanner.backgroundColor = UIColor.systemOrange.withAlphaComponent(0.92)
            connectionIcon.image = UIImage(systemName: "antenna.radiowaves.left.and.right.slash")
            connectionLabel.text = "Low Connection"
            showBanner(true)
        case .wifi, .cellular:
            showBanner(false)
        }
    }

    private func showBanner(_ visible: Bool) {
        if visible {
            connectionBanner.isHidden = false
            UIView.animate(withDuration: 0.25) {
                self.connectionBanner.alpha = 1.0
            }
        } else {
            UIView.animate(withDuration: 0.25, animations: {
                self.connectionBanner.alpha = 0.0
            }) { _ in
                self.connectionBanner.isHidden = true
            }
        }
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
        NotificationCenter.default.addObserver(self, selector: #selector(updateConnectionBanner), name: NetworkMonitor.statusChangedNotification, object: nil)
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
            song: song,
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
