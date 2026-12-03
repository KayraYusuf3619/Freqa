import UIKit

class MainTabBarController: UITabBarController {

    // Floating Dynamic Artwork-Tinted Mini-Player (Spotify Encore craft)
    private let playerShadowHost = UIView()
    let playerBar = UIView()
    private let playerGradient = CAGradientLayer()
    private let trackContentContainer = UIView()
    let coverImageView = UIImageView()
    private let miniEqView = AnimatedEqualizerView()
    let nowPlayingLabel = UILabel()
    let artistLabel = UILabel()
    let likeButton = UIButton(type: .system)
    let playPauseButton = UIButton(type: .system)
    private let progressTrack = UIView()
    private let progressFill = UIView()
    private var progressFillWidthConstraint: NSLayoutConstraint!
    private var currentProgressFraction: CGFloat = 0

    // Bottom Gradient Scrim behind floating mini-player + tab bar
    private let bottomScrim = UIView()
    private let bottomScrimGradient = CAGradientLayer()

    // No / Low Connection Floating Banner
    private let connectionBanner = UIView()
    private let connectionIcon = UIImageView()
    private let connectionLabel = UILabel()

    var currentPlayingSong: Song?
    private var hasPresentedMiniPlayer = false
    private var lastMiniSwipeDirection: CGFloat = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = FreqaTheme.canvas
        setupTabs()
        setupBottomScrim()
        setupGlobalPlayerBar()
        setupConnectionBanner()
        setupObservers()
        updateConnectionBanner()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        playerGradient.frame = playerBar.bounds
        bottomScrimGradient.frame = bottomScrim.bounds
        updateProgressFillLayout()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private func setupTabs() {
        let homeVC = HomeViewController()
        let homeNav = UINavigationController(rootViewController: homeVC)
        homeNav.tabBarItem = UITabBarItem(
            title: "Home",
            image: UIImage(systemName: "house"),
            selectedImage: UIImage(systemName: "house.fill")
        )

        let searchVC = SearchViewController()
        let searchNav = UINavigationController(rootViewController: searchVC)
        searchNav.tabBarItem = UITabBarItem(
            title: "Search",
            image: UIImage(systemName: "magnifyingglass"),
            selectedImage: UIImage(systemName: "magnifyingglass", withConfiguration: UIImage.SymbolConfiguration(weight: .heavy))
        )

        let libraryVC = LibraryViewController()
        let libraryNav = UINavigationController(rootViewController: libraryVC)
        libraryNav.tabBarItem = UITabBarItem(
            title: "Your Library",
            image: UIImage(systemName: "books.vertical"),
            selectedImage: UIImage(systemName: "books.vertical.fill")
        )

        let settingsVC = SettingsViewController()
        let settingsNav = UINavigationController(rootViewController: settingsVC)
        settingsNav.tabBarItem = UITabBarItem(
            title: "Settings",
            image: UIImage(systemName: "gearshape"),
            selectedImage: UIImage(systemName: "gearshape.fill")
        )

        viewControllers = [homeNav, searchNav, libraryNav, settingsNav]
        tabBar.tintColor = FreqaTheme.textPrimary
        tabBar.unselectedItemTintColor = FreqaTheme.textSecondary
    }

    override func tabBar(_ tabBar: UITabBar, didSelect item: UITabBarItem) {
        FreqaHaptics.select()
        guard let index = tabBar.items?.firstIndex(of: item) else { return }
        let tabButtons = tabBar.subviews.filter { String(describing: type(of: $0)).contains("TabBarButton") }
            .sorted { $0.frame.minX < $1.frame.minX }
        guard index < tabButtons.count else { return }
        let target = tabButtons[index]
        target.transform = CGAffineTransform(scaleX: 0.88, y: 0.88)
        FreqaSpring.bouncy {
            target.transform = .identity
        }
    }

    private func setupBottomScrim() {
        bottomScrim.translatesAutoresizingMaskIntoConstraints = false
        bottomScrim.isUserInteractionEnabled = false
        bottomScrimGradient.colors = [
            UIColor.clear.cgColor,
            UIColor.black.withAlphaComponent(0.32).cgColor,
            UIColor.black.withAlphaComponent(0.62).cgColor
        ]
        bottomScrimGradient.locations = [0.0, 0.55, 1.0]
        bottomScrim.layer.addSublayer(bottomScrimGradient)
        view.insertSubview(bottomScrim, belowSubview: tabBar)

        NSLayoutConstraint.activate([
            bottomScrim.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bottomScrim.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bottomScrim.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            bottomScrim.topAnchor.constraint(equalTo: tabBar.topAnchor, constant: -82)
        ])
    }

