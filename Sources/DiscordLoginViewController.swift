import UIKit
import WebKit

/// One-tap in-app Discord sign-in that automatically extracts the session token
/// and activates live "Listening to Freqa" Rich Presence on the user's profile.
class DiscordLoginViewController: UIViewController, WKNavigationDelegate, WKScriptMessageHandler {
    private var webView: WKWebView!
    private let statusLabel = UILabel()
    private let closeButton = UIButton(type: .system)
    private var hasCapturedToken = false

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Connect Discord"
        view.backgroundColor = .systemBackground
        setupUI()
        loadDiscordLogin()
    }

    private func setupUI() {
        let topBar = UIView()
        topBar.translatesAutoresizingMaskIntoConstraints = false
        topBar.backgroundColor = .secondarySystemBackground
        view.addSubview(topBar)

        closeButton.translatesAutoresizingMaskIntoConstraints = false
        closeButton.setTitle("Cancel", for: .normal)
        closeButton.titleLabel?.font = .systemFont(ofSize: 16, weight: .bold)
        closeButton.tintColor = .spotifyGreen
        closeButton.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        topBar.addSubview(closeButton)

        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.text = "Sign in to Discord to auto-connect"
        statusLabel.font = .systemFont(ofSize: 13, weight: .medium)
        statusLabel.textColor = .secondaryLabel
        topBar.addSubview(statusLabel)

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.userContentController.add(self, name: "discordToken")

        // Intercept Discord's own authenticated API request header or localStorage token after user signs in
        let hookJS = """
        (function() {
            function report(t) {
                if (!t || typeof t !== 'string') return;
                var clean = t.replace(/^"|"$/g, '').trim();
                if (clean.length > 30 && clean.indexOf('Bot ') !== 0 && clean.indexOf('Bearer ') !== 0) {
                    window.webkit.messageHandlers.discordToken.postMessage(clean);
                }
            }
            var origOpen = XMLHttpRequest.prototype.setRequestHeader;
            XMLHttpRequest.prototype.setRequestHeader = function(header, value) {
                if (header && header.toLowerCase() === 'authorization') {
                    report(value);
                }
                return origOpen.apply(this, arguments);
            };
            var origFetch = window.fetch;
            if (origFetch) {
                window.fetch = function(input, init) {
                    try {
                        if (init && init.headers) {
                            var auth = init.headers['Authorization'] || init.headers['authorization'];
                            if (auth) report(auth);
                        }
                    } catch(e) {}
                    return origFetch.apply(this, arguments);
                };
            }
            setInterval(function() {
                try {
                    var iframe = document.createElement('iframe');
                    iframe.style.display = 'none';
                    document.body.appendChild(iframe);
                    var ls = iframe.contentWindow.localStorage;
                    var tok = ls.getItem('token');
                    document.body.removeChild(iframe);
                    if (tok) report(tok);
                } catch(e) {}
            }, 1500);
        })();
        """
        config.userContentController.addUserScript(WKUserScript(source: hookJS, injectionTime: .atDocumentStart, forMainFrameOnly: false))

        webView = WKWebView(frame: .zero, configuration: config)
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.navigationDelegate = self
        webView.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1"
        view.addSubview(webView)

        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: safe.topAnchor),
            topBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            topBar.heightAnchor.constraint(equalToConstant: 48),

            statusLabel.leadingAnchor.constraint(equalTo: topBar.leadingAnchor, constant: 16),
            statusLabel.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            statusLabel.trailingAnchor.constraint(lessThanOrEqualTo: closeButton.leadingAnchor, constant: -10),

            closeButton.trailingAnchor.constraint(equalTo: topBar.trailingAnchor, constant: -16),
            closeButton.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),

            webView.topAnchor.constraint(equalTo: topBar.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    private func loadDiscordLogin() {
        if let url = URL(string: "https://discord.com/login") {
            webView.load(URLRequest(url: url))
        }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "discordToken",
              !hasCapturedToken,
              let token = message.body as? String,
              token.count > 30 else { return }

        hasCapturedToken = true
        DiscordRPCManager.shared.userToken = token
        if let song = HiddenPlayerManager.shared.currentSong, HiddenPlayerManager.shared.isPlaying {
            DiscordRPCManager.shared.updatePresence(
                song: song,
                isPlaying: true,
                elapsed: HiddenPlayerManager.shared.currentTime,
                duration: HiddenPlayerManager.shared.duration
            )
        }

        DispatchQueue.main.async { [weak self] in
            self?.statusLabel.text = "Connected! Profile status active ✓"
            self?.statusLabel.textColor = .spotifyGreen
            NotificationCenter.default.post(name: .audioSettingsChanged, object: nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                self?.dismiss(animated: true)
            }
        }
    }

    @objc private func closeTapped() {
        dismiss(animated: true)
    }
}
