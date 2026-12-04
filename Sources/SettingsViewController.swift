import UIKit
import WebKit
import UniformTypeIdentifiers

class SettingsViewController: UIViewController, UITableViewDelegate, UITableViewDataSource, UIDocumentPickerDelegate {
    static let discordInviteURLString = "https://discord.gg/6tArYatvR9"

    let tableView = UITableView(frame: .zero, style: .insetGrouped)

    private enum Section: Int, CaseIterable {
        case account = 0
        case playback = 1
        case audioAndData = 2
        case privacyAndStats = 3
        case storageAndSocial = 4
        case community = 5

        var headerTitle: String {
            switch self {
            case .account: return "Account"
            case .playback: return "Playback"
            case .audioAndData: return "Audio Quality & Appearance"
            case .privacyAndStats: return "Privacy & Wrapped"
            case .storageAndSocial: return "Storage & Integrations"
            case .community: return "Community & Support"
            }
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Settings"
        view.backgroundColor = FreqaTheme.canvas
        navigationController?.navigationBar.prefersLargeTitles = true

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = FreqaTheme.canvas
        tableView.separatorColor = FreqaTheme.separator
        tableView.delegate = self
        tableView.dataSource = self
        tableView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 112, right: 0)
        tableView.tableFooterView = buildVersionFooter()
        view.addSubview(tableView)

        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])

        NotificationCenter.default.addObserver(self, selector: #selector(reloadTable), name: .youTubeLoginSuccess, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(reloadTable), name: .audioSettingsChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(reloadTable), name: .sleepTimerUpdated, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(reloadTable), name: .downloadCompleted, object: nil)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        tableView.reloadData()
    }

    @objc private func reloadTable() {
        tableView.reloadData()
    }

    private func buildVersionFooter() -> UIView {
        let footer = UIView(frame: CGRect(x: 0, y: 0, width: view.bounds.width, height: 64))
        let ver = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "3.3"
        let label = UILabel()
        label.translatesAutoresizingMaskIntoConstraints = false
        label.attributedText = FreqaType.trackedUppercase("FREQA v\(ver) • STUDIO EDITION", size: 10.5, weight: .bold, color: FreqaTheme.textTertiary)
        label.textAlignment = .center
        footer.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: footer.centerXAnchor),
            label.topAnchor.constraint(equalTo: footer.topAnchor, constant: 18)
        ])
        return footer
    }

    private func makeSettingsIcon(_ systemName: String, tint: UIColor) -> UIImage? {
        let size = CGSize(width: 28, height: 28)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            let path = UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 7)
            tint.withAlphaComponent(0.16).setFill()
            path.fill()
            let cfg = UIImage.SymbolConfiguration(pointSize: 13.5, weight: .semibold)
            if let img = UIImage(systemName: systemName, withConfiguration: cfg)?.withTintColor(tint, renderingMode: .alwaysOriginal) {
                let pt = CGPoint(x: (size.width - img.size.width) / 2.0, y: (size.height - img.size.height) / 2.0)
                img.draw(at: pt)
            }
        }
    }

    func numberOfSections(in tableView: UITableView) -> Int {
        return Section.allCases.count
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return Section(rawValue: section)?.headerTitle
    }

    func tableView(_ tableView: UITableView, willDisplayHeaderView view: UIView, forSection section: Int) {
        if let header = view as? UITableViewHeaderFooterView {
            header.textLabel?.font = FreqaType.caption(11.5)
            header.textLabel?.textColor = FreqaTheme.textSecondary
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch Section(rawValue: section) {
        case .account: return 1
        case .playback: return 4
        case .audioAndData: return 4
        case .privacyAndStats: return 3
        case .storageAndSocial: return 5
        case .community: return 2
        case .none: return 0
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "SettingsCell") ?? UITableViewCell(style: .value1, reuseIdentifier: "SettingsCell")
        cell.backgroundColor = FreqaTheme.surface
        cell.accessoryView = nil
        cell.accessoryType = .disclosureIndicator
        cell.textLabel?.font = FreqaType.rowTitle(15)
        cell.textLabel?.textColor = FreqaTheme.textPrimary
        cell.detailTextLabel?.font = FreqaType.subtitle(13.5)
        cell.detailTextLabel?.textColor = FreqaTheme.textSecondary
        let mgr = AudioSettingsManager.shared

        switch Section(rawValue: indexPath.section) {
        case .account:
            cell.textLabel?.text = "YouTube Music Account"
            let isLoggedIn = UserDefaults.standard.string(forKey: "YTCookies") != nil
            cell.imageView?.image = makeSettingsIcon("person.crop.circle.fill", tint: isLoggedIn ? FreqaTheme.accent : UIColor(hex: "FF3B30"))
            cell.detailTextLabel?.text = isLoggedIn ? "Signed In" : "Sign In"
            cell.detailTextLabel?.textColor = isLoggedIn ? FreqaTheme.accent : FreqaTheme.textSecondary

        case .playback:
            switch indexPath.row {
            case 0:
                cell.textLabel?.text = "Equalizer & Crossfade"
                cell.imageView?.image = makeSettingsIcon("slider.vertical.3", tint: FreqaTheme.accent)
                let cf = Int(round(mgr.crossfadeSeconds))
                cell.detailTextLabel?.text = mgr.isEQEnabled ? "\(mgr.eqPresetName) • \(cf)s" : (cf > 0 ? "Crossfade \(cf)s" : "Off")
            case 1:
                cell.textLabel?.text = "Sleep Timer"
                cell.imageView?.image = makeSettingsIcon("moon.zzz.fill", tint: UIColor(hex: "8E7CFF"))
                cell.detailTextLabel?.text = mgr.sleepTimerRemainingText ?? "Off"
                if mgr.isSleepTimerActive { cell.detailTextLabel?.textColor = FreqaTheme.accent }
            case 2:
                cell.textLabel?.text = "Playback Speed"
                cell.imageView?.image = makeSettingsIcon("speedometer", tint: UIColor(hex: "32ADE6"))
                cell.detailTextLabel?.text = String(format: "%.2gx", mgr.playbackSpeed)
            default:
                cell.textLabel?.text = "Autoplay Similar Songs"
                cell.imageView?.image = makeSettingsIcon("infinity", tint: FreqaTheme.accent)
                cell.detailTextLabel?.text = nil
                cell.accessoryType = .none
                let sw = UISwitch()
                sw.isOn = mgr.isAutoplayEnabled
                sw.onTintColor = FreqaTheme.accent
                sw.addTarget(self, action: #selector(autoplaySwitchChanged(_:)), for: .valueChanged)
                cell.accessoryView = sw
            }

        case .audioAndData:
            switch indexPath.row {
            case 0:
                cell.textLabel?.text = "Audio Quality"
                cell.imageView?.image = makeSettingsIcon("waveform", tint: FreqaTheme.accent)
                cell.detailTextLabel?.text = mgr.audioQuality
            case 1:
                cell.textLabel?.text = "Data Saver"
                cell.imageView?.image = makeSettingsIcon("leaf.fill", tint: FreqaTheme.warning)
                cell.detailTextLabel?.text = nil
                cell.accessoryType = .none
                let sw = UISwitch()
                sw.isOn = mgr.isDataSaverEnabled
                sw.onTintColor = FreqaTheme.accent
                sw.addTarget(self, action: #selector(dataSaverSwitchChanged(_:)), for: .valueChanged)
                cell.accessoryView = sw
            case 2:
                cell.textLabel?.text = "Auto Data Saver on Cellular"
                cell.imageView?.image = makeSettingsIcon("antenna.radiowaves.left.and.right", tint: UIColor(hex: "32ADE6"))
                cell.detailTextLabel?.text = nil
                cell.accessoryType = .none
                let sw = UISwitch()
                sw.isOn = mgr.autoDataSaverOnCellular
                sw.onTintColor = FreqaTheme.accent
                sw.addTarget(self, action: #selector(autoCellularDataSaverChanged(_:)), for: .valueChanged)
                cell.accessoryView = sw
            default:
                cell.textLabel?.text = "Appearance"
                cell.imageView?.image = makeSettingsIcon("circle.lefthalf.filled", tint: UIColor(hex: "A78BFA"))
                let modes = ["System", "Dark", "Light"]
                cell.detailTextLabel?.text = modes[min(max(0, mgr.appearanceMode), 2)]
            }

        case .privacyAndStats:
            switch indexPath.row {
            case 0:
                cell.textLabel?.text = "Private Session"
                cell.imageView?.image = makeSettingsIcon("eye.slash.fill", tint: UIColor(hex: "9CA3AF"))
                cell.detailTextLabel?.text = nil
                cell.accessoryType = .none
                let sw = UISwitch()
                sw.isOn = mgr.isPrivateSession
                sw.onTintColor = FreqaTheme.accent
                sw.addTarget(self, action: #selector(privateSessionChanged(_:)), for: .valueChanged)
                cell.accessoryView = sw
            case 1:
                cell.textLabel?.text = "Your Wrapped"
                cell.imageView?.image = makeSettingsIcon("chart.bar.fill", tint: FreqaTheme.accent)
                cell.detailTextLabel?.text = "\(LibraryStore.shared.totalListeningMinutes()) min"
                cell.detailTextLabel?.textColor = FreqaTheme.accent
            default:
                cell.textLabel?.text = "Clear Listening History"
                cell.imageView?.image = makeSettingsIcon("trash.fill", tint: FreqaTheme.danger)
                cell.textLabel?.textColor = FreqaTheme.danger
                cell.detailTextLabel?.text = nil
                cell.accessoryType = .none
            }

        case .storageAndSocial:
            switch indexPath.row {
            case 0:
                cell.textLabel?.text = "Download Format"
                cell.imageView?.image = makeSettingsIcon("doc.badge.gearshape.fill", tint: UIColor(hex: "38BDF8"))
                cell.detailTextLabel?.text = mgr.downloadFormatPreference
            case 1:
                cell.textLabel?.text = "Download Folder"
                cell.imageView?.image = makeSettingsIcon("folder.fill", tint: UIColor(hex: "F59E0B"))
                cell.detailTextLabel?.text = mgr.customDownloadFolderName ?? "Freqa App Storage"
            case 2:
                cell.textLabel?.text = "Offline Downloads"
                cell.imageView?.image = makeSettingsIcon("arrow.down.circle.fill", tint: FreqaTheme.accent)
                let count = DownloadManager.shared.getDownloadedSongs().count
                cell.detailTextLabel?.text = "\(count) tracks (\(DownloadManager.shared.totalDownloadsSizeFormatted()))"
            case 3:
                cell.textLabel?.text = "Clear Streaming & Image Cache"
                cell.imageView?.image = makeSettingsIcon("sparkles", tint: UIColor(hex: "9CA3AF"))
                cell.detailTextLabel?.text = nil
            default:
                cell.textLabel?.text = "Discord Rich Presence"
                let hasRPC = DiscordRPCManager.shared.isConfigured
                cell.imageView?.image = makeSettingsIcon("gamecontroller.fill", tint: UIColor(hex: "5865F2"))
                cell.detailTextLabel?.text = hasRPC ? DiscordRPCManager.shared.connectionStatusText : "Connect"
                cell.detailTextLabel?.textColor = hasRPC ? FreqaTheme.accent : UIColor(hex: "5865F2")
            }

        case .community:
            if indexPath.row == 0 {
                cell.textLabel?.text = "Join Freqa Discord"
                cell.imageView?.image = makeSettingsIcon("bubble.left.and.bubble.right.fill", tint: UIColor(hex: "5865F2"))
                cell.detailTextLabel?.text = "Join Server"
                cell.detailTextLabel?.textColor = UIColor(hex: "5865F2")
            } else {
                cell.textLabel?.text = "Suggestions & Bug Reports"
                cell.imageView?.image = makeSettingsIcon("ticket.fill", tint: FreqaTheme.accent)
                cell.detailTextLabel?.text = "Open Ticket"
                cell.detailTextLabel?.textColor = FreqaTheme.accent
            }

        case .none:
            break
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        FreqaHaptics.light()

        switch Section(rawValue: indexPath.section) {
        case .account:
            handleAccountTap()
        case .playback:
            switch indexPath.row {
            case 0:
                navigationController?.pushViewController(EqualizerViewController(), animated: true)
            case 1:
                SongContextMenu.presentSleepTimerSheet(from: self)
            case 2:
                SongContextMenu.presentPlaybackSpeedSheet(from: self)
            default:
                break
            }
        case .audioAndData:
            switch indexPath.row {
            case 0: showAudioQualitySheet()
            case 3: showAppearanceSheet()
            default: break
            }
        case .privacyAndStats:
            switch indexPath.row {
            case 1:
                navigationController?.pushViewController(StatsViewController(), animated: true)
            case 2:
                confirmClearHistory()
            default:
                break
            }
        case .storageAndSocial:
            switch indexPath.row {
            case 0:
                showDownloadFormatSheet()
            case 1:
                handleDownloadFolderTap()
            case 2:
                tabBarController?.selectedIndex = 2
            case 3:
                clearCache()
            default:
                handleDiscordTap()
            }
        case .community:
            if indexPath.row == 0 {
                openDiscordServer()
            } else {
                presentCommunitySupportSheet(sourceIndexPath: indexPath)
            }
        case .none:
            break
        }
    }

    @objc private func autoplaySwitchChanged(_ sender: UISwitch) {
        AudioSettingsManager.shared.isAutoplayEnabled = sender.isOn
    }

    @objc private func dataSaverSwitchChanged(_ sender: UISwitch) {
        AudioSettingsManager.shared.isDataSaverEnabled = sender.isOn
        tableView.reloadData()
    }

    @objc private func autoCellularDataSaverChanged(_ sender: UISwitch) {
        AudioSettingsManager.shared.autoDataSaverOnCellular = sender.isOn
        tableView.reloadData()
    }

    @objc private func privateSessionChanged(_ sender: UISwitch) {
        AudioSettingsManager.shared.isPrivateSession = sender.isOn
        if sender.isOn {
            DiscordRPCManager.shared.updatePresence(song: nil, isPlaying: false, elapsed: 0, duration: 0)
        }
        SongContextMenu.showToast(sender.isOn ? "Private Session On" : "Private Session Off", in: self)
    }

    private func handleAccountTap() {
        let isLoggedIn = UserDefaults.standard.string(forKey: "YTCookies") != nil
        if isLoggedIn {
            let alert = UIAlertController(title: "YouTube Music Account", message: "You are signed in. Your playlists are synced in Your Library.", preferredStyle: .actionSheet)
            alert.addAction(UIAlertAction(title: "Re-authenticate", style: .default) { _ in
                self.present(LoginViewController(), animated: true)
            })
            alert.addAction(UIAlertAction(title: "Sign Out", style: .destructive) { _ in
                UserDefaults.standard.removeObject(forKey: "YTCookies")
                UserDefaults.standard.removeObject(forKey: "SAPISID")
                self.tableView.reloadData()
            })
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            present(alert, animated: true)
        } else {
            present(LoginViewController(), animated: true)
        }
    }

    private func showAudioQualitySheet() {
        let actionSheet = UIAlertController(title: "Audio Quality", message: "Select streaming & download bitrate.", preferredStyle: .actionSheet)
        actionSheet.addAction(UIAlertAction(title: "Very High (256 kbps AAC)", style: .default) { _ in
            AudioSettingsManager.shared.audioQuality = "High"
            self.tableView.reloadData()
        })
        actionSheet.addAction(UIAlertAction(title: "Normal (128 kbps)", style: .default) { _ in
            AudioSettingsManager.shared.audioQuality = "Normal"
            self.tableView.reloadData()
        })
        actionSheet.addAction(UIAlertAction(title: "Data Saver (48 kbps)", style: .default) { _ in
            AudioSettingsManager.shared.audioQuality = "Low"
            self.tableView.reloadData()
        })
        actionSheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        present(actionSheet, animated: true)
    }

    private func showAppearanceSheet() {
        let sheet = UIAlertController(title: "Appearance", message: nil, preferredStyle: .actionSheet)
        let options = [("System Default", 0), ("Dark", 1), ("Light", 2)]
        for (label, value) in options {
            sheet.addAction(UIAlertAction(title: label, style: .default) { _ in
                AudioSettingsManager.shared.appearanceMode = value
                self.tableView.reloadData()
            })
        }
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        present(sheet, animated: true)
    }

    private func confirmClearHistory() {
        let alert = UIAlertController(title: "Clear Listening History?", message: "This resets Recently Played and Your Wrapped stats.", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Clear", style: .destructive) { _ in
            LibraryStore.shared.clearListeningHistory()
            self.tableView.reloadData()
        })
        present(alert, animated: true)
    }

    private func clearCache() {
        URLCache.shared.removeAllCachedResponses()
        ImageLoader.shared.clearCache()
        SongContextMenu.showToast("Cache cleared", in: self)
    }

    private func showDownloadFormatSheet() {
        let current = AudioSettingsManager.shared.downloadFormatPreference
        let sheet = UIAlertController(
            title: "Download Format",
            message: "Choose a default format or ask every time you download.",
            preferredStyle: .actionSheet
        )
        let options: [(String, String)] = [
            ("Always Ask", "Always Ask"),
            ("M4A (AAC — Fast & Compact)", "M4A"),
            ("FLAC (Lossless)", "FLAC"),
            ("WAV (Uncompressed PCM)", "WAV"),
            ("ALAC (Apple Lossless)", "ALAC")
        ]
        for (title, val) in options {
            let prefix = (current == val) ? "✓ " : ""
            sheet.addAction(UIAlertAction(title: "\(prefix)\(title)", style: .default) { _ in
                AudioSettingsManager.shared.downloadFormatPreference = val
                self.tableView.reloadData()
            })
        }
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        present(sheet, animated: true)
    }

    private func handleDownloadFolderTap() {
        let sheet = UIAlertController(
            title: "Download Folder",
            message: AudioSettingsManager.shared.customDownloadFolderName != nil
                ? "Currently exporting downloads to: \(AudioSettingsManager.shared.customDownloadFolderName!)"
                : "Choose a folder in Files to also save downloaded tracks.",
            preferredStyle: .actionSheet
        )
        sheet.addAction(UIAlertAction(title: "Choose Folder in Files...", style: .default) { _ in
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
            picker.delegate = self
            picker.allowsMultipleSelection = false
            self.present(picker, animated: true)
        })
        if AudioSettingsManager.shared.customDownloadFolderName != nil {
            sheet.addAction(UIAlertAction(title: "Reset to Freqa App Storage", style: .destructive) { _ in
                AudioSettingsManager.shared.clearCustomDownloadFolder()
                self.tableView.reloadData()
                SongContextMenu.showToast("Reset to default folder", in: self)
            })
        }
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        present(sheet, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let folderURL = urls.first else { return }
        AudioSettingsManager.shared.setCustomDownloadFolder(url: folderURL)
        tableView.reloadData()
        SongContextMenu.showToast("Download folder: \(folderURL.lastPathComponent)", in: self)
    }

    private func handleDiscordTap() {
        if DiscordRPCManager.shared.isConfigured {
            let sheet = UIAlertController(title: "Discord Rich Presence", message: "Your Discord profile is connected and displays \"Listening to Freqa\" while playing.", preferredStyle: .actionSheet)
            sheet.addAction(UIAlertAction(title: "Reconnect Discord Account", style: .default) { _ in
                let vc = DiscordLoginViewController()
                vc.modalPresentationStyle = .pageSheet
                self.present(vc, animated: true)
            })
            sheet.addAction(UIAlertAction(title: "Disconnect", style: .destructive) { _ in
                DiscordRPCManager.shared.userToken = nil
                self.tableView.reloadData()
                SongContextMenu.showToast("Discord disconnected", in: self)
            })
            sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            present(sheet, animated: true)
        } else {
            let vc = DiscordLoginViewController()
            vc.modalPresentationStyle = .pageSheet
            present(vc, animated: true)
        }
    }

    private func openDiscordServer() {
        guard let url = URL(string: Self.discordInviteURLString) else { return }
        UIApplication.shared.open(url)
    }

    private func presentCommunitySupportSheet(sourceIndexPath: IndexPath) {
        let sheet = UIAlertController(
            title: "Freqa Discord Support",
            message: "Open a private ticket in #suggestions or #support-and-bugs on the official Freqa Discord server.",
            preferredStyle: .actionSheet
        )
        sheet.addAction(UIAlertAction(title: "Join Freqa Discord", style: .default) { [weak self] _ in
            self?.openDiscordServer()
        })
        sheet.addAction(UIAlertAction(title: "Copy Invite Link", style: .default) { [weak self] _ in
            UIPasteboard.general.string = Self.discordInviteURLString
            if let self = self {
                SongContextMenu.showToast("Discord invite copied", in: self)
            }
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            let cell = tableView.cellForRow(at: sourceIndexPath)
            pop.sourceView = cell ?? view
            pop.sourceRect = cell?.bounds ?? CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        }
        present(sheet, animated: true)
    }
}
