import UIKit

/// Editorial Queue Manager with album artwork on the left and Spotify-style always-available
/// drag handles (≡) on the right for BOTH "Next in Queue" and "Next From" sections.
class QueueViewController: UIViewController, UITableViewDelegate, UITableViewDataSource {

    private let tableView = UITableView(frame: .zero, style: .insetGrouped)

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Queue"
        view.backgroundColor = FreqaTheme.canvas

        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .close, target: self, action: #selector(closeTapped))
        updateRightBarButtons()

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = FreqaTheme.canvas
        tableView.separatorColor = FreqaTheme.separator
        tableView.delegate = self
        tableView.dataSource = self
        tableView.register(SongRowCell.self, forCellReuseIdentifier: SongRowCell.reuseId)
        tableView.rowHeight = 66
        tableView.isEditing = true
        tableView.allowsSelectionDuringEditing = true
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
        let clearBtn = UIBarButtonItem(title: "Clear", style: .plain, target: self, action: #selector(clearQueueTapped))
        clearBtn.tintColor = FreqaTheme.danger
        clearBtn.isEnabled = !HiddenPlayerManager.shared.upNextQueue.isEmpty
        navigationItem.rightBarButtonItem = clearBtn
    }

    @objc private func closeTapped() { dismiss(animated: true) }

    @objc private func clearQueueTapped() {
        FreqaHaptics.light()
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

    func tableView(_ tableView: UITableView, willDisplayHeaderView view: UIView, forSection section: Int) {
        if let header = view as? UITableViewHeaderFooterView {
            header.textLabel?.font = FreqaType.caption(11.5)
            header.textLabel?.textColor = FreqaTheme.textSecondary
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
        switch indexPath.section {
        case 0:
            let cell = tableView.dequeueReusableCell(withIdentifier: SongRowCell.reuseId, for: indexPath) as! SongRowCell
            cell.backgroundColor = FreqaTheme.surface
            if let song = HiddenPlayerManager.shared.currentSong {
                cell.configure(with: song, isNowPlaying: true, showMoreButton: false)
                cell.selectionStyle = .none
            }
            return cell

        case 1:
            let cell = tableView.dequeueReusableCell(withIdentifier: SongRowCell.reuseId, for: indexPath) as! SongRowCell
            cell.backgroundColor = FreqaTheme.surface
            let song = HiddenPlayerManager.shared.upNextQueue[indexPath.row]
            cell.configure(with: song, isNowPlaying: false, showMoreButton: false)
            return cell

        default:
            let upcoming = upcomingContextSongs
            if upcoming.isEmpty {
                let cell = tableView.dequeueReusableCell(withIdentifier: "EmptyQueueCell") ?? UITableViewCell(style: .default, reuseIdentifier: "EmptyQueueCell")
                cell.backgroundColor = FreqaTheme.surface
                cell.textLabel?.text = AudioSettingsManager.shared.isAutoplayEnabled ? "Autoplay will queue similar tracks" : "End of queue"
                cell.textLabel?.font = FreqaType.subtitle(14)
                cell.textLabel?.textColor = FreqaTheme.textSecondary
                cell.imageView?.image = UIImage(systemName: "infinity")
                cell.imageView?.tintColor = FreqaTheme.accent
                cell.selectionStyle = .none
                return cell
            }
            let cell = tableView.dequeueReusableCell(withIdentifier: SongRowCell.reuseId, for: indexPath) as! SongRowCell
            cell.backgroundColor = FreqaTheme.surface
            let song = upcoming[indexPath.row]
            cell.configure(with: song, isNowPlaying: false, showMoreButton: false)
            return cell
        }
    }

    func tableView(_ tableView: UITableView, editingStyleForRowAt indexPath: IndexPath) -> UITableViewCell.EditingStyle {
        return .none
    }

    func tableView(_ tableView: UITableView, shouldIndentWhileEditingRowAt indexPath: IndexPath) -> Bool {
        return false
    }

    func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        if indexPath.section == 1 { return true }
        if indexPath.section == 2 { return !upcomingContextSongs.isEmpty }
        return false
    }

    func tableView(_ tableView: UITableView, canMoveRowAt indexPath: IndexPath) -> Bool {
        if indexPath.section == 1 { return true }
        if indexPath.section == 2 { return !upcomingContextSongs.isEmpty }
        return false
    }

    func tableView(_ tableView: UITableView, targetIndexPathForMoveFromRowAt sourceIndexPath: IndexPath, toProposedIndexPath proposedDestinationIndexPath: IndexPath) -> IndexPath {
        if proposedDestinationIndexPath.section != sourceIndexPath.section {
            return sourceIndexPath
        }
        return proposedDestinationIndexPath
    }

    func tableView(_ tableView: UITableView, moveRowAt sourceIndexPath: IndexPath, to destinationIndexPath: IndexPath) {
        guard sourceIndexPath.section == destinationIndexPath.section else { return }
        if sourceIndexPath.section == 1 {
            HiddenPlayerManager.shared.moveInUpNext(from: sourceIndexPath.row, to: destinationIndexPath.row)
        } else if sourceIndexPath.section == 2 {
            HiddenPlayerManager.shared.moveInContextQueue(fromOffset: sourceIndexPath.row, toOffset: destinationIndexPath.row)
        }
        FreqaHaptics.light()
    }

    func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard indexPath.section == 1 || (indexPath.section == 2 && !upcomingContextSongs.isEmpty) else { return nil }
        let remove = UIContextualAction(style: .destructive, title: "Remove") { [weak self] _, _, done in
            if indexPath.section == 1 {
                HiddenPlayerManager.shared.removeFromUpNext(at: indexPath.row)
            } else {
                HiddenPlayerManager.shared.removeFromContextQueue(atOffset: indexPath.row)
            }
            self?.reloadQueue()
            done(true)
        }
        return UISwipeActionsConfiguration(actions: [remove])
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        FreqaHaptics.light()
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
