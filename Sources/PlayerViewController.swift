import UIKit
import AVKit

class PlayerViewController: UIViewController {
    var song: Song?

    // Dynamic Background
    private let backgroundImageView = UIImageView()
    private let backgroundBlur = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterialDark))

    // Spotify-style Top Bar
    private let dismissButton = UIButton(type: .system)
    private let contextHeaderLabel = UILabel()
    private let moreButton = UIButton(type: .system)

    // Artwork & Metadata
    private let shadowView = UIView()
    private let coverImageView = UIImageView()
    private let titleLabel = UILabel()
    private let artistButton = UIButton(type: .system)
    private let likeButton = UIButton(type: .system)

    // Scrubber
    private let progressSlider = UISlider()
    private let currentTimeLabel = UILabel()
    private let remainingTimeLabel = UILabel()
    private var isDraggingSlider = false

    // Glassmorphic Transport Buttons
    private let playPauseButton = UIButton(type: .system)
    private let nextButton = UIButton(type: .system)
    private let prevButton = UIButton(type: .system)
    private let shuffleButton = UIButton(type: .system)
    private let repeatButton = UIButton(type: .system)

    // Spotify Utility Row (AirPlay/Devices, Sleep Timer, Speed, Equalizer, Queue)
    private let routePickerView = AVRoutePickerView()
    private let sleepTimerButton = UIButton(type: .system)
    private let speedButton = UIButton(type: .system)
    private let eqButton = UIButton(type: .system)
    private let togetherButton = UIButton(type: .system)
    private let queueButton = UIButton(type: .system)

    // Bottom Capsule Action Pills
    private let downloadButton = UIButton(type: .system)
    private let lyricsButton = UIButton(type: .system)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        setupObservers()
        setupResponsiveUI()
        configureWithSong()
        syncCurrentPlaybackTime()
    }

    deinit {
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
        view.addSubview(backgroundImageView)

        backgroundBlur.frame = view.bounds
        backgroundBlur.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(backgroundBlur)

        // Top Bar: Chevron Down | Context Name | ••• More
        dismissButton.translatesAutoresizingMaskIntoConstraints = false
        dismissButton.setImage(UIImage(systemName: "chevron.down", withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .bold)), for: .normal)
        dismissButton.tintColor = .white
        dismissButton.addTarget(self, action: #selector(dismissTapped), for: .touchUpInside)

        contextHeaderLabel.translatesAutoresizingMaskIntoConstraints = false
        contextHeaderLabel.font = .systemFont(ofSize: 12, weight: .bold)
        contextHeaderLabel.textColor = UIColor.white.withAlphaComponent(0.78)
        contextHeaderLabel.textAlignment = .center
        contextHeaderLabel.text = HiddenPlayerManager.shared.currentContextName.uppercased()

        moreButton.translatesAutoresizingMaskIntoConstraints = false
        moreButton.setImage(UIImage(systemName: "ellipsis", withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .bold)), for: .normal)
        moreButton.tintColor = .white
        moreButton.addTarget(self, action: #selector(moreTapped), for: .touchUpInside)

        let topBar = UIStackView(arrangedSubviews: [dismissButton, contextHeaderLabel, moreButton])
        topBar.translatesAutoresizingMaskIntoConstraints = false
        topBar.axis = .horizontal
        topBar.alignment = .center
        dismissButton.widthAnchor.constraint(equalToConstant: 36).isActive = true
        moreButton.widthAnchor.constraint(equalToConstant: 36).isActive = true
        view.addSubview(topBar)

        // Album Art with Swipe-to-Skip
        shadowView.translatesAutoresizingMaskIntoConstraints = false
        shadowView.layer.shadowColor = UIColor.black.cgColor
        shadowView.layer.shadowOpacity = 0.55
        shadowView.layer.shadowOffset = CGSize(width: 0, height: 14)
        shadowView.layer.shadowRadius = 24
        shadowView.isUserInteractionEnabled = true

        let swipeLeft = UISwipeGestureRecognizer(target: self, action: #selector(nextTapped))
        swipeLeft.direction = .left
        shadowView.addGestureRecognizer(swipeLeft)

        let swipeRight = UISwipeGestureRecognizer(target: self, action: #selector(prevTapped))
        swipeRight.direction = .right
        shadowView.addGestureRecognizer(swipeRight)

        coverImageView.translatesAutoresizingMaskIntoConstraints = false
        coverImageView.contentMode = .scaleAspectFill
        coverImageView.layer.cornerRadius = 18
        coverImageView.layer.cornerCurve = .continuous
        coverImageView.clipsToBounds = true
        coverImageView.backgroundColor = UIColor.white.withAlphaComponent(0.08)
        shadowView.addSubview(coverImageView)

        // Metadata + Heart Like Button Row
        titleLabel.font = .systemFont(ofSize: isCompactScreen ? 19 : 22, weight: .bold)
        titleLabel.textColor = .white
        titleLabel.numberOfLines = 1
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.78

        artistButton.contentHorizontalAlignment = .leading
        artistButton.titleLabel?.font = .systemFont(ofSize: isCompactScreen ? 14 : 16, weight: .medium)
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

        // Progress Scrubber Stack
        progressSlider.minimumTrackTintColor = .white
        progressSlider.maximumTrackTintColor = UIColor.white.withAlphaComponent(0.22)
        let thumbConfig = UIImage.SymbolConfiguration(pointSize: 13, weight: .bold)
        let thumbImg = UIImage(systemName: "circle.fill", withConfiguration: thumbConfig)?.withTintColor(.white, renderingMode: .alwaysOriginal)
        progressSlider.setThumbImage(thumbImg, for: .normal)
        progressSlider.addTarget(self, action: #selector(sliderTouchBegan), for: .touchDown)
        progressSlider.addTarget(self, action: #selector(sliderValueChanged), for: .valueChanged)
        progressSlider.addTarget(self, action: #selector(sliderTouchEnded), for: [.touchUpInside, .touchUpOutside])

        currentTimeLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        currentTimeLabel.textColor = UIColor.white.withAlphaComponent(0.55)
        currentTimeLabel.text = "0:00"

        remainingTimeLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        remainingTimeLabel.textColor = UIColor.white.withAlphaComponent(0.55)
        remainingTimeLabel.text = "-0:00"
        remainingTimeLabel.textAlignment = .right

        let timeRow = UIStackView(arrangedSubviews: [currentTimeLabel, UIView(), remainingTimeLabel])
        timeRow.axis = .horizontal

        let progressStack = UIStackView(arrangedSubviews: [progressSlider, timeRow])
        progressStack.axis = .vertical
        progressStack.spacing = 4

        // Transport Buttons
        let playSize: CGFloat = isCompactScreen ? 60 : 68
        let skipSize: CGFloat = isCompactScreen ? 44 : 50
        let modeSize: CGFloat = isCompactScreen ? 36 : 40

        styleCircleButton(playPauseButton, size: playSize, isPrimary: true)
        styleCircleButton(prevButton, size: skipSize, isPrimary: false)
        styleCircleButton(nextButton, size: skipSize, isPrimary: false)
        styleCircleButton(shuffleButton, size: modeSize, isPrimary: false)
        styleCircleButton(repeatButton, size: modeSize, isPrimary: false)

        let skipIconConfig = UIImage.SymbolConfiguration(pointSize: isCompactScreen ? 17 : 19, weight: .bold)
        prevButton.setImage(UIImage(systemName: "backward.fill", withConfiguration: skipIconConfig), for: .normal)
        nextButton.setImage(UIImage(systemName: "forward.fill", withConfiguration: skipIconConfig), for: .normal)

        playPauseButton.addTarget(self, action: #selector(togglePlayPause), for: .touchUpInside)
        prevButton.addTarget(self, action: #selector(prevTapped), for: .touchUpInside)
        nextButton.addTarget(self, action: #selector(nextTapped), for: .touchUpInside)
        shuffleButton.addTarget(self, action: #selector(shuffleTapped), for: .touchUpInside)
        repeatButton.addTarget(self, action: #selector(repeatTapped), for: .touchUpInside)

        let transportStack = UIStackView(arrangedSubviews: [shuffleButton, prevButton, playPauseButton, nextButton, repeatButton])
        transportStack.axis = .horizontal
        transportStack.distribution = .equalCentering
        transportStack.alignment = .center

        // Spotify Utility Row (AirPlay Devices, Sleep Timer, Speed, EQ, Queue)
        routePickerView.tintColor = UIColor.white.withAlphaComponent(0.85)
        routePickerView.activeTintColor = .spotifyGreen
        routePickerView.translatesAutoresizingMaskIntoConstraints = false
        routePickerView.widthAnchor.constraint(equalToConstant: 34).isActive = true
        routePickerView.heightAnchor.constraint(equalToConstant: 34).isActive = true

        configureUtilityButton(sleepTimerButton, icon: "moon.zzz.fill", action: #selector(sleepTimerTapped))
        configureUtilityButton(speedButton, icon: "speedometer", action: #selector(speedTapped))
        configureUtilityButton(eqButton, icon: "slider.vertical.3", action: #selector(eqTapped))
        configureUtilityButton(togetherButton, icon: "person.2.wave.2.fill", action: #selector(togetherTapped))
        configureUtilityButton(queueButton, icon: "list.bullet", action: #selector(queueTapped))

        let utilityStack = UIStackView(arrangedSubviews: [routePickerView, togetherButton, sleepTimerButton, speedButton, eqButton, queueButton])
        utilityStack.axis = .horizontal
        utilityStack.distribution = .equalSpacing
        utilityStack.alignment = .center

        // Bottom Capsule Action Pills
        styleCapsulePill(downloadButton, icon: "arrow.down.to.line", title: "Download")
        styleCapsulePill(lyricsButton, icon: "quote.bubble.fill", title: "Lyrics")

        downloadButton.addTarget(self, action: #selector(downloadTapped), for: .touchUpInside)
        lyricsButton.addTarget(self, action: #selector(lyricsTapped), for: .touchUpInside)

        let actionsStack = UIStackView(arrangedSubviews: [downloadButton, lyricsButton])
        actionsStack.axis = .horizontal
        actionsStack.distribution = .fillEqually
        actionsStack.spacing = 12
        actionsStack.translatesAutoresizingMaskIntoConstraints = false
        actionsStack.heightAnchor.constraint(equalToConstant: isCompactScreen ? 38 : 42).isActive = true

        // Wrapper container so album art is ALWAYS a mathematically exact 1:1 square & centered
        let artContainer = UIView()
        artContainer.translatesAutoresizingMaskIntoConstraints = false
        artContainer.addSubview(shadowView)

        // Master Stack
        let mainStack = UIStackView(arrangedSubviews: [artContainer, metaRow, progressStack, transportStack, utilityStack, actionsStack])
        mainStack.translatesAutoresizingMaskIntoConstraints = false
        mainStack.axis = .vertical
        mainStack.distribution = .equalSpacing
        view.addSubview(mainStack)

        let safeArea = view.safeAreaLayoutGuide
        let maxArtSide = min(UIScreen.main.bounds.width - 48, screenHeight * (isCompactScreen ? 0.35 : 0.39))

        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: safeArea.topAnchor, constant: 8),
            topBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 18),
            topBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -18),
            topBar.heightAnchor.constraint(equalToConstant: 36),

            mainStack.topAnchor.constraint(equalTo: topBar.bottomAnchor, constant: isCompactScreen ? 10 : 16),
            mainStack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            mainStack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
            mainStack.bottomAnchor.constraint(equalTo: safeArea.bottomAnchor, constant: isCompactScreen ? -12 : -20),

            shadowView.topAnchor.constraint(equalTo: artContainer.topAnchor),
            shadowView.bottomAnchor.constraint(equalTo: artContainer.bottomAnchor),
            shadowView.centerXAnchor.constraint(equalTo: artContainer.centerXAnchor),
            shadowView.widthAnchor.constraint(equalToConstant: maxArtSide),
            shadowView.heightAnchor.constraint(equalTo: shadowView.widthAnchor),

            coverImageView.topAnchor.constraint(equalTo: shadowView.topAnchor),
            coverImageView.bottomAnchor.constraint(equalTo: shadowView.bottomAnchor),
            coverImageView.leadingAnchor.constraint(equalTo: shadowView.leadingAnchor),
            coverImageView.trailingAnchor.constraint(equalTo: shadowView.trailingAnchor)
        ])
    }

    private func configureUtilityButton(_ btn: UIButton, icon: String, action: Selector) {
        let cfg = UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
        btn.setImage(UIImage(systemName: icon, withConfiguration: cfg), for: .normal)
        btn.tintColor = UIColor.white.withAlphaComponent(0.85)
        btn.titleLabel?.font = .monospacedDigitSystemFont(ofSize: 11, weight: .bold)
        btn.addTarget(self, action: action, for: .touchUpInside)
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

    private func configureWithSong() {
        guard let song = song else { return }
        contextHeaderLabel.text = HiddenPlayerManager.shared.currentContextName.uppercased()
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

        ImageLoader.shared.fetchImage(song: song, size: 800) { [weak self] image in
            guard let self = self, self.song?.id == song.id else { return }
            self.coverImageView.image = image ?? UIImage(systemName: "music.note")
            self.backgroundImageView.image = image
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

    @objc private func sleepTimerTapped() {
        SongContextMenu.presentSleepTimerSheet(from: self, sourceView: sleepTimerButton)
    }

    @objc private func speedTapped() {
        SongContextMenu.presentPlaybackSpeedSheet(from: self, sourceView: speedButton)
    }

    @objc private func eqTapped() {
        let eqVC = EqualizerViewController()
        let nav = UINavigationController(rootViewController: eqVC)
        present(nav, animated: true)
    }

    @objc private func togetherTapped() {
        let vc = FreqaTogetherViewController()
        let nav = UINavigationController(rootViewController: vc)
        if let sheet = nav.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
        }
        present(nav, animated: true)
    }

    @objc private func updateTogetherUI() {
        let active = FreqaTogetherManager.shared.isActive
        togetherButton.tintColor = active ? .spotifyGreen : UIColor.white.withAlphaComponent(0.85)
    }

    @objc private func queueTapped() {
        let qVC = QueueViewController()
        let nav = UINavigationController(rootViewController: qVC)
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
        let config = UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        downloadButton.setImage(UIImage(systemName: "arrow.down.circle.dotted", withConfiguration: config), for: .normal)
        downloadButton.setTitle("  Starting...", for: .normal)
        downloadButton.tintColor = .systemYellow
        DownloadManager.shared.download(song: song)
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
        guard !isDraggingSlider,
              let timeData = notification.userInfo as? [String: Double],
              let currentTime = timeData["currentTime"],
              let duration = timeData["duration"],
              duration > 0 else { return }

        progressSlider.maximumValue = Float(duration)
        progressSlider.value = Float(currentTime)
        currentTimeLabel.text = formatTime(currentTime)
        remainingTimeLabel.text = "-" + formatTime(max(0, duration - currentTime))
    }

    @objc private func sliderTouchBegan() { isDraggingSlider = true }
    @objc private func sliderValueChanged() { currentTimeLabel.text = formatTime(Double(progressSlider.value)) }
    @objc private func sliderTouchEnded() {
        isDraggingSlider = false
        HiddenPlayerManager.shared.seek(to: Double(progressSlider.value))
    }

    @objc private func togglePlayPause() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if HiddenPlayerManager.shared.isPlaying {
            HiddenPlayerManager.shared.pause()
        } else {
            HiddenPlayerManager.shared.resume()
        }
    }

    @objc private func prevTapped() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        HiddenPlayerManager.shared.skipPrevious()
    }

    @objc private func nextTapped() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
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

    // MARK: - UI Sync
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
        playPauseButton.setImage(UIImage(systemName: iconName, withConfiguration: config), for: .normal)
    }

    @objc private func updateShuffleUI() {
        let mode = HiddenPlayerManager.shared.shuffleMode
        let iconConfig = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        switch mode {
        case .off:
            shuffleButton.setImage(UIImage(systemName: "shuffle", withConfiguration: iconConfig), for: .normal)
            shuffleButton.backgroundColor = UIColor.white.withAlphaComponent(0.12)
            shuffleButton.tintColor = UIColor.white.withAlphaComponent(0.6)
        case .normal:
            shuffleButton.setImage(UIImage(systemName: "shuffle", withConfiguration: iconConfig), for: .normal)
            shuffleButton.backgroundColor = UIColor.spotifyGreen.withAlphaComponent(0.28)
            shuffleButton.tintColor = .spotifyGreen
        case .smart:
            shuffleButton.setImage(UIImage(systemName: "sparkles", withConfiguration: iconConfig), for: .normal)
            shuffleButton.backgroundColor = UIColor.spotifyGreen.withAlphaComponent(0.35)
            shuffleButton.tintColor = .spotifyGreen
        }
    }

    @objc private func updateRepeatUI() {
        let mode = HiddenPlayerManager.shared.repeatMode
        let iconName = mode == .one ? "repeat.1" : "repeat"
        let config = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        repeatButton.setImage(UIImage(systemName: iconName, withConfiguration: config), for: .normal)
        repeatButton.backgroundColor = mode != .off ? UIColor.spotifyGreen.withAlphaComponent(0.28) : UIColor.white.withAlphaComponent(0.12)
        repeatButton.tintColor = mode != .off ? .spotifyGreen : UIColor.white.withAlphaComponent(0.6)
    }

    @objc private func handleSongChange(_ notification: Notification) {
        if let newSong = notification.object as? Song {
            self.song = newSong
            progressSlider.value = 0
            currentTimeLabel.text = "0:00"
            remainingTimeLabel.text = "-0:00"
            configureWithSong()
        }
    }
}
