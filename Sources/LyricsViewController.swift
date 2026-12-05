import UIKit

/// Immersive Full-Screen Fluid Lyrics Experience:
/// Living dual-orb palette mesh background, feathered scroll mask, progressive word-by-word
/// karaoke illumination, staggered Apple Music spring cascade, waiting dots, and floating playback controls.
class LyricsViewController: UIViewController, UITableViewDelegate, UITableViewDataSource {
    var song: Song?
    private var lyrics: [LyricLine] = []
    private var currentLineIndex: Int = -1
    private var currentAdjustedTime: Double = 0.0
    private var coverArtwork: UIImage?
    private var currentPalette: ArtworkPalette = .fallback

    // Interactive Share Line Selection Mode
    private var isSelectingLinesToShare = false
    private var selectedShareIndices: Set<Int> = []
    private let maxShareLines = 5

    // Living Animated Background Layers
    private let backgroundImageView = UIImageView()
    private let backgroundBlur = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
    private let ambientGlowLayer = CAGradientLayer()
    private let orbLayerA = CAGradientLayer()
    private let orbLayerB = CAGradientLayer()

    // Full-screen header bar
    private let closeButton = UIButton(type: .system)
    private let miniCoverView = UIImageView()
    private let songTitleLabel = UILabel()
    private let songArtistLabel = UILabel()
    private let syncToggleButton = UIButton(type: .system)
    private let searchProviderButton = UIButton(type: .system)
    private let shareCardButton = UIButton(type: .system)

    // Collapsible Sync Offset Drawer
    private let syncDrawer = UIView()
    private var syncDrawerHeightConstraint: NSLayoutConstraint!
    private var isSyncDrawerVisible = false
    private let offsetSlider = UISlider()
    private let offsetLabel = UILabel()
    private let resetOffsetButton = UIButton(type: .system)
    private var currentOffset: Double = 0.0
    private let visualSyncLeadSeconds: Double = 0.18
    private var hasRefetchedWithDuration = false

    // Feathered Lyrics Container + TableView + Intro Waiting Dots
    private let tableContainer = UIView()
    private let tableMaskLayer = CAGradientLayer()
    private let tableView = UITableView()
    private let waitingDotsView = LyricsWaitingDotsView()
    private let loadingIndicator = UIActivityIndicatorView(style: .large)

