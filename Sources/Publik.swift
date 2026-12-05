import Foundation
import UIKit
import WebKit

/// Protocol for presenting the Sign in with publik gate screens.
protocol PublikGateUI: Sendable {
    func show(_ screen: Publik.Screen) async -> String?
    func open(_ url: URL)
}

/// UI with an in-app WKWebView sheet: shows `embedURL` inside the app without opening Safari.
protocol PublikSignInUI: PublikGateUI {
    func signIn(_ embedURL: URL) async -> String
}
extension PublikSignInUI {
    func open(_ url: URL) {}
}

enum Publik {
    static let appSlug = "freqa"
    static let appVersion = "3.4.0"
    /// Freqa calls no AI model; it signs in with publik and counts usage.
    static let usesAI = false
    static let origin = ProcessInfo.processInfo.environment["PUBLIK_ORIGIN"] ?? "https://publikhq.com"
    static let defaultBaseURL = "\(origin)/api/v1"

    struct Credential: Codable {
        var key: String
        var base_url: String
        var install_id: String
        var claim_url: String?
        var embed_url: String?
        var choice: String?
    }

    struct Wallet: Sendable {
        var claimed: Bool
        var claimURL: String?
        var embedURL: String?
        var handle: String?
        var planKind: String
        var planLabel: String?
        var balanceMicros: Int
        var topUpURL: String
    }

    struct Screen: Sendable {
        let id: String
        let title: String
        let body: String
        let note: String?
        let buttons: [(action: String, label: String)]
    }

