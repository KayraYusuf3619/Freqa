import UIKit
import AVKit
import CoreMotion

class PlayerViewController: UIViewController, UIGestureRecognizerDelegate {
    var song: Song?

    // Dynamic Extracted-Palette Canvas + Subtle Artwork Glow
    private let backgroundImageView = UIImageView()
    private let backgroundBlur = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
    private let dynamicGradientLayer = CAGradientLayer()

    // Scrollable Spotify-style Now Playing Canvas
    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()

    // Top Bar (2-line Spotify editorial header)
    private let dismissButton = UIButton(type: .system)
    private let contextSubtitleLabel = UILabel()
    private let contextHeaderLabel = UILabel()
    private let moreButton = UIButton(type: .system)

    // Exact 1:1 Album Artwork + Interactive Finger-Tracking Swipe + 3D Gyroscope Tilt
    private let artStageView = UIView()
    private let prevCoverImageView = UIImageView()
    private let nextCoverImageView = UIImageView()
    private let shadowView = UIView()
    private let coverImageView = UIImageView()
    private let sheenLayer = CAGradientLayer()
    private let motionManager = CMMotionManager()
    private var isGyroTiltActive = false
    private var artPanGesture: UIPanGestureRecognizer!
    private var artCardSize: CGFloat = 300
    private var pendingSlideDirection: CGFloat = 0 // -1 = next (slide left), +1 = prev (slide right)
    private var isCompletingInteractiveSwipe = false

    // Metadata
    private let titleLabel = UILabel()
    private let artistButton = UIButton(type: .system)
    private let likeButton = UIButton(type: .system)

    // Custom Spotify-Style Expanding Pill Scrubber
    private let progressSlider = FreqaScrubber()
    private let currentTimeLabel = UILabel()
    private let remainingTimeLabel = UILabel()
    private var isDraggingSlider = false

    // Pure Editorial Transport Buttons + Active Indicator Dots
    private let playPauseButton = UIButton(type: .system)
    private let nextButton = UIButton(type: .system)
    private let prevButton = UIButton(type: .system)
    private let shuffleButton = UIButton(type: .system)
    private let repeatButton = UIButton(type: .system)
    private let shuffleDot = UIView()
    private let repeatDot = UIView()

    // Utility Row
    private let routePickerView = AVRoutePickerView()
    private let togetherButton = UIButton(type: .system)
    private let sleepTimerButton = UIButton(type: .system)
    private let speedButton = UIButton(type: .system)
    private let eqButton = UIButton(type: .system)
    private let queueButton = UIButton(type: .system)

    // Action Pills
    private let downloadButton = UIButton(type: .system)
    private let lyricsButton = UIButton(type: .system)

    // Inline Scrollable Spotify Cards (below controls)
    private var inlineLyricsCardView: UIView?
    private let inlineLyricsLabel = UILabel()
    private var inlineLyrics: [LyricLine] = []
    private var inlineLyricIndex: Int = -1

    private let aboutSongMetaLabel = UILabel()
    private let aboutSongBodyLabel = UILabel()
    private let aboutSongShowMoreButton = UIButton(type: .system)
    private var isAboutSongExpanded = false

    private let songDNAStack = UIStackView()
    private let songDNAShowAllButton = UIButton(type: .system)
    private var allSongCredits: [(name: String, roles: String, icon: String)] = []
    private var isSongDNAExpanded = false

    private let artistCardNameLabel = UILabel()
    private let artistCardBioLabel = UILabel()
    private let artistBioShowMoreButton = UIButton(type: .system)
    private var isArtistBioExpanded = false
    private let artistFollowButton = UIButton(type: .system)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(hex: "121212")

