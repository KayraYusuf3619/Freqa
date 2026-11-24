import UIKit
import WebKit

/// One-tap in-app Discord login that intercepts the authenticated session header
/// (supporting XHR, fetch Headers objects, and webpack modules) and verifies the account via /users/@me.
class DiscordLoginViewController: UIViewController, WKNavigationDelegate, WKScriptMessageHandler {
    private var webView: WKWebView!
    private let statusLabel = UILabel()
    private let closeButton = UIButton(type: .system)
    private var isVerifying = false
    private var hasSucceeded = false

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Connect Discord"
        view.backgroundColor = .systemBackground
        setupUI()
        loadDiscordApp()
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
        statusLabel.text = "Sign in to Discord to connect profile status"
        statusLabel.font = .systemFont(ofSize: 13, weight: .medium)
        statusLabel.textColor = .secondaryLabel
        topBar.addSubview(statusLabel)

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.userContentController.add(self, name: "discordToken")

        let hookJS = """
        (function() {
            var reported = {};
            function report(t) {
                if (!t || typeof t !== 'string') return;
                var clean = t.replace(/^"|"$/g, '').trim();
                if (clean.length > 35 && clean.indexOf('Bot ') !== 0 && clean.indexOf('Bearer ') !== 0 && !reported[clean]) {
                    reported[clean] = true;
                    window.webkit.messageHandlers.discordToken.postMessage(clean);
                }
            }
            var origSetHeader = XMLHttpRequest.prototype.setRequestHeader;
            XMLHttpRequest.prototype.setRequestHeader = function(header, value) {
                if (header && String(header).toLowerCase() === 'authorization') {
                    report(value);
                }
                return origSetHeader.apply(this, arguments);
            };
            var origFetch = window.fetch;
            if (origFetch) {
                window.fetch = function(input, init) {
                    try {
                        if (init && init.headers) {
                            if (typeof init.headers.get === 'function') {
                                report(init.headers.get('authorization') || init.headers.get('Authorization'));
                            } else if (Array.isArray(init.headers)) {
                                for (var i = 0; i < init.headers.length; i++) {
                                    if (String(init.headers[i][0]).toLowerCase() === 'authorization') {
                                        report(init.headers[i][1]);
                                    }
                                }
                            } else {
                                report(init.headers['Authorization'] || init.headers['authorization']);
                            }
                        }
                        if (input && input.headers && typeof input.headers.get === 'function') {
                            report(input.headers.get('authorization') || input.headers.get('Authorization'));
                        }
                    } catch(e) {}
                    return origFetch.apply(this, arguments);
                };
            }
            // Fallback: extract token from Discord webpack chunk if already logged in
            setInterval(function() {
                try {
                    if (window.webpackChunkdiscord_app) {
                        window.webpackChunkdiscord_app.push([[Math.random()], {}, function(req) {
                            for (var m in req.c) {
                                var exp = req.c[m] && req.c[m].exports;
                                if (exp && exp.default && typeof exp.default.getToken === 'function') {
                                    report(exp.default.getToken());
                                }
                                if (exp && typeof exp.getToken === 'function') {
                                    report(exp.getToken());
                                }
                            }
                        }]);
                    }
                } catch(e) {}
            }, 2000);
        })();
        """
        config.userContentController.addUserScript(WKUserScript(source: hookJS, injectionTime: .atDocumentStart, forMainFrameOnly: false))

        webView = WKWebView(frame: .zero, configuration: config)
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.navigationDelegate = self
        // Use Desktop Safari UA so Discord loads the full web client instead of prompting to open the native app
        webView.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Safari/605.1.15"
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

    private func loadDiscordApp() {
        if let url = URL(string: "https://discord.com/app") {
            webView.load(URLRequest(url: url))
        }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "discordToken",
              !hasSucceeded, !isVerifying,
              let token = message.body as? String,
              token.count > 35 else { return }

        isVerifying = true
        statusLabel.text = "Verifying Discord session..."

        DiscordRPCManager.shared.verifyToken(token) { [weak self] username in
            guard let self = self else { return }
            self.isVerifying = false
            guard let username = username else { return }

            self.hasSucceeded = true
            DiscordRPCManager.shared.connectedUsername = username
            DiscordRPCManager.shared.userToken = token

            if let song = HiddenPlayerManager.shared.currentSong, HiddenPlayerManager.shared.isPlaying {
                DiscordRPCManager.shared.updatePresence(
                    song: song,
                    isPlaying: true,
                    elapsed: HiddenPlayerManager.shared.currentTime,
                    duration: HiddenPlayerManager.shared.duration
                )
            }

            self.statusLabel.text = "Connected as @\(username) ✓"
            self.statusLabel.textColor = .spotifyGreen
            NotificationCenter.default.post(name: .audioSettingsChanged, object: nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                self.dismiss(animated: true)
            }
        }
    }

    @objc private func closeTapped() {
        dismiss(animated: true)
    }
}
