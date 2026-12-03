import UIKit

class LyricsViewController: UIViewController, UITableViewDelegate, UITableViewDataSource {
    var song: Song?
    private var lyrics: [LyricLine] = []
    private var currentLineIndex: Int = -1
    private var currentAdjustedTime: Double = 0.0
    private var coverArtwork: UIImage?

    // Interactive Share Line Selection Mode
    private var isSelectingLinesToShare = false
    private var selectedShareIndices: Set<Int> = []
    private let maxShareLines = 5

    private let backgroundImageView = UIImageView()
    private let ambientGlowLayer = CAGradientLayer()
    private let backgroundBlur = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterialDark))

    // Full-screen header bar
    private let closeButton = UIButton(type: .system)
    private let songTitleLabel = UILabel()
    private let songArtistLabel = UILabel()

    private let searchProviderButton = UIButton(type: .system)
    private let shareCardButton = UIButton(type: .system)
    private let offsetSlider = UISlider()
    private let offsetLabel = UILabel()
    private let resetOffsetButton = UIButton(type: .system)
    private var currentOffset: Double = 0.0

    // Bottom floating bar shown during Share Line Selection Mode
    private let shareBar = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterialDark))
    private let shareCountLabel = UILabel()
    private let shareConfirmButton = UIButton(type: .system)
    private let shareCancelButton = UIButton(type: .system)

    private let tableView = UITableView()
    private let loadingIndicator = UIActivityIndicatorView(style: .large)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        setupUI()
        setupObservers()
        loadCoverBackground()
        loadLyrics()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        ambientGlowLayer.frame = view.bounds
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        UIApplication.shared.isIdleTimerDisabled = true
        startAmbientGlowAnimation()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        UIApplication.shared.isIdleTimerDisabled = false
        ambientGlowLayer.removeAllAnimations()
    }

    deinit {
        UIApplication.shared.isIdleTimerDisabled = false
        NotificationCenter.default.removeObserver(self)
    }

    private func startAmbientGlowAnimation() {
        let anim = CABasicAnimation(keyPath: "opacity")
        anim.fromValue = 0.22
        anim.toValue = 0.48
        anim.duration = 4.5
        anim.autoreverses = true
        anim.repeatCount = .infinity
        anim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        ambientGlowLayer.add(anim, forKey: "ambientPulse")
    }

    private func loadCoverBackground() {
        guard let song = song else { return }
        ImageLoader.shared.fetchImage(song: song, size: 600) { [weak self] img in
            guard let self = self else { return }
            self.coverArtwork = img
            UIView.transition(with: self.backgroundImageView, duration: 0.45, options: .transitionCrossDissolve) {
                self.backgroundImageView.image = img
            }
            ArtworkPaletteCache.shared.extract(from: img, cacheKey: song.id) { [weak self] palette in
                guard let self = self else { return }
                let newColors = [
                    palette.vibrant.withAlphaComponent(0.75).cgColor,
                    palette.primary.withAlphaComponent(0.60).cgColor,
                    palette.deep.withAlphaComponent(0.92).cgColor
                ]
                let anim = CABasicAnimation(keyPath: "colors")
                anim.fromValue = self.ambientGlowLayer.colors
                anim.toValue = newColors
                anim.duration = 0.6
                self.ambientGlowLayer.add(anim, forKey: "lyricsPaletteShift")
                self.ambientGlowLayer.colors = newColors
            }
        }
    }

    private func setupUI() {
        backgroundImageView.frame = view.bounds
        backgroundImageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        backgroundImageView.contentMode = .scaleAspectFill
        view.addSubview(backgroundImageView)

        backgroundBlur.frame = view.bounds
        backgroundBlur.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(backgroundBlur)

        ambientGlowLayer.colors = [
            UIColor.spotifyGreen.withAlphaComponent(0.30).cgColor,
            UIColor.clear.cgColor,
            UIColor(hex: "1E3264").withAlphaComponent(0.35).cgColor
        ]
        ambientGlowLayer.startPoint = CGPoint(x: 0, y: 0)
        ambientGlowLayer.endPoint = CGPoint(x: 1, y: 1)
        view.layer.addSublayer(ambientGlowLayer)

        // Top Full-Screen Bar: Dismiss + Song Title/Artist + Search + Share
        let closeCfg = UIImage.SymbolConfiguration(pointSize: 18, weight: .bold)
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        closeButton.setImage(UIImage(systemName: "chevron.down", withConfiguration: closeCfg), for: .normal)
        closeButton.tintColor = .white
        closeButton.backgroundColor = UIColor.white.withAlphaComponent(0.14)
        closeButton.layer.cornerRadius = 18
        closeButton.addTarget(self, action: #selector(closeLyricsTapped), for: .touchUpInside)
        view.addSubview(closeButton)

        songTitleLabel.font = .systemFont(ofSize: 16, weight: .bold)
        songTitleLabel.textColor = .white
        songTitleLabel.text = song?.title ?? "Lyrics"
        songTitleLabel.numberOfLines = 1

        songArtistLabel.font = .systemFont(ofSize: 12, weight: .medium)
        songArtistLabel.textColor = UIColor.white.withAlphaComponent(0.68)
        songArtistLabel.text = song?.artist ?? ""
        songArtistLabel.numberOfLines = 1

        let headerStack = UIStackView(arrangedSubviews: [songTitleLabel, songArtistLabel])
        headerStack.translatesAutoresizingMaskIntoConstraints = false
        headerStack.axis = .vertical
        headerStack.spacing = 1
        view.addSubview(headerStack)

        let iconConfig = UIImage.SymbolConfiguration(pointSize: 15, weight: .bold)
        searchProviderButton.translatesAutoresizingMaskIntoConstraints = false
        searchProviderButton.setImage(UIImage(systemName: "magnifyingglass", withConfiguration: iconConfig), for: .normal)
        searchProviderButton.tintColor = .white
        searchProviderButton.backgroundColor = UIColor.white.withAlphaComponent(0.14)
        searchProviderButton.layer.cornerRadius = 18
        searchProviderButton.addTarget(self, action: #selector(openLyricsSearch), for: .touchUpInside)
        view.addSubview(searchProviderButton)

        shareCardButton.translatesAutoresizingMaskIntoConstraints = false
        shareCardButton.setImage(UIImage(systemName: "square.and.arrow.up", withConfiguration: iconConfig), for: .normal)
        shareCardButton.tintColor = .spotifyGreen
        shareCardButton.backgroundColor = UIColor.spotifyGreen.withAlphaComponent(0.18)
        shareCardButton.layer.cornerRadius = 18
        shareCardButton.addTarget(self, action: #selector(shareLyricCardTapped), for: .touchUpInside)
        view.addSubview(shareCardButton)

        offsetLabel.translatesAutoresizingMaskIntoConstraints = false
        offsetLabel.text = "Sync: 0.0s"
        offsetLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        offsetLabel.textColor = UIColor.white.withAlphaComponent(0.75)
        view.addSubview(offsetLabel)

        resetOffsetButton.translatesAutoresizingMaskIntoConstraints = false
        resetOffsetButton.setTitle("Reset", for: .normal)
        resetOffsetButton.tintColor = .spotifyGreen
        resetOffsetButton.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
        resetOffsetButton.addTarget(self, action: #selector(resetOffset), for: .touchUpInside)
        view.addSubview(resetOffsetButton)

        offsetSlider.translatesAutoresizingMaskIntoConstraints = false
        offsetSlider.minimumValue = -5.0
        offsetSlider.maximumValue = 5.0
        offsetSlider.value = 0.0
        offsetSlider.minimumTrackTintColor = .spotifyGreen
        offsetSlider.addTarget(self, action: #selector(offsetChanged), for: .valueChanged)
        view.addSubview(offsetSlider)

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = .clear
        tableView.separatorStyle = .none
        tableView.showsVerticalScrollIndicator = false
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 76
        tableView.delegate = self
        tableView.dataSource = self
        tableView.register(LyricCell.self, forCellReuseIdentifier: "LyricCell")
        tableView.contentInset = UIEdgeInsets(top: 50, left: 0, bottom: 200, right: 0)
        view.addSubview(tableView)

        loadingIndicator.translatesAutoresizingMaskIntoConstraints = false
        loadingIndicator.color = .white
        loadingIndicator.hidesWhenStopped = true
        view.addSubview(loadingIndicator)

        // Share Selection Floating Bar
        shareBar.translatesAutoresizingMaskIntoConstraints = false
        shareBar.layer.cornerRadius = 18
        shareBar.layer.cornerCurve = .continuous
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
        shareConfirmButton.backgroundColor = .spotifyGreen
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

        let safeArea = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            closeButton.topAnchor.constraint(equalTo: safeArea.topAnchor, constant: 10),
            closeButton.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            closeButton.widthAnchor.constraint(equalToConstant: 36),
            closeButton.heightAnchor.constraint(equalToConstant: 36),

            headerStack.centerYAnchor.constraint(equalTo: closeButton.centerYAnchor),
            headerStack.leadingAnchor.constraint(equalTo: closeButton.trailingAnchor, constant: 12),
            headerStack.trailingAnchor.constraint(equalTo: searchProviderButton.leadingAnchor, constant: -10),

            searchProviderButton.centerYAnchor.constraint(equalTo: closeButton.centerYAnchor),
            searchProviderButton.trailingAnchor.constraint(equalTo: shareCardButton.leadingAnchor, constant: -8),
            searchProviderButton.widthAnchor.constraint(equalToConstant: 36),
            searchProviderButton.heightAnchor.constraint(equalToConstant: 36),

            shareCardButton.centerYAnchor.constraint(equalTo: closeButton.centerYAnchor),
            shareCardButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            shareCardButton.widthAnchor.constraint(equalToConstant: 36),
            shareCardButton.heightAnchor.constraint(equalToConstant: 36),

            offsetSlider.topAnchor.constraint(equalTo: closeButton.bottomAnchor, constant: 12),
            offsetSlider.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            offsetSlider.trailingAnchor.constraint(equalTo: offsetLabel.leadingAnchor, constant: -10),

            offsetLabel.centerYAnchor.constraint(equalTo: offsetSlider.centerYAnchor),
            offsetLabel.trailingAnchor.constraint(equalTo: resetOffsetButton.leadingAnchor, constant: -8),
            offsetLabel.widthAnchor.constraint(equalToConstant: 76),

            resetOffsetButton.centerYAnchor.constraint(equalTo: offsetSlider.centerYAnchor),
            resetOffsetButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),

            tableView.topAnchor.constraint(equalTo: offsetSlider.bottomAnchor, constant: 8),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            loadingIndicator.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            loadingIndicator.centerYAnchor.constraint(equalTo: view.centerYAnchor),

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
        shareBar.isHidden = false
        shareBar.alpha = 0
        shareBar.transform = CGAffineTransform(translationX: 0, y: 30)
        UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.8, initialSpringVelocity: 0.6) {
            self.shareBar.alpha = 1
            self.shareBar.transform = .identity
        }
        tableView.reloadData()
    }

    @objc private func cancelShareSelection() {
        isSelectingLinesToShare = false
        selectedShareIndices.removeAll()
        shareBar.isHidden = true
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
                colors: [UIColor(hex: "1E3264").cgColor, UIColor(hex: "0D1117").cgColor] as CFArray,
                locations: [0.0, 1.0]
            )!
            ctx.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])

            let artRect = CGRect(x: 48, y: 56, width: 88, height: 88)
            ctx.cgContext.saveGState()
            UIBezierPath(roundedRect: artRect, cornerRadius: 14).addClip()
            if let art = coverArtwork {
                art.draw(in: artRect)
            } else {
                UIColor.spotifyGreen.setFill()
                ctx.fill(artRect)
            }
            ctx.cgContext.restoreGState()

            let titleAttr: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 28, weight: .bold),
                .foregroundColor: UIColor.white
            ]
            let artistAttr: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 22, weight: .medium),
                .foregroundColor: UIColor.white.withAlphaComponent(0.72)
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
                .foregroundColor: UIColor.spotifyGreen
            ]
            "Freqa iOS".draw(at: CGPoint(x: 48, y: 845), withAttributes: brandAttr)
        }
    }

    @objc private func offsetChanged() {
        currentOffset = Double(round(offsetSlider.value * 10) / 10)
        offsetLabel.text = String(format: "Sync: %+.1fs", currentOffset)
    }

    @objc private func resetOffset() {
        offsetSlider.value = 0.0
        currentOffset = 0.0
        offsetLabel.text = "Sync: 0.0s"
    }

    private func loadLyrics() {
        guard let song = song else { return }
        lyrics.removeAll()
        currentLineIndex = -1
        tableView.reloadData()

        // 1. Instant offline saved lyrics if downloaded
        if let offline = DownloadManager.shared.localLyrics(for: song.id) {
            self.lyrics = offline
            self.tableView.reloadData()
            return
        }

        // 2. Auto-fetch best synced lyrics (LRCLIB -> NetEase -> YouTube)
        loadingIndicator.startAnimating()
        YouTubeManager.shared.fetchLyrics(song: song, provider: "LRCLIB") { [weak self] parsedLyrics in
            guard let self = self else { return }
            self.loadingIndicator.stopAnimating()
            self.lyrics = parsedLyrics
            if DownloadManager.shared.isSongDownloaded(song.id) && parsedLyrics.count > 1 {
                DownloadManager.shared.saveOfflineLyrics(parsedLyrics, for: song.id)
            }
            self.tableView.reloadData()
        }
    }

    @objc private func handleTimeUpdate(_ notification: Notification) {
        guard let timeData = notification.userInfo as? [String: Double],
              let currentTime = timeData["currentTime"],
              !lyrics.isEmpty else { return }

        currentAdjustedTime = currentTime - currentOffset
        var activeIndex = -1

        for (index, line) in lyrics.enumerated() {
            if currentAdjustedTime >= line.timeInSeconds {
                activeIndex = index
            } else {
                break
            }
        }

        if activeIndex != currentLineIndex && activeIndex >= 0 {
            currentLineIndex = activeIndex

            // Apple Music-style staggered fluid spring cascade across all visible lyric lines
            for path in tableView.indexPathsForVisibleRows ?? [] {
                if let cell = tableView.cellForRow(at: path) as? LyricCell {
                    let dist = abs(path.row - activeIndex)
                    cell.configure(
                        line: lyrics[path.row],
                        isActive: path.row == activeIndex,
                        distanceFromActive: dist,
                        currentTime: currentAdjustedTime,
                        isShareMode: isSelectingLinesToShare,
                        isSelectedForShare: selectedShareIndices.contains(path.row),
                        animated: true
                    )
                }
            }

            // Recalculate multi-line row heights smoothly so 2+ line lyrics NEVER truncate with "..."
            UIView.performWithoutAnimation {
                tableView.beginUpdates()
                tableView.endUpdates()
            }

            if !isSelectingLinesToShare {
                tableView.scrollToRow(at: IndexPath(row: activeIndex, section: 0), at: .middle, animated: true)
            }
        } else if activeIndex >= 0 {
            let activePath = IndexPath(row: activeIndex, section: 0)
            if let cell = tableView.cellForRow(at: activePath) as? LyricCell {
                cell.configure(
                    line: lyrics[activeIndex],
                    isActive: true,
                    distanceFromActive: 0,
                    currentTime: currentAdjustedTime,
                    isShareMode: isSelectingLinesToShare,
                    isSelectedForShare: selectedShareIndices.contains(activeIndex),
                    animated: false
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
            isActive: indexPath.row == currentLineIndex,
            distanceFromActive: dist,
            currentTime: currentAdjustedTime,
            isShareMode: isSelectingLinesToShare,
            isSelectedForShare: selectedShareIndices.contains(indexPath.row),
            animated: false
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
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            updateShareBarUI()
            if let cell = tableView.cellForRow(at: indexPath) as? LyricCell {
                cell.configure(
                    line: lyrics[indexPath.row],
                    isActive: indexPath.row == currentLineIndex,
                    currentTime: currentAdjustedTime,
                    isShareMode: true,
                    isSelectedForShare: selectedShareIndices.contains(indexPath.row),
                    animated: true
                )
            }
            return
        }

        let line = lyrics[indexPath.row]
        if let cell = tableView.cellForRow(at: indexPath) as? LyricCell {
            cell.animateTapBounce()
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if line.timeInSeconds > 0 {
            HiddenPlayerManager.shared.seek(to: line.timeInSeconds + currentOffset)
        }
    }
}

class LyricCell: UITableViewCell {
    private let cardContainer = UIView()
    private let lyricLabel = UILabel()
    private var currentlyActive = false

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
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
        lyricLabel.layer.shadowRadius = 12
        lyricLabel.layer.shadowOpacity = 0.0
        cardContainer.addSubview(lyricLabel)

        NSLayoutConstraint.activate([
            cardContainer.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 6),
            cardContainer.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -6),
            cardContainer.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            cardContainer.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),

            lyricLabel.topAnchor.constraint(equalTo: cardContainer.topAnchor, constant: 10),
            lyricLabel.bottomAnchor.constraint(equalTo: cardContainer.bottomAnchor, constant: -10),
            lyricLabel.leadingAnchor.constraint(equalTo: cardContainer.leadingAnchor, constant: 10),
            lyricLabel.trailingAnchor.constraint(equalTo: cardContainer.trailingAnchor, constant: -10)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func animateTapBounce() {
        UIView.animate(withDuration: 0.12, animations: {
            self.cardContainer.transform = CGAffineTransform(scaleX: 0.96, y: 0.96)
        }) { _ in
            UIView.animate(withDuration: 0.34, delay: 0, usingSpringWithDamping: 0.6, initialSpringVelocity: 0.8) {
                self.cardContainer.transform = self.currentlyActive ? CGAffineTransform(scaleX: 1.02, y: 1.02).translatedBy(x: 0, y: -2) : .identity
            }
        }
    }

    func configure(line: LyricLine, isActive: Bool, distanceFromActive: Int = 1, currentTime: Double, isShareMode: Bool = false, isSelectedForShare: Bool = false, animated: Bool = false) {
        currentlyActive = isActive

        let baseFont = UIFont.systemFont(ofSize: 24, weight: isActive ? .heavy : .bold)

        if isShareMode {
            lyricLabel.attributedText = nil
            lyricLabel.text = line.text
            lyricLabel.font = baseFont
            lyricLabel.textColor = isSelectedForShare ? .white : UIColor.white.withAlphaComponent(0.62)
        } else if !isActive {
            lyricLabel.attributedText = nil
            lyricLabel.text = line.text
            lyricLabel.font = baseFont
            let depthAlpha: CGFloat = distanceFromActive <= 1 ? 0.56 : (distanceFromActive == 2 ? 0.36 : 0.24)
            lyricLabel.textColor = UIColor.white.withAlphaComponent(depthAlpha)
        } else if line.words.isEmpty {
            lyricLabel.attributedText = nil
            lyricLabel.text = line.text
            lyricLabel.font = baseFont
            lyricLabel.textColor = .white
        } else {
            let attributed = NSMutableAttributedString()
            for (idx, word) in line.words.enumerated() {
                let isSung = currentTime >= word.startTime
                let color: UIColor = isSung ? .white : UIColor.white.withAlphaComponent(0.38)
                let suffix = (idx < line.words.count - 1) ? " " : ""
                let part = NSAttributedString(
                    string: word.text + suffix,
                    attributes: [
                        .font: baseFont,
                        .foregroundColor: color
                    ]
                )
                attributed.append(part)
            }
            lyricLabel.attributedText = attributed
        }

        let applyVisuals = {
            if isShareMode {
                self.cardContainer.backgroundColor = isSelectedForShare ? UIColor.spotifyGreen.withAlphaComponent(0.24) : UIColor.white.withAlphaComponent(0.05)
                self.cardContainer.layer.borderWidth = isSelectedForShare ? 1.5 : 0
                self.cardContainer.layer.borderColor = UIColor.spotifyGreen.cgColor
                self.cardContainer.transform = isSelectedForShare ? CGAffineTransform(scaleX: 1.01, y: 1.01) : .identity
                self.lyricLabel.alpha = isSelectedForShare ? 1.0 : 0.65
                self.lyricLabel.layer.shadowOpacity = 0
            } else {
                self.cardContainer.backgroundColor = .clear
                self.cardContainer.layer.borderWidth = 0
                self.cardContainer.transform = isActive ? CGAffineTransform(scaleX: 1.02, y: 1.02).translatedBy(x: 0, y: -2) : .identity
                self.lyricLabel.alpha = isActive ? 1.0 : 0.36
                self.lyricLabel.layer.shadowOpacity = isActive ? 0.38 : 0.0
            }
        }

        if animated {
            UIView.animate(withDuration: 0.42, delay: 0, usingSpringWithDamping: 0.76, initialSpringVelocity: 0.5, options: [.allowUserInteraction]) {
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
        tableView.delegate = self
        tableView.dataSource = self
        view.addSubview(tableView)

        spinner.translatesAutoresizingMaskIntoConstraints = false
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
        let item = results[indexPath.row]
        cell.textLabel?.text = "\(item.title) — \(item.artist)"
        cell.textLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        cell.detailTextLabel?.text = "\(item.provider) • \(item.isSynced ? "Word/Time Synced ⚡️" : "Standard")"
        cell.detailTextLabel?.textColor = item.isSynced ? .spotifyGreen : .secondaryLabel
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        let item = results[indexPath.row]
        onSelectLyrics?(item.lines)
        dismiss(animated: true)
    }
}
