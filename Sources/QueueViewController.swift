import UIKit

/// Spotify-style Queue Manager ("Now Playing", "Next in Queue", "Next From...")
/// Supports drag-to-reorder, swipe-to-delete, clear queue, and tap-to-jump.
class QueueViewController: UIViewController, UITableViewDelegate, UITableViewDataSource {

    private let tableView = UITableView(frame: .zero, style: .insetGrouped)

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Queue"
        view.backgroundColor = .systemGroupedBackground

        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .close, target: self, action: #selector(closeTapped))
        updateRightBarButtons()

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.delegate = self
        tableView.dataSource = self
        tableView.isEditing = false
        view.addSubview(tableView)

        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        NotificationCenter.default.addObserver(self, selector: #selector(reloadQueue), name: .queueUpdated, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(reloadQueue), name: .nowPlayingUpdated, object: nil)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private func updateRightBarButtons() {
        let editBtn = UIBarButtonItem(title: tableView.isEditing ? "Done" : "Reorder", style: .plain, target: self, action: #selector(toggleEditing))
        let clearBtn = UIBarButtonItem(title: "Clear", style: .plain, target: self, action: #selector(clearQueueTapped))
        clearBtn.tintColor = .systemRed
        clearBtn.isEnabled = !HiddenPlayerManager.shared.upNextQueue.isEmpty
        navigationItem.rightBarButtonItems = [editBtn, clearBtn]
    }

    @objc private func closeTapped() { dismiss(animated: true) }

    @objc private func toggleEditing() {
        tableView.setEditing(!tableView.isEditing, animated: true)
        updateRightBarButtons()
    }

    @objc private func clearQueueTapped() {
        HiddenPlayerManager.shared.clearUpNextQueue()
        reloadQueue()
    }

    @objc private func reloadQueue() {
        updateRightBarButtons()
        tableView.reloadData()
    }

    private var upcomingContextSongs: [Song] {
        let mgr = HiddenPlayerManager.shared
        guard mgr.currentIndex + 1 < mgr.queue.count else { return [] }
        return Array(mgr.queue[(mgr.currentIndex + 1)...])
    }

    // MARK: - UITableViewDataSource
    func numberOfSections(in tableView: UITableView) -> Int {
        return 3
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0: return "Now Playing"
        case 1: return HiddenPlayerManager.shared.upNextQueue.isEmpty ? nil : "Next in Queue"
        default: return "Next From: \(HiddenPlayerManager.shared.currentContextName)"
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0: return HiddenPlayerManager.shared.currentSong == nil ? 0 : 1
        case 1: return HiddenPlayerManager.shared.upNextQueue.count
        default: return max(1, upcomingContextSongs.count)
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "QueueCell") ?? UITableViewCell(style: .subtitle, reuseIdentifier: "QueueCell")
        cell.accessoryType = .none
        cell.selectionStyle = .default
        cell.textLabel?.textColor = .label
        cell.detailTextLabel?.textColor = .secondaryLabel

        switch indexPath.section {
        case 0:
            if let song = HiddenPlayerManager.shared.currentSong {
                cell.textLabel?.text = song.title
                cell.textLabel?.textColor = .spotifyGreen
                cell.textLabel?.font = .systemFont(ofSize: 15, weight: .bold)
                cell.detailTextLabel?.text = song.artist
                cell.imageView?.image = UIImage(systemName: "waveform")
                cell.imageView?.tintColor = .spotifyGreen
                cell.selectionStyle = .none
            }
        case 1:
            let song = HiddenPlayerManager.shared.upNextQueue[indexPath.row]
            cell.textLabel?.text = song.title
            cell.textLabel?.font = .systemFont(ofSize: 15, weight: .medium)
            cell.detailTextLabel?.text = song.artist
            cell.imageView?.image = UIImage(systemName: "text.line.first.and.arrowtriangle.forward")
            cell.imageView?.tintColor = .label
        default:
            let upcoming = upcomingContextSongs
            if upcoming.isEmpty {
                cell.textLabel?.text = AudioSettingsManager.shared.isAutoplayEnabled ? "Autoplay will queue similar tracks" : "End of queue"
                cell.textLabel?.textColor = .secondaryLabel
                cell.detailTextLabel?.text = nil
                cell.imageView?.image = UIImage(systemName: "infinity")
                cell.imageView?.tintColor = .secondaryLabel
                cell.selectionStyle = .none
            } else {
                let song = upcoming[indexPath.row]
                cell.textLabel?.text = song.title
                cell.textLabel?.font = .systemFont(ofSize: 15, weight: .regular)
                cell.detailTextLabel?.text = song.artist
                cell.imageView?.image = UIImage(systemName: "music.note")
                cell.imageView?.tintColor = .secondaryLabel
            }
        }
        return cell
    }

    func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        return indexPath.section == 1
    }

    func tableView(_ tableView: UITableView, canMoveRowAt indexPath: IndexPath) -> Bool {
        return indexPath.section == 1
    }

    func tableView(_ tableView: UITableView, targetIndexPathForMoveFromRowAt sourceIndexPath: IndexPath, toProposedIndexPath proposedDestinationIndexPath: IndexPath) -> IndexPath {
        if proposedDestinationIndexPath.section != 1 {
            return sourceIndexPath
        }
        return proposedDestinationIndexPath
    }

    func tableView(_ tableView: UITableView, moveRowAt sourceIndexPath: IndexPath, to destinationIndexPath: IndexPath) {
        if sourceIndexPath.section == 1 && destinationIndexPath.section == 1 {
            HiddenPlayerManager.shared.moveInUpNext(from: sourceIndexPath.row, to: destinationIndexPath.row)
        }
    }

    func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        if indexPath.section == 1 && editingStyle == .delete {
            HiddenPlayerManager.shared.removeFromUpNext(at: indexPath.row)
            reloadQueue()
        }
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if indexPath.section == 1 {
            let song = HiddenPlayerManager.shared.upNextQueue[indexPath.row]
            HiddenPlayerManager.shared.removeFromUpNext(at: indexPath.row)
            HiddenPlayerManager.shared.play(song: song)
        } else if indexPath.section == 2 {
            let upcoming = upcomingContextSongs
            guard indexPath.row < upcoming.count else { return }
            let song = upcoming[indexPath.row]
            HiddenPlayerManager.shared.play(song: song)
        }
    }
}