    struct PublikError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// Reads PUBLIK_APP_TOKEN from environment, else Resources/publik-app-token.txt in the app bundle.
    static var appToken: String {
        if let env = ProcessInfo.processInfo.environment["PUBLIK_APP_TOKEN"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !env.isEmpty {
            return env
        }
        let beside = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("publik-app-token.txt")
        guard let url = Bundle.main.url(forResource: "publik-app-token", withExtension: "txt") ?? beside,
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return ""
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    #if arch(arm64)
    static let arch: String? = "arm64"
    #elseif arch(x86_64)
    static let arch: String? = "x64"
    #else
    static let arch: String? = nil
    #endif

    /// Application Support/publik: shared across publik apps; never uses UserDefaults.
    static var publikDir: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("publik", isDirectory: true)
    }

    static var credentialURL: URL {
        publikDir.appendingPathComponent("apps/\(appSlug).json")
    }

    static func readCredential() -> Credential? {
        guard let data = try? Data(contentsOf: credentialURL),
              let c = try? JSONDecoder().decode(Credential.self, from: data),
              c.key.hasPrefix("pk_") else {
            return nil
        }
        return c
    }

    private static func write(_ c: Credential?) throws {
        try FileManager.default.createDirectory(at: credentialURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try (c.map { try JSONEncoder().encode($0) } ?? Data("{}".utf8)).write(to: credentialURL, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: credentialURL.path)
    }

    static func setChoice(_ choice: String?) {
        if var c = readCredential() {
            c.choice = choice
            try? write(c)
        }
    }

    private static func request(
        _ method: String,
        _ url: String,
        body: [String: Any]? = nil,
        key: String? = nil,
        timeout: TimeInterval = 20
    ) async throws -> (Int, [String: Any]) {
        guard let targetURL = URL(string: url) else {
            throw PublikError(message: "Invalid publik URL.")
        }
        var req = URLRequest(url: targetURL, timeoutInterval: timeout)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        if let key {
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await URLSession.shared.data(for: req)
        return ((response as? HTTPURLResponse)?.statusCode ?? 0, (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:])
    }

    /// POST /api/v1/installs: provision or load this device's publik install key.
    static func provision() async throws -> Credential {
        let token = appToken
        guard token.hasPrefix("pat_") else {
            throw PublikError(message: "This build has no publik app token. Ask the developer for a new build.")
        }
        let prior = readCredential()
        var installID = prior?.install_id ?? UUID().uuidString.lowercased()
        let deviceName = await MainActor.run { String(UIDevice.current.name.prefix(120)) }

        for _ in 0..<2 {
            var fields: [String: Any] = [
                "app_token": token,
                "app_slug": appSlug,
                "app_version": appVersion,
                "os": "ios",
                "install_id": installID,
                "device_name": deviceName,
                "disclosure_version": 1,
                "dialects": ["chat_completions"]
            ]
            if let arch {
                fields["arch"] = arch
            }
            let (status, body) = try await request("POST", "\(origin)/api/v1/installs", body: fields)
            let error = body["error"] as? [String: Any]
            if status == 200 || status == 201,
               let key = (body["key"] as? String) ?? (status == 200 ? prior?.key : nil) {
                let cred = Credential(
                    key: key,
                    base_url: body["base_url"] as? String ?? defaultBaseURL,
                    install_id: body["install_id"] as? String ?? installID,
                    claim_url: body["claim_url"] as? String,
                    embed_url: body["embed_url"] as? String,
                    choice: prior?.choice
                )
                try write(cred)
                return cred
            }
            if status == 200 || (error?["type"] as? String == "install_revoked") {
                installID = UUID().uuidString.lowercased()
                continue
            }
            throw PublikError(message: error?["message"] as? String ?? "publik could not set up this device (\(status)).")
        }
        throw PublikError(message: "publik could not set up this device.")
    }

    /// GET /api/v1/wallet
    static func readWallet(_ key: String) async throws -> (Int, Wallet?, String?) {
        let (status, b) = try await request("GET", "\(origin)/api/v1/wallet", key: key, timeout: 15)
        guard status == 200, let state = b["claim_state"] as? String else {
            return (status, nil, (b["error"] as? [String: Any])?["message"] as? String)
        }
        let plan = b["plan"] as? [String: Any]
        let wallet = Wallet(
            claimed: state == "claimed",
            claimURL: b["claim_url"] as? String,
            embedURL: b["embed_url"] as? String,
            handle: (b["account"] as? [String: Any])?["handle"] as? String,
            planKind: plan?["kind"] as? String ?? "none",
            planLabel: plan?["label"] as? String,
            balanceMicros: b["balance_micros"] as? Int ?? 0,
            topUpURL: b["top_up_url"] as? String ?? "\(origin)/wallet"
        )
        return (status, wallet, nil)
    }

    static func gateScreen(_ id: String, _ w: Wallet? = nil, note: String? = nil, message: String? = nil, browser: Bool = false) -> Screen {
        if id == "unreachable" {
            return Screen(
                id: id,
                title: "Sign in with publik",
                body: message ?? "publik is not reachable. Check your connection.",
                note: note,
                buttons: [("retry", "Retry")]
            )
        }
        let body = browser
            ? "This app uses your publik account. Tap Sign in with publik, then sign in in your browser."
            : "This app uses your publik account. Tap Sign in with publik and sign in here. No browser opens."
        return Screen(
            id: "sign_in",
            title: "Sign in with publik",
            body: body,
            note: note,
            buttons: [("sign_in", "Sign in with publik")]
        )
    }

    private static func ask(
        _ ui: PublikGateUI,
        _ screen: Screen,
        key: String = "",
        until: (@Sendable (Wallet) -> Bool)? = nil
    ) async -> String {
        await withTaskGroup(of: String?.self) { group in
            group.addTask { await ui.show(screen) }
            if let until {
                group.addTask {
                    for _ in 0..<200 {
                        try? await Task.sleep(nanoseconds: 3_000_000_000)
                        if Task.isCancelled { return nil }
                        if let w = try? await readWallet(key).1, until(w) { return "done" }
                    }
                    return "timeout"
                }
            }
            defer { group.cancelAll() }
            for await result in group {
                if let result { return result }
            }
            return "retry"
        }
    }

    /// Start-up sign-in gate. Blocks until signed in, starts usage counting, then returns.
    @discardableResult
    static func ensureSignedIn(_ ui: PublikGateUI) async -> (key: String, wallet: Wallet, choice: String?) {
        var signNote: String?
        var signPoll = true
        let signedIn: @Sendable (Wallet) -> Bool = { $0.claimed }

        while true {
            let envKey = ProcessInfo.processInfo.environment["PUBLIK_API_KEY"].flatMap { $0.isEmpty ? nil : $0 }
            let cred: Credential
            let status: Int
            let wallet: Wallet?
            let message: String?
            do {
                if let envKey {
                    cred = Credential(key: envKey, base_url: defaultBaseURL, install_id: "")
                } else if let saved = readCredential() {
                    cred = saved
                } else {
                    cred = try await provision()
                }
                (status, wallet, message) = try await readWallet(cred.key)
            } catch {
                _ = await ask(ui, gateScreen("unreachable", message: error is URLError ? nil : error.localizedDescription))
                continue
            }

            if status == 401 && envKey == nil {
                try? write(nil)
                continue
            }
            guard let w = wallet else {
                _ = await ask(ui, gateScreen("unreachable", message: message))
                continue
            }

            if !w.claimed {
                let web = ui as? any PublikSignInUI
                let claim = w.claimURL ?? cred.claim_url
                let action = await ask(
                    ui,
                    gateScreen("sign_in", w, note: signNote, browser: web == nil),
                    key: cred.key,
                    until: web == nil && signPoll ? signedIn : nil
                )
                let embed = URL(string: w.embedURL ?? cred.embed_url ?? claim?.replacingOccurrences(of: "/claim/", with: "/embed/claim/") ?? "")
                if action == "sign_in", let web {
                    if let embed {
                        _ = await web.signIn(embed)
                    }
                } else if action == "sign_in", let url = URL(string: claim ?? "\(origin)/wallet") {
                    ui.open(url)
                    signNote = "Waiting for you to sign in in your browser."
                    signPoll = true
                }
                if action == "timeout" {
                    signNote = "No sign-in after 10 minutes. Tap Sign in with publik to try again."
                    signPoll = false
                }
                continue
            }

            let choice = usesAI ? readCredential()?.choice : nil
            startTelemetry()
            return (cred.key, w, choice)
        }
    }

    // MARK: - Usage Counting (/api/v1/telemetry)

    private static let telemetryLock = NSLock()
    private static var telemetryStarted = false

    private static func usageOff() -> Bool {
        let env = ProcessInfo.processInfo.environment
        let dnt = (env["DO_NOT_TRACK"] ?? "").trimmingCharacters(in: .whitespaces).lowercased()
        if !["", "0", "false"].contains(dnt) ||
            ["0", "false", "off"].contains((env["PUBLIK_TELEMETRY"] ?? "").trimmingCharacters(in: .whitespaces).lowercased()) {
            return true
        }
        guard let data = try? Data(contentsOf: publikDir.appendingPathComponent("consent.json")),
              let consent = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return false
        }
        return consent["usage"] as? Bool == false
    }

    private static let telemetryInstallID: String = {
        let file = publikDir.appendingPathComponent("telemetry.json")
        func saved() -> String? {
            guard let data = try? Data(contentsOf: file),
                  let id = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["install_id"] as? String,
                  let uuid = UUID(uuidString: id),
                  id.count == 36,
                  Array(id)[14] == "4" else {
                return nil
            }
            return uuid.uuidString.lowercased()
        }
        if let id = saved() { return id }
        let fresh = UUID().uuidString.lowercased()
        try? FileManager.default.createDirectory(at: publikDir, withIntermediateDirectories: true)
        let created = ISO8601DateFormatter().string(from: Date())
        let text = Data("{\"install_id\":\"\(fresh)\",\"created_at\":\"\(created)\"}\n".utf8)
        let fd = open(file.path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
        guard fd >= 0 else { return saved() ?? fresh }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        handle.write(text)
        try? handle.close()
        return fresh
    }()

    private static func sendEvent(_ event: String) async {
        let env = ProcessInfo.processInfo.environment
        func say(_ result: String) {
            if env["PUBLIK_TELEMETRY_DEBUG"] == "1" {
                FileHandle.standardError.write(Data("publik-telemetry: \(event) -> \(result)\n".utf8))
            }
        }
        if usageOff() {
            say("off (opt-out)")
            return
        }
        let key = env["PUBLIK_API_KEY"] ?? readCredential()?.key
        var body: [String: Any] = [
            "v": 1,
            "app": appSlug,
            "install_id": telemetryInstallID,
            "event": event,
            "app_version": appVersion.hasPrefix("v") ? String(appVersion.dropFirst()) : appVersion,
            "os": "ios"
        ]
        if let arch {
            body["arch"] = arch
        }
        do {
            let code = try await request(
                "POST",
                env["PUBLIK_TELEMETRY_URL"] ?? "\(origin)/api/v1/telemetry",
                body: body,
                key: key?.hasPrefix("pk_") == true ? key : nil,
                timeout: 5
            ).0
            say(String(code))
        } catch {
            say((error as? URLError).map { "\($0.code.rawValue)" } ?? "error")
        }
    }

    static func startTelemetry() {
        telemetryLock.lock()
        let already = telemetryStarted
        telemetryStarted = true
        telemetryLock.unlock()
        if already { return }

        let s = Double(ProcessInfo.processInfo.environment["PUBLIK_TELEMETRY_INTERVAL_SECONDS"] ?? "") ?? 0
        let interval = (1...86_400).contains(s) ? s : 1_800
        Task.detached(priority: .background) {
            await sendEvent("app_opened")
            while true {
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
                await sendEvent("active_session")
            }
        }
    }
}

// MARK: - Studio Obsidian UIKit Sign in with publik Gate

@MainActor
final class PublikGateViewController: UIViewController, PublikSignInUI {
    var onSignedIn: (() -> Void)?

    private let cardView = UIView()
    private let brandStack = UIStackView()
    private let titleLabel = UILabel()
    private let bodyLabel = UILabel()
    private let noteLabel = UILabel()
    private let buttonsStack = UIStackView()
    private let spinner = UIActivityIndicatorView(style: .medium)

    private var hasStartedGate = false
    private var pickContinuation: CheckedContinuation<String?, Never>?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = FreqaTheme.canvas
        setupUI()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !hasStartedGate else { return }
        hasStartedGate = true
        Task { @MainActor [weak self] in
            guard let self = self else { return }
            _ = await Publik.ensureSignedIn(self)
            self.onSignedIn?()
        }
    }

    private func setupUI() {
        let avatar = FreqaArtworkFactory.brandAvatarView(size: 56)
        let appLabel = UILabel()
        appLabel.text = "Freqa"
        appLabel.font = FreqaType.display(26)
        appLabel.textColor = FreqaTheme.textPrimary

        brandStack.axis = .vertical
        brandStack.alignment = .center
        brandStack.spacing = 10
        brandStack.addArrangedSubview(avatar)
        brandStack.addArrangedSubview(appLabel)

        cardView.translatesAutoresizingMaskIntoConstraints = false
        cardView.backgroundColor = FreqaTheme.surface
        cardView.layer.cornerRadius = 22
        cardView.layer.cornerCurve = .continuous
        cardView.layer.borderWidth = 0.5
        cardView.layer.borderColor = FreqaTheme.hairline.cgColor
        view.addSubview(cardView)

        titleLabel.font = FreqaType.sectionTitle(21)
        titleLabel.textColor = FreqaTheme.textPrimary
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 0
        titleLabel.text = "Sign in with publik"

        bodyLabel.font = FreqaType.subtitle(14.5)
        bodyLabel.textColor = FreqaTheme.textSecondary
        bodyLabel.textAlignment = .center
        bodyLabel.numberOfLines = 0
        bodyLabel.text = "Checking your publik account..."

        noteLabel.font = FreqaType.caption(12.5)
        noteLabel.textColor = FreqaTheme.warning
        noteLabel.textAlignment = .center
        noteLabel.numberOfLines = 0
        noteLabel.isHidden = true

        spinner.color = FreqaTheme.accent
        spinner.startAnimating()

        buttonsStack.axis = .vertical
        buttonsStack.spacing = 10
        buttonsStack.alignment = .fill
        buttonsStack.isHidden = true

        let contentStack = UIStackView(arrangedSubviews: [brandStack, titleLabel, bodyLabel, noteLabel, spinner, buttonsStack])
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        contentStack.axis = .vertical
        contentStack.spacing = 14
        contentStack.alignment = .fill
        contentStack.setCustomSpacing(22, after: brandStack)
        contentStack.setCustomSpacing(18, after: noteLabel)
        cardView.addSubview(contentStack)

        NSLayoutConstraint.activate([
            cardView.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerYAnchor),
            cardView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            cardView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),

            contentStack.topAnchor.constraint(equalTo: cardView.topAnchor, constant: 28),
            contentStack.bottomAnchor.constraint(equalTo: cardView.bottomAnchor, constant: -26),
            contentStack.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: 22),
            contentStack.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -22)
        ])
    }

    func show(_ screen: Publik.Screen) async -> String? {
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                pickContinuation?.resume(returning: nil)
                pickContinuation = continuation
                render(screen)
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.finishPick(nil)
            }
        }
    }

    private func render(_ screen: Publik.Screen) {
        spinner.stopAnimating()
        spinner.isHidden = true
        titleLabel.text = screen.title
        bodyLabel.text = screen.body
        if let note = screen.note, !note.isEmpty {
            noteLabel.text = note
            noteLabel.isHidden = false
        } else {
            noteLabel.text = nil
            noteLabel.isHidden = true
        }

        buttonsStack.arrangedSubviews.forEach {
            buttonsStack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }

        for (idx, item) in screen.buttons.enumerated() {
            let button = UIButton(type: .system)
            button.setTitle(item.label, for: .normal)
            button.titleLabel?.font = FreqaType.cardTitle(15.5)
            button.layer.cornerRadius = 24
            button.layer.cornerCurve = .continuous
            button.heightAnchor.constraint(equalToConstant: 48).isActive = true
            if idx == 0 {
                button.backgroundColor = FreqaTheme.accent
                button.setTitleColor(.black, for: .normal)
            } else {
                button.backgroundColor = FreqaTheme.surfaceElevated
                button.setTitleColor(FreqaTheme.textPrimary, for: .normal)
            }
            let actionId = item.action
            button.addAction(UIAction { [weak self] _ in
                FreqaHaptics.light()
                self?.finishPick(actionId)
            }, for: .touchUpInside)
            buttonsStack.addArrangedSubview(button)
        }
        buttonsStack.isHidden = screen.buttons.isEmpty
    }

    private func finishPick(_ action: String?) {
        let cont = pickContinuation
        pickContinuation = nil
        if action == nil {
            buttonsStack.isHidden = true
            spinner.isHidden = false
            spinner.startAnimating()
        }
        cont?.resume(returning: action)
    }

    func signIn(_ embedURL: URL) async -> String {
        await withCheckedContinuation { continuation in
            let webVC = PublikSignInWebViewController(url: embedURL) { result in
                continuation.resume(returning: result)
            }
            let nav = UINavigationController(rootViewController: webVC)
            nav.modalPresentationStyle = .pageSheet
            nav.presentationController?.delegate = webVC
            present(nav, animated: true)
        }
    }
}