    private func setupConnectionBanner() {
        connectionBanner.translatesAutoresizingMaskIntoConstraints = false
        connectionBanner.layer.cornerRadius = 16
        connectionBanner.layer.cornerCurve = .continuous
        connectionBanner.layer.shadowColor = UIColor.black.cgColor
        connectionBanner.layer.shadowOpacity = 0.28
        connectionBanner.layer.shadowOffset = CGSize(width: 0, height: 6)
        connectionBanner.layer.shadowRadius = 12
        connectionBanner.isHidden = true
        connectionBanner.alpha = 0
        view.addSubview(connectionBanner)

        connectionIcon.translatesAutoresizingMaskIntoConstraints = false
        connectionIcon.tintColor = .white
        connectionIcon.contentMode = .scaleAspectFit

        connectionLabel.translatesAutoresizingMaskIntoConstraints = false
        connectionLabel.font = FreqaType.caption(12)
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
            connectionBanner.backgroundColor = FreqaTheme.danger.withAlphaComponent(0.95)
            connectionIcon.image = UIImage(systemName: "wifi.slash")
            connectionLabel.text = "Offline Mode • Showing Saved Music"
            showBanner(true)
        case .constrained:
            connectionBanner.backgroundColor = FreqaTheme.warning.withAlphaComponent(0.95)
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
        playerShadowHost.translatesAutoresizingMaskIntoConstraints = false
        playerShadowHost.isHidden = true
        playerShadowHost.layer.shadowColor = UIColor.black.cgColor
        playerShadowHost.layer.shadowOpacity = 0.42
        playerShadowHost.layer.shadowOffset = CGSize(width: 0, height: 8)
        playerShadowHost.layer.shadowRadius = 16
        view.addSubview(playerShadowHost)

        playerBar.translatesAutoresizingMaskIntoConstraints = false
        playerBar.backgroundColor = ArtworkPalette.fallback.primary
        playerBar.layer.cornerRadius = 11
        playerBar.layer.cornerCurve = .continuous
        playerBar.layer.borderWidth = 0.5
        playerBar.layer.borderColor = UIColor.white.withAlphaComponent(0.14).cgColor
        playerBar.clipsToBounds = true
        playerShadowHost.addSubview(playerBar)

        playerGradient.colors = [
            ArtworkPalette.fallback.primary.cgColor,
            ArtworkPalette.fallback.deep.cgColor
        ]
        playerGradient.startPoint = CGPoint(x: 0.0, y: 0.0)
        playerGradient.endPoint = CGPoint(x: 1.0, y: 1.0)
        playerBar.layer.insertSublayer(playerGradient, at: 0)

        let tapGesture = UITapGestureRecognizer(target: self, action: #selector(expandPlayer))
        playerBar.addGestureRecognizer(tapGesture)
        playerBar.isUserInteractionEnabled = true

        let panGesture = UIPanGestureRecognizer(target: self, action: #selector(handleMiniPan(_:)))
        playerBar.addGestureRecognizer(panGesture)

        trackContentContainer.translatesAutoresizingMaskIntoConstraints = false
        trackContentContainer.isUserInteractionEnabled = false
        playerBar.addSubview(trackContentContainer)

        coverImageView.translatesAutoresizingMaskIntoConstraints = false
        coverImageView.contentMode = .scaleAspectFill
        coverImageView.layer.cornerRadius = 6
        coverImageView.layer.cornerCurve = .continuous
        coverImageView.clipsToBounds = true
        coverImageView.backgroundColor = UIColor.white.withAlphaComponent(0.12)
        coverImageView.layer.borderWidth = 0.5
        coverImageView.layer.borderColor = UIColor.white.withAlphaComponent(0.14).cgColor
        trackContentContainer.addSubview(coverImageView)

        nowPlayingLabel.translatesAutoresizingMaskIntoConstraints = false
        nowPlayingLabel.font = .systemFont(ofSize: 13.5, weight: .bold)
        nowPlayingLabel.textColor = .white
        nowPlayingLabel.text = "Not Playing"

        miniEqView.translatesAutoresizingMaskIntoConstraints = false
        miniEqView.barColor = FreqaTheme.accent
        miniEqView.widthAnchor.constraint(equalToConstant: 11).isActive = true
        miniEqView.heightAnchor.constraint(equalToConstant: 10).isActive = true

        artistLabel.translatesAutoresizingMaskIntoConstraints = false
        artistLabel.font = .systemFont(ofSize: 12, weight: .medium)
        artistLabel.textColor = UIColor.white.withAlphaComponent(0.74)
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

        let heartCfg = UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold)
        likeButton.translatesAutoresizingMaskIntoConstraints = false
        likeButton.setImage(UIImage(systemName: "heart", withConfiguration: heartCfg), for: .normal)
        likeButton.tintColor = UIColor.white.withAlphaComponent(0.78)
        likeButton.addTarget(self, action: #selector(toggleLike), for: .touchUpInside)
        playerBar.addSubview(likeButton)

        let playCfg = UIImage.SymbolConfiguration(pointSize: 19, weight: .bold)
        playPauseButton.translatesAutoresizingMaskIntoConstraints = false
        playPauseButton.setImage(UIImage(systemName: "pause.fill", withConfiguration: playCfg), for: .normal)
        playPauseButton.tintColor = .white
        playPauseButton.addTarget(self, action: #selector(togglePlayPause), for: .touchUpInside)
        playerBar.addSubview(playPauseButton)

        // Inset rounded Spotify-style hairline progress indicator along bottom
        progressTrack.translatesAutoresizingMaskIntoConstraints = false
        progressTrack.backgroundColor = UIColor.white.withAlphaComponent(0.22)
        progressTrack.layer.cornerRadius = 1.25
        progressTrack.clipsToBounds = true
        playerBar.addSubview(progressTrack)

        progressFill.translatesAutoresizingMaskIntoConstraints = false
        progressFill.backgroundColor = .white
        progressFill.layer.cornerRadius = 1.25
        progressTrack.addSubview(progressFill)
        progressFillWidthConstraint = progressFill.widthAnchor.constraint(equalToConstant: 0)

        NSLayoutConstraint.activate([
            playerShadowHost.bottomAnchor.constraint(equalTo: tabBar.topAnchor, constant: -8),
            playerShadowHost.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),
            playerShadowHost.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8),
            playerShadowHost.heightAnchor.constraint(equalToConstant: 58),

            playerBar.topAnchor.constraint(equalTo: playerShadowHost.topAnchor),
            playerBar.bottomAnchor.constraint(equalTo: playerShadowHost.bottomAnchor),
            playerBar.leadingAnchor.constraint(equalTo: playerShadowHost.leadingAnchor),
            playerBar.trailingAnchor.constraint(equalTo: playerShadowHost.trailingAnchor),

            trackContentContainer.leadingAnchor.constraint(equalTo: playerBar.leadingAnchor),
            trackContentContainer.topAnchor.constraint(equalTo: playerBar.topAnchor),
            trackContentContainer.bottomAnchor.constraint(equalTo: playerBar.bottomAnchor),
            trackContentContainer.trailingAnchor.constraint(equalTo: likeButton.leadingAnchor, constant: -4),

            coverImageView.leadingAnchor.constraint(equalTo: trackContentContainer.leadingAnchor, constant: 8),
            coverImageView.centerYAnchor.constraint(equalTo: trackContentContainer.centerYAnchor, constant: -1),
            coverImageView.widthAnchor.constraint(equalToConstant: 42),
            coverImageView.heightAnchor.constraint(equalToConstant: 42),

            textStack.leadingAnchor.constraint(equalTo: coverImageView.trailingAnchor, constant: 10),
            textStack.centerYAnchor.constraint(equalTo: trackContentContainer.centerYAnchor, constant: -1),
            textStack.trailingAnchor.constraint(equalTo: trackContentContainer.trailingAnchor, constant: -4),

            likeButton.trailingAnchor.constraint(equalTo: playPauseButton.leadingAnchor, constant: -2),
            likeButton.centerYAnchor.constraint(equalTo: playerBar.centerYAnchor, constant: -1),
            likeButton.widthAnchor.constraint(equalToConstant: 38),
            likeButton.heightAnchor.constraint(equalToConstant: 38),

            playPauseButton.trailingAnchor.constraint(equalTo: playerBar.trailingAnchor, constant: -8),
            playPauseButton.centerYAnchor.constraint(equalTo: playerBar.centerYAnchor, constant: -1),
            playPauseButton.widthAnchor.constraint(equalToConstant: 40),
            playPauseButton.heightAnchor.constraint(equalToConstant: 40),

            progressTrack.bottomAnchor.constraint(equalTo: playerBar.bottomAnchor, constant: -1.5),
            progressTrack.leadingAnchor.constraint(equalTo: playerBar.leadingAnchor, constant: 10),
            progressTrack.trailingAnchor.constraint(equalTo: playerBar.trailingAnchor, constant: -10),
            progressTrack.heightAnchor.constraint(equalToConstant: 2.5),

            progressFill.leadingAnchor.constraint(equalTo: progressTrack.leadingAnchor),
            progressFill.topAnchor.constraint(equalTo: progressTrack.topAnchor),
            progressFill.bottomAnchor.constraint(equalTo: progressTrack.bottomAnchor),
            progressFillWidthConstraint
        ])
    }

    private func updateProgressFillLayout() {
        let trackWidth = progressTrack.bounds.width
        guard trackWidth > 0 else { return }
        progressFillWidthConstraint.constant = trackWidth * currentProgressFraction
    }

    private func applyMiniPlayerPalette(_ palette: ArtworkPalette) {
        let topColor = palette.primary
        let bottomColor = palette.deep

        let colorAnim = CABasicAnimation(keyPath: "colors")
        colorAnim.fromValue = playerGradient.colors
        colorAnim.toValue = [topColor.cgColor, bottomColor.cgColor]
        colorAnim.duration = 0.45
        colorAnim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        playerGradient.add(colorAnim, forKey: "paletteShift")
        playerGradient.colors = [topColor.cgColor, bottomColor.cgColor]

        UIView.animate(withDuration: 0.4) {
            self.playerBar.backgroundColor = topColor
        }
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
            playerShadowHost.isHidden = false
            playerShadowHost.alpha = 0
            playerShadowHost.transform = CGAffineTransform(translationX: 0, y: 24).scaledBy(x: 0.96, y: 0.96)
            FreqaSpring.fluid {
                self.playerShadowHost.alpha = 1
                self.playerShadowHost.transform = .identity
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
        currentProgressFraction = 0
        updateProgressFillLayout()
        updatePlayButtonUI()
        updateLikeButtonUI()

        ImageLoader.shared.fetchImage(song: song, size: 160) { [weak self] img in
            guard let self = self, self.currentPlayingSong?.id == song.id else { return }
            UIView.transition(with: self.coverImageView, duration: 0.26, options: .transitionCrossDissolve) {
                self.coverImageView.image = img ?? UIImage(systemName: "music.note")
            }
            ArtworkPaletteCache.shared.extract(from: img, cacheKey: song.id) { [weak self] palette in
                guard let self = self, self.currentPlayingSong?.id == song.id else { return }
                self.applyMiniPlayerPalette(palette)
            }
        }
    }

    @objc private func updatePlayButtonUI() {
        let playing = HiddenPlayerManager.shared.isPlaying
        let iconName = playing ? "pause.fill" : "play.fill"
        let playCfg = UIImage.SymbolConfiguration(pointSize: 19, weight: .bold)
        miniEqView.setAnimating(playing)
        UIView.transition(with: playPauseButton, duration: 0.16, options: .transitionCrossDissolve) {
            self.playPauseButton.setImage(UIImage(systemName: iconName, withConfiguration: playCfg), for: .normal)
        }
    }

    @objc private func updateLikeButtonUI() {
        guard let song = currentPlayingSong else { return }
        let liked = LibraryStore.shared.isLiked(song.id)
        let cfg = UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold)
        likeButton.setImage(UIImage(systemName: liked ? "heart.fill" : "heart", withConfiguration: cfg), for: .normal)
        likeButton.tintColor = liked ? FreqaTheme.accent : UIColor.white.withAlphaComponent(0.78)
    }

    @objc private func updateProgressUI(_ notification: Notification) {
        guard let timeData = notification.userInfo as? [String: Double],
              let currentTime = timeData["currentTime"],
              let duration = timeData["duration"],
              duration > 0 else { return }
        currentProgressFraction = CGFloat(min(1.0, max(0.0, currentTime / duration)))
        updateProgressFillLayout()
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
        playerShadowHost.transform = CGAffineTransform(scaleX: 0.97, y: 0.97)
        FreqaSpring.snappy { self.playerShadowHost.transform = .identity }
        let playerVC = PlayerViewController()
        playerVC.song = song
        playerVC.modalPresentationStyle = .pageSheet
        present(playerVC, animated: true)
    }
}
