import UIKit

class LyricsViewController: UIViewController, UITableViewDelegate, UITableViewDataSource {
    var song: Song?
    private var lyrics: [LyricLine] = []
    private var currentLineIndex: Int = -1
    private var currentAdjustedTime: Double = 0.0
    private var coverArtwork: UIImage?

    private let backgroundImageView = UIImageView()
    private let backgroundBlur = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterialDark))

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

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private func loadCoverBackground() {
        guard let song = song else { return }
        ImageLoader.shared.fetchImage(urlString: song.coverUrl, size: 600) { [weak self] img in
            self?.coverArtwork = img
            self?.backgroundImageView.image = img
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

        providerSegment.translatesAutoresizingMaskIntoConstraints = false
        providerSegment.selectedSegmentIndex = 0
        providerSegment.addTarget(self, action: #selector(providerChanged), for: .valueChanged)
        view.addSubview(providerSegment)

        let iconConfig = UIImage.SymbolConfiguration(pointSize: 15, weight: .bold)
        searchProviderButton.translatesAutoresizingMaskIntoConstraints = false
        searchProviderButton.setImage(UIImage(systemName: "magnifyingglass", withConfiguration: iconConfig), for: .normal)
        searchProviderButton.tintColor = .white
        searchProviderButton.backgroundColor = UIColor.white.withAlphaComponent(0.14)
        searchProviderButton.layer.cornerRadius = 8
        searchProviderButton.addTarget(self, action: #selector(openLyricsSearch), for: .touchUpInside)
        view.addSubview(searchProviderButton)

        shareCardButton.translatesAutoresizingMaskIntoConstraints = false
        shareCardButton.setImage(UIImage(systemName: "square.and.arrow.up", withConfiguration: iconConfig), for: .normal)
        shareCardButton.tintColor = .spotifyGreen
        shareCardButton.backgroundColor = UIColor.spotifyGreen.withAlphaComponent(0.18)
        shareCardButton.layer.cornerRadius = 8
        shareCardButton.addTarget(self, action: #selector(shareLyricCardTapped), for: .touchUpInside)
        view.addSubview(shareCardButton)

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
        tableView.delegate = self
        tableView.dataSource = self
        tableView.register(LyricCell.self, forCellReuseIdentifier: "LyricCell")
        tableView.contentInset = UIEdgeInsets(top: 20, left: 0, bottom: 120, right: 0)
        view.addSubview(tableView)

        loadingIndicator.translatesAutoresizingMaskIntoConstraints = false
        loadingIndicator.color = .white
        loadingIndicator.hidesWhenStopped = true
        view.addSubview(loadingIndicator)

        let safeArea = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            providerSegment.topAnchor.constraint(equalTo: safeArea.topAnchor, constant: 16),
            providerSegment.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            providerSegment.trailingAnchor.constraint(equalTo: searchProviderButton.leadingAnchor, constant: -8),

            searchProviderButton.centerYAnchor.constraint(equalTo: providerSegment.centerYAnchor),
            searchProviderButton.trailingAnchor.constraint(equalTo: shareCardButton.leadingAnchor, constant: -8),
            searchProviderButton.widthAnchor.constraint(equalToConstant: 36),
            searchProviderButton.heightAnchor.constraint(equalTo: providerSegment.heightAnchor),

            shareCardButton.centerYAnchor.constraint(equalTo: providerSegment.centerYAnchor),
            shareCardButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            shareCardButton.widthAnchor.constraint(equalToConstant: 36),
            shareCardButton.heightAnchor.constraint(equalTo: providerSegment.heightAnchor),

            offsetSlider.topAnchor.constraint(equalTo: providerSegment.bottomAnchor, constant: 12),
            offsetSlider.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            offsetSlider.trailingAnchor.constraint(equalTo: offsetLabel.leadingAnchor, constant: -10),

            offsetLabel.centerYAnchor.constraint(equalTo: offsetSlider.centerYAnchor),
            offsetLabel.trailingAnchor.constraint(equalTo: resetOffsetButton.leadingAnchor, constant: -8),
            offsetLabel.widthAnchor.constraint(equalToConstant: 82),

            resetOffsetButton.centerYAnchor.constraint(equalTo: offsetSlider.centerYAnchor),
            resetOffsetButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),

            tableView.topAnchor.constraint(equalTo: offsetSlider.bottomAnchor, constant: 10),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            loadingIndicator.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            loadingIndicator.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])
    }

    private func setupObservers() {
        NotificationCenter.default.addObserver(self, selector: #selector(handleTimeUpdate), name: .timeUpdated, object: nil)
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

    /// Spotify-style Shareable Lyric Card Generator!
    @objc private func shareLyricCardTapped() {
        guard let song = song, !lyrics.isEmpty else { return }
        let startIndex = max(0, currentLineIndex >= 0 ? currentLineIndex : 0)
        let selectedSlice = lyrics[startIndex..<min(lyrics.count, startIndex + 4)].map { $0.text }
        let snippet = selectedSlice.joined(separator: "\n")

        let sheet = UIAlertController(title: "Share Lyrics", message: "Create a Spotify-style lyric card or copy all lyrics.", preferredStyle: .actionSheet)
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

            // Cover art thumbnail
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
            "ArchiveTune iOS".draw(at: CGPoint(x: 48, y: 825), withAttributes: brandAttr)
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
            currentLineIndex = activeIndex
            tableView.reloadData()
            tableView.scrollToRow(at: IndexPath(row: activeIndex, section: 0), at: .middle, animated: true)
        } else if activeIndex >= 0 {
            let activePath = IndexPath(row: activeIndex, section: 0)
            if let cell = tableView.cellForRow(at: activePath) as? LyricCell {
                cell.configure(line: lyrics[activeIndex], isActive: true, currentTime: currentAdjustedTime)
            }
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return lyrics.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "LyricCell", for: indexPath) as! LyricCell
        let line = lyrics[indexPath.row]
        cell.configure(line: line, isActive: indexPath.row == currentLineIndex, currentTime: currentAdjustedTime)
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        let line = lyrics[indexPath.row]
        if line.timeInSeconds > 0 {
            HiddenPlayerManager.shared.seek(to: line.timeInSeconds + currentOffset)
        }
    }
}

class LyricCell: UITableViewCell {
    private let lyricLabel = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        selectionStyle = .none

        lyricLabel.translatesAutoresizingMaskIntoConstraints = false
        lyricLabel.numberOfLines = 0
        lyricLabel.textAlignment = .left
        contentView.addSubview(lyricLabel)

        NSLayoutConstraint.activate([
            lyricLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 10),
            lyricLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -10),
            lyricLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 22),
            lyricLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -22)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(line: LyricLine, isActive: Bool, currentTime: Double) {
        if !isActive {
            lyricLabel.attributedText = nil
            lyricLabel.text = line.text
            lyricLabel.font = .systemFont(ofSize: 20, weight: .semibold)
            lyricLabel.textColor = UIColor.white.withAlphaComponent(0.55)
            lyricLabel.alpha = 0.55
            return
        }

        lyricLabel.alpha = 1.0
        guard !line.words.isEmpty else {
            lyricLabel.attributedText = nil
            lyricLabel.text = line.text
            lyricLabel.font = .systemFont(ofSize: 25, weight: .bold)
            lyricLabel.textColor = .white
            return
        }

        let attributed = NSMutableAttributedString()
        let activeFont = UIFont.systemFont(ofSize: 25, weight: .heavy)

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
