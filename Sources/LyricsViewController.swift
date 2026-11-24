import UIKit

class LyricsViewController: UIViewController, UITableViewDelegate, UITableViewDataSource {
    var song: Song?
    private var lyrics: [LyricLine] = []
    private var currentLineIndex: Int = -1
    private var currentAdjustedTime: Double = 0.0
    private var coverArtwork: UIImage?

    private let backgroundImageView = UIImageView()
    private let backgroundBlur = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterialDark))

    // Full-screen header bar
    private let closeButton = UIButton(type: .system)
    private let songTitleLabel = UILabel()
    private let songArtistLabel = UILabel()

    private let providerSegment = UISegmentedControl(items: ["LRCLIB", "NetEase", "Fuzzy", "YouTube"])
    private let searchProviderButton = UIButton(type: .system)
    private let shareCardButton = UIButton(type: .system)
    private let offsetSlider = UISlider()
    private let offsetLabel = UILabel()
    private let resetOffsetButton = UIButton(type: .system)
    private var currentOffset: Double = 0.0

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

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // Keep the iPhone screen awake while viewing full-screen lyrics
        UIApplication.shared.isIdleTimerDisabled = true
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        UIApplication.shared.isIdleTimerDisabled = false
    }

    deinit {
        UIApplication.shared.isIdleTimerDisabled = false
        NotificationCenter.default.removeObserver(self)
    }

    private func loadCoverBackground() {
        guard let song = song else { return }
        ImageLoader.shared.fetchImage(song: song, size: 600) { [weak self] img in
            self?.coverArtwork = img
            UIView.transition(with: self?.backgroundImageView ?? UIView(), duration: 0.4, options: .transitionCrossDissolve) {
                self?.backgroundImageView.image = img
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

        // Top Full-Screen Bar: Dismiss + Song Title/Artist + Search + Share
        let closeCfg = UIImage.SymbolConfiguration(pointSize: 18, weight: .bold)
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        closeButton.setImage(UIImage(systemName: "chevron.down", withConfiguration: closeCfg), for: .normal)
        closeButton.tintColor = .white
        closeButton.backgroundColor = UIColor.white.withAlphaComponent(0.14)
        closeButton.layer.cornerRadius = 18
        closeButton.addTarget(self, action: #selector(closeLyricsTapped), for: .touchUpInside)
        view.addSubview(closeButton)

        songTitleLabel.font = .systemFont(ofSize: 15, weight: .bold)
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

        providerSegment.translatesAutoresizingMaskIntoConstraints = false
        providerSegment.selectedSegmentIndex = 0
        providerSegment.addTarget(self, action: #selector(providerChanged), for: .valueChanged)
        view.addSubview(providerSegment)

        offsetLabel.translatesAutoresizingMaskIntoConstraints = false
        offsetLabel.text = "Offset: 0.0s"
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
        tableView.delegate = self
        tableView.dataSource = self
        tableView.register(LyricCell.self, forCellReuseIdentifier: "LyricCell")
        tableView.contentInset = UIEdgeInsets(top: 60, left: 0, bottom: 200, right: 0)
        view.addSubview(tableView)

        loadingIndicator.translatesAutoresizingMaskIntoConstraints = false
        loadingIndicator.color = .white
        loadingIndicator.hidesWhenStopped = true
        view.addSubview(loadingIndicator)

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

            providerSegment.topAnchor.constraint(equalTo: closeButton.bottomAnchor, constant: 12),
            providerSegment.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            providerSegment.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),

            offsetSlider.topAnchor.constraint(equalTo: providerSegment.bottomAnchor, constant: 10),
            offsetSlider.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            offsetSlider.trailingAnchor.constraint(equalTo: offsetLabel.leadingAnchor, constant: -10),

            offsetLabel.centerYAnchor.constraint(equalTo: offsetSlider.centerYAnchor),
            offsetLabel.trailingAnchor.constraint(equalTo: resetOffsetButton.leadingAnchor, constant: -8),
            offsetLabel.widthAnchor.constraint(equalToConstant: 82),

            resetOffsetButton.centerYAnchor.constraint(equalTo: offsetSlider.centerYAnchor),
            resetOffsetButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),

            tableView.topAnchor.constraint(equalTo: offsetSlider.bottomAnchor, constant: 8),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            loadingIndicator.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            loadingIndicator.centerYAnchor.constraint(equalTo: view.centerYAnchor)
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
        loadCoverBackground()
        loadLyrics()
    }

    @objc private func providerChanged() { loadLyrics() }

    @objc private func openLyricsSearch() {
        guard let song = song else { return }
        let searchVC = LyricsSearchViewController()
        searchVC.song = song
        searchVC.onSelectLyrics = { [weak self] selectedLines in
            self?.lyrics = selectedLines
            self?.currentLineIndex = -1
            self?.tableView.reloadData()
        }
        let nav = UINavigationController(rootViewController: searchVC)
        present(nav, animated: true)
    }

    @objc private func shareLyricCardTapped() {
        guard let song = song, !lyrics.isEmpty else { return }
        let startIndex = max(0, currentLineIndex >= 0 ? currentLineIndex : 0)
        let selectedSlice = lyrics[startIndex..<min(lyrics.count, startIndex + 4)].map { $0.text }
        let snippet = selectedSlice.joined(separator: "\n")

        let sheet = UIAlertController(title: "Share Lyrics", message: "Create a shareable lyric card or copy all lyrics.", preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "Share Lyric Card Image", style: .default) { [weak self] _ in
            guard let self = self else { return }
            let cardImage = self.renderLyricCardImage(song: song, lines: selectedSlice)
            let activity = UIActivityViewController(activityItems: [cardImage], applicationActivities: nil)
            if let pop = activity.popoverPresentationController {
                pop.sourceView = self.shareCardButton
            }
            self.present(activity, animated: true)
        })
        sheet.addAction(UIAlertAction(title: "Copy Active Lines", style: .default) { [weak self] _ in
            UIPasteboard.general.string = "\(snippet)\n— \(song.title) by \(song.artist)"
            if let self = self { SongContextMenu.showToast("Lyrics copied", in: self) }
        })
        sheet.addAction(UIAlertAction(title: "Copy Full Lyrics", style: .default) { [weak self] _ in
            guard let self = self else { return }
            UIPasteboard.general.string = self.lyrics.map { $0.text }.joined(separator: "\n")
            SongContextMenu.showToast("Full lyrics copied", in: self)
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = shareCardButton
        }
        present(sheet, animated: true)
    }

    private func renderLyricCardImage(song: Song, lines: [String]) -> UIImage {
        let size = CGSize(width: 720, height: 900)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: [UIColor(hex: "1E3264").cgColor, UIColor(hex: "121212").cgColor] as CFArray,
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

            let lyricAttr: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 38, weight: .heavy),
                .foregroundColor: UIColor.white
            ]
            let body = lines.joined(separator: "\n\n")
            body.draw(in: CGRect(x: 48, y: 210, width: 624, height: 580), withAttributes: lyricAttr)

            let brandAttr: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 20, weight: .bold),
                .foregroundColor: UIColor.spotifyGreen
            ]
            "Freqa iOS".draw(at: CGPoint(x: 48, y: 825), withAttributes: brandAttr)
        }
    }

    @objc private func offsetChanged() {
        currentOffset = Double(round(offsetSlider.value * 10) / 10)
        offsetLabel.text = String(format: "Offset: %+.1fs", currentOffset)
    }

    @objc private func resetOffset() {
        offsetSlider.value = 0.0
        currentOffset = 0.0
        offsetLabel.text = "Offset: 0.0s"
    }

    private func loadLyrics() {
        guard let song = song else { return }
        loadingIndicator.startAnimating()
        lyrics.removeAll()
        currentLineIndex = -1
        tableView.reloadData()

        let providers = ["LRCLIB", "NetEase", "Fuzzy", "YouTube"]
        let selectedProvider = providers[providerSegment.selectedSegmentIndex]

        YouTubeManager.shared.fetchLyrics(song: song, provider: selectedProvider) { [weak self] parsedLyrics in
            self?.loadingIndicator.stopAnimating()
            self?.lyrics = parsedLyrics
            self?.tableView.reloadData()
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
            let previousIndex = currentLineIndex
            currentLineIndex = activeIndex

            // Animate visible cells smoothly without snapping via full tableView.reloadData()
            if previousIndex >= 0, let prevCell = tableView.cellForRow(at: IndexPath(row: previousIndex, section: 0)) as? LyricCell {
                prevCell.configure(line: lyrics[previousIndex], isActive: false, currentTime: currentAdjustedTime, animated: true)
            }
            if let activeCell = tableView.cellForRow(at: IndexPath(row: activeIndex, section: 0)) as? LyricCell {
                activeCell.configure(line: lyrics[activeIndex], isActive: true, currentTime: currentAdjustedTime, animated: true)
            }

            tableView.scrollToRow(at: IndexPath(row: activeIndex, section: 0), at: .middle, animated: true)
        } else if activeIndex >= 0 {
            let activePath = IndexPath(row: activeIndex, section: 0)
            if let cell = tableView.cellForRow(at: activePath) as? LyricCell {
                cell.configure(line: lyrics[activeIndex], isActive: true, currentTime: currentAdjustedTime, animated: false)
            }
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return lyrics.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "LyricCell", for: indexPath) as! LyricCell
        let line = lyrics[indexPath.row]
        cell.configure(line: line, isActive: indexPath.row == currentLineIndex, currentTime: currentAdjustedTime, animated: false)
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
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
    private let lyricLabel = UILabel()
    private var currentlyActive = false

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        selectionStyle = .none

        lyricLabel.translatesAutoresizingMaskIntoConstraints = false
        lyricLabel.numberOfLines = 0
        lyricLabel.textAlignment = .left
        lyricLabel.layer.shadowColor = UIColor.white.cgColor
        lyricLabel.layer.shadowOffset = .zero
        lyricLabel.layer.shadowRadius = 10
        lyricLabel.layer.shadowOpacity = 0.0
        contentView.addSubview(lyricLabel)

        NSLayoutConstraint.activate([
            lyricLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 13),
            lyricLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -13),
            lyricLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 24),
            lyricLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -24)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func animateTapBounce() {
        UIView.animate(withDuration: 0.12, animations: {
            self.lyricLabel.transform = CGAffineTransform(scaleX: 0.96, y: 0.96)
        }) { _ in
            UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.6, initialSpringVelocity: 0.8) {
                self.lyricLabel.transform = self.currentlyActive ? CGAffineTransform(scaleX: 1.04, y: 1.04) : .identity
            }
        }
    }

    func configure(line: LyricLine, isActive: Bool, currentTime: Double, animated: Bool = false) {
        currentlyActive = isActive

        let applyState = {
            self.lyricLabel.transform = isActive ? CGAffineTransform(scaleX: 1.04, y: 1.04) : .identity
            self.lyricLabel.alpha = isActive ? 1.0 : 0.42
            self.lyricLabel.layer.shadowOpacity = isActive ? 0.35 : 0.0
        }

        if !isActive {
            lyricLabel.attributedText = nil
            lyricLabel.text = line.text
            lyricLabel.font = .systemFont(ofSize: 22, weight: .bold)
            lyricLabel.textColor = UIColor.white.withAlphaComponent(0.75)
        } else if line.words.isEmpty {
            lyricLabel.attributedText = nil
            lyricLabel.text = line.text
            lyricLabel.font = .systemFont(ofSize: 27, weight: .heavy)
            lyricLabel.textColor = .white
        } else {
            let attributed = NSMutableAttributedString()
            let activeFont = UIFont.systemFont(ofSize: 27, weight: .heavy)
            for (idx, word) in line.words.enumerated() {
                let isSung = currentTime >= word.startTime
                let color: UIColor = isSung ? .white : UIColor.white.withAlphaComponent(0.38)
                let suffix = (idx < line.words.count - 1) ? " " : ""
                let part = NSAttributedString(
                    string: word.text + suffix,
                    attributes: [
                        .font: activeFont,
                        .foregroundColor: color
                    ]
                )
                attributed.append(part)
            }
            lyricLabel.attributedText = attributed
        }

        if animated {
            UIView.animate(withDuration: 0.38, delay: 0, usingSpringWithDamping: 0.78, initialSpringVelocity: 0.4, options: [.allowUserInteraction]) {
                applyState()
            }
        } else {
            applyState()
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
        view.backgroundColor = .systemGroupedBackground
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .close, target: self, action: #selector(closeSheet))

        searchBar.placeholder = "Search song & artist across providers..."
        searchBar.text = "\(song?.title ?? "") \(song?.artist ?? "")".trimmingCharacters(in: .whitespaces)
        searchBar.delegate = self
        searchBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(searchBar)

        tableView.translatesAutoresizingMaskIntoConstraints = false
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
