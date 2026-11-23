import UIKit

/// Spotify Wrapped-style Listening Stats & Shareable Summary Card.
class StatsViewController: UIViewController, UITableViewDelegate, UITableViewDataSource {

    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private var topSongs: [(song: Song, plays: Int)] = []
    private var topArtists: [(artist: String, plays: Int)] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Your Wrapped"
        view.backgroundColor = .systemGroupedBackground

        navigationItem.rightBarButtonItem = UIBarButtonItem(image: UIImage(systemName: "square.and.arrow.up"), style: .plain, target: self, action: #selector(shareWrappedCard))
        if navigationController?.viewControllers.first == self {
            navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .close, target: self, action: #selector(closeTapped))
        }

        tableView.frame = view.bounds
        tableView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        tableView.delegate = self
        tableView.dataSource = self
        tableView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 80, right: 0)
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
        let container = UIView(frame: CGRect(x: 0, y: 0, width: view.bounds.width, height: 185))

        let card = UIView()
        card.translatesAutoresizingMaskIntoConstraints = false
        card.backgroundColor = UIColor(hex: "121212")
        card.layer.cornerRadius = 18
        card.layer.cornerCurve = .continuous
        card.layer.borderWidth = 1
        card.layer.borderColor = UIColor.spotifyGreen.withAlphaComponent(0.45).cgColor
        container.addSubview(card)

        let badge = UILabel()
        badge.text = "ARCHIVETUNE WRAPPED"
        badge.font = .systemFont(ofSize: 11, weight: .heavy)
        badge.textColor = .spotifyGreen
        badge.translatesAutoresizingMaskIntoConstraints = false

        let mins = LibraryStore.shared.totalListeningMinutes()
        let plays = LibraryStore.shared.listeningHistory.count
        let peak = LibraryStore.shared.peakListeningPeriod()

        let minutesLabel = UILabel()
        minutesLabel.text = "\(mins) min listened"
        minutesLabel.font = .systemFont(ofSize: 28, weight: .heavy)
        minutesLabel.textColor = .white
        minutesLabel.translatesAutoresizingMaskIntoConstraints = false

        let subLabel = UILabel()
        subLabel.text = "\(plays) total plays  •  Liked: \(LibraryStore.shared.likedSongs.count)  •  Peak: \(peak)"
        subLabel.font = .systemFont(ofSize: 12, weight: .medium)
        subLabel.textColor = UIColor.white.withAlphaComponent(0.72)
        subLabel.numberOfLines = 2
        subLabel.translatesAutoresizingMaskIntoConstraints = false

        card.addSubview(badge)
        card.addSubview(minutesLabel)
        card.addSubview(subLabel)

        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: container.topAnchor, constant: 12),
            card.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            card.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
            card.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -8),

            badge.topAnchor.constraint(equalTo: card.topAnchor, constant: 18),
            badge.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 18),

            minutesLabel.topAnchor.constraint(equalTo: badge.bottomAnchor, constant: 8),
            minutesLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 18),
            minutesLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -18),

            subLabel.topAnchor.constraint(equalTo: minutesLabel.bottomAnchor, constant: 10),
            subLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 18),
            subLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -18)
        ])

        return container
    }

    @objc private func shareWrappedCard() {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 720, height: 960))
        let image = renderer.image { ctx in
            let rect = CGRect(x: 0, y: 0, width: 720, height: 960)
            let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: [UIColor(hex: "0D2B1D").cgColor, UIColor(hex: "121212").cgColor] as CFArray,
                locations: [0.0, 1.0]
            )!
            ctx.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: 960), options: [])

            let titleAttr: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 32, weight: .heavy),
                .foregroundColor: UIColor.spotifyGreen
            ]
            "ARCHIVETUNE WRAPPED".draw(at: CGPoint(x: 48, y: 64), withAttributes: titleAttr)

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
                .foregroundColor: UIColor.spotifyGreen
            ]
            "ArchiveTune iOS".draw(at: CGPoint(x: 48, y: 890), withAttributes: footerAttr)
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

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return section == 0 ? max(1, topSongs.count) : max(1, topArtists.count)
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "StatCell") ?? UITableViewCell(style: .value1, reuseIdentifier: "StatCell")
        cell.accessoryType = .none
        if indexPath.section == 0 {
            if topSongs.isEmpty {
                cell.textLabel?.text = "Play songs to build your Wrapped stats!"
                cell.textLabel?.textColor = .secondaryLabel
                cell.detailTextLabel?.text = nil
            } else {
                let entry = topSongs[indexPath.row]
                cell.textLabel?.text = "\(indexPath.row + 1). \(entry.song.title)"
                cell.textLabel?.textColor = .label
                cell.detailTextLabel?.text = "\(entry.plays) plays"
                cell.detailTextLabel?.textColor = .spotifyGreen
            }
        } else {
            if topArtists.isEmpty {
                cell.textLabel?.text = "No top artists recorded yet."
                cell.textLabel?.textColor = .secondaryLabel
                cell.detailTextLabel?.text = nil
            } else {
                let entry = topArtists[indexPath.row]
                cell.textLabel?.text = "\(indexPath.row + 1). \(entry.artist)"
                cell.textLabel?.textColor = .label
                cell.detailTextLabel?.text = "\(entry.plays) plays"
                cell.detailTextLabel?.textColor = .secondaryLabel
                cell.accessoryType = .disclosureIndicator
            }
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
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