    // Floating Bottom Playback Controls Bar
    private let transportBar = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterialDark))
    private let miniScrubber = FreqaScrubber()
    private let prevBtn = UIButton(type: .system)
    private let playPauseBtn = UIButton(type: .system)
    private let nextBtn = UIButton(type: .system)
    private var isScrubbingMini = false

    // Bottom floating bar shown during Share Line Selection Mode
    private let shareBar = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterialDark))
    private let shareCountLabel = UILabel()
    private let shareConfirmButton = UIButton(type: .system)
    private let shareCancelButton = UIButton(type: .system)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(hex: "101012")

        setupUI()
        setupObservers()
        loadCoverBackground()
        loadLyrics()
        updateTransportPlayState()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        ambientGlowLayer.frame = view.bounds
        tableMaskLayer.frame = tableContainer.bounds
        let orbSize = max(view.bounds.width, view.bounds.height) * 0.85
        if orbLayerA.bounds.width != orbSize {
            orbLayerA.bounds = CGRect(x: 0, y: 0, width: orbSize, height: orbSize)
            orbLayerA.cornerRadius = orbSize / 2.0
            orbLayerA.position = CGPoint(x: view.bounds.width * 0.22, y: view.bounds.height * 0.26)

            orbLayerB.bounds = CGRect(x: 0, y: 0, width: orbSize * 0.9, height: orbSize * 0.9)
            orbLayerB.cornerRadius = (orbSize * 0.9) / 2.0
            orbLayerB.position = CGPoint(x: view.bounds.width * 0.82, y: view.bounds.height * 0.72)
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        UIApplication.shared.isIdleTimerDisabled = true
        startLivingOrbAnimations()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        UIApplication.shared.isIdleTimerDisabled = false
        orbLayerA.removeAllAnimations()
        orbLayerB.removeAllAnimations()
        waitingDotsView.setAnimating(false)
    }

    deinit {
        UIApplication.shared.isIdleTimerDisabled = false
        NotificationCenter.default.removeObserver(self)
    }

    private func startLivingOrbAnimations() {
        orbLayerA.removeAllAnimations()
        orbLayerB.removeAllAnimations()

        let driftA = CAKeyframeAnimation(keyPath: "transform")
        driftA.values = [
            NSValue(caTransform3D: CATransform3DMakeTranslation(-20, -15, 0)),
            NSValue(caTransform3D: CATransform3DScale(CATransform3DMakeTranslation(65, 45, 0), 1.14, 1.14, 1)),
            NSValue(caTransform3D: CATransform3DScale(CATransform3DMakeTranslation(15, 90, 0), 0.94, 0.94, 1)),
            NSValue(caTransform3D: CATransform3DMakeTranslation(-20, -15, 0))
        ]
        driftA.duration = 14.0
        driftA.repeatCount = .infinity
        driftA.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        driftA.isRemovedOnCompletion = false
        orbLayerA.add(driftA, forKey: "orbDriftA")

        let driftB = CAKeyframeAnimation(keyPath: "transform")
        driftB.values = [
            NSValue(caTransform3D: CATransform3DMakeTranslation(25, 20, 0)),
            NSValue(caTransform3D: CATransform3DScale(CATransform3DMakeTranslation(-70, -55, 0), 1.16, 1.16, 1)),
            NSValue(caTransform3D: CATransform3DScale(CATransform3DMakeTranslation(-20, -95, 0), 0.92, 0.92, 1)),
            NSValue(caTransform3D: CATransform3DMakeTranslation(25, 20, 0))
        ]
        driftB.duration = 17.5
        driftB.repeatCount = .infinity
        driftB.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        driftB.isRemovedOnCompletion = false
        orbLayerB.add(driftB, forKey: "orbDriftB")
    }

    private func applyPalette(_ palette: ArtworkPalette) {
        currentPalette = palette
        let newBase = [
            palette.vibrant.withAlphaComponent(0.72).cgColor,
            palette.primary.withAlphaComponent(0.84).cgColor,
            palette.deep.withAlphaComponent(0.96).cgColor
        ]
        let anim = CABasicAnimation(keyPath: "colors")
        anim.fromValue = ambientGlowLayer.colors
        anim.toValue = newBase
        anim.duration = 0.65
        ambientGlowLayer.add(anim, forKey: "lyricsPaletteShift")
        ambientGlowLayer.colors = newBase

        orbLayerA.colors = [
            palette.vibrant.withAlphaComponent(0.52).cgColor,
            palette.vibrant.withAlphaComponent(0.18).cgColor,
            UIColor.clear.cgColor
        ]
        orbLayerB.colors = [
            palette.primary.adjustedHSB(saturationRange: 0.55...0.9, brightnessRange: 0.45...0.72).withAlphaComponent(0.45).cgColor,
            palette.deep.withAlphaComponent(0.16).cgColor,
            UIColor.clear.cgColor
        ]
    }

    private func loadCoverBackground() {
        guard let song = song else { return }
        ImageLoader.shared.fetchImage(song: song, size: 600) { [weak self] img in
            guard let self = self else { return }
            self.coverArtwork = img
            UIView.transition(with: self.backgroundImageView, duration: 0.45, options: .transitionCrossDissolve) {
                self.backgroundImageView.image = img
            }
            UIView.transition(with: self.miniCoverView, duration: 0.25, options: .transitionCrossDissolve) {
                self.miniCoverView.image = img ?? UIImage(systemName: "music.note")
            }
            ArtworkPaletteCache.shared.extract(from: img, cacheKey: song.id) { [weak self] palette in
                self?.applyPalette(palette)
            }
        }
    }

    private func setupUI() {
        backgroundImageView.frame = view.bounds
        backgroundImageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        backgroundImageView.contentMode = .scaleAspectFill
        backgroundImageView.alpha = 0.28
        view.addSubview(backgroundImageView)

        backgroundBlur.frame = view.bounds
        backgroundBlur.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        backgroundBlur.alpha = 0.65
        view.addSubview(backgroundBlur)

        ambientGlowLayer.colors = [
            ArtworkPalette.fallback.vibrant.withAlphaComponent(0.75).cgColor,
            ArtworkPalette.fallback.primary.withAlphaComponent(0.84).cgColor,
            ArtworkPalette.fallback.deep.withAlphaComponent(0.96).cgColor
        ]
        ambientGlowLayer.locations = [0.0, 0.5, 1.0]
        ambientGlowLayer.startPoint = CGPoint(x: 0.15, y: 0.0)
        ambientGlowLayer.endPoint = CGPoint(x: 0.85, y: 1.0)
        view.layer.addSublayer(ambientGlowLayer)

        for orb in [orbLayerA, orbLayerB] {
            orb.type = .radial
            orb.startPoint = CGPoint(x: 0.5, y: 0.5)
            orb.endPoint = CGPoint(x: 1.0, y: 1.0)
            orb.locations = [0.0, 0.45, 1.0]
            view.layer.addSublayer(orb)
        }
        applyPalette(.fallback)

        // Top Bar: Dismiss + Mini Artwork + Title/Artist + Sync + Search + Share
        let closeCfg = UIImage.SymbolConfiguration(pointSize: 17, weight: .bold)
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        closeButton.setImage(UIImage(systemName: "chevron.down", withConfiguration: closeCfg), for: .normal)
        closeButton.tintColor = .white
        closeButton.backgroundColor = UIColor.white.withAlphaComponent(0.14)
        closeButton.layer.cornerRadius = 18
        closeButton.addTarget(self, action: #selector(closeLyricsTapped), for: .touchUpInside)
        view.addSubview(closeButton)

        miniCoverView.translatesAutoresizingMaskIntoConstraints = false
        FreqaTheme.styleArtworkImageView(miniCoverView, radius: 6)
        view.addSubview(miniCoverView)

        songTitleLabel.font = .systemFont(ofSize: 15, weight: .bold)
        songTitleLabel.textColor = .white
        songTitleLabel.text = song?.title ?? "Lyrics"
        songTitleLabel.numberOfLines = 1

        songArtistLabel.font = .systemFont(ofSize: 12, weight: .medium)
        songArtistLabel.textColor = UIColor.white.withAlphaComponent(0.70)
        songArtistLabel.text = song?.artist ?? ""
        songArtistLabel.numberOfLines = 1

        let headerStack = UIStackView(arrangedSubviews: [songTitleLabel, songArtistLabel])
        headerStack.translatesAutoresizingMaskIntoConstraints = false
        headerStack.axis = .vertical
        headerStack.spacing = 1
        view.addSubview(headerStack)

        let iconConfig = UIImage.SymbolConfiguration(pointSize: 14, weight: .bold)
        for (btn, icon, action) in [
            (syncToggleButton, "timer", #selector(toggleSyncDrawer)),
            (searchProviderButton, "magnifyingglass", #selector(openLyricsSearch)),
            (shareCardButton, "square.and.arrow.up", #selector(shareLyricCardTapped))
        ] {
            btn.translatesAutoresizingMaskIntoConstraints = false
            btn.setImage(UIImage(systemName: icon, withConfiguration: iconConfig), for: .normal)
            btn.tintColor = .white
            btn.backgroundColor = UIColor.white.withAlphaComponent(0.14)
            btn.layer.cornerRadius = 17
            btn.addTarget(self, action: action, for: .touchUpInside)
            view.addSubview(btn)
        }

        // Collapsible Sync Offset Drawer
        syncDrawer.translatesAutoresizingMaskIntoConstraints = false
        syncDrawer.backgroundColor = UIColor.black.withAlphaComponent(0.28)
        syncDrawer.layer.cornerRadius = 14
        syncDrawer.layer.cornerCurve = .continuous
        syncDrawer.clipsToBounds = true
        syncDrawer.alpha = 0
        view.addSubview(syncDrawer)

        offsetLabel.translatesAutoresizingMaskIntoConstraints = false
        offsetLabel.text = "Sync: 0.0s"
        offsetLabel.font = FreqaType.mono(11.5, weight: .semibold)
        offsetLabel.textColor = UIColor.white.withAlphaComponent(0.85)
        syncDrawer.addSubview(offsetLabel)

        resetOffsetButton.translatesAutoresizingMaskIntoConstraints = false
        resetOffsetButton.setTitle("Reset", for: .normal)
        resetOffsetButton.tintColor = FreqaTheme.accent
        resetOffsetButton.titleLabel?.font = .systemFont(ofSize: 12, weight: .bold)
        resetOffsetButton.addTarget(self, action: #selector(resetOffset), for: .touchUpInside)
        syncDrawer.addSubview(resetOffsetButton)

        offsetSlider.translatesAutoresizingMaskIntoConstraints = false
        offsetSlider.minimumValue = -5.0
        offsetSlider.maximumValue = 5.0
        offsetSlider.value = 0.0
        offsetSlider.minimumTrackTintColor = FreqaTheme.accent
        offsetSlider.addTarget(self, action: #selector(offsetChanged), for: .valueChanged)
        syncDrawer.addSubview(offsetSlider)

        // Feathered Scroll Mask Container for Cinema-Quality Lyrics Scroll
        tableContainer.translatesAutoresizingMaskIntoConstraints = false
        tableContainer.backgroundColor = .clear
        view.addSubview(tableContainer)

        tableMaskLayer.colors = [
            UIColor.clear.cgColor,
            UIColor.white.cgColor,
            UIColor.white.cgColor,
            UIColor.clear.cgColor
        ]
        tableMaskLayer.locations = [0.0, 0.07, 0.86, 1.0]
        tableContainer.layer.mask = tableMaskLayer

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = .clear
        tableView.separatorStyle = .none
        tableView.showsVerticalScrollIndicator = false
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 82
        tableView.delegate = self
        tableView.dataSource = self
        tableView.register(LyricCell.self, forCellReuseIdentifier: "LyricCell")
        tableView.contentInset = UIEdgeInsets(top: 72, left: 0, bottom: 220, right: 0)
        tableContainer.addSubview(tableView)

        waitingDotsView.translatesAutoresizingMaskIntoConstraints = false
        waitingDotsView.isHidden = true
        view.addSubview(waitingDotsView)

        loadingIndicator.translatesAutoresizingMaskIntoConstraints = false
        loadingIndicator.color = .white
        loadingIndicator.hidesWhenStopped = true
        view.addSubview(loadingIndicator)

        // Floating Mini-Transport Bar
        transportBar.translatesAutoresizingMaskIntoConstraints = false
        transportBar.layer.cornerRadius = 22
        transportBar.layer.cornerCurve = .continuous
        transportBar.layer.borderWidth = 0.5
        transportBar.layer.borderColor = UIColor.white.withAlphaComponent(0.16).cgColor
        transportBar.clipsToBounds = true
        view.addSubview(transportBar)

        miniScrubber.translatesAutoresizingMaskIntoConstraints = false
        miniScrubber.fillColor = .white
        miniScrubber.trackColor = UIColor.white.withAlphaComponent(0.24)
        miniScrubber.addTarget(self, action: #selector(miniScrubBegan), for: .touchDown)
        miniScrubber.addTarget(self, action: #selector(miniScrubEnded), for: [.touchUpInside, .touchUpOutside])
        transportBar.contentView.addSubview(miniScrubber)

        let skipCfg = UIImage.SymbolConfiguration(pointSize: 18, weight: .bold)
        prevBtn.setImage(UIImage(systemName: "backward.end.fill", withConfiguration: skipCfg), for: .normal)
        prevBtn.tintColor = .white
        prevBtn.addTarget(self, action: #selector(prevTapped), for: .touchUpInside)

        let playCfg = UIImage.SymbolConfiguration(pointSize: 20, weight: .bold)
        playPauseBtn.setImage(UIImage(systemName: "pause.fill", withConfiguration: playCfg), for: .normal)
        playPauseBtn.backgroundColor = .white
        playPauseBtn.tintColor = .black
        playPauseBtn.layer.cornerRadius = 21
        playPauseBtn.translatesAutoresizingMaskIntoConstraints = false
        playPauseBtn.widthAnchor.constraint(equalToConstant: 42).isActive = true
        playPauseBtn.heightAnchor.constraint(equalToConstant: 42).isActive = true
        playPauseBtn.addTarget(self, action: #selector(playPauseTapped), for: .touchUpInside)

        nextBtn.setImage(UIImage(systemName: "forward.end.fill", withConfiguration: skipCfg), for: .normal)
        nextBtn.tintColor = .white
        nextBtn.addTarget(self, action: #selector(nextTapped), for: .touchUpInside)

        let ctrlStack = UIStackView(arrangedSubviews: [prevBtn, playPauseBtn, nextBtn])
        ctrlStack.translatesAutoresizingMaskIntoConstraints = false
        ctrlStack.axis = .horizontal
        ctrlStack.alignment = .center
        ctrlStack.spacing = 28
        transportBar.contentView.addSubview(ctrlStack)

        // Share Selection Floating Bar
        shareBar.translatesAutoresizingMaskIntoConstraints = false
        shareBar.layer.cornerRadius = 20
        shareBar.layer.cornerCurve = .continuous
        shareBar.layer.borderWidth = 0.5
        shareBar.layer.borderColor = UIColor.white.withAlphaComponent(0.18).cgColor
        shareBar.clipsToBounds = true
        shareBar.isHidden = true
        view.addSubview(shareBar)

        shareCancelButton.translatesAutoresizingMaskIntoConstraints = false
        shareCancelButton.setTitle("Cancel", for: .normal)
        shareCancelButton.tintColor = UIColor.white.withAlphaComponent(0.8)
        shareCancelButton.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        shareCancelButton.addTarget(self, action: #selector(cancelShareSelection), for: .touchUpInside)

        shareCountLabel.translatesAutoresizingMaskIntoConstraints = false
        shareCountLabel.text = "Tap lines to select (0/\(maxShareLines))"
        shareCountLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        shareCountLabel.textColor = .white
        shareCountLabel.textAlignment = .center

        shareConfirmButton.translatesAutoresizingMaskIntoConstraints = false
        shareConfirmButton.setTitle("  Share Card  ", for: .normal)
        shareConfirmButton.backgroundColor = FreqaTheme.accent
        shareConfirmButton.setTitleColor(.black, for: .normal)
        shareConfirmButton.titleLabel?.font = .systemFont(ofSize: 14, weight: .bold)
        shareConfirmButton.layer.cornerRadius = 15
        shareConfirmButton.addTarget(self, action: #selector(confirmShareSelectedLines), for: .touchUpInside)

        let shareRow = UIStackView(arrangedSubviews: [shareCancelButton, shareCountLabel, shareConfirmButton])
        shareRow.translatesAutoresizingMaskIntoConstraints = false
        shareRow.axis = .horizontal
        shareRow.alignment = .center
        shareRow.spacing = 8
        shareBar.contentView.addSubview(shareRow)

        syncDrawerHeightConstraint = syncDrawer.heightAnchor.constraint(equalToConstant: 0)

        let safeArea = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            closeButton.topAnchor.constraint(equalTo: safeArea.topAnchor, constant: 10),
            closeButton.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            closeButton.widthAnchor.constraint(equalToConstant: 36),
            closeButton.heightAnchor.constraint(equalToConstant: 36),

            miniCoverView.centerYAnchor.constraint(equalTo: closeButton.centerYAnchor),
            miniCoverView.leadingAnchor.constraint(equalTo: closeButton.trailingAnchor, constant: 10),
            miniCoverView.widthAnchor.constraint(equalToConstant: 34),
            miniCoverView.heightAnchor.constraint(equalToConstant: 34),

            headerStack.centerYAnchor.constraint(equalTo: closeButton.centerYAnchor),
            headerStack.leadingAnchor.constraint(equalTo: miniCoverView.trailingAnchor, constant: 10),
            headerStack.trailingAnchor.constraint(equalTo: syncToggleButton.leadingAnchor, constant: -8),

            syncToggleButton.centerYAnchor.constraint(equalTo: closeButton.centerYAnchor),
            syncToggleButton.trailingAnchor.constraint(equalTo: searchProviderButton.leadingAnchor, constant: -6),
            syncToggleButton.widthAnchor.constraint(equalToConstant: 34),
            syncToggleButton.heightAnchor.constraint(equalToConstant: 34),

            searchProviderButton.centerYAnchor.constraint(equalTo: closeButton.centerYAnchor),
            searchProviderButton.trailingAnchor.constraint(equalTo: shareCardButton.leadingAnchor, constant: -6),
            searchProviderButton.widthAnchor.constraint(equalToConstant: 34),
            searchProviderButton.heightAnchor.constraint(equalToConstant: 34),

            shareCardButton.centerYAnchor.constraint(equalTo: closeButton.centerYAnchor),
            shareCardButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            shareCardButton.widthAnchor.constraint(equalToConstant: 34),
            shareCardButton.heightAnchor.constraint(equalToConstant: 34),

            syncDrawer.topAnchor.constraint(equalTo: closeButton.bottomAnchor, constant: 8),
            syncDrawer.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            syncDrawer.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            syncDrawerHeightConstraint,

            offsetSlider.centerYAnchor.constraint(equalTo: syncDrawer.centerYAnchor),
            offsetSlider.leadingAnchor.constraint(equalTo: syncDrawer.leadingAnchor, constant: 12),
            offsetSlider.trailingAnchor.constraint(equalTo: offsetLabel.leadingAnchor, constant: -8),

            offsetLabel.centerYAnchor.constraint(equalTo: syncDrawer.centerYAnchor),
            offsetLabel.trailingAnchor.constraint(equalTo: resetOffsetButton.leadingAnchor, constant: -6),
            offsetLabel.widthAnchor.constraint(equalToConstant: 72),

            resetOffsetButton.centerYAnchor.constraint(equalTo: syncDrawer.centerYAnchor),
            resetOffsetButton.trailingAnchor.constraint(equalTo: syncDrawer.trailingAnchor, constant: -12),

            tableContainer.topAnchor.constraint(equalTo: syncDrawer.bottomAnchor, constant: 4),
            tableContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableContainer.bottomAnchor.constraint(equalTo: transportBar.topAnchor, constant: -6),

            tableView.topAnchor.constraint(equalTo: tableContainer.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: tableContainer.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: tableContainer.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: tableContainer.trailingAnchor),

            waitingDotsView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 26),
            waitingDotsView.topAnchor.constraint(equalTo: tableContainer.topAnchor, constant: 22),
            waitingDotsView.heightAnchor.constraint(equalToConstant: 24),

            loadingIndicator.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            loadingIndicator.centerYAnchor.constraint(equalTo: view.centerYAnchor),

            transportBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            transportBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            transportBar.bottomAnchor.constraint(equalTo: safeArea.bottomAnchor, constant: -10),
            transportBar.heightAnchor.constraint(equalToConstant: 82),

            miniScrubber.topAnchor.constraint(equalTo: transportBar.contentView.topAnchor, constant: 8),
            miniScrubber.leadingAnchor.constraint(equalTo: transportBar.contentView.leadingAnchor, constant: 18),
            miniScrubber.trailingAnchor.constraint(equalTo: transportBar.contentView.trailingAnchor, constant: -18),
            miniScrubber.heightAnchor.constraint(equalToConstant: 20),

            ctrlStack.centerXAnchor.constraint(equalTo: transportBar.contentView.centerXAnchor),
            ctrlStack.bottomAnchor.constraint(equalTo: transportBar.contentView.bottomAnchor, constant: -10),

            shareBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            shareBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            shareBar.bottomAnchor.constraint(equalTo: safeArea.bottomAnchor, constant: -12),
            shareBar.heightAnchor.constraint(equalToConstant: 58),

            shareRow.leadingAnchor.constraint(equalTo: shareBar.contentView.leadingAnchor, constant: 14),
            shareRow.trailingAnchor.constraint(equalTo: shareBar.contentView.trailingAnchor, constant: -14),
            shareRow.centerYAnchor.constraint(equalTo: shareBar.contentView.centerYAnchor),
            shareConfirmButton.heightAnchor.constraint(equalToConstant: 34)
        ])
    }

    private func setupObservers() {
        NotificationCenter.default.addObserver(self, selector: #selector(handleTimeUpdate), name: .timeUpdated, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleSongChanged), name: .nowPlayingUpdated, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(updateTransportPlayState), name: .playbackStateChanged, object: nil)
    }

    @objc private func toggleSyncDrawer() {
        FreqaHaptics.light()
        isSyncDrawerVisible.toggle()
        syncDrawerHeightConstraint.constant = isSyncDrawerVisible ? 44 : 0
        syncToggleButton.tintColor = isSyncDrawerVisible ? FreqaTheme.accent : .white
        FreqaSpring.snappy {
            self.syncDrawer.alpha = self.isSyncDrawerVisible ? 1.0 : 0.0
            self.view.layoutIfNeeded()
        }
    }

    @objc private func miniScrubBegan() {
        isScrubbingMini = true
        FreqaHaptics.select()
    }

    @objc private func miniScrubEnded() {
        isScrubbingMini = false
        HiddenPlayerManager.shared.seek(to: Double(miniScrubber.value))
    }

    @objc private func prevTapped() {
        FreqaHaptics.light()
        HiddenPlayerManager.shared.skipPrevious()
    }

    @objc private func nextTapped() {
        FreqaHaptics.light()
        HiddenPlayerManager.shared.skipNext()
    }

    @objc private func playPauseTapped() {
        FreqaHaptics.light()
        playPauseBtn.transform = CGAffineTransform(scaleX: 0.88, y: 0.88)
        FreqaSpring.bouncy { self.playPauseBtn.transform = .identity }
        if HiddenPlayerManager.shared.isPlaying {
            HiddenPlayerManager.shared.pause()
        } else {
            HiddenPlayerManager.shared.resume()
        }
    }

    @objc private func updateTransportPlayState() {
        let playing = HiddenPlayerManager.shared.isPlaying
        let cfg = UIImage.SymbolConfiguration(pointSize: 20, weight: .bold)
        playPauseBtn.setImage(UIImage(systemName: playing ? "pause.fill" : "play.fill", withConfiguration: cfg), for: .normal)
    }

    @objc private func closeLyricsTapped() {
        dismiss(animated: true)
    }

    @objc private func handleSongChanged(_ notification: Notification) {
        guard let newSong = notification.object as? Song else { return }
        self.song = newSong
        songTitleLabel.text = newSong.title
        songArtistLabel.text = newSong.artist
        cancelShareSelection()
        loadCoverBackground()
        loadLyrics()
    }

    @objc private func openLyricsSearch() {
        guard let song = song else { return }
        let searchVC = LyricsSearchViewController()
        searchVC.song = song
        searchVC.onSelectLyrics = { [weak self] selectedLines in
            guard let self = self else { return }
            self.lyrics = selectedLines
            self.currentLineIndex = -1
            if DownloadManager.shared.isSongDownloaded(song.id) {
                DownloadManager.shared.saveOfflineLyrics(selectedLines, for: song.id)
            }
            self.tableView.reloadData()
        }
        let nav = UINavigationController(rootViewController: searchVC)
        present(nav, animated: true)
    }

    // MARK: - Interactive Lyric Line Selection for Share Card
    @objc private func shareLyricCardTapped() {
        guard !lyrics.isEmpty else { return }
        if isSelectingLinesToShare {
            cancelShareSelection()
            return
        }
        isSelectingLinesToShare = true
        selectedShareIndices.removeAll()
        if currentLineIndex >= 0 && currentLineIndex < lyrics.count {
            selectedShareIndices.insert(currentLineIndex)
        }
        updateShareBarUI()
        transportBar.isHidden = true
        shareBar.isHidden = false
        shareBar.alpha = 0
        shareBar.transform = CGAffineTransform(translationX: 0, y: 30)
        FreqaSpring.snappy {
            self.shareBar.alpha = 1
            self.shareBar.transform = .identity
        }
        tableView.reloadData()
    }

    @objc private func cancelShareSelection() {
        isSelectingLinesToShare = false
        selectedShareIndices.removeAll()
        shareBar.isHidden = true
        transportBar.isHidden = false
        tableView.reloadData()
    }

    private func updateShareBarUI() {
        let count = selectedShareIndices.count
        shareCountLabel.text = count == 0 ? "Tap lines to select (0/\(maxShareLines))" : "\(count)/\(maxShareLines) selected"
        shareConfirmButton.isEnabled = count > 0
        shareConfirmButton.alpha = count > 0 ? 1.0 : 0.45
    }

    @objc private func confirmShareSelectedLines() {
        guard let song = song, !selectedShareIndices.isEmpty else { return }
        let ordered = selectedShareIndices.sorted().compactMap { idx -> String? in
            guard idx >= 0 && idx < lyrics.count else { return nil }
            return lyrics[idx].text
        }
        let cardImage = renderLyricCardImage(song: song, lines: ordered)
        cancelShareSelection()

        let activity = UIActivityViewController(activityItems: [cardImage], applicationActivities: nil)
        if let pop = activity.popoverPresentationController {
            pop.sourceView = shareCardButton
        }
        present(activity, animated: true)
    }

    private func renderLyricCardImage(song: Song, lines: [String]) -> UIImage {
        let size = CGSize(width: 720, height: 920)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: [currentPalette.vibrant.cgColor, currentPalette.deep.cgColor] as CFArray,
                locations: [0.0, 1.0]
            )!
            ctx.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])

            let artRect = CGRect(x: 48, y: 56, width: 88, height: 88)
            ctx.cgContext.saveGState()
            UIBezierPath(roundedRect: artRect, cornerRadius: 12).addClip()
            if let art = coverArtwork {
                art.draw(in: artRect)
            } else {
                FreqaTheme.accent.setFill()
                ctx.fill(artRect)
            }
            ctx.cgContext.restoreGState()

            let titleAttr: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 28, weight: .bold),
                .foregroundColor: UIColor.white
            ]
            let artistAttr: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 22, weight: .medium),
                .foregroundColor: UIColor.white.withAlphaComponent(0.74)
            ]
            song.title.draw(in: CGRect(x: 156, y: 66, width: 516, height: 38), withAttributes: titleAttr)
            song.artist.draw(in: CGRect(x: 156, y: 106, width: 516, height: 32), withAttributes: artistAttr)

            let fontSize: CGFloat = lines.count >= 4 ? 32 : 38
            let lyricAttr: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: fontSize, weight: .heavy),
                .foregroundColor: UIColor.white
            ]
            let body = lines.joined(separator: "\n\n")
            body.draw(in: CGRect(x: 48, y: 205, width: 624, height: 610), withAttributes: lyricAttr)

            let brandAttr: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 20, weight: .bold),
                .foregroundColor: FreqaTheme.accent
            ]
            "Freqa".draw(at: CGPoint(x: 48, y: 845), withAttributes: brandAttr)
        }
    }

    @objc private func offsetChanged() {
        currentOffset = Double(round(offsetSlider.value * 10) / 10)
        offsetLabel.text = abs(currentOffset) < 0.05 ? "Sync: 0.0s" : String(format: "Sync: %+.1fs", currentOffset)
        if let songId = song?.id {
            LibraryStore.shared.setLyricsSyncOffset(currentOffset, forSongId: songId)
        }
        syncLyrics(to: HiddenPlayerManager.shared.currentTime, duration: HiddenPlayerManager.shared.duration)
    }

    @objc private func resetOffset() {
        offsetSlider.value = 0.0
        currentOffset = 0.0
        offsetLabel.text = "Sync: 0.0s"
        if let songId = song?.id {
            LibraryStore.shared.setLyricsSyncOffset(0.0, forSongId: songId)
        }
        syncLyrics(to: HiddenPlayerManager.shared.currentTime, duration: HiddenPlayerManager.shared.duration)
    }

    private func loadLyrics(isDurationRetry: Bool = false) {
        guard let song = song else { return }
        if !isDurationRetry {
            hasRefetchedWithDuration = false
            currentOffset = LibraryStore.shared.lyricsSyncOffset(forSongId: song.id)
            offsetSlider.value = Float(currentOffset)
            offsetLabel.text = abs(currentOffset) < 0.05 ? "Sync: 0.0s" : String(format: "Sync: %+.1fs", currentOffset)
        }
        lyrics.removeAll()
        currentLineIndex = -1
        tableView.reloadData()

        if let offline = DownloadManager.shared.localLyrics(for: song.id) {
            self.lyrics = offline
            self.tableView.reloadData()
            self.syncLyrics(to: HiddenPlayerManager.shared.currentTime, duration: HiddenPlayerManager.shared.duration)
            return
        }

        loadingIndicator.startAnimating()
        YouTubeManager.shared.fetchLyrics(song: song, provider: "LRCLIB") { [weak self] parsedLyrics in
            guard let self = self, self.song?.id == song.id else { return }
            self.loadingIndicator.stopAnimating()
            self.lyrics = parsedLyrics
            if DownloadManager.shared.isSongDownloaded(song.id) && parsedLyrics.count > 1 && parsedLyrics.contains(where: { $0.isSynced }) {
                DownloadManager.shared.saveOfflineLyrics(parsedLyrics, for: song.id)
            }
            self.tableView.reloadData()
            self.syncLyrics(to: HiddenPlayerManager.shared.currentTime, duration: HiddenPlayerManager.shared.duration)
        }
    }

    private func lineEndTime(for index: Int) -> Double {
        guard index >= 0 && index < lyrics.count else { return 0 }
        let line = lyrics[index]
        if index + 1 < lyrics.count {
            let nextStart = lyrics[index + 1].timeInSeconds
            if nextStart > line.timeInSeconds + 0.3 {
                return min(nextStart, line.timeInSeconds + max(line.duration, 10.0))
            }
        }
        return line.timeInSeconds + max(2.5, line.duration)
    }

    @objc private func handleTimeUpdate(_ notification: Notification) {
        guard let timeData = notification.userInfo as? [String: Double],
              let currentTime = timeData["currentTime"] else { return }
        let dur = timeData["duration"] ?? HiddenPlayerManager.shared.duration
        syncLyrics(to: currentTime, duration: dur)
    }

    private func syncLyrics(to currentTime: Double, duration dur: Double) {
        if dur > 0 && !isScrubbingMini {
            miniScrubber.maximumValue = Float(dur)
            miniScrubber.value = Float(currentTime)
        }

        guard !lyrics.isEmpty else { return }

        // If lyrics loaded before AVPlayer knew the exact track duration and fell back to plain text, retry once now
        let hasAnySynced = lyrics.contains(where: { $0.isSynced })
        if !hasAnySynced {
            waitingDotsView.isHidden = true
            waitingDotsView.setAnimating(false)
            if !hasRefetchedWithDuration, dur > 15, let s = song, !DownloadManager.shared.isSongDownloaded(s.id), lyrics.count > 1 {
                hasRefetchedWithDuration = true
                loadLyrics(isDurationRetry: true)
            }
            return
        }

        currentAdjustedTime = currentTime + visualSyncLeadSeconds - currentOffset
        var activeIndex = -1

        for (index, line) in lyrics.enumerated() where line.isSynced {
            if currentAdjustedTime >= line.timeInSeconds {
                activeIndex = index
            } else {
                break
            }
        }

        // Show animated waiting 3-dot wave during instrumental intro before first lyric!
        let showWaiting = (activeIndex == -1 && lyrics.first?.timeInSeconds ?? 0 > 1.5 && !isSelectingLinesToShare)
        waitingDotsView.isHidden = !showWaiting
        waitingDotsView.setAnimating(showWaiting && HiddenPlayerManager.shared.isPlaying)

        if activeIndex != currentLineIndex && activeIndex >= 0 {
            currentLineIndex = activeIndex

            // Apple Music-style staggered fluid spring wave across all visible lines!
            for path in tableView.indexPathsForVisibleRows ?? [] {
                if let cell = tableView.cellForRow(at: path) as? LyricCell {
                    let dist = abs(path.row - activeIndex)
                    let cascadeDelay = Double(min(dist, 4)) * 0.035
                    cell.configure(
                        line: lyrics[path.row],
                        lineEndTime: lineEndTime(for: path.row),
                        isActive: path.row == activeIndex,
                        isPast: path.row < activeIndex,
                        distanceFromActive: dist,
                        currentTime: currentAdjustedTime,
                        isShareMode: isSelectingLinesToShare,
                        isSelectedForShare: selectedShareIndices.contains(path.row),
                        animated: true,
                        animationDelay: cascadeDelay
                    )
                }
            }

            UIView.performWithoutAnimation {
                tableView.beginUpdates()
                tableView.endUpdates()
            }

            if !isSelectingLinesToShare {
                tableView.scrollToRow(at: IndexPath(row: activeIndex, section: 0), at: .middle, animated: true)
            }
        } else if activeIndex >= 0 {
            // Smooth 10Hz progressive word-by-word karaoke sweep on the active line
            let activePath = IndexPath(row: activeIndex, section: 0)
            if let cell = tableView.cellForRow(at: activePath) as? LyricCell {
                cell.configure(
                    line: lyrics[activeIndex],
                    lineEndTime: lineEndTime(for: activeIndex),
                    isActive: true,
                    isPast: false,
                    distanceFromActive: 0,
                    currentTime: currentAdjustedTime,
                    isShareMode: isSelectingLinesToShare,
                    isSelectedForShare: selectedShareIndices.contains(activeIndex),
                    animated: false,
                    animationDelay: 0
                )
            }
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return lyrics.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "LyricCell", for: indexPath) as! LyricCell
        let line = lyrics[indexPath.row]
        let dist = currentLineIndex >= 0 ? abs(indexPath.row - currentLineIndex) : 1
        cell.configure(
            line: line,
            lineEndTime: lineEndTime(for: indexPath.row),
            isActive: indexPath.row == currentLineIndex,
            isPast: currentLineIndex >= 0 && indexPath.row < currentLineIndex,
            distanceFromActive: dist,
            currentTime: currentAdjustedTime,
            isShareMode: isSelectingLinesToShare,
            isSelectedForShare: selectedShareIndices.contains(indexPath.row),
            animated: false,
            animationDelay: 0
        )
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        if isSelectingLinesToShare {
            if selectedShareIndices.contains(indexPath.row) {
                selectedShareIndices.remove(indexPath.row)
            } else if selectedShareIndices.count < maxShareLines {
                selectedShareIndices.insert(indexPath.row)
            } else {
                SongContextMenu.showToast("Max \(maxShareLines) lines", in: self)
                return
            }
            FreqaHaptics.light()
            updateShareBarUI()
            if let cell = tableView.cellForRow(at: indexPath) as? LyricCell {
                cell.configure(
                    line: lyrics[indexPath.row],
                    lineEndTime: lineEndTime(for: indexPath.row),
                    isActive: indexPath.row == currentLineIndex,
                    isPast: currentLineIndex >= 0 && indexPath.row < currentLineIndex,
                    currentTime: currentAdjustedTime,
                    isShareMode: true,
                    isSelectedForShare: selectedShareIndices.contains(indexPath.row),
                    animated: true,
                    animationDelay: 0
                )
            }
            return
        }

        let line = lyrics[indexPath.row]
        if let cell = tableView.cellForRow(at: indexPath) as? LyricCell {
            cell.animateTapBounce()
        }
        FreqaHaptics.light()
        if line.isSynced && line.timeInSeconds >= 0 {
            HiddenPlayerManager.shared.seek(to: max(0, line.timeInSeconds + currentOffset))
        }
    }
}