        setupObservers()
        setupResponsiveUI()
        configureWithSong()
        syncCurrentPlaybackTime()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        sheenLayer.frame = coverImageView.bounds
        dynamicGradientLayer.frame = view.bounds
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        stopGyroTilt()
    }

    deinit {
        stopGyroTilt()
        NotificationCenter.default.removeObserver(self)
    }

    private func setupObservers() {
        NotificationCenter.default.addObserver(self, selector: #selector(updatePlayButtonUI), name: .playbackStateChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleSongChange), name: .nowPlayingUpdated, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(updateTimeUI), name: .timeUpdated, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(updateShuffleUI), name: .shuffleStateChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(updateRepeatUI), name: .repeatStateChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleDownloadProgress), name: .downloadProgress, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleDownloadCompleted), name: .downloadCompleted, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleDownloadFailed), name: .downloadFailed, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(updateLikeUI), name: .likedSongsUpdated, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(updateSleepTimerUI), name: .sleepTimerUpdated, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(updateSpeedAndEQUI), name: .audioSettingsChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(updateTogetherUI), name: FreqaTogetherManager.stateChangedNotification, object: nil)
    }

    private func setupResponsiveUI() {
        let screenHeight = UIScreen.main.bounds.height
        let isCompactScreen = screenHeight < 760

        backgroundImageView.frame = view.bounds
        backgroundImageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        backgroundImageView.contentMode = .scaleAspectFill
        backgroundImageView.alpha = 0.24
        view.addSubview(backgroundImageView)

        backgroundBlur.frame = view.bounds
        backgroundBlur.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        backgroundBlur.alpha = 0.65
        view.addSubview(backgroundBlur)

        dynamicGradientLayer.colors = [
            ArtworkPalette.fallback.vibrant.withAlphaComponent(0.88).cgColor,
            ArtworkPalette.fallback.deep.withAlphaComponent(0.95).cgColor,
            UIColor(hex: "121212").cgColor
        ]
        dynamicGradientLayer.locations = [0.0, 0.48, 0.90]
        dynamicGradientLayer.startPoint = CGPoint(x: 0.35, y: 0.0)
        dynamicGradientLayer.endPoint = CGPoint(x: 0.65, y: 1.0)
        view.layer.insertSublayer(dynamicGradientLayer, above: backgroundBlur.layer)

        // Top Bar (2-line Spotify editorial header)
        dismissButton.translatesAutoresizingMaskIntoConstraints = false
        dismissButton.setImage(UIImage(systemName: "chevron.down", withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .bold)), for: .normal)
        dismissButton.tintColor = .white
        dismissButton.addTarget(self, action: #selector(dismissTapped), for: .touchUpInside)

        contextSubtitleLabel.attributedText = FreqaType.trackedUppercase("PLAYING FROM", size: 9.5, weight: .bold, color: UIColor.white.withAlphaComponent(0.62))
        contextSubtitleLabel.textAlignment = .center

        contextHeaderLabel.font = .systemFont(ofSize: 13, weight: .bold)
        contextHeaderLabel.textColor = .white
        contextHeaderLabel.textAlignment = .center
        contextHeaderLabel.lineBreakMode = .byTruncatingTail
        contextHeaderLabel.text = HiddenPlayerManager.shared.currentContextName

        let headerTitleStack = UIStackView(arrangedSubviews: [contextSubtitleLabel, contextHeaderLabel])
        headerTitleStack.axis = .vertical
        headerTitleStack.alignment = .center
        headerTitleStack.spacing = 1

        moreButton.translatesAutoresizingMaskIntoConstraints = false
        moreButton.setImage(UIImage(systemName: "ellipsis", withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .bold)), for: .normal)
        moreButton.tintColor = .white
        moreButton.addTarget(self, action: #selector(moreTapped), for: .touchUpInside)

        let topBar = UIStackView(arrangedSubviews: [dismissButton, headerTitleStack, moreButton])
        topBar.translatesAutoresizingMaskIntoConstraints = false
        topBar.axis = .horizontal
        topBar.alignment = .center
        dismissButton.widthAnchor.constraint(equalToConstant: 36).isActive = true
        moreButton.widthAnchor.constraint(equalToConstant: 36).isActive = true
        view.addSubview(topBar)

        // Vertical ScrollView for Spotify-style scrolling cards
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.alwaysBounceVertical = true
        view.addSubview(scrollView)

        contentStack.translatesAutoresizingMaskIntoConstraints = false
        contentStack.axis = .vertical
        contentStack.spacing = isCompactScreen ? 16 : 20
        scrollView.addSubview(contentStack)

        // 1:1 Album Art Stage + Interactive Finger-Tracking Swipe + 3D Gyroscope Tilt
        let maxArtSide = min(UIScreen.main.bounds.width - 48, screenHeight * (isCompactScreen ? 0.36 : 0.40))
        artCardSize = maxArtSide

        artStageView.translatesAutoresizingMaskIntoConstraints = false
        artStageView.clipsToBounds = false
        artStageView.isUserInteractionEnabled = true

        for previewView in [prevCoverImageView, nextCoverImageView] {
            previewView.translatesAutoresizingMaskIntoConstraints = false
            previewView.contentMode = .scaleAspectFill
            previewView.layer.cornerRadius = 12
            previewView.layer.cornerCurve = .continuous
            previewView.clipsToBounds = true
            previewView.backgroundColor = UIColor.white.withAlphaComponent(0.08)
            previewView.layer.borderWidth = 0.5
            previewView.layer.borderColor = UIColor.white.withAlphaComponent(0.14).cgColor
            previewView.alpha = 0
            previewView.isUserInteractionEnabled = false
            artStageView.addSubview(previewView)
        }

        shadowView.translatesAutoresizingMaskIntoConstraints = false
        shadowView.layer.shadowColor = UIColor.black.cgColor
        shadowView.layer.shadowOpacity = 0.58
        shadowView.layer.shadowOffset = CGSize(width: 0, height: 16)
        shadowView.layer.shadowRadius = 26
        shadowView.isUserInteractionEnabled = true
        artStageView.addSubview(shadowView)

        let tapArt = UITapGestureRecognizer(target: self, action: #selector(toggleGyroTilt))
        shadowView.addGestureRecognizer(tapArt)

        artPanGesture = UIPanGestureRecognizer(target: self, action: #selector(handleArtworkPan(_:)))
        artPanGesture.delegate = self
        artStageView.addGestureRecognizer(artPanGesture)

        coverImageView.translatesAutoresizingMaskIntoConstraints = false
        coverImageView.contentMode = .scaleAspectFill
        coverImageView.layer.cornerRadius = 12
        coverImageView.layer.cornerCurve = .continuous
        coverImageView.clipsToBounds = true
        coverImageView.backgroundColor = UIColor.white.withAlphaComponent(0.08)
        coverImageView.layer.borderWidth = 0.5
        coverImageView.layer.borderColor = UIColor.white.withAlphaComponent(0.15).cgColor
        shadowView.addSubview(coverImageView)

        sheenLayer.colors = [
            UIColor.white.withAlphaComponent(0.0).cgColor,
            UIColor.white.withAlphaComponent(0.28).cgColor,
            UIColor.white.withAlphaComponent(0.0).cgColor
        ]
        sheenLayer.locations = [0.0, 0.5, 1.0]
        sheenLayer.startPoint = CGPoint(x: 0, y: 0)
        sheenLayer.endPoint = CGPoint(x: 1, y: 1)
        sheenLayer.opacity = 0.0
        coverImageView.layer.addSublayer(sheenLayer)

        let artContainer = artStageView
        NSLayoutConstraint.activate([
            shadowView.topAnchor.constraint(equalTo: artStageView.topAnchor, constant: 4),
            shadowView.bottomAnchor.constraint(equalTo: artStageView.bottomAnchor, constant: -4),
            shadowView.centerXAnchor.constraint(equalTo: artStageView.centerXAnchor),
            shadowView.widthAnchor.constraint(equalToConstant: maxArtSide),
            shadowView.heightAnchor.constraint(equalTo: shadowView.widthAnchor),

            prevCoverImageView.centerYAnchor.constraint(equalTo: shadowView.centerYAnchor),
            prevCoverImageView.centerXAnchor.constraint(equalTo: shadowView.centerXAnchor),
            prevCoverImageView.widthAnchor.constraint(equalTo: shadowView.widthAnchor),
            prevCoverImageView.heightAnchor.constraint(equalTo: shadowView.heightAnchor),

            nextCoverImageView.centerYAnchor.constraint(equalTo: shadowView.centerYAnchor),
            nextCoverImageView.centerXAnchor.constraint(equalTo: shadowView.centerXAnchor),
            nextCoverImageView.widthAnchor.constraint(equalTo: shadowView.widthAnchor),
            nextCoverImageView.heightAnchor.constraint(equalTo: shadowView.heightAnchor),

            coverImageView.topAnchor.constraint(equalTo: shadowView.topAnchor),
            coverImageView.bottomAnchor.constraint(equalTo: shadowView.bottomAnchor),
            coverImageView.leadingAnchor.constraint(equalTo: shadowView.leadingAnchor),
            coverImageView.trailingAnchor.constraint(equalTo: shadowView.trailingAnchor)
        ])

        // Metadata + Heart Row
        titleLabel.font = .systemFont(ofSize: isCompactScreen ? 20 : 23, weight: .bold)
        titleLabel.textColor = .white
        titleLabel.numberOfLines = 1
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.78

        artistButton.contentHorizontalAlignment = .leading
        artistButton.titleLabel?.font = .systemFont(ofSize: isCompactScreen ? 15 : 16, weight: .medium)
        artistButton.setTitleColor(UIColor.white.withAlphaComponent(0.68), for: .normal)
        artistButton.addTarget(self, action: #selector(artistTapped), for: .touchUpInside)

        let textStack = UIStackView(arrangedSubviews: [titleLabel, artistButton])
        textStack.axis = .vertical
        textStack.spacing = 2

        likeButton.translatesAutoresizingMaskIntoConstraints = false
        likeButton.widthAnchor.constraint(equalToConstant: 40).isActive = true
        likeButton.heightAnchor.constraint(equalToConstant: 40).isActive = true
        likeButton.addTarget(self, action: #selector(likeTapped), for: .touchUpInside)

        let metaRow = UIStackView(arrangedSubviews: [textStack, likeButton])
        metaRow.axis = .horizontal
        metaRow.alignment = .center
        metaRow.spacing = 10

        // Custom Spotify-Style Expanding Pill Scrubber
        progressSlider.translatesAutoresizingMaskIntoConstraints = false
        progressSlider.fillColor = .white
        progressSlider.trackColor = UIColor.white.withAlphaComponent(0.24)
        progressSlider.heightAnchor.constraint(equalToConstant: 26).isActive = true
        progressSlider.addTarget(self, action: #selector(sliderTouchBegan), for: .touchDown)
        progressSlider.addTarget(self, action: #selector(sliderValueChanged), for: .valueChanged)
        progressSlider.addTarget(self, action: #selector(sliderTouchEnded), for: [.touchUpInside, .touchUpOutside])

        currentTimeLabel.font = FreqaType.mono(11.5, weight: .semibold)
        currentTimeLabel.textColor = UIColor.white.withAlphaComponent(0.62)
        currentTimeLabel.text = "0:00"

        remainingTimeLabel.font = FreqaType.mono(11.5, weight: .semibold)
        remainingTimeLabel.textColor = UIColor.white.withAlphaComponent(0.62)
        remainingTimeLabel.text = "-0:00"
        remainingTimeLabel.textAlignment = .right

        let timeRow = UIStackView(arrangedSubviews: [currentTimeLabel, UIView(), remainingTimeLabel])
        timeRow.axis = .horizontal

        let progressStack = UIStackView(arrangedSubviews: [progressSlider, timeRow])
        progressStack.axis = .vertical
        progressStack.spacing = 2

        // Pure Editorial Transport Buttons (Spotify Encore hardware restraint)
        let playSize: CGFloat = isCompactScreen ? 62 : 68
        let skipSize: CGFloat = isCompactScreen ? 44 : 50
        let modeSize: CGFloat = isCompactScreen ? 38 : 42

        styleCircleButton(playPauseButton, size: playSize, isPrimary: true)
        styleBorderlessTransportButton(prevButton, size: skipSize)
        styleBorderlessTransportButton(nextButton, size: skipSize)
        styleBorderlessTransportButton(shuffleButton, size: modeSize)
        styleBorderlessTransportButton(repeatButton, size: modeSize)

        let skipIconConfig = UIImage.SymbolConfiguration(pointSize: isCompactScreen ? 25 : 28, weight: .bold)
        prevButton.setImage(UIImage(systemName: "backward.end.fill", withConfiguration: skipIconConfig), for: .normal)
        nextButton.setImage(UIImage(systemName: "forward.end.fill", withConfiguration: skipIconConfig), for: .normal)

        playPauseButton.addTarget(self, action: #selector(togglePlayPause), for: .touchUpInside)
        prevButton.addTarget(self, action: #selector(prevTapped), for: .touchUpInside)
        nextButton.addTarget(self, action: #selector(nextTapped), for: .touchUpInside)
        shuffleButton.addTarget(self, action: #selector(shuffleTapped), for: .touchUpInside)
        repeatButton.addTarget(self, action: #selector(repeatTapped), for: .touchUpInside)

        for dot in [shuffleDot, repeatDot] {
            dot.translatesAutoresizingMaskIntoConstraints = false
            dot.backgroundColor = FreqaTheme.accent
            dot.layer.cornerRadius = 2.25
            dot.alpha = 0
            dot.widthAnchor.constraint(equalToConstant: 4.5).isActive = true
            dot.heightAnchor.constraint(equalToConstant: 4.5).isActive = true
        }

        let shuffleWrap = UIStackView(arrangedSubviews: [shuffleButton, shuffleDot])
        shuffleWrap.axis = .vertical
        shuffleWrap.alignment = .center
        shuffleWrap.spacing = 2

        let repeatWrap = UIStackView(arrangedSubviews: [repeatButton, repeatDot])
        repeatWrap.axis = .vertical
        repeatWrap.alignment = .center
        repeatWrap.spacing = 2

        let transportStack = UIStackView(arrangedSubviews: [shuffleWrap, prevButton, playPauseButton, nextButton, repeatWrap])
        transportStack.axis = .horizontal
        transportStack.distribution = .equalCentering
        transportStack.alignment = .center

        // Utility Row
        routePickerView.tintColor = UIColor.white.withAlphaComponent(0.85)
        routePickerView.activeTintColor = .spotifyGreen
        routePickerView.translatesAutoresizingMaskIntoConstraints = false
        routePickerView.widthAnchor.constraint(equalToConstant: 34).isActive = true
        routePickerView.heightAnchor.constraint(equalToConstant: 34).isActive = true

        configureUtilityButton(togetherButton, icon: "person.2.wave.2.fill", action: #selector(togetherTapped))
        configureUtilityButton(sleepTimerButton, icon: "moon.zzz.fill", action: #selector(sleepTimerTapped))
        configureUtilityButton(speedButton, icon: "speedometer", action: #selector(speedTapped))
        configureUtilityButton(eqButton, icon: "slider.vertical.3", action: #selector(eqTapped))
        configureUtilityButton(queueButton, icon: "list.bullet", action: #selector(queueTapped))

        let utilityStack = UIStackView(arrangedSubviews: [routePickerView, togetherButton, sleepTimerButton, speedButton, eqButton, queueButton])
        utilityStack.axis = .horizontal
        utilityStack.distribution = .equalSpacing
        utilityStack.alignment = .center

        // Action Pills
        styleCapsulePill(downloadButton, icon: "arrow.down.to.line", title: "Download")
        styleCapsulePill(lyricsButton, icon: "quote.bubble.fill", title: "Lyrics")
        downloadButton.addTarget(self, action: #selector(downloadTapped), for: .touchUpInside)
        lyricsButton.addTarget(self, action: #selector(lyricsTapped), for: .touchUpInside)

        let actionsStack = UIStackView(arrangedSubviews: [downloadButton, lyricsButton])
        actionsStack.axis = .horizontal
        actionsStack.distribution = .fillEqually
        actionsStack.spacing = 12
        actionsStack.heightAnchor.constraint(equalToConstant: isCompactScreen ? 40 : 44).isActive = true

        // Add primary player controls
        contentStack.addArrangedSubview(artContainer)
        contentStack.addArrangedSubview(metaRow)
        contentStack.addArrangedSubview(progressStack)
        contentStack.addArrangedSubview(transportStack)
        contentStack.addArrangedSubview(utilityStack)
        contentStack.addArrangedSubview(actionsStack)

        // Add Spotify-style Scrollable Cards below controls
        contentStack.addArrangedSubview(buildInlineLyricsCard())
        contentStack.addArrangedSubview(buildAboutSongCard())
        contentStack.addArrangedSubview(buildSongDNACard())
        contentStack.addArrangedSubview(buildAboutArtistCard())

        let safeArea = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: safeArea.topAnchor, constant: 8),
            topBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 18),
            topBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -18),
            topBar.heightAnchor.constraint(equalToConstant: 36),

            scrollView.topAnchor.constraint(equalTo: topBar.bottomAnchor, constant: 8),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            contentStack.topAnchor.constraint(equalTo: scrollView.topAnchor, constant: 6),
            contentStack.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor, constant: 24),
            contentStack.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor, constant: -24),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor, constant: -44),
            contentStack.widthAnchor.constraint(equalTo: scrollView.widthAnchor, constant: -48)
        ])
    }

    // MARK: - Interactive Finger-Tracking Album Cover Swipe
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === artPanGesture {
            let v = artPanGesture.velocity(in: artStageView)
            return abs(v.x) > abs(v.y) * 1.15
        }
        return true
    }

    private func preloadNeighborArtworks() {
        let mgr = HiddenPlayerManager.shared
        // Next track candidate
        var nextSong: Song?
        if let firstUpNext = mgr.upNextQueue.first {
            nextSong = firstUpNext
        } else if mgr.currentIndex + 1 < mgr.queue.count {
            nextSong = mgr.queue[mgr.currentIndex + 1]
        } else if mgr.repeatMode == .all, let first = mgr.queue.first {
            nextSong = first
        }
        if let nSong = nextSong {
            ImageLoader.shared.fetchImage(song: nSong, size: 600) { [weak self] img in
                self?.nextCoverImageView.image = img
            }
        } else {
            nextCoverImageView.image = nil
        }

        // Previous track candidate
        var prevSong: Song?
        if mgr.currentIndex - 1 >= 0 && mgr.currentIndex - 1 < mgr.queue.count {
            prevSong = mgr.queue[mgr.currentIndex - 1]
        } else if mgr.repeatMode == .all, let last = mgr.queue.last {
            prevSong = last
        }
        if let pSong = prevSong {
            ImageLoader.shared.fetchImage(song: pSong, size: 600) { [weak self] img in
                self?.prevCoverImageView.image = img
            }
        } else {
            prevCoverImageView.image = nil
        }
    }

    @objc private func handleArtworkPan(_ gesture: UIPanGestureRecognizer) {
        let tx = gesture.translation(in: artStageView).x
        let vx = gesture.velocity(in: artStageView).x
        let slideSpan = UIScreen.main.bounds.width * 0.92
        let progress = min(1.0, abs(tx) / slideSpan)

        switch gesture.state {
        case .began:
            if isGyroTiltActive { stopGyroTilt() }
            preloadNeighborArtworks()
        case .changed:
            // Current cover tracks finger 1:1 with subtle 3D perspective tilt & scale
            let scale = 1.0 - (progress * 0.10)
            let tiltAngle = max(-0.22, min(0.22, tx / 950.0))
            var t = CATransform3DIdentity
            t.m34 = -1.0 / 800.0
            t = CATransform3DTranslate(t, tx, abs(tx) * 0.04, 0)
            t = CATransform3DRotate(t, tiltAngle, 0, 1, 0)
            t = CATransform3DScale(t, scale, scale, 1.0)
            shadowView.layer.transform = t
            shadowView.alpha = max(0.35, 1.0 - progress * 0.55)

            // Incoming neighbor cover glides in from edge & scales up in real time
            if tx < 0 {
                prevCoverImageView.alpha = 0
                let inScale = 0.84 + (progress * 0.16)
                nextCoverImageView.alpha = max(0.0, min(1.0, progress * 1.35))
                nextCoverImageView.transform = CGAffineTransform(translationX: slideSpan + tx, y: 0).scaledBy(x: inScale, y: inScale)
            } else if tx > 0 {
                nextCoverImageView.alpha = 0
                let inScale = 0.84 + (progress * 0.16)
                prevCoverImageView.alpha = max(0.0, min(1.0, progress * 1.35))
                prevCoverImageView.transform = CGAffineTransform(translationX: -slideSpan + tx, y: 0).scaledBy(x: inScale, y: inScale)
            }
        case .ended, .cancelled:
            if tx < -75 || vx < -520 {
                // Commit swipe to Next Track
                FreqaHaptics.medium()
                isCompletingInteractiveSwipe = true
                pendingSlideDirection = 0
                UIView.animate(withDuration: 0.28, delay: 0, usingSpringWithDamping: 0.84, initialSpringVelocity: 0.8, options: [.curveEaseOut]) {
                    self.shadowView.layer.transform = CATransform3DMakeTranslation(-slideSpan * 1.1, 0, 0)
                    self.shadowView.alpha = 0
                    self.nextCoverImageView.transform = .identity
                    self.nextCoverImageView.alpha = 1.0
                } completion: { _ in
                    if let nextImg = self.nextCoverImageView.image {
                        self.coverImageView.image = nextImg
                    }
                    self.resetArtworkStageTransforms()
                    self.isCompletingInteractiveSwipe = false
                    HiddenPlayerManager.shared.skipNext()
                }
            } else if tx > 75 || vx > 520 {
                // Commit swipe to Previous Track
                FreqaHaptics.medium()
                isCompletingInteractiveSwipe = true
                pendingSlideDirection = 0
                UIView.animate(withDuration: 0.28, delay: 0, usingSpringWithDamping: 0.84, initialSpringVelocity: 0.8, options: [.curveEaseOut]) {
                    self.shadowView.layer.transform = CATransform3DMakeTranslation(slideSpan * 1.1, 0, 0)
                    self.shadowView.alpha = 0
                    self.prevCoverImageView.transform = .identity
                    self.prevCoverImageView.alpha = 1.0
                } completion: { _ in
                    if let prevImg = self.prevCoverImageView.image {
                        self.coverImageView.image = prevImg
                    }
                    self.resetArtworkStageTransforms()
                    self.isCompletingInteractiveSwipe = false
                    HiddenPlayerManager.shared.skipPrevious()
                }
            } else {
                // Elastic rubber-band snap back to center
                FreqaSpring.snappy {
                    self.applyPlaybackArtworkScale(animated: false)
                    self.shadowView.alpha = 1.0
                    self.nextCoverImageView.alpha = 0
                    self.prevCoverImageView.alpha = 0
                    self.nextCoverImageView.transform = CGAffineTransform(translationX: slideSpan, y: 0).scaledBy(x: 0.84, y: 0.84)
                    self.prevCoverImageView.transform = CGAffineTransform(translationX: -slideSpan, y: 0).scaledBy(x: 0.84, y: 0.84)
                }
            }
        default:
            break
        }
    }

    private func resetArtworkStageTransforms() {
        let slideSpan = UIScreen.main.bounds.width * 0.92
        shadowView.layer.transform = CATransform3DIdentity
        shadowView.alpha = 1.0
        applyPlaybackArtworkScale(animated: false)
        nextCoverImageView.alpha = 0
        prevCoverImageView.alpha = 0
        nextCoverImageView.transform = CGAffineTransform(translationX: slideSpan, y: 0).scaledBy(x: 0.84, y: 0.84)
        prevCoverImageView.transform = CGAffineTransform(translationX: -slideSpan, y: 0).scaledBy(x: 0.84, y: 0.84)
    }

    /// Apple Music-style subtle breath: 1.0x deep shadow when playing, 0.88x soft shadow when paused
    private func applyPlaybackArtworkScale(animated: Bool) {
        guard !isGyroTiltActive else { return }
        let playing = HiddenPlayerManager.shared.isPlaying
        let apply = {
            self.shadowView.layer.transform = playing ? CATransform3DIdentity : CATransform3DMakeScale(0.88, 0.88, 1.0)
            self.shadowView.layer.shadowOpacity = playing ? 0.56 : 0.24
            self.shadowView.layer.shadowRadius = playing ? 24 : 12
        }
        if animated {
            FreqaSpring.fluid(apply)
        } else {
            apply()
        }
    }

    // MARK: - 3D Gyroscope Tilt Effect (Tap Album Cover)
    @objc private func toggleGyroTilt() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        if isGyroTiltActive {
            stopGyroTilt()
            SongContextMenu.showToast("3D Tilt Off", in: self)
        } else {
            startGyroTilt()
            SongContextMenu.showToast("3D Tilt Active — Tilt your iPhone", in: self)
        }
    }

    private func startGyroTilt() {
        isGyroTiltActive = true
        UIView.animate(withDuration: 0.25) {
            self.sheenLayer.opacity = 1.0
        }
        guard motionManager.isDeviceMotionAvailable else {
            // Subtle spring preview if motion sensor is unavailable
            UIView.animate(withDuration: 0.35, animations: {
                var t = CATransform3DIdentity
                t.m34 = -1.0 / 600.0
                t = CATransform3DRotate(t, 0.14, 1, 0.5, 0)
                self.shadowView.layer.transform = t
            }) { _ in
                UIView.animate(withDuration: 0.35) { self.shadowView.layer.transform = CATransform3DIdentity }
            }
            return
        }
        motionManager.deviceMotionUpdateInterval = 1.0 / 60.0
        motionManager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let self = self, self.isGyroTiltActive, let att = motion?.attitude else { return }
            let pitch = max(-0.35, min(0.35, att.pitch - 0.5))
            let roll = max(-0.35, min(0.35, att.roll))

            var transform = CATransform3DIdentity
            transform.m34 = -1.0 / 650.0
            transform = CATransform3DRotate(transform, CGFloat(-pitch * 0.65), 1, 0, 0)
            transform = CATransform3DRotate(transform, CGFloat(roll * 0.65), 0, 1, 0)
            transform = CATransform3DScale(transform, 1.03, 1.03, 1.0)
            self.shadowView.layer.transform = transform
            self.shadowView.layer.shadowOffset = CGSize(width: CGFloat(-roll * 28), height: 14 + CGFloat(pitch * 22))

            // Shift specular light reflection with tilt angle
            let shiftX = CGFloat(0.5 + roll * 1.1)
            let shiftY = CGFloat(0.5 + pitch * 1.1)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self.sheenLayer.startPoint = CGPoint(x: max(-0.4, shiftX - 0.5), y: max(-0.4, shiftY - 0.5))
            self.sheenLayer.endPoint = CGPoint(x: min(1.4, shiftX + 0.5), y: min(1.4, shiftY + 0.5))
            CATransaction.commit()
        }
    }

    private func stopGyroTilt() {
        isGyroTiltActive = false
        motionManager.stopDeviceMotionUpdates()
        UIView.animate(withDuration: 0.35, delay: 0, usingSpringWithDamping: 0.75, initialSpringVelocity: 0.5) {
            self.shadowView.layer.transform = CATransform3DIdentity
            self.shadowView.layer.shadowOffset = CGSize(width: 0, height: 14)
            self.sheenLayer.opacity = 0.0
        }
    }

    // MARK: - Scrollable Cards (Inline Lyrics, About the Song, SongDNA, About the Artist)
    private func makeGlassCard(accentColor: UIColor = UIColor(hex: "1C1C1E").withAlphaComponent(0.92)) -> UIStackView {
        let card = UIStackView()
        card.axis = .vertical
        card.spacing = 12
        card.backgroundColor = accentColor
        card.layer.cornerRadius = 16
        card.layer.cornerCurve = .continuous
        card.layer.borderWidth = 0.5
        card.layer.borderColor = UIColor.white.withAlphaComponent(0.10).cgColor
        card.isLayoutMarginsRelativeArrangement = true
        card.layoutMargins = UIEdgeInsets(top: 18, left: 18, bottom: 18, right: 18)
        return card
    }

    private func buildInlineLyricsCard() -> UIView {
        let card = makeGlassCard(accentColor: ArtworkPalette.fallback.vibrant)
        inlineLyricsCardView = card

        let titleLbl = UILabel()
        titleLbl.text = "Lyrics"
        titleLbl.font = .systemFont(ofSize: 16, weight: .bold)
        titleLbl.textColor = .white

        let expandBtn = UIButton(type: .system)
        expandBtn.setTitle("Full Screen", for: .normal)
        expandBtn.setImage(UIImage(systemName: "arrow.up.left.and.arrow.down.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .bold)), for: .normal)
        expandBtn.tintColor = .white
        expandBtn.titleLabel?.font = .systemFont(ofSize: 12, weight: .bold)
        expandBtn.backgroundColor = UIColor.white.withAlphaComponent(0.16)
        expandBtn.layer.cornerRadius = 12
        expandBtn.contentEdgeInsets = UIEdgeInsets(top: 5, left: 10, bottom: 5, right: 10)
        expandBtn.addTarget(self, action: #selector(lyricsTapped), for: .touchUpInside)

        let header = UIStackView(arrangedSubviews: [titleLbl, UIView(), expandBtn])
        header.axis = .horizontal
        header.alignment = .center

        inlineLyricsLabel.numberOfLines = 0
        inlineLyricsLabel.font = .systemFont(ofSize: 19, weight: .heavy)
        inlineLyricsLabel.textColor = .white
        inlineLyricsLabel.text = "Loading synced lyrics..."

        let tap = UITapGestureRecognizer(target: self, action: #selector(lyricsTapped))
        card.addGestureRecognizer(tap)

        card.addArrangedSubview(header)
        card.addArrangedSubview(inlineLyricsLabel)
        return card
    }

    private func buildAboutSongCard() -> UIView {
        let card = makeGlassCard()

        let titleLbl = UILabel()
        titleLbl.text = "About the Song"
        titleLbl.font = .systemFont(ofSize: 16, weight: .bold)
        titleLbl.textColor = .white

        aboutSongMetaLabel.numberOfLines = 0
        aboutSongMetaLabel.font = .systemFont(ofSize: 12.5, weight: .semibold)
        aboutSongMetaLabel.textColor = .spotifyGreen

        aboutSongBodyLabel.numberOfLines = 4
        aboutSongBodyLabel.font = .systemFont(ofSize: 14, weight: .regular)
        aboutSongBodyLabel.textColor = UIColor.white.withAlphaComponent(0.84)

        aboutSongShowMoreButton.setTitle("Show more", for: .normal)
        aboutSongShowMoreButton.tintColor = .white
        aboutSongShowMoreButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .bold)
        aboutSongShowMoreButton.contentHorizontalAlignment = .leading
        aboutSongShowMoreButton.isHidden = true
        aboutSongShowMoreButton.addTarget(self, action: #selector(toggleAboutSongShowMore), for: .touchUpInside)

        card.addArrangedSubview(titleLbl)
        card.addArrangedSubview(aboutSongMetaLabel)
        card.addArrangedSubview(aboutSongBodyLabel)
        card.addArrangedSubview(aboutSongShowMoreButton)
        return card
    }

    private func buildSongDNACard() -> UIView {
        let card = makeGlassCard()

        let titleLbl = UILabel()
        titleLbl.text = "SongDNA"
        titleLbl.font = .systemFont(ofSize: 16, weight: .bold)
        titleLbl.textColor = .white

        let subLbl = UILabel()
        subLbl.text = "Credits & contributors"
        subLbl.font = .systemFont(ofSize: 12, weight: .medium)
        subLbl.textColor = UIColor.white.withAlphaComponent(0.6)

        songDNAStack.axis = .vertical
        songDNAStack.spacing = 12

        songDNAShowAllButton.setTitle("Show all credits", for: .normal)
        songDNAShowAllButton.tintColor = .white
        songDNAShowAllButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .bold)
        songDNAShowAllButton.contentHorizontalAlignment = .leading
        songDNAShowAllButton.isHidden = true
        songDNAShowAllButton.addTarget(self, action: #selector(toggleSongDNAShowAll), for: .touchUpInside)

        card.addArrangedSubview(titleLbl)
        card.addArrangedSubview(subLbl)
        card.addArrangedSubview(songDNAStack)
        card.addArrangedSubview(songDNAShowAllButton)
        return card
    }

    private func buildAboutArtistCard() -> UIView {
        let card = makeGlassCard()

        let headerLbl = UILabel()
        headerLbl.text = "About the Artist"
        headerLbl.font = .systemFont(ofSize: 16, weight: .bold)
        headerLbl.textColor = .white

        artistCardNameLabel.font = .systemFont(ofSize: 20, weight: .heavy)
        artistCardNameLabel.textColor = .white

        artistFollowButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .bold)
        artistFollowButton.layer.cornerRadius = 15
        artistFollowButton.layer.borderWidth = 1
        artistFollowButton.contentEdgeInsets = UIEdgeInsets(top: 6, left: 14, bottom: 6, right: 14)
        artistFollowButton.addTarget(self, action: #selector(toggleArtistFollowFromCard), for: .touchUpInside)

        let nameRow = UIStackView(arrangedSubviews: [artistCardNameLabel, UIView(), artistFollowButton])
        nameRow.axis = .horizontal
        nameRow.alignment = .center

        artistCardBioLabel.numberOfLines = 4
        artistCardBioLabel.font = .systemFont(ofSize: 13.5, weight: .regular)
        artistCardBioLabel.textColor = UIColor.white.withAlphaComponent(0.80)

        artistBioShowMoreButton.setTitle("Show more", for: .normal)
        artistBioShowMoreButton.tintColor = .white
        artistBioShowMoreButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .bold)
        artistBioShowMoreButton.contentHorizontalAlignment = .leading
        artistBioShowMoreButton.isHidden = true
        artistBioShowMoreButton.addTarget(self, action: #selector(toggleArtistBioShowMore), for: .touchUpInside)

        let openArtistBtn = UIButton(type: .system)
        openArtistBtn.setTitle("View Artist Page", for: .normal)
        openArtistBtn.tintColor = .spotifyGreen
        openArtistBtn.titleLabel?.font = .systemFont(ofSize: 13, weight: .bold)
        openArtistBtn.contentHorizontalAlignment = .leading
        openArtistBtn.addTarget(self, action: #selector(artistTapped), for: .touchUpInside)

        card.addArrangedSubview(headerLbl)
        card.addArrangedSubview(nameRow)
        card.addArrangedSubview(artistCardBioLabel)
        card.addArrangedSubview(artistBioShowMoreButton)
        card.addArrangedSubview(openArtistBtn)
        return card
    }

    private func cleanTrackTitleForLookup(_ rawTitle: String) -> String {
        var s = rawTitle
        let patterns = [
            "\\s*\\((Official|Music|Lyric|Audio|Visualizer|Live|HD|4K)[^)]*\\)",
            "\\s*\\[(Official|Music|Lyric|Audio|Visualizer|Live|HD|4K)[^\\]]*\\]",
            "\\s*\\((feat\\.|ft\\.|featuring)[^)]*\\)",
            "\\s*\\[(feat\\.|ft\\.|featuring)[^\\]]*\\]"
        ]
        for pat in patterns {
            if let regex = try? NSRegularExpression(pattern: pat, options: .caseInsensitive) {
                s = regex.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "")
            }
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func extractFeaturedArtists(from title: String) -> [String] {
        let pattern = "(?:feat\\.|ft\\.|featuring)\\s+([^\\)\\]\\-]+)"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: title, range: NSRange(title.startIndex..., in: title)),
              let range = Range(match.range(at: 1), in: title) else { return [] }
        let raw = String(title[range])
        return raw.components(separatedBy: CharacterSet(charactersIn: ",&"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private func populateInfoCards(for song: Song) {
        // 1. Inline Synced Lyrics
        inlineLyrics = []
        inlineLyricIndex = -1
        inlineLyricsLabel.text = "Loading synced lyrics..."
        if let offline = DownloadManager.shared.localLyrics(for: song.id) {
            inlineLyrics = offline
            updateInlineLyricsPreview(at: HiddenPlayerManager.shared.currentTime)
        } else {
            YouTubeManager.shared.fetchLyrics(song: song, provider: "LRCLIB") { [weak self] lines in
                guard let self = self, self.song?.id == song.id else { return }
                self.inlineLyrics = lines
                self.updateInlineLyricsPreview(at: HiddenPlayerManager.shared.currentTime)
            }
        }

        // 2. About the Song (Wikipedia song story + iTunes release/genre/album metadata)
        isAboutSongExpanded = false
        aboutSongBodyLabel.numberOfLines = 4
        aboutSongShowMoreButton.setTitle("Show more", for: .normal)
        aboutSongShowMoreButton.isHidden = true
        aboutSongMetaLabel.text = (song.album?.isEmpty == false) ? song.album! : song.artist
        aboutSongBodyLabel.text = "Loading song story & details..."
        fetchAboutSong(for: song) { [weak self] metaLine, storyText in
            guard let self = self, self.song?.id == song.id else { return }
            self.aboutSongMetaLabel.text = metaLine
            self.aboutSongBodyLabel.text = storyText
            self.aboutSongShowMoreButton.isHidden = storyText.count < 170
            UIView.animate(withDuration: 0.2) { self.view.layoutIfNeeded() }
        }

        // 3. SongDNA (Real Spotify-style Credits & Contributors via MusicBrainz + iTunes)
        isSongDNAExpanded = false
        songDNAShowAllButton.isHidden = true
        var baseCredits: [(name: String, roles: String, icon: String)] = [
            (song.artist, "Main Artist", "mic.fill")
        ]
        for feat in extractFeaturedArtists(from: song.title) {
            if feat.caseInsensitiveCompare(song.artist) != .orderedSame {
                baseCredits.append((feat, "Featured Artist", "mic.fill"))
            }
        }
        allSongCredits = baseCredits
        renderSongDNACredits()

        fetchSongCredits(for: song) { [weak self] credits in
            guard let self = self, self.song?.id == song.id else { return }
            if !credits.isEmpty {
                self.allSongCredits = credits
                self.renderSongDNACredits()
                UIView.animate(withDuration: 0.2) { self.view.layoutIfNeeded() }
            }
        }

        // 4. About the Artist (Full Wikipedia intro + Show more / Show less)
        isArtistBioExpanded = false
        artistCardBioLabel.numberOfLines = 4
        artistBioShowMoreButton.setTitle("Show more", for: .normal)
        artistBioShowMoreButton.isHidden = true
        artistCardNameLabel.text = song.artist
        updateArtistFollowCardButton()
        artistCardBioLabel.text = "Loading artist profile..."
        fetchArtistSummary(artist: song.artist) { [weak self] summary in
            guard let self = self, self.song?.id == song.id else { return }
            let artistPlays = LibraryStore.shared.listeningHistory.filter { $0.artist.caseInsensitiveCompare(song.artist) == .orderedSame }.count
            let finalBio: String
            if let summary = summary, !summary.isEmpty {
                finalBio = summary
            } else {
                finalBio = "You've played \(song.artist) \(artistPlays) time(s) on Freqa. Tap View Artist Page to explore top tracks."
            }
            self.artistCardBioLabel.text = finalBio
            self.artistBioShowMoreButton.isHidden = finalBio.count < 170
            UIView.animate(withDuration: 0.2) { self.view.layoutIfNeeded() }
        }
    }

    // MARK: - About the Song Fetcher (iTunes Metadata + Wikipedia Song Article)
    private func fetchAboutSong(for song: Song, completion: @escaping (String, String) -> Void) {
        let cleanTitle = cleanTrackTitleForLookup(song.title)
        let artist = song.artist.trimmingCharacters(in: .whitespacesAndNewlines)

        let group = DispatchGroup()
        var itunesAlbum: String? = song.album
        var itunesGenre: String?
        var itunesYear: String?
        var itunesReleaseFormatted: String?
        var itunesTrackInfo: String?
        var wikiExtract: String?

        // 1. iTunes Search for verified release date, album, genre, track number
        group.enter()
        let q = "\(artist) \(cleanTitle)"
        if let encoded = q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let url = URL(string: "https://itunes.apple.com/search?term=\(encoded)&entity=song&limit=3") {
            URLSession.shared.dataTask(with: url) { data, _, _ in
                defer { group.leave() }
                guard let data = data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let results = json["results"] as? [[String: Any]] else { return }
                let match = results.first(where: {
                    let a = ($0["artistName"] as? String ?? "").lowercased()
                    return a.contains(artist.lowercased()) || artist.lowercased().contains(a)
                }) ?? results.first
                guard let item = match else { return }
                if let col = item["collectionName"] as? String, !col.isEmpty { itunesAlbum = col }
                if let g = item["primaryGenreName"] as? String, !g.isEmpty { itunesGenre = g }
                if let rel = item["releaseDate"] as? String, rel.count >= 10 {
                    itunesYear = String(rel.prefix(4))
                    let iso = String(rel.prefix(10))
                    let inFmt = DateFormatter()
                    inFmt.dateFormat = "yyyy-MM-dd"
                    if let d = inFmt.date(from: iso) {
                        let outFmt = DateFormatter()
                        outFmt.dateStyle = .medium
                        itunesReleaseFormatted = outFmt.string(from: d)
                    }
                }
                if let tn = item["trackNumber"] as? Int, let tc = item["trackCount"] as? Int, tc > 1 {
                    itunesTrackInfo = "Track \(tn) of \(tc)"
                }
            }.resume()
        } else {
            group.leave()
        }

        // 2. Wikipedia search for dedicated song article
        group.enter()
        let wikiQuery = "\"\(cleanTitle)\" \(artist) song"
        if let encoded = wikiQuery.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let searchUrl = URL(string: "https://en.wikipedia.org/w/api.php?action=query&list=search&srsearch=\(encoded)&srlimit=3&format=json") {
            var req = URLRequest(url: searchUrl)
            req.setValue("Freqa-iOS/2.6", forHTTPHeaderField: "User-Agent")
            URLSession.shared.dataTask(with: req) { data, _, _ in
                guard let data = data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let queryObj = json["query"] as? [String: Any],
                      let results = queryObj["search"] as? [[String: Any]] else {
                    group.leave()
                    return
                }
                let lowerTitle = cleanTitle.lowercased()
                let best = results.first(where: {
                    let t = ($0["title"] as? String ?? "").lowercased()
                    let sn = ($0["snippet"] as? String ?? "").lowercased()
                    return t.contains(lowerTitle) && (t.contains("song") || sn.contains("song") || sn.contains("single") || sn.contains(artist.lowercased()))
                })
                guard let pageTitle = best?["title"] as? String,
                      let encTitle = pageTitle.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
                      let extUrl = URL(string: "https://en.wikipedia.org/w/api.php?action=query&prop=extracts&exintro=1&explaintext=1&redirects=1&titles=\(encTitle)&format=json") else {
                    group.leave()
                    return
                }
                var extReq = URLRequest(url: extUrl)
                extReq.setValue("Freqa-iOS/2.6", forHTTPHeaderField: "User-Agent")
                URLSession.shared.dataTask(with: extReq) { extData, _, _ in
                    defer { group.leave() }
                    guard let extData = extData,
                          let extJson = try? JSONSerialization.jsonObject(with: extData) as? [String: Any],
                          let qDict = extJson["query"] as? [String: Any],
                          let pages = qDict["pages"] as? [String: Any],
                          let firstPage = pages.values.first as? [String: Any],
                          let extract = firstPage["extract"] as? String, !extract.isEmpty else { return }
                    wikiExtract = extract.trimmingCharacters(in: .whitespacesAndNewlines)
                }.resume()
            }.resume()
        } else {
            group.leave()
        }

        group.notify(queue: .main) {
            var metaParts: [String] = []
            if let y = itunesYear { metaParts.append(y) }
            if let g = itunesGenre { metaParts.append(g) }
            if let a = itunesAlbum, !a.isEmpty { metaParts.append(a) }
            let metaLine = metaParts.isEmpty ? artist : metaParts.joined(separator: " • ")

            if let wiki = wikiExtract, !wiki.isEmpty {
                completion(metaLine, wiki)
            } else {
                var sentences: [String] = []
                if let album = itunesAlbum, !album.isEmpty, let rel = itunesReleaseFormatted {
                    sentences.append("\"\(cleanTitle)\" is a \(itunesGenre ?? "music") track by \(artist), featured on \"\(album)\" and released on \(rel).")
                } else if let rel = itunesReleaseFormatted {
                    sentences.append("\"\(cleanTitle)\" is a \(itunesGenre ?? "music") release by \(artist) from \(rel).")
                } else {
                    sentences.append("\"\(cleanTitle)\" is performed by \(artist).")
                }
                if let trackInfo = itunesTrackInfo {
                    sentences.append("\(trackInfo) on the release.")
                }
                let playCount = LibraryStore.shared.listeningHistory.filter { $0.songId == song.id }.count
                if playCount > 0 {
                    sentences.append("You've listened to this track \(playCount) time\(playCount == 1 ? "" : "s") on Freqa.")
                }
                completion(metaLine, sentences.joined(separator: " "))
            }
        }
    }

    // MARK: - SongDNA Credits & Contributors Fetcher (MusicBrainz API v2)
    private func fetchSongCredits(for song: Song, completion: @escaping ([(name: String, roles: String, icon: String)]) -> Void) {
        let cleanTitle = cleanTrackTitleForLookup(song.title)
        let artist = song.artist.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !song.isLocalImport, !cleanTitle.isEmpty, artist != "Unknown Artist", artist != "Local File" else {
            completion([])
            return
        }

        let mbQuery = "recording:\"\(cleanTitle)\" AND artist:\"\(artist)\""
        guard let encoded = mbQuery.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let searchUrl = URL(string: "https://musicbrainz.org/ws/2/recording/?query=\(encoded)&fmt=json&limit=3") else {
            completion([])
            return
        }

        var req = URLRequest(url: searchUrl)
        req.timeoutInterval = 8.0
        req.setValue("Freqa/2.6 (https://github.com/KayraYusuf3619/Freqa)", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: req) { [weak self] data, _, _ in
            guard let self = self,
                  let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let recordings = json["recordings"] as? [[String: Any]],
                  let top = recordings.first,
                  let mbid = top["id"] as? String,
                  let detailUrl = URL(string: "https://musicbrainz.org/ws/2/recording/\(mbid)?inc=artist-credits+artist-rels+work-rels+work-level-rels+releases+labels&fmt=json") else {
                DispatchQueue.main.async { completion([]) }
                return
            }

            var detailReq = URLRequest(url: detailUrl)
            detailReq.timeoutInterval = 8.0
            detailReq.setValue("Freqa/2.6 (https://github.com/KayraYusuf3619/Freqa)", forHTTPHeaderField: "User-Agent")

            URLSession.shared.dataTask(with: detailReq) { dData, _, _ in
                guard let dData = dData,
                      let dJson = try? JSONSerialization.jsonObject(with: dData) as? [String: Any] else {
                    DispatchQueue.main.async { completion([]) }
                    return
                }

                var orderedNames: [String] = []
                var roleMap: [String: [String]] = [:]
                var iconMap: [String: String] = [:]

                func addCredit(name: String, role: String, icon: String) {
                    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { return }
                    if roleMap[trimmed] == nil {
                        orderedNames.append(trimmed)
                        roleMap[trimmed] = []
                        iconMap[trimmed] = icon
                    }
                    if !(roleMap[trimmed]?.contains(where: { $0.caseInsensitiveCompare(role) == .orderedSame }) ?? false) {
                        roleMap[trimmed]?.append(role)
                    }
                }

                func mapRole(_ rawType: String, attributes: [String]) -> (String, String) {
                    let lower = rawType.lowercased()
                    switch lower {
                    case "composer": return ("Composer", "music.quarternote.3")
                    case "lyricist": return ("Lyricist", "pencil.and.outline")
                    case "writer": return ("Writer", "pencil.and.outline")
                    case "producer": return ("Producer", "slider.horizontal.3")
                    case "mix": return ("Mixing Engineer", "dial.medium.fill")
                    case "mastering": return ("Mastering", "waveform")
                    case "engineer", "recording": return ("Engineer", "dial.medium.fill")
                    case "arranger": return ("Arranger", "music.note.list")
                    case "vocal":
                        let attr = attributes.first?.capitalized
                        return (attr != nil ? "\(attr!) Vocals" : "Vocals", "mic.fill")
                    case "instrument":
                        let attr = attributes.first?.capitalized
                        return (attr ?? "Instrumentalist", "guitars.fill")
                    case "performer": return ("Performer", "mic.fill")
                    default: return (rawType.capitalized, "person.fill")
                    }
                }

                // 1. Main & featured artists
                addCredit(name: song.artist, role: "Main Artist", icon: "mic.fill")
                if let artistCredits = dJson["artist-credit"] as? [[String: Any]] {
                    for ac in artistCredits {
                        if let name = ac["name"] as? String, name.caseInsensitiveCompare(song.artist) != .orderedSame {
                            addCredit(name: name, role: "Performer", icon: "mic.fill")
                        }
                    }
                }
                for feat in self.extractFeaturedArtists(from: song.title) {
                    addCredit(name: feat, role: "Featured Artist", icon: "mic.fill")
                }

                // 2. Recording-level & Work-level relations (Writers, Composers, Producers, Mixers, Instrumentalists)
                if let relations = dJson["relations"] as? [[String: Any]] {
                    for rel in relations {
                        if let artistObj = rel["artist"] as? [String: Any],
                           let name = artistObj["name"] as? String,
                           let type = rel["type"] as? String {
                            let attrs = rel["attributes"] as? [String] ?? []
                            let mapped = mapRole(type, attributes: attrs)
                            addCredit(name: name, role: mapped.0, icon: mapped.1)
                        }
                        if let workObj = rel["work"] as? [String: Any],
                           let workRels = workObj["relations"] as? [[String: Any]] {
                            for wRel in workRels {
                                if let artistObj = wRel["artist"] as? [String: Any],
                                   let name = artistObj["name"] as? String,
                                   let type = wRel["type"] as? String {
                                    let attrs = wRel["attributes"] as? [String] ?? []
                                    let mapped = mapRole(type, attributes: attrs)
                                    addCredit(name: name, role: mapped.0, icon: mapped.1)
                                }
                            }
                        }
                    }
                }

                // 3. Record Label from release info
                if let releases = dJson["releases"] as? [[String: Any]] {
                    for r in releases {
                        if let labels = r["label-info"] as? [[String: Any]],
                           let labelObj = labels.first?["label"] as? [String: Any],
                           let labelName = labelObj["name"] as? String,
                           !labelName.isEmpty, labelName.lowercased() != "[no label]" {
                            addCredit(name: labelName, role: "Label / Source", icon: "building.2.fill")
                            break
                        }
                    }
                }

                let finalCredits = orderedNames.map { name -> (name: String, roles: String, icon: String) in
                    let rolesText = (roleMap[name] ?? []).joined(separator: ", ")
                    return (name: name, roles: rolesText, icon: iconMap[name] ?? "person.fill")
                }

                DispatchQueue.main.async {
                    completion(finalCredits)
                }
            }.resume()
        }.resume()
    }

    private func renderSongDNACredits() {
        for v in songDNAStack.arrangedSubviews { v.removeFromSuperview() }
        let limit = isSongDNAExpanded ? allSongCredits.count : min(5, allSongCredits.count)
        for idx in 0..<limit {
            let item = allSongCredits[idx]
            songDNAStack.addArrangedSubview(makeContributorRow(name: item.name, roles: item.roles, icon: item.icon))
        }
        if allSongCredits.count > 5 {
            songDNAShowAllButton.isHidden = false
            songDNAShowAllButton.setTitle(isSongDNAExpanded ? "Show fewer credits" : "Show all credits (\(allSongCredits.count))", for: .normal)
        } else {
            songDNAShowAllButton.isHidden = true
        }
    }

    private func makeContributorRow(name: String, roles: String, icon: String) -> UIView {
        let iconView = UIImageView(image: UIImage(systemName: icon, withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)))
        iconView.tintColor = .spotifyGreen
        iconView.contentMode = .center
        iconView.backgroundColor = UIColor.spotifyGreen.withAlphaComponent(0.16)
        iconView.layer.cornerRadius = 18
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.widthAnchor.constraint(equalToConstant: 36).isActive = true
        iconView.heightAnchor.constraint(equalToConstant: 36).isActive = true

        let nameLbl = UILabel()
        nameLbl.text = name
        nameLbl.font = .systemFont(ofSize: 14.5, weight: .bold)
        nameLbl.textColor = .white
        nameLbl.numberOfLines = 1

        let roleLbl = UILabel()
        roleLbl.text = roles
        roleLbl.font = .systemFont(ofSize: 12.5, weight: .medium)
        roleLbl.textColor = UIColor.white.withAlphaComponent(0.65)
        roleLbl.numberOfLines = 2

        let textStack = UIStackView(arrangedSubviews: [nameLbl, roleLbl])
        textStack.axis = .vertical
        textStack.spacing = 2

        let chevron = UIImageView(image: UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold)))
        chevron.tintColor = UIColor.white.withAlphaComponent(0.35)
        chevron.setContentHuggingPriority(.required, for: .horizontal)

        let row = UIStackView(arrangedSubviews: [iconView, textStack, chevron])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 12
        row.isUserInteractionEnabled = true
        row.accessibilityLabel = name

        let tap = UITapGestureRecognizer(target: self, action: #selector(contributorRowTapped(_:)))
        row.addGestureRecognizer(tap)
        return row
    }

    @objc private func contributorRowTapped(_ gesture: UITapGestureRecognizer) {
        guard let name = gesture.view?.accessibilityLabel, !name.isEmpty else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        let artistVC = ArtistViewController(artistName: name)
        let nav = UINavigationController(rootViewController: artistVC)
        present(nav, animated: true)
    }

    @objc private func toggleAboutSongShowMore() {
        isAboutSongExpanded.toggle()
        aboutSongBodyLabel.numberOfLines = isAboutSongExpanded ? 0 : 4
        aboutSongShowMoreButton.setTitle(isAboutSongExpanded ? "Show less" : "Show more", for: .normal)
        UIView.animate(withDuration: 0.25) {
            self.view.layoutIfNeeded()
        }
    }

    @objc private func toggleSongDNAShowAll() {
        isSongDNAExpanded.toggle()
        renderSongDNACredits()
        UIView.animate(withDuration: 0.25) {
            self.view.layoutIfNeeded()
        }
    }

    @objc private func toggleArtistBioShowMore() {
        isArtistBioExpanded.toggle()
        artistCardBioLabel.numberOfLines = isArtistBioExpanded ? 0 : 4
        artistBioShowMoreButton.setTitle(isArtistBioExpanded ? "Show less" : "Show more", for: .normal)
        UIView.animate(withDuration: 0.25) {
            self.view.layoutIfNeeded()
        }
    }

    private func fetchArtistSummary(artist: String, completion: @escaping (String?) -> Void) {
        let cleaned = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, cleaned != "Unknown Artist", cleaned != "Local File",
              let encoded = cleaned.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://en.wikipedia.org/w/api.php?action=query&prop=extracts&exintro=1&explaintext=1&redirects=1&titles=\(encoded)&format=json") else {
            DispatchQueue.main.async { completion(nil) }
            return
        }
        var req = URLRequest(url: url)
        req.setValue("Freqa-iOS/2.6", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { data, _, _ in
            if let data = data,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let queryObj = json["query"] as? [String: Any],
               let pages = queryObj["pages"] as? [String: Any],
               let firstPage = pages.values.first as? [String: Any],
               let extract = firstPage["extract"] as? String,
               !extract.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                DispatchQueue.main.async { completion(extract.trimmingCharacters(in: .whitespacesAndNewlines)) }
                return
            }
            // Fallback to REST summary
            if let pathEnc = cleaned.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
               let fallbackUrl = URL(string: "https://en.wikipedia.org/api/rest_v1/page/summary/\(pathEnc)") {
                var fReq = URLRequest(url: fallbackUrl)
                fReq.setValue("Freqa-iOS/2.6", forHTTPHeaderField: "User-Agent")
                URLSession.shared.dataTask(with: fReq) { fData, _, _ in
                    if let fData = fData,
                       let fJson = try? JSONSerialization.jsonObject(with: fData) as? [String: Any],
                       let extract = fJson["extract"] as? String, !extract.isEmpty {
                        DispatchQueue.main.async { completion(extract) }
                    } else {
                        DispatchQueue.main.async { completion(nil) }
                    }
                }.resume()
            } else {
                DispatchQueue.main.async { completion(nil) }
            }
        }.resume()
    }

    private func updateInlineLyricsPreview(at currentTime: Double) {
        guard !inlineLyrics.isEmpty else {
            inlineLyricsLabel.text = "No lyrics found yet — tap to search providers."
            return
        }
        let para = NSMutableParagraphStyle()
        para.lineSpacing = 4

        guard inlineLyrics.contains(where: { $0.isSynced }) else {
            let preview = inlineLyrics.prefix(5).map { $0.text }.joined(separator: "\n")
            inlineLyricsLabel.attributedText = NSAttributedString(string: preview, attributes: [
                .font: UIFont.systemFont(ofSize: 18, weight: .bold),
                .foregroundColor: UIColor.white.withAlphaComponent(0.90),
                .paragraphStyle: para
            ])
            return
        }

        let offset = LibraryStore.shared.lyricsSyncOffset(forSongId: song?.id ?? "")
        let adjustedTime = currentTime + 0.18 - offset

        var active = 0
        for (i, line) in inlineLyrics.enumerated() where line.isSynced {
            if adjustedTime >= line.timeInSeconds { active = i } else { break }
        }
        let lineChanged = (active != inlineLyricIndex)
        inlineLyricIndex = active

        let endIdx = min(inlineLyrics.count, active + 4)
        let attr = NSMutableAttributedString()

        for idx in active..<endIdx {
            let isCurrent = (idx == active)
            let suffix = idx < endIdx - 1 ? "\n" : ""
            if isCurrent {
                let line = inlineLyrics[idx]
                let nextStart = (idx + 1 < inlineLyrics.count) ? inlineLyrics[idx + 1].timeInSeconds : (line.timeInSeconds + max(3.0, line.duration))
                let words = line.text.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
                let span = max(0.8, (nextStart - line.timeInSeconds) * 0.88)
                let progress = min(1.0, max(0.0, (adjustedTime - line.timeInSeconds) / span))
                if words.count > 1 && line.timeInSeconds >= 0 {
                    let wordFloat = progress * Double(words.count)
                    for (wIdx, word) in words.enumerated() {
                        let wp = max(0.0, min(1.0, wordFloat - Double(wIdx)))
                        let a = CGFloat(0.48 + 0.52 * wp)
                        let tail = (wIdx < words.count - 1) ? " " : suffix
                        attr.append(NSAttributedString(string: word + tail, attributes: [
                            .font: UIFont.systemFont(ofSize: 21, weight: .heavy),
                            .foregroundColor: UIColor.white.withAlphaComponent(a),
                            .paragraphStyle: para
                        ]))
                    }
                } else {
                    attr.append(NSAttributedString(string: line.text + suffix, attributes: [
                        .font: UIFont.systemFont(ofSize: 21, weight: .heavy),
                        .foregroundColor: UIColor.white,
                        .paragraphStyle: para
                    ]))
                }
            } else {
                let alpha: CGFloat = (idx == active + 1) ? 0.56 : 0.34
                attr.append(NSAttributedString(string: inlineLyrics[idx].text + suffix, attributes: [
                    .font: UIFont.systemFont(ofSize: 17, weight: .bold),
                    .foregroundColor: UIColor.white.withAlphaComponent(alpha),
                    .paragraphStyle: para
                ]))
            }
        }
        inlineLyricsLabel.attributedText = attr
        if lineChanged {
            inlineLyricsLabel.transform = CGAffineTransform(translationX: 0, y: 12)
            inlineLyricsLabel.alpha = 0.25
            FreqaSpring.snappy {
                self.inlineLyricsLabel.transform = .identity
                self.inlineLyricsLabel.alpha = 1.0
            }
        }
    }

    private func updateArtistFollowCardButton() {
        guard let artist = song?.artist else { return }
        let following = LibraryStore.shared.isFollowingArtist(artist)
        artistFollowButton.setTitle(following ? "Following" : "Follow", for: .normal)
        artistFollowButton.setTitleColor(following ? .spotifyGreen : .white, for: .normal)
        artistFollowButton.layer.borderColor = (following ? UIColor.spotifyGreen : UIColor.white.withAlphaComponent(0.5)).cgColor
    }

    @objc private func toggleArtistFollowFromCard() {
        guard let artist = song?.artist else { return }
        LibraryStore.shared.toggleFollowArtist(artist)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        updateArtistFollowCardButton()
    }

    // MARK: - Helpers & Styling
    private func configureUtilityButton(_ btn: UIButton, icon: String, action: Selector) {
        let cfg = UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
        btn.setImage(UIImage(systemName: icon, withConfiguration: cfg), for: .normal)
        btn.tintColor = UIColor.white.withAlphaComponent(0.85)
        btn.titleLabel?.font = .monospacedDigitSystemFont(ofSize: 11, weight: .bold)
        btn.addTarget(self, action: action, for: .touchUpInside)
    }

    private func styleBorderlessTransportButton(_ button: UIButton, size: CGFloat) {
        button.translatesAutoresizingMaskIntoConstraints = false
        button.widthAnchor.constraint(equalToConstant: size).isActive = true
        button.heightAnchor.constraint(equalToConstant: size).isActive = true
        button.backgroundColor = .clear
        button.tintColor = .white
        button.addTarget(self, action: #selector(animateButtonPress(_:)), for: .touchDown)
        button.addTarget(self, action: #selector(animateButtonRelease(_:)), for: [.touchUpInside, .touchUpOutside, .touchCancel])
    }

    private func styleCircleButton(_ button: UIButton, size: CGFloat, isPrimary: Bool) {
        button.translatesAutoresizingMaskIntoConstraints = false
        button.widthAnchor.constraint(equalToConstant: size).isActive = true
        button.heightAnchor.constraint(equalToConstant: size).isActive = true
        button.layer.cornerRadius = size / 2.0
        button.layer.cornerCurve = .continuous

        if isPrimary {
            button.backgroundColor = .white
            button.tintColor = .black
            button.layer.shadowColor = UIColor.white.cgColor
            button.layer.shadowOpacity = 0.25
            button.layer.shadowOffset = CGSize(width: 0, height: 4)
            button.layer.shadowRadius = 12
        } else {
            button.backgroundColor = UIColor.white.withAlphaComponent(0.12)
            button.tintColor = .white
            button.layer.borderWidth = 0.5
            button.layer.borderColor = UIColor.white.withAlphaComponent(0.22).cgColor
        }

        button.addTarget(self, action: #selector(animateButtonPress(_:)), for: .touchDown)
        button.addTarget(self, action: #selector(animateButtonRelease(_:)), for: [.touchUpInside, .touchUpOutside, .touchCancel])
    }

    private func styleCapsulePill(_ button: UIButton, icon: String, title: String) {
        button.backgroundColor = UIColor.white.withAlphaComponent(0.12)
        button.tintColor = .white
        button.layer.cornerRadius = 14
        button.layer.cornerCurve = .continuous
        button.layer.borderWidth = 0.5
        button.layer.borderColor = UIColor.white.withAlphaComponent(0.22).cgColor

        let config = UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        button.setImage(UIImage(systemName: icon, withConfiguration: config), for: .normal)
        button.setTitle("  \(title)", for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)

        button.addTarget(self, action: #selector(animateButtonPress(_:)), for: .touchDown)
        button.addTarget(self, action: #selector(animateButtonRelease(_:)), for: [.touchUpInside, .touchUpOutside, .touchCancel])
    }

    @objc private func animateButtonPress(_ sender: UIButton) {
        UIView.animate(withDuration: 0.12, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
            sender.transform = CGAffineTransform(scaleX: 0.91, y: 0.91)
        }
    }

    @objc private func animateButtonRelease(_ sender: UIButton) {
        UIView.animate(withDuration: 0.22, delay: 0, usingSpringWithDamping: 0.55, initialSpringVelocity: 0.8, options: [.allowUserInteraction]) {
            sender.transform = .identity
        }
    }

    private func applyDynamicPalette(_ palette: ArtworkPalette) {
        let targetColors = [
            palette.vibrant.withAlphaComponent(0.90).cgColor,
            palette.deep.withAlphaComponent(0.96).cgColor,
            UIColor(hex: "121212").cgColor
        ]
        let anim = CABasicAnimation(keyPath: "colors")
        anim.fromValue = dynamicGradientLayer.colors
        anim.toValue = targetColors
        anim.duration = 0.55
        anim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        dynamicGradientLayer.add(anim, forKey: "playerPaletteShift")
        dynamicGradientLayer.colors = targetColors

        UIView.animate(withDuration: 0.45) {
            self.inlineLyricsCardView?.backgroundColor = palette.vibrant.adjustedHSB(
                saturationRange: 0.42...0.78,
                brightnessRange: 0.36...0.52
            )
            self.shadowView.layer.shadowColor = palette.deep.cgColor
        }
    }

    private func configureWithSong() {
        guard let song = song else { return }
        contextHeaderLabel.text = HiddenPlayerManager.shared.currentContextName
        titleLabel.text = song.title
        artistButton.setTitle(song.artist, for: .normal)

        updateDownloadPillState()
        updateLikeUI()
        updatePlayButtonUI()
        updateShuffleUI()
        updateRepeatUI()
        updateSleepTimerUI()
        updateSpeedAndEQUI()
        updateTogetherUI()
        populateInfoCards(for: song)

        preloadNeighborArtworks()
        ImageLoader.shared.fetchImage(song: song, size: 800) { [weak self] image in
            guard let self = self, self.song?.id == song.id else { return }
            UIView.transition(with: self.coverImageView, duration: 0.30, options: .transitionCrossDissolve) {
                self.coverImageView.image = image ?? UIImage(systemName: "music.note")
            }
            UIView.transition(with: self.backgroundImageView, duration: 0.55, options: .transitionCrossDissolve) {
                self.backgroundImageView.image = image
            }
            ArtworkPaletteCache.shared.extract(from: image, cacheKey: song.id) { [weak self] palette in
                guard let self = self, self.song?.id == song.id else { return }
                self.applyDynamicPalette(palette)
            }
        }
    }

    private func syncCurrentPlaybackTime() {
        let mgr = HiddenPlayerManager.shared
        if mgr.duration > 0 {
            progressSlider.maximumValue = Float(mgr.duration)
            progressSlider.value = Float(mgr.currentTime)
            currentTimeLabel.text = formatTime(mgr.currentTime)
            remainingTimeLabel.text = "-" + formatTime(max(0, mgr.duration - mgr.currentTime))
        }
    }

    // MARK: - Actions
    @objc private func dismissTapped() { dismiss(animated: true) }

    @objc private func moreTapped() {
        guard let song = song else { return }
        SongContextMenu.presentSongOptions(for: song, from: self, sourceView: moreButton)
    }

    @objc private func artistTapped() {
        guard let artist = song?.artist, !artist.isEmpty, artist != "Unknown Artist", artist != "Local File" else { return }
        let artistVC = ArtistViewController(artistName: artist)
        let nav = UINavigationController(rootViewController: artistVC)
        present(nav, animated: true)
    }

    @objc private func likeTapped() {
        guard let song = song else { return }
        let liked = LibraryStore.shared.toggleLike(song)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        UIView.animate(withDuration: 0.15, animations: {
            self.likeButton.transform = CGAffineTransform(scaleX: 1.25, y: 1.25)
        }) { _ in
            UIView.animate(withDuration: 0.2) { self.likeButton.transform = .identity }
        }
        updateLikeUI()
        SongContextMenu.showToast(liked ? "Added to Liked Songs" : "Removed from Liked Songs", in: self)
    }

    @objc private func sleepTimerTapped() { SongContextMenu.presentSleepTimerSheet(from: self, sourceView: sleepTimerButton) }
    @objc private func speedTapped() { SongContextMenu.presentPlaybackSpeedSheet(from: self, sourceView: speedButton) }

    @objc private func eqTapped() {
        let nav = UINavigationController(rootViewController: EqualizerViewController())
        present(nav, animated: true)
    }

    @objc private func togetherTapped() {
        let nav = UINavigationController(rootViewController: FreqaTogetherViewController())
        if let sheet = nav.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
        }
        present(nav, animated: true)
    }

    @objc private func updateTogetherUI() {
        togetherButton.tintColor = FreqaTogetherManager.shared.isActive ? .spotifyGreen : UIColor.white.withAlphaComponent(0.85)
    }

    @objc private func queueTapped() {
        let nav = UINavigationController(rootViewController: QueueViewController())
        if let sheet = nav.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
        }
        present(nav, animated: true)
    }

    private func updateDownloadPillState() {
        guard let song = song else { return }
        let config = UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        if DownloadManager.shared.isSongDownloaded(song.id) {
            downloadButton.setImage(UIImage(systemName: "checkmark.circle.fill", withConfiguration: config), for: .normal)
            downloadButton.setTitle("  Saved Offline", for: .normal)
            downloadButton.tintColor = .spotifyGreen
            downloadButton.backgroundColor = UIColor.spotifyGreen.withAlphaComponent(0.18)
        } else {
            downloadButton.setImage(UIImage(systemName: "arrow.down.to.line", withConfiguration: config), for: .normal)
            downloadButton.setTitle("  Download", for: .normal)
            downloadButton.tintColor = .white
            downloadButton.backgroundColor = UIColor.white.withAlphaComponent(0.12)
        }
    }

    @objc private func downloadTapped() {
        guard let song = song, !DownloadManager.shared.isSongDownloaded(song.id) else { return }
        DownloadManager.shared.requestDownload(song: song, from: self, sourceView: downloadButton) { [weak self] fmt in
            guard let self = self else { return }
            let config = UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
            self.downloadButton.setImage(UIImage(systemName: "arrow.down.circle.dotted", withConfiguration: config), for: .normal)
            self.downloadButton.setTitle("  \(fmt.shortLabel)...", for: .normal)
            self.downloadButton.tintColor = .systemYellow
        }
    }

    @objc private func handleDownloadProgress(_ notification: Notification) {
        guard let info = notification.userInfo,
              let songId = info["songId"] as? String,
              songId == song?.id,
              let progress = info["progress"] as? Double else { return }
        let pct = Int(max(1, min(99, progress * 100)))
        downloadButton.setTitle("  \(pct)%", for: .normal)
    }

    @objc private func handleDownloadCompleted(_ notification: Notification) {
        guard let downloadedSong = notification.object as? Song, downloadedSong.id == song?.id else { return }
        updateDownloadPillState()
    }

    @objc private func handleDownloadFailed(_ notification: Notification) {
        guard let failedId = notification.object as? String, failedId == song?.id else { return }
        let config = UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        downloadButton.setImage(UIImage(systemName: "exclamationmark.triangle.fill", withConfiguration: config), for: .normal)
        downloadButton.setTitle("  Retry", for: .normal)
        downloadButton.tintColor = .systemOrange
    }

    @objc private func lyricsTapped() {
        guard let song = song else { return }
        let lyricsVC = LyricsViewController()
        lyricsVC.song = song
        lyricsVC.modalPresentationStyle = .fullScreen
        lyricsVC.modalTransitionStyle = .coverVertical
        present(lyricsVC, animated: true)
    }

    private func formatTime(_ seconds: Double) -> String {
        guard !seconds.isNaN && seconds >= 0 else { return "0:00" }
        let mins = Int(seconds) / 60
        let secs = Int(seconds) % 60
        return String(format: "%d:%02d", mins, secs)
    }

    @objc private func updateTimeUI(_ notification: Notification) {
        guard let timeData = notification.userInfo as? [String: Double],
              let currentTime = timeData["currentTime"],
              let duration = timeData["duration"],
              duration > 0 else { return }

        if !isDraggingSlider {
            progressSlider.maximumValue = Float(duration)
            progressSlider.value = Float(currentTime)
            currentTimeLabel.text = formatTime(currentTime)
            remainingTimeLabel.text = "-" + formatTime(max(0, duration - currentTime))
        }
        updateInlineLyricsPreview(at: currentTime)
    }

    @objc private func sliderTouchBegan() {
        isDraggingSlider = true
        FreqaHaptics.select()
        FreqaSpring.snappy {
            self.currentTimeLabel.transform = CGAffineTransform(scaleX: 1.12, y: 1.12)
            self.currentTimeLabel.textColor = .white
            self.remainingTimeLabel.transform = CGAffineTransform(scaleX: 1.12, y: 1.12)
            self.remainingTimeLabel.textColor = .white
        }
    }
    @objc private func sliderValueChanged() { currentTimeLabel.text = formatTime(Double(progressSlider.value)) }
    @objc private func sliderTouchEnded() {
        isDraggingSlider = false
        FreqaSpring.snappy {
            self.currentTimeLabel.transform = .identity
            self.currentTimeLabel.textColor = UIColor.white.withAlphaComponent(0.55)
            self.remainingTimeLabel.transform = .identity
            self.remainingTimeLabel.textColor = UIColor.white.withAlphaComponent(0.55)
        }
        HiddenPlayerManager.shared.seek(to: Double(progressSlider.value))
    }

    @objc private func togglePlayPause() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if HiddenPlayerManager.shared.isPlaying { HiddenPlayerManager.shared.pause() }
        else { HiddenPlayerManager.shared.resume() }
    }

    @objc private func prevTapped() {
        FreqaHaptics.light()
        pendingSlideDirection = 1
        HiddenPlayerManager.shared.skipPrevious()
    }

    @objc private func nextTapped() {
        FreqaHaptics.light()
        pendingSlideDirection = -1
        HiddenPlayerManager.shared.skipNext()
    }

    @objc private func shuffleTapped() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        HiddenPlayerManager.shared.toggleShuffle()
        switch HiddenPlayerManager.shared.shuffleMode {
        case .off: SongContextMenu.showToast("Shuffle Off", in: self)
        case .normal: SongContextMenu.showToast("Shuffle On", in: self)
        case .smart: SongContextMenu.showToast("Smart Shuffle On ✨", in: self)
        }
    }

    @objc private func repeatTapped() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        HiddenPlayerManager.shared.toggleRepeat()
    }

    @objc private func updateLikeUI() {
        guard let song = song else { return }
        let liked = LibraryStore.shared.isLiked(song.id)
        let cfg = UIImage.SymbolConfiguration(pointSize: 22, weight: .semibold)
        likeButton.setImage(UIImage(systemName: liked ? "heart.fill" : "heart", withConfiguration: cfg), for: .normal)
        likeButton.tintColor = liked ? .spotifyGreen : UIColor.white.withAlphaComponent(0.75)
    }

    @objc private func updateSleepTimerUI() {
        if let rem = AudioSettingsManager.shared.sleepTimerRemainingText {
            sleepTimerButton.tintColor = .spotifyGreen
            sleepTimerButton.setTitle(" \(rem)", for: .normal)
        } else {
            sleepTimerButton.tintColor = UIColor.white.withAlphaComponent(0.85)
            sleepTimerButton.setTitle(nil, for: .normal)
        }
    }

    @objc private func updateSpeedAndEQUI() {
        let spd = AudioSettingsManager.shared.playbackSpeed
        if abs(spd - 1.0) > 0.01 {
            speedButton.tintColor = .spotifyGreen
            speedButton.setTitle(String(format: " %.2gx", spd), for: .normal)
        } else {
            speedButton.tintColor = UIColor.white.withAlphaComponent(0.85)
            speedButton.setTitle(nil, for: .normal)
        }
        eqButton.tintColor = AudioSettingsManager.shared.isEQEnabled ? .spotifyGreen : UIColor.white.withAlphaComponent(0.85)
    }

    @objc private func updatePlayButtonUI() {
        let config = UIImage.SymbolConfiguration(pointSize: 24, weight: .bold)
        let iconName = HiddenPlayerManager.shared.isPlaying ? "pause.fill" : "play.fill"
        UIView.transition(with: playPauseButton, duration: 0.18, options: .transitionCrossDissolve) {
            self.playPauseButton.setImage(UIImage(systemName: iconName, withConfiguration: config), for: .normal)
        }
        applyPlaybackArtworkScale(animated: true)
    }

    @objc private func updateShuffleUI() {
        let mode = HiddenPlayerManager.shared.shuffleMode
        let iconConfig = UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold)
        switch mode {
        case .off:
            shuffleButton.setImage(UIImage(systemName: "shuffle", withConfiguration: iconConfig), for: .normal)
            shuffleButton.tintColor = UIColor.white.withAlphaComponent(0.65)
            shuffleDot.alpha = 0
        case .normal:
            shuffleButton.setImage(UIImage(systemName: "shuffle", withConfiguration: iconConfig), for: .normal)
            shuffleButton.tintColor = FreqaTheme.accent
            shuffleDot.alpha = 1
        case .smart:
            shuffleButton.setImage(UIImage(systemName: "sparkles", withConfiguration: iconConfig), for: .normal)
            shuffleButton.tintColor = FreqaTheme.accent
            shuffleDot.alpha = 1
        }
    }

    @objc private func updateRepeatUI() {
        let mode = HiddenPlayerManager.shared.repeatMode
        let iconName = mode == .one ? "repeat.1" : "repeat"
        let config = UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold)
        repeatButton.setImage(UIImage(systemName: iconName, withConfiguration: config), for: .normal)
        repeatButton.tintColor = mode != .off ? FreqaTheme.accent : UIColor.white.withAlphaComponent(0.65)
        repeatDot.alpha = mode != .off ? 1 : 0
    }

    @objc private func handleSongChange(_ notification: Notification) {
        if let newSong = notification.object as? Song {
            let dir: CGFloat = pendingSlideDirection != 0 ? pendingSlideDirection : -1
            let shouldSlideArt = !isCompletingInteractiveSwipe && (self.song != nil && self.song?.id != newSong.id)
            pendingSlideDirection = 0

            self.song = newSong
            progressSlider.value = 0
            currentTimeLabel.text = "0:00"
            remainingTimeLabel.text = "-0:00"
            configureWithSong()

            if shouldSlideArt {
                let offsetX: CGFloat = -dir * 70
                shadowView.layer.transform = CATransform3DConcat(
                    CATransform3DMakeScale(0.90, 0.90, 1.0),
                    CATransform3DMakeTranslation(offsetX, 0, 0)
                )
                shadowView.alpha = 0.2
                titleLabel.transform = CGAffineTransform(translationX: -dir * 26, y: 0)
                titleLabel.alpha = 0.1
                artistButton.transform = CGAffineTransform(translationX: -dir * 20, y: 0)
                artistButton.alpha = 0.1

                FreqaSpring.fluid {
                    self.applyPlaybackArtworkScale(animated: false)
                    self.shadowView.alpha = 1.0
                    self.titleLabel.transform = .identity
                    self.titleLabel.alpha = 1.0
                    self.artistButton.transform = .identity
                    self.artistButton.alpha = 1.0
                }
            }
        }
    }
}
