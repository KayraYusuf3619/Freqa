import UIKit

/// Editorial Freqa Wrapped Listening Stats & Shareable Poster Card.
class StatsViewController: UIViewController, UITableViewDelegate, UITableViewDataSource {

    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private var topSongs: [(song: Song, plays: Int)] = []
    private var topArtists: [(artist: String, plays: Int)] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Your Wrapped"
        view.backgroundColor = FreqaTheme.canvas

        let shareBtn = UIBarButtonItem(image: UIImage(systemName: "square.and.arrow.up"), style: .plain, target: self, action: #selector(shareWrappedCard))
        shareBtn.tintColor = FreqaTheme.accent
        navigationItem.rightBarButtonItem = shareBtn
        if navigationController?.viewControllers.first == self {
            navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .close, target: self, action: #selector(closeTapped))
        }

        tableView.frame = view.bounds
        tableView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        tableView.backgroundColor = FreqaTheme.canvas
        tableView.separatorColor = FreqaTheme.separator
        tableView.delegate = self
        tableView.dataSource = self
        tableView.register(SongRowCell.self, forCellReuseIdentifier: SongRowCell.reuseId)
        tableView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 112, right: 0)
        view.addSubview(tableView)

        loadStats()
    }

    @objc private func closeTapped() { dismiss(animated: true) }

    private func loadStats() {
        topSongs = LibraryStore.shared.topSongs(limit: 10)
        topArtists = LibraryStore.shared.topArtists(limit: 8)
        tableView.tableHeaderView = buildSummaryHeader()
        tableView.reloadData()
    }

    private func buildSummaryHeader() -> UIView {
        let container = UIView(frame: CGRect(x: 0, y: 0, width: view.bounds.width, height: 210))

        let card = UIView()
        card.translatesAutoresizingMaskIntoConstraints = false
        card.layer.cornerRadius = 20
        card.layer.cornerCurve = .continuous
        card.layer.borderWidth = 0.5
        card.layer.borderColor = FreqaTheme.accent.withAlphaComponent(0.40).cgColor
        card.clipsToBounds = true
        container.addSubview(card)

        let grad = CAGradientLayer()
        grad.colors = [
            UIColor(hex: "0F3B24").cgColor,
            UIColor(hex: "162620").cgColor,
            UIColor(hex: "141416").cgColor
        ]
        grad.locations = [0.0, 0.5, 1.0]
        grad.startPoint = CGPoint(x: 0, y: 0)
        grad.endPoint = CGPoint(x: 1, y: 1)
        grad.frame = CGRect(x: 0, y: 0, width: max(360, view.bounds.width), height: 200)
        card.layer.insertSublayer(grad, at: 0)

        let badge = UILabel()
        badge.attributedText = FreqaType.trackedUppercase("FREQA WRAPPED", size: 11, weight: .heavy, color: FreqaTheme.accent)
        badge.translatesAutoresizingMaskIntoConstraints = false

        let mins = LibraryStore.shared.totalListeningMinutes()
        let plays = LibraryStore.shared.listeningHistory.count
        let peak = LibraryStore.shared.peakListeningPeriod()

        let minutesLabel = UILabel()
        minutesLabel.text = "\(mins) min"
        minutesLabel.font = .systemFont(ofSize: 38, weight: .black)
        minutesLabel.textColor = .white
        minutesLabel.translatesAutoresizingMaskIntoConstraints = false

        let captionLabel = UILabel()
        captionLabel.text = "total listening time"
        captionLabel.font = FreqaType.subtitle(13)
        captionLabel.textColor = UIColor.white.withAlphaComponent(0.66)
        captionLabel.translatesAutoresizingMaskIntoConstraints = false

        let statRow = UIStackView(arrangedSubviews: [
            makeMiniMetricPill(value: "\(plays)", label: "Plays"),
            makeMiniMetricPill(value: "\(LibraryStore.shared.likedSongs.count)", label: "Liked"),
            makeMiniMetricPill(value: peak, label: "Peak")
        ])
        statRow.translatesAutoresizingMaskIntoConstraints = false
        statRow.axis = .horizontal
        statRow.spacing = 8
        statRow.distribution = .fillEqually

        card.addSubview(badge)
        card.addSubview(minutesLabel)
        card.addSubview(captionLabel)
        card.addSubview(statRow)

        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: container.topAnchor, constant: 12),
            card.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            card.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
            card.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -8),

            badge.topAnchor.constraint(equalTo: card.topAnchor, constant: 18),
            badge.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 18),

            minutesLabel.topAnchor.constraint(equalTo: badge.bottomAnchor, constant: 6),
            minutesLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 18),

            captionLabel.leadingAnchor.constraint(equalTo: minutesLabel.trailingAnchor, constant: 8),
            captionLabel.lastBaselineAnchor.constraint(equalTo: minutesLabel.lastBaselineAnchor),

            statRow.topAnchor.constraint(equalTo: minutesLabel.bottomAnchor, constant: 16),
            statRow.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            statRow.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            statRow.heightAnchor.constraint(equalToConstant: 48)
        ])

        return container
    }

    private func makeMiniMetricPill(value: String, label: String) -> UIView {
        let box = UIView()
        box.backgroundColor = UIColor.white.withAlphaComponent(0.08)
        box.layer.cornerRadius = 11
        box.layer.cornerCurve = .continuous

        let vLbl = UILabel()
        vLbl.text = value
        vLbl.font = FreqaType.mono(13.5, weight: .bold)
        vLbl.textColor = .white
        vLbl.textAlignment = .center
        vLbl.adjustsFontSizeToFitWidth = true
        vLbl.minimumScaleFactor = 0.72

        let kLbl = UILabel()
        kLbl.text = label
        kLbl.font = FreqaType.caption(10)
        kLbl.textColor = UIColor.white.withAlphaComponent(0.62)
        kLbl.textAlignment = .center

        let stack = UIStackView(arrangedSubviews: [vLbl, kLbl])
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .vertical
        stack.spacing = 1
        box.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: box.centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 6),
            stack.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -6)
        ])
        return box
    }

    @objc private func shareWrappedCard() {
        FreqaHaptics.light()
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 720, height: 960))
        let image = renderer.image { ctx in
            let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: [UIColor(hex: "0D3321").cgColor, UIColor(hex: "121212").cgColor] as CFArray,
                locations: [0.0, 1.0]
            )!
            ctx.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: 960), options: [])

            let titleAttr: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 32, weight: .heavy),
                .foregroundColor: FreqaTheme.accent
            ]
            "FREQA WRAPPED".draw(at: CGPoint(x: 48, y: 64), withAttributes: titleAttr)

            let minsAttr: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 64, weight: .black),
                .foregroundColor: UIColor.white
            ]
            "\(LibraryStore.shared.totalListeningMinutes()) min".draw(at: CGPoint(x: 48, y: 120), withAttributes: minsAttr)

            let sectionAttr: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 22, weight: .bold),
                .foregroundColor: UIColor.white.withAlphaComponent(0.7)
            ]
            "TOP SONGS".draw(at: CGPoint(x: 48, y: 240), withAttributes: sectionAttr)

            let rowAttr: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 24, weight: .semibold),
                .foregroundColor: UIColor.white
            ]
            for (i, item) in topSongs.prefix(5).enumerated() {
                let text = "\(i + 1). \(item.song.title) — \(item.song.artist)"
                text.draw(in: CGRect(x: 48, y: 288 + (i * 48), width: 624, height: 40), withAttributes: rowAttr)
            }

            "TOP ARTISTS".draw(at: CGPoint(x: 48, y: 560), withAttributes: sectionAttr)
            for (i, artist) in topArtists.prefix(5).enumerated() {
                let text = "\(i + 1). \(artist.artist) (\(artist.plays) plays)"
                text.draw(in: CGRect(x: 48, y: 608 + (i * 48), width: 624, height: 40), withAttributes: rowAttr)
            }

            let footerAttr: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 18, weight: .semibold),
                .foregroundColor: FreqaTheme.accent
            ]
            "Freqa Studio".draw(at: CGPoint(x: 48, y: 890), withAttributes: footerAttr)
        }

        let activity = UIActivityViewController(activityItems: [image], applicationActivities: nil)
        if let pop = activity.popoverPresentationController {
            pop.barButtonItem = navigationItem.rightBarButtonItem
        }
        present(activity, animated: true)
    }

    // MARK: - TableView
    func numberOfSections(in tableView: UITableView) -> Int { return 2 }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return section == 0 ? "Your Top Songs" : "Your Top Artists"
    }

    func tableView(_ tableView: UITableView, willDisplayHeaderView view: UIView, forSection section: Int) {
        if let header = view as? UITableViewHeaderFooterView {
            header.textLabel?.font = FreqaType.caption(11.5)
            header.textLabel?.textColor = FreqaTheme.textSecondary
        }
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        return (indexPath.section == 0 && !topSongs.isEmpty) ? 64 : 52
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return section == 0 ? max(1, topSongs.count) : max(1, topArtists.count)
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if indexPath.section == 0 && !topSongs.isEmpty {
            let cell = tableView.dequeueReusableCell(withIdentifier: SongRowCell.reuseId, for: indexPath) as! SongRowCell
            cell.backgroundColor = FreqaTheme.surface
            let entry = topSongs[indexPath.row]
            cell.configure(with: entry.song, isNowPlaying: HiddenPlayerManager.shared.currentSong?.id == entry.song.id, trackNumber: indexPath.row + 1) { [weak self] in
                guard let self = self else { return }
                SongContextMenu.presentSongOptions(for: entry.song, from: self)
            }
            return cell
        }

        let cell = tableView.dequeueReusableCell(withIdentifier: "StatCell") ?? UITableViewCell(style: .value1, reuseIdentifier: "StatCell")
        cell.backgroundColor = FreqaTheme.surface
        cell.accessoryType = .none
        if indexPath.section == 0 {
            cell.textLabel?.text = "Play songs to build your Wrapped stats"
            cell.textLabel?.font = FreqaType.subtitle(14)
            cell.textLabel?.textColor = FreqaTheme.textSecondary
            cell.detailTextLabel?.text = nil
        } else if topArtists.isEmpty {
            cell.textLabel?.text = "No top artists recorded yet"
            cell.textLabel?.font = FreqaType.subtitle(14)
            cell.textLabel?.textColor = FreqaTheme.textSecondary
            cell.detailTextLabel?.text = nil
        } else {
            let entry = topArtists[indexPath.row]
            cell.textLabel?.text = "\(indexPath.row + 1).  \(entry.artist)"
            cell.textLabel?.font = FreqaType.rowTitle(15)
            cell.textLabel?.textColor = FreqaTheme.textPrimary
            cell.detailTextLabel?.text = "\(entry.plays) plays"
            cell.detailTextLabel?.font = FreqaType.mono(12.5, weight: .semibold)
            cell.detailTextLabel?.textColor = FreqaTheme.accent
            cell.accessoryType = .disclosureIndicator
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        FreqaHaptics.light()
        if indexPath.section == 0 && !topSongs.isEmpty {
            let queue = topSongs.map { $0.song }
            HiddenPlayerManager.shared.play(song: queue[indexPath.row], inQueue: queue, contextName: "Your Top Songs")
        } else if indexPath.section == 1 && !topArtists.isEmpty {
            let artist = topArtists[indexPath.row].artist
            let vc = ArtistViewController(artistName: artist)
            navigationController?.pushViewController(vc, animated: true)
        }
    }
}