// MARK: - Animated 3-Dot Instrumental Wave Indicator

private final class LyricsWaitingDotsView: UIView {
    private var dots: [UIView] = []
    private var isAnimatingDots = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        let stack = UIStackView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .horizontal
        stack.spacing = 8
        stack.alignment = .center
        addSubview(stack)

        for _ in 0..<3 {
            let dot = UIView()
            dot.translatesAutoresizingMaskIntoConstraints = false
            dot.backgroundColor = UIColor.white.withAlphaComponent(0.75)
            dot.layer.cornerRadius = 4.5
            dot.widthAnchor.constraint(equalToConstant: 9).isActive = true
            dot.heightAnchor.constraint(equalToConstant: 9).isActive = true
            stack.addArrangedSubview(dot)
            dots.append(dot)
        }

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setAnimating(_ active: Bool) {
        guard active != isAnimatingDots else { return }
        isAnimatingDots = active
        if active {
            for (idx, dot) in dots.enumerated() {
                dot.layer.removeAllAnimations()
                let scale = CABasicAnimation(keyPath: "transform.scale")
                scale.fromValue = 0.72
                scale.toValue = 1.24
                scale.duration = 0.65
                scale.autoreverses = true
                scale.repeatCount = .infinity
                scale.timeOffset = Double(idx) * 0.22
                scale.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)

                let opacity = CABasicAnimation(keyPath: "opacity")
                opacity.fromValue = 0.35
                opacity.toValue = 1.0
                opacity.duration = 0.65
                opacity.autoreverses = true
                opacity.repeatCount = .infinity
                opacity.timeOffset = Double(idx) * 0.22
                opacity.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)

                dot.layer.add(scale, forKey: "dotScale")
                dot.layer.add(opacity, forKey: "dotOpacity")
            }
        } else {
            dots.forEach { $0.layer.removeAllAnimations() }
        }
    }
}

