import UIKit

class MainTabBarController: UITabBarController {

    let playerBar = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
    private let trackContentContainer = UIView()
    let coverImageView = UIImageView()
    private let miniEqView = AnimatedEqualizerView()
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
    private var hasPresentedMiniPlayer = false
    private var lastMiniSwipeDirection: CGFloat = 0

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

    /// Subtle spring icon bounce + light haptic whenever switching tabs
    override func tabBar(_ tabBar: UITabBar, didSelect item: UITabBarItem) {
        FreqaHaptics.select()
        guard let index = tabBar.items?.firstIndex(of: item) else { return }
        let tabButtons = tabBar.subviews.filter { String(describing: type(of: $0)).contains("TabBarButton") }
            .sorted { $0.frame.minX < $1.frame.minX }
        guard index < tabButtons.count else { return }
        let target = tabButtons[index]
        target.transform = CGAffineTransform(scaleX: 0.86, y: 0.86)
        FreqaSpring.bouncy {
            target.transform = .identity
        }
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
            connectionBanner.transform = CGAffineTransform(translationX: 0, y: -14).scaledBy(x: 0.94, y: 0.94)
            FreqaSpring.snappy {
                self.connectionBanner.alpha = 1.0
                self.connectionBanner.transform = .identity
            }
        } else {
            FreqaSpring.snappy({
                self.connectionBanner.alpha = 0.0
                self.connectionBanner.transform = CGAffineTransform(translationX: 0, y: -10)
            }) { _ in
                self.connectionBanner.isHidden = true
            }
        }
    }

    private func setupGlobalPlayerBar() {
        playerBar.translatesAutoresizingMaskIntoConstraints = false
        playerBar.isHidden = true
        playerBar.layer.cornerRadius = 15
        playerBar.layer.cornerCurve = .continuous
        playerBar.layer.borderWidth = 0.5
        playerBar.layer.borderColor = UIColor.label.withAlphaComponent(0.10).cgColor
        playerBar.clipsToBounds = true
        view.addSubview(playerBar)

        let tapGesture = UITapGestureRecognizer(target: self, action: #selector(expandPlayer))
        playerBar.contentView.addGestureRecognizer(tapGesture)
        playerBar.contentView.isUserInteractionEnabled = true

        // Interactive finger-tracking pan gesture on the mini-player to scrub to next/previous track
        let panGesture = UIPanGestureRecognizer(target: self, action: #selector(handleMiniPan(_:)))
        playerBar.contentView.addGestureRecognizer(panGesture)

        trackContentContainer.translatesAutoresizingMaskIntoConstraints = false
        trackContentContainer.isUserInteractionEnabled = false
        playerBar.contentView.addSubview(trackContentContainer)

        coverImageView.translatesAutoresizingMaskIntoConstraints = false
        coverImageView.contentMode = .scaleAspectFill
        coverImageView.layer.cornerRadius = 8
        coverImageView.layer.cornerCurve = .continuous
        coverImageView.clipsToBounds = true
        coverImageView.backgroundColor = .systemGray5
        trackContentContainer.addSubview(coverImageView)

        nowPlayingLabel.translatesAutoresizingMaskIntoConstraints = false
        nowPlayingLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        nowPlayingLabel.text = "Not Playing"

        miniEqView.translatesAutoresizingMaskIntoConstraints = false
        miniEqView.barColor = .spotifyGreen
        miniEqView.widthAnchor.constraint(equalToConstant: 12).isActive = true
        miniEqView.heightAnchor.constraint(equalToConstant: 11).isActive = true

        artistLabel.translatesAutoresizingMaskIntoConstraints = false
        artistLabel.font = .systemFont(ofSize: 12, weight: .regular)
        artistLabel.textColor = .secondaryLabel
        artistLabel.text = ""

        let subRow = UIStackView(arrangedSubviews: [miniEqView, artistLabel])
        subRow.axis = .horizontal
        subRow.spacing = 5
        subRow.alignment = .center

        let textStack = UIStackView(arrangedSubviews: [nowPlayingLabel, subRow])
        textStack.translatesAutoresizingMaskIntoConstraints = false
        textStack.axis = .vertical
        textStack.spacing = 2
        trackContentContainer.addSubview(textStack)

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
            playerBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 10),
            playerBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -10),
            playerBar.heightAnchor.constraint(equalToConstant: 60),

            trackContentContainer.leadingAnchor.constraint(equalTo: playerBar.contentView.leadingAnchor),
            trackContentContainer.topAnchor.constraint(equalTo: playerBar.contentView.topAnchor),
            trackContentContainer.bottomAnchor.constraint(equalTo: playerBar.contentView.bottomAnchor),
            trackContentContainer.trailingAnchor.constraint(equalTo: likeButton.leadingAnchor, constant: -4),

            coverImageView.leadingAnchor.constraint(equalTo: trackContentContainer.leadingAnchor, constant: 9),
            coverImageView.centerYAnchor.constraint(equalTo: trackContentContainer.centerYAnchor),
            coverImageView.widthAnchor.constraint(equalToConstant: 44),
            coverImageView.heightAnchor.constraint(equalToConstant: 44),

            textStack.leadingAnchor.constraint(equalTo: coverImageView.trailingAnchor, constant: 10),
            textStack.centerYAnchor.constraint(equalTo: trackContentContainer.centerYAnchor),
            textStack.trailingAnchor.constraint(equalTo: trackContentContainer.trailingAnchor, constant: -4),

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
        let isFirstShow = !hasPresentedMiniPlayer
        hasPresentedMiniPlayer = true
        currentPlayingSong = song

        if isFirstShow {
            playerBar.isHidden = false
            playerBar.alpha = 0
            playerBar.transform = CGAffineTransform(translationX: 0, y: 24).scaledBy(x: 0.96, y: 0.96)
            FreqaSpring.fluid {
                self.playerBar.alpha = 1
                self.playerBar.transform = .identity
            }
        } else {
            let enterOffset: CGFloat = lastMiniSwipeDirection != 0 ? -lastMiniSwipeDirection * 36 : 20
            lastMiniSwipeDirection = 0
            trackContentContainer.transform = CGAffineTransform(translationX: enterOffset, y: 0)
            trackContentContainer.alpha = 0.25
            FreqaSpring.snappy {
                self.trackContentContainer.transform = .identity
                self.trackContentContainer.alpha = 1.0
            }
        }

        nowPlayingLabel.text = song.title
        artistLabel.text = song.artist
        progressView.progress = 0.0
        updatePlayButtonUI()
        updateLikeButtonUI()
        ImageLoader.shared.fetchImage(song: song, size: 120) { [weak self] img in
            guard let self = self, self.currentPlayingSong?.id == song.id else { return }
            UIView.transition(with: self.coverImageView, duration: 0.28, options: .transitionCrossDissolve) {
                self.coverImageView.image = img ?? UIImage(systemName: "music.note")
            }
        }
    }

    @objc private func updatePlayButtonUI() {
        let playing = HiddenPlayerManager.shared.isPlaying
        let iconName = playing ? "pause.fill" : "play.fill"
        miniEqView.setAnimating(playing)
        UIView.transition(with: playPauseButton, duration: 0.18, options: .transitionCrossDissolve) {
            self.playPauseButton.setImage(UIImage(systemName: iconName), for: .normal)
        }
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
        FreqaHaptics.light()
        likeButton.transform = CGAffineTransform(scaleX: 1.32, y: 1.32)
        FreqaSpring.bouncy { self.likeButton.transform = .identity }
        updateLikeButtonUI()
    }

    @objc private func togglePlayPause() {
        FreqaHaptics.light()
        playPauseButton.transform = CGAffineTransform(scaleX: 0.84, y: 0.84)
        FreqaSpring.bouncy { self.playPauseButton.transform = .identity }
        if HiddenPlayerManager.shared.isPlaying {
            HiddenPlayerManager.shared.pause()
        } else {
            HiddenPlayerManager.shared.resume()
        }
    }

    @objc private func handleMiniPan(_ gesture: UIPanGestureRecognizer) {
        let tx = gesture.translation(in: playerBar).x
        let vx = gesture.velocity(in: playerBar).x
        switch gesture.state {
        case .changed:
            // Rubber-banded finger tracking on the mini-player content
            let damped = tx * 0.62
            trackContentContainer.transform = CGAffineTransform(translationX: damped, y: 0)
            trackContentContainer.alpha = max(0.35, 1.0 - abs(tx) / 220.0)
        case .ended, .cancelled:
            if tx < -55 || vx < -420 {
                lastMiniSwipeDirection = -1
                FreqaHaptics.medium()
                UIView.animate(withDuration: 0.16, animations: {
                    self.trackContentContainer.transform = CGAffineTransform(translationX: -80, y: 0)
                    self.trackContentContainer.alpha = 0
                }) { _ in
                    HiddenPlayerManager.shared.skipNext()
                }
            } else if tx > 55 || vx > 420 {
                lastMiniSwipeDirection = 1
                FreqaHaptics.medium()
                UIView.animate(withDuration: 0.16, animations: {
                    self.trackContentContainer.transform = CGAffineTransform(translationX: 80, y: 0)
                    self.trackContentContainer.alpha = 0
                }) { _ in
                    HiddenPlayerManager.shared.skipPrevious()
                }
            } else {
                FreqaSpring.snappy {
                    self.trackContentContainer.transform = .identity
                    self.trackContentContainer.alpha = 1.0
                }
            }
        default:
            break
        }
    }

    @objc private func expandPlayer() {
        guard let song = currentPlayingSong else { return }
        FreqaHaptics.soft()
        playerBar.transform = CGAffineTransform(scaleX: 0.97, y: 0.97)
        FreqaSpring.snappy { self.playerBar.transform = .identity }
        let playerVC = PlayerViewController()
        playerVC.song = song
        playerVC.modalPresentationStyle = .pageSheet
        present(playerVC, animated: true)
    }
}