@MainActor
private final class PublikSignInWebViewController: UIViewController, WKNavigationDelegate, WKUIDelegate, UIAdaptivePresentationControllerDelegate {
    private let targetURL: URL
    private let onComplete: (String) -> Void
    private var webView: WKWebView!
    private var didFinishCallback = false
    private var reachedDone = false

    init(url: URL, onComplete: @escaping (String) -> Void) {
        self.targetURL = url
        self.onComplete = onComplete
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Sign in with publik"
        view.backgroundColor = FreqaTheme.canvas
        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(cancelTapped))

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        webView = WKWebView(frame: .zero, configuration: config)
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.navigationDelegate = self
        webView.uiDelegate = self
        view.addSubview(webView)

        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])

        webView.load(URLRequest(url: targetURL))
    }

    private func completeOnce(_ result: String, dismissModal: Bool) {
        guard !didFinishCallback else { return }
        didFinishCallback = true
        if dismissModal {
            dismiss(animated: true) {
                self.onComplete(result)
            }
        } else {
            onComplete(result)
        }
    }

    @objc private func cancelTapped() {
        completeOnce("closed", dismissModal: true)
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        completeOnce("closed", dismissModal: false)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let url = navigationAction.request.url
        if navigationAction.targetFrame?.isMainFrame == true, url?.path.hasPrefix("/embed/done") == true {
            reachedDone = true
        }
        let allowed = ["https", "http", "about", "blob", "data"].contains(url?.scheme ?? "")
        decisionHandler(allowed ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if reachedDone {
            completeOnce("done", dismissModal: true)
        }
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        return nil
    }
}