// MARK: - Living Fluid Lyric Cell (Progressive Karaoke Sweep + Staggered Spring Glow)

class LyricCell: UITableViewCell {
    private let cardContainer = UIView()
    private let lyricLabel = UILabel()
    private var currentlyActive = false

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        contentView.backgroundColor = .clear
        selectionStyle = .none

        cardContainer.translatesAutoresizingMaskIntoConstraints = false
        cardContainer.layer.cornerRadius = 14
        cardContainer.layer.cornerCurve = .continuous
        cardContainer.layer.borderWidth = 0
        contentView.addSubview(cardContainer)

        lyricLabel.translatesAutoresizingMaskIntoConstraints = false
        lyricLabel.numberOfLines = 0
        lyricLabel.lineBreakMode = .byWordWrapping
        lyricLabel.textAlignment = .left
        lyricLabel.layer.shadowColor = UIColor.white.cgColor
        lyricLabel.layer.shadowOffset = .zero
        lyricLabel.layer.shadowRadius = 14
        lyricLabel.layer.shadowOpacity = 0.0
        cardContainer.addSubview(lyricLabel)

        NSLayoutConstraint.activate([
            cardContainer.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 6),
            cardContainer.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -6),
            cardContainer.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 18),
            cardContainer.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -18),

            lyricLabel.topAnchor.constraint(equalTo: cardContainer.topAnchor, constant: 10),
            lyricLabel.bottomAnchor.constraint(equalTo: cardContainer.bottomAnchor, constant: -10),
            lyricLabel.leadingAnchor.constraint(equalTo: cardContainer.leadingAnchor, constant: 8),
            lyricLabel.trailingAnchor.constraint(equalTo: cardContainer.trailingAnchor, constant: -8)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func animateTapBounce() {
        UIView.animate(withDuration: 0.10, animations: {
            self.cardContainer.transform = CGAffineTransform(scaleX: 0.95, y: 0.95)
        }) { _ in
            UIView.animate(withDuration: 0.36, delay: 0, usingSpringWithDamping: 0.58, initialSpringVelocity: 0.85) {
                self.cardContainer.transform = self.currentlyActive
                    ? CGAffineTransform(scaleX: 1.04, y: 1.04).translatedBy(x: 0, y: -3)
                    : .identity
            }
        }
    }

    func configure(
        line: LyricLine,
        lineEndTime: Double = 0,
        isActive: Bool,
        isPast: Bool = false,
        distanceFromActive: Int = 1,
        currentTime: Double,
        isShareMode: Bool = false,
        isSelectedForShare: Bool = false,
        animated: Bool = false,
        animationDelay: TimeInterval = 0
    ) {
        currentlyActive = isActive

        let baseFont = UIFont.systemFont(ofSize: isActive ? 26 : 23, weight: isActive ? .heavy : .bold)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 3

        if isShareMode {
            lyricLabel.attributedText = NSAttributedString(string: line.text, attributes: [
                .font: UIFont.systemFont(ofSize: 23, weight: .bold),
                .foregroundColor: isSelectedForShare ? UIColor.white : UIColor.white.withAlphaComponent(0.58),
                .paragraphStyle: paragraph
            ])
        } else if !line.isSynced {
            lyricLabel.attributedText = NSAttributedString(string: line.text, attributes: [
                .font: UIFont.systemFont(ofSize: 21, weight: .semibold),
                .foregroundColor: UIColor.white.withAlphaComponent(0.90),
                .paragraphStyle: paragraph
            ])
        } else if !isActive {
            let depthAlpha: CGFloat
            if isPast {
                depthAlpha = distanceFromActive <= 1 ? 0.36 : 0.20
            } else {
                depthAlpha = distanceFromActive <= 1 ? 0.54 : (distanceFromActive == 2 ? 0.34 : 0.20)
            }
            lyricLabel.attributedText = NSAttributedString(string: line.text, attributes: [
                .font: baseFont,
                .foregroundColor: UIColor.white.withAlphaComponent(depthAlpha),
                .paragraphStyle: paragraph
            ])
        } else if !line.words.isEmpty {
            // Native word-synced progressive illumination
            let attributed = NSMutableAttributedString()
            for (idx, word) in line.words.enumerated() {
                let isSung = currentTime >= word.startTime
                let color: UIColor = isSung ? .white : UIColor.white.withAlphaComponent(0.38)
                let suffix = (idx < line.words.count - 1) ? " " : ""
                attributed.append(NSAttributedString(string: word.text + suffix, attributes: [
                    .font: baseFont,
                    .foregroundColor: color,
                    .paragraphStyle: paragraph
                ]))
            }
            lyricLabel.attributedText = attributed
        } else {
            // Synthesized smooth progressive word-by-word karaoke sweep for standard line-synced LRC!
            let words = line.text.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
            let totalDuration = max(0.8, (lineEndTime > line.timeInSeconds ? lineEndTime - line.timeInSeconds : line.duration) * 0.88)
            let elapsed = max(0, currentTime - line.timeInSeconds)
            let progress = min(1.0, elapsed / totalDuration)

            if words.count > 1 && line.timeInSeconds >= 0 {
                let activeWordFloat = progress * Double(words.count)
                let attributed = NSMutableAttributedString()
                for (idx, word) in words.enumerated() {
                    let wordProgress = max(0.0, min(1.0, activeWordFloat - Double(idx)))
                    let alpha = CGFloat(0.42 + (0.58 * wordProgress))
                    let suffix = (idx < words.count - 1) ? " " : ""
                    attributed.append(NSAttributedString(string: word + suffix, attributes: [
                        .font: baseFont,
                        .foregroundColor: UIColor.white.withAlphaComponent(alpha),
                        .paragraphStyle: paragraph
                    ]))
                }
                lyricLabel.attributedText = attributed
            } else {
                lyricLabel.attributedText = NSAttributedString(string: line.text, attributes: [
                    .font: baseFont,
                    .foregroundColor: UIColor.white,
                    .paragraphStyle: paragraph
                ])
            }
        }

        let applyVisuals = {
            if isShareMode {
                self.cardContainer.backgroundColor = isSelectedForShare ? FreqaTheme.accent.withAlphaComponent(0.24) : UIColor.white.withAlphaComponent(0.05)
                self.cardContainer.layer.borderWidth = isSelectedForShare ? 1.5 : 0
                self.cardContainer.layer.borderColor = FreqaTheme.accent.cgColor
                self.cardContainer.transform = isSelectedForShare ? CGAffineTransform(scaleX: 1.01, y: 1.01) : .identity
                self.lyricLabel.alpha = isSelectedForShare ? 1.0 : 0.65
                self.lyricLabel.layer.shadowOpacity = 0
            } else {
                self.cardContainer.backgroundColor = .clear
                self.cardContainer.layer.borderWidth = 0
                if isActive {
                    self.cardContainer.transform = CGAffineTransform(scaleX: 1.04, y: 1.04).translatedBy(x: 0, y: -3)
                    self.lyricLabel.alpha = 1.0
                    self.lyricLabel.layer.shadowOpacity = 0.44
                } else {
                    let subtleScale: CGFloat = distanceFromActive <= 1 ? 0.99 : 0.96
                    self.cardContainer.transform = CGAffineTransform(scaleX: subtleScale, y: subtleScale)
                    self.lyricLabel.alpha = 1.0
                    self.lyricLabel.layer.shadowOpacity = 0.0
                }
            }
        }

        if animated {
            UIView.animate(
                withDuration: 0.48,
                delay: animationDelay,
                usingSpringWithDamping: 0.72,
                initialSpringVelocity: 0.55,
                options: [.allowUserInteraction, .beginFromCurrentState]
            ) {
                applyVisuals()
            }
        } else {
            applyVisuals()
        }
    }
}

