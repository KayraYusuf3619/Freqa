import UIKit
import WebKit

class LoginViewController: UIViewController, WKNavigationDelegate {
    private var webView: WKWebView!
    private let statusLabel = UILabel()
    private let closeButton = UIButton(type: .system)

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Sign In to YouTube Music"
        view.backgroundColor = .systemBackground
        setupUI()
        loadLoginPage()
    }

    private func setupUI() {
        let topBar = UIView()
        topBar.translatesAutoresizingMaskIntoConstraints = false
        topBar.backgroundColor = .secondarySystemBackground
        view.addSubview(topBar)

        closeButton.translatesAutoresizingMaskIntoConstraints = false
        closeButton.setTitle("Done", for: .normal)
        closeButton.titleLabel?.font = .systemFont(ofSize: 16, weight: .bold)
        closeButton.tintColor = .spotifyGreen
        closeButton.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        topBar.addSubview(closeButton)

        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.text = "Sign in to sync playlists"
        statusLabel.font = .systemFont(ofSize: 14, weight: .medium)
        statusLabel.textColor = .secondaryLabel
        topBar.addSubview(statusLabel)

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        webView = WKWebView(frame: .zero, configuration: config)
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.navigationDelegate = self
        webView.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1"
        view.addSubview(webView)

        let safeArea = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: safeArea.topAnchor),
            topBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            topBar.heightAnchor.constraint(equalToConstant: 48),

            statusLabel.leadingAnchor.constraint(equalTo: topBar.leadingAnchor, constant: 16),
            statusLabel.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),

            closeButton.trailingAnchor.constraint(equalTo: topBar.trailingAnchor, constant: -16),
            closeButton.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),

            webView.topAnchor.constraint(equalTo: topBar.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    private func loadLoginPage() {
        if let url = URL(string: "https://accounts.google.com/ServiceLogin?service=youtube&uilel=3&passive=true&continue=https%3A%2F%2Fmusic.youtube.com%2F") {
            webView.load(URLRequest(url: url))
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        extractCookies { [weak self] success in
            if success, webView.url?.host?.contains("music.youtube.com") == true {
                DispatchQueue.main.async {
                    self?.statusLabel.text = "Connected! Syncing..."
                    self?.statusLabel.textColor = .spotifyGreen
                    NotificationCenter.default.post(name: .youTubeLoginSuccess, object: nil)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                        self?.dismiss(animated: true)
                    }
                }
            }
        }
    }

    private func extractCookies(completion: @escaping (Bool) -> Void) {
        WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
            let ytCookies = cookies.filter { $0.domain.contains("youtube.com") }
            guard !ytCookies.isEmpty else {
                completion(false)
                return
            }

            var sapisidValue: String?
            var cookiePairs: [String] = []

            for cookie in ytCookies {
                cookiePairs.append("\(cookie.name)=\(cookie.value)")
                if cookie.name == "SAPISID" || cookie.name == "__Secure-3PAPISID" {
                    sapisidValue = cookie.value
                }
            }

            if let sapisid = sapisidValue {
                let cookieHeader = cookiePairs.joined(separator: "; ")
                UserDefaults.standard.set(cookieHeader, forKey: "YTCookies")
                UserDefaults.standard.set(sapisid, forKey: "SAPISID")
                completion(true)
            } else {
                completion(false)
            }
        }
    }

    @objc private func closeTapped() {
        extractCookies { [weak self] _ in
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .youTubeLoginSuccess, object: nil)
                self?.dismiss(animated: true)
            }
        }
    }
}
