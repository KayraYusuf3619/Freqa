import UIKit

/// Spotify Jam-style "Freqa Together" UI:
/// Start a live session, discover & join nearby sessions, view participants, and sync playback.
class FreqaTogetherViewController: UIViewController, UITableViewDelegate, UITableViewDataSource {

    private let tableView = UITableView(frame: .zero, style: .insetGrouped)

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Freqa Together"
        view.backgroundColor = FreqaTheme.canvas

        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .close, target: self, action: #selector(closeTapped))

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = FreqaTheme.canvas
        tableView.separatorColor = FreqaTheme.separator
        tableView.delegate = self
        tableView.dataSource = self
        view.addSubview(tableView)

        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        NotificationCenter.default.addObserver(self, selector: #selector(reloadUI), name: FreqaTogetherManager.stateChangedNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(reloadUI), name: FreqaTogetherManager.discoveredSessionsChangedNotification, object: nil)

        if !FreqaTogetherManager.shared.isActive {
            FreqaTogetherManager.shared.startBrowsing()
        }
        reloadUI()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if !FreqaTogetherManager.shared.isActive {
            FreqaTogetherManager.shared.stopBrowsing()
        }
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func closeTapped() { dismiss(animated: true) }

    @objc private func reloadUI() {
        tableView.tableHeaderView = buildHeroHeader()
        tableView.reloadData()
    }

    private func buildHeroHeader() -> UIView {
        let mgr = FreqaTogetherManager.shared
        let height: CGFloat = mgr.isActive ? 210 : 220
        let container = UIView(frame: CGRect(x: 0, y: 0, width: view.bounds.width, height: height))

        let card = UIView()
        card.translatesAutoresizingMaskIntoConstraints = false
        card.backgroundColor = UIColor(hex: "121212")
        card.layer.cornerRadius = 18
        card.layer.cornerCurve = .continuous
        card.layer.borderWidth = 1
        card.layer.borderColor = (mgr.isActive ? UIColor.spotifyGreen : UIColor.white.withAlphaComponent(0.14)).cgColor
        container.addSubview(card)

        let icon = UIImageView(image: UIImage(systemName: "person.2.wave.2.fill"))
        icon.tintColor = .spotifyGreen
        icon.contentMode = .scaleAspectFit
        icon.translatesAutoresizingMaskIntoConstraints = false

        let titleLbl = UILabel()
        titleLbl.font = .systemFont(ofSize: 22, weight: .heavy)
        titleLbl.textColor = .white
        titleLbl.translatesAutoresizingMaskIntoConstraints = false

        let subLbl = UILabel()
        subLbl.font = .systemFont(ofSize: 13, weight: .medium)
        subLbl.textColor = UIColor.white.withAlphaComponent(0.72)
        subLbl.numberOfLines = 2
        subLbl.translatesAutoresizingMaskIntoConstraints = false

        let primaryBtn = UIButton(type: .system)
        primaryBtn.translatesAutoresizingMaskIntoConstraints = false
        primaryBtn.layer.cornerRadius = 20
        primaryBtn.titleLabel?.font = .systemFont(ofSize: 15, weight: .bold)

        if mgr.isActive {
            let roleText = mgr.role == .host ? "HOSTING • \(mgr.roomCode)" : "JOINED • \(mgr.roomCode)"
            titleLbl.text = roleText
            let peerCount = mgr.connectedPeers.count + 1
            subLbl.text = "\(peerCount) listener(s) synced live. Play, pause, seek & queue updates stay in sync."

            primaryBtn.setTitle(mgr.role == .host ? "End Session" : "Leave Session", for: .normal)
            primaryBtn.backgroundColor = .systemRed
            primaryBtn.setTitleColor(.white, for: .normal)
            primaryBtn.addTarget(self, action: #selector(endSessionTapped), for: .touchUpInside)
        } else {
            titleLbl.text = "Freqa Together"
            subLbl.text = "Listen in sync with friends nearby over Wi-Fi & Bluetooth — share the queue in real time."

            primaryBtn.setTitle("  Start a Session", for: .normal)
            primaryBtn.setImage(UIImage(systemName: "dot.radiowaves.left.and.right"), for: .normal)
            primaryBtn.backgroundColor = .spotifyGreen
            primaryBtn.tintColor = .black
            primaryBtn.setTitleColor(.black, for: .normal)
            primaryBtn.addTarget(self, action: #selector(startSessionTapped), for: .touchUpInside)
        }

        card.addSubview(icon)
        card.addSubview(titleLbl)
        card.addSubview(subLbl)
        card.addSubview(primaryBtn)

        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: container.topAnchor, constant: 12),
            card.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            card.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
            card.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -8),

            icon.topAnchor.constraint(equalTo: card.topAnchor, constant: 18),
            icon.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 18),
            icon.widthAnchor.constraint(equalToConstant: 32),
            icon.heightAnchor.constraint(equalToConstant: 32),

            titleLbl.centerYAnchor.constraint(equalTo: icon.centerYAnchor),
            titleLbl.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 10),
            titleLbl.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -18),

            subLbl.topAnchor.constraint(equalTo: icon.bottomAnchor, constant: 10),
            subLbl.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 18),
            subLbl.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -18),

            primaryBtn.topAnchor.constraint(equalTo: subLbl.bottomAnchor, constant: 16),
            primaryBtn.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 18),
            primaryBtn.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -18),
            primaryBtn.heightAnchor.constraint(equalToConstant: 42)
        ])

        return container
    }

    @objc private func startSessionTapped() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        FreqaTogetherManager.shared.startHosting()
    }

    @objc private func endSessionTapped() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        FreqaTogetherManager.shared.stopSession()
        FreqaTogetherManager.shared.startBrowsing()
    }

    @objc private func guestControlSwitchChanged(_ sender: UISwitch) {
        FreqaTogetherManager.shared.allowGuestsToControlPlayback = sender.isOn
    }

    // MARK: - UITableViewDataSource
    func numberOfSections(in tableView: UITableView) -> Int {
        return FreqaTogetherManager.shared.isActive ? 2 : 1
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        if FreqaTogetherManager.shared.isActive {
            return section == 0 ? "In This Session" : "Session Controls"
        }
        return "Nearby Sessions (Searching...)"
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        let mgr = FreqaTogetherManager.shared
        if mgr.isActive {
            if section == 0 {
                return mgr.connectedPeers.count + 1
            }
            return mgr.role == .host ? 2 : 1
        }
        return max(1, mgr.discoveredSessions.count)
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let mgr = FreqaTogetherManager.shared
        let cell = tableView.dequeueReusableCell(withIdentifier: "TogetherCell") ?? UITableViewCell(style: .subtitle, reuseIdentifier: "TogetherCell")
        cell.backgroundColor = FreqaTheme.surface
        cell.accessoryView = nil
        cell.accessoryType = .none
        cell.selectionStyle = .default
        cell.textLabel?.font = FreqaType.rowTitle(15)
        cell.textLabel?.textColor = FreqaTheme.textPrimary
        cell.detailTextLabel?.font = FreqaType.subtitle(12.5)
        cell.detailTextLabel?.textColor = FreqaTheme.textSecondary

        if mgr.isActive {
            if indexPath.section == 0 {
                cell.selectionStyle = .none
                if indexPath.row == 0 {
                    cell.textLabel?.text = "\(mgr.localDisplayName) (You)"
                    cell.detailTextLabel?.text = mgr.role == .host ? "Host" : "Guest"
                    cell.imageView?.image = UIImage(systemName: "person.crop.circle.fill")
                    cell.imageView?.tintColor = .spotifyGreen
                } else {
                    let peer = mgr.connectedPeers[indexPath.row - 1]
                    cell.textLabel?.text = peer.displayName
                    cell.detailTextLabel?.text = "Connected • In Sync"
                    cell.imageView?.image = UIImage(systemName: "waveform.circle.fill")
                    cell.imageView?.tintColor = .spotifyGreen
                }
            } else {
                if indexPath.row == 0 {
                    cell.textLabel?.text = "Re-sync Playback Now"
                    cell.detailTextLabel?.text = "Align everyone to the exact current timestamp"
                    cell.imageView?.image = UIImage(systemName: "arrow.triangle.2.circlepath")
                    cell.imageView?.tintColor = .spotifyGreen
                } else {
                    cell.textLabel?.text = "Let Guests Control Playback"
                    cell.detailTextLabel?.text = "Pause, skip, and seek for everyone"
                    cell.selectionStyle = .none
                    let sw = UISwitch()
                    sw.isOn = mgr.allowGuestsToControlPlayback
                    sw.onTintColor = .spotifyGreen
                    sw.addTarget(self, action: #selector(guestControlSwitchChanged(_:)), for: .valueChanged)
                    cell.accessoryView = sw
                }
            }
        } else {
            let discovered = mgr.discoveredSessions
            if discovered.isEmpty {
                cell.textLabel?.text = "Looking for nearby Freqa sessions..."
                cell.detailTextLabel?.text = "Ask a friend to open Freqa Together and tap Start a Session."
                cell.textLabel?.textColor = .secondaryLabel
                cell.imageView?.image = UIImage(systemName: "antenna.radiowaves.left.and.right")
                cell.imageView?.tintColor = .secondaryLabel
                cell.selectionStyle = .none
            } else {
                let item = discovered[indexPath.row]
                cell.textLabel?.text = "\(item.hostName)  (\(item.roomCode))"
                cell.detailTextLabel?.text = "Now Playing: \(item.currentTrack)"
                cell.imageView?.image = UIImage(systemName: "person.2.wave.2.fill")
                cell.imageView?.tintColor = .spotifyGreen
                cell.accessoryType = .disclosureIndicator
            }
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let mgr = FreqaTogetherManager.shared
        if mgr.isActive {
            if indexPath.section == 1 && indexPath.row == 0 {
                mgr.broadcastFullSync()
                SongContextMenu.showToast("Playback synced ✓", in: self)
            }
        } else {
            guard indexPath.row < mgr.discoveredSessions.count else { return }
            let target = mgr.discoveredSessions[indexPath.row]
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            mgr.joinSession(target)
            SongContextMenu.showToast("Joining \(target.hostName)...", in: self)
        }
    }
}