// MARK: - Provider Search Browser Modal

class LyricsSearchViewController: UIViewController, UITableViewDelegate, UITableViewDataSource, UISearchBarDelegate {
    var song: Song?
    var onSelectLyrics: (([LyricLine]) -> Void)?

    private let searchBar = UISearchBar()
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private let spinner = UIActivityIndicatorView(style: .medium)
    private var results: [LyricSearchResult] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Lyrics Providers"
        view.backgroundColor = FreqaTheme.canvas
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .close, target: self, action: #selector(closeSheet))

        searchBar.placeholder = "Search song & artist across providers..."
        searchBar.searchBarStyle = .minimal
        searchBar.tintColor = FreqaTheme.accent
        searchBar.text = "\(song?.title ?? "") \(song?.artist ?? "")".trimmingCharacters(in: .whitespaces)
        searchBar.delegate = self
        searchBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(searchBar)

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = FreqaTheme.canvas
        tableView.separatorColor = FreqaTheme.separator
        tableView.delegate = self
        tableView.dataSource = self
        view.addSubview(tableView)

        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.color = FreqaTheme.accent
        spinner.hidesWhenStopped = true
        view.addSubview(spinner)

        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            searchBar.topAnchor.constraint(equalTo: safe.topAnchor),
            searchBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            searchBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            tableView.topAnchor.constraint(equalTo: searchBar.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])

        performProviderSearch()
    }

    private func performProviderSearch() {
        guard let q = searchBar.text, !q.isEmpty, let song = song else { return }
        spinner.startAnimating()
        YouTubeManager.shared.searchAllLyricsProviders(query: q, song: song) { [weak self] fetched in
            self?.spinner.stopAnimating()
            self?.results = fetched
            self?.tableView.reloadData()
        }
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        searchBar.resignFirstResponder()
        performProviderSearch()
    }

    @objc private func closeSheet() { dismiss(animated: true) }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return results.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "ProviderCell") ?? UITableViewCell(style: .subtitle, reuseIdentifier: "ProviderCell")
        cell.backgroundColor = FreqaTheme.surface
        let item = results[indexPath.row]
        cell.textLabel?.text = "\(item.title) — \(item.artist)"
        cell.textLabel?.font = FreqaType.rowTitle(15)
        cell.textLabel?.textColor = FreqaTheme.textPrimary
        cell.detailTextLabel?.text = "\(item.provider) • \(item.isSynced ? "Word/Time Synced" : "Standard")"
        cell.detailTextLabel?.font = FreqaType.subtitle(12.5)
        cell.detailTextLabel?.textColor = item.isSynced ? FreqaTheme.accent : FreqaTheme.textSecondary
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        let item = results[indexPath.row]
        onSelectLyrics?(item.lines)
        dismiss(animated: true)
    }
}
