import UIKit

/// Thread-safe, memory-cached image loader with offline saved artwork support,
/// automatic YouTube thumbnail fallback & cell-reuse safety.
final class ImageLoader {
    static let shared = ImageLoader()

    private let cache = NSCache<NSString, UIImage>()
    private var runningTasks: [ObjectIdentifier: URLSessionDataTask] = [:]
    private let lock = NSLock()
    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.requestCachePolicy = .returnCacheDataElseLoad
        cfg.timeoutIntervalForRequest = 12
        return URLSession(configuration: cfg)
    }()

    private init() {
        cache.countLimit = 400
        cache.totalCostLimit = 80 * 1024 * 1024
    }

    func normalizedThumbnailURL(from urlString: String?, size: Int) -> URL? {
        guard var raw = urlString?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        if raw.hasPrefix("//") {
            raw = "https:" + raw
        }
        if raw.contains("googleusercontent.com") || raw.contains("ggpht.com") {
            let base = raw.components(separatedBy: "=").first ?? raw
            return URL(string: "\(base)=w\(size)-h\(size)-l90-rj")
        }
        return URL(string: raw)
    }

    func load(song: Song, size: Int = 300, into imageView: UIImageView, placeholder: UIImage? = nil) {
        cancelLoad(for: imageView)
        // 1. Instant offline artwork if downloaded
        if let offlineImg = DownloadManager.shared.localArtworkImage(for: song.id) {
            DispatchQueue.main.async {
                imageView.image = offlineImg
            }
            return
        }
        let primary = normalizedThumbnailURL(from: song.coverUrl, size: size)
        let fallback = song.fallbackThumbnailUrl.flatMap { URL(string: $0) }
        loadURL(primary ?? fallback, fallbackURL: primary != nil ? fallback : nil, into: imageView, placeholder: placeholder)
    }

    func load(urlString: String?, fallbackUrlString: String? = nil, size: Int = 300, into imageView: UIImageView, placeholder: UIImage? = nil) {
        let primary = normalizedThumbnailURL(from: urlString, size: size)
        let fallback = normalizedThumbnailURL(from: fallbackUrlString, size: size)
        loadURL(primary ?? fallback, fallbackURL: primary != nil ? fallback : nil, into: imageView, placeholder: placeholder)
    }

    /// Center-crops non-square images (e.g. YouTube 4:3 hqdefault with black bars) into a clean 1:1 square.
    private func squareCroppedImage(_ image: UIImage, from url: URL) -> UIImage {
        guard let cgImage = image.cgImage else { return image }
        let w = CGFloat(cgImage.width)
        let h = CGFloat(cgImage.height)
        guard w > 1, h > 1 else { return image }

        // If already square (within 2%), keep as-is
        if abs(w - h) / max(w, h) <= 0.02 {
            return image
        }

        // For YouTube 4:3 hqdefault (480x360), trim the top/bottom black letterbox bars (~12.5% each) first
        var cropW = w
        var cropH = h
        if url.absoluteString.contains("ytimg.com") && w > h {
            cropH = h * 0.75
            cropW = cropH
        } else {
            let side = min(w, h)
            cropW = side
            cropH = side
        }

        let originX = max(0, (w - cropW) / 2.0)
        let originY = max(0, (h - cropH) / 2.0)
        let cropRect = CGRect(x: originX, y: originY, width: cropW, height: cropH).integral
        guard let cropped = cgImage.cropping(to: cropRect) else { return image }
        return UIImage(cgImage: cropped, scale: image.scale, orientation: image.imageOrientation)
    }

    private func loadURL(_ url: URL?, fallbackURL: URL?, into imageView: UIImageView, placeholder: UIImage?) {
        let key = ObjectIdentifier(imageView)
        cancelLoad(for: imageView)

        guard let url = url else {
            DispatchQueue.main.async {
                imageView.image = placeholder
            }
            return
        }

        let cacheKey = url.absoluteString as NSString
        if let cached = cache.object(forKey: cacheKey) {
            DispatchQueue.main.async {
                imageView.image = cached
            }
            return
        }

        DispatchQueue.main.async {
            imageView.image = placeholder
        }

        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")

        let task = session.dataTask(with: request) { [weak self, weak imageView] data, response, error in
            guard let self = self else { return }
            self.lock.lock()
            self.runningTasks.removeValue(forKey: key)
            self.lock.unlock()

            let httpOK = (response as? HTTPURLResponse)?.statusCode ?? 200 < 400
            if error == nil, httpOK, let data = data, let rawImage = UIImage(data: data), rawImage.size.width > 1 {
                let image = self.squareCroppedImage(rawImage, from: url)
                self.cache.setObject(image, forKey: cacheKey, cost: data.count)
                DispatchQueue.main.async {
                    imageView?.image = image
                }
            } else if let fb = fallbackURL, fb != url, let iv = imageView {
                self.loadURL(fb, fallbackURL: nil, into: iv, placeholder: placeholder)
            }
        }

        lock.lock()
        runningTasks[key] = task
        lock.unlock()
        task.resume()
    }

    func fetchImage(song: Song, size: Int = 600, completion: @escaping (UIImage?) -> Void) {
        if let offlineImg = DownloadManager.shared.localArtworkImage(for: song.id) {
            DispatchQueue.main.async { completion(offlineImg) }
            return
        }
        let primary = normalizedThumbnailURL(from: song.coverUrl, size: size)
        let fallback = song.fallbackThumbnailUrl.flatMap { URL(string: $0) }
        fetchURL(primary ?? fallback, fallbackURL: primary != nil ? fallback : nil, completion: completion)
    }

    func fetchImage(urlString: String?, size: Int = 600, completion: @escaping (UIImage?) -> Void) {
        let primary = normalizedThumbnailURL(from: urlString, size: size)
        fetchURL(primary, fallbackURL: nil, completion: completion)
    }

    private func fetchURL(_ url: URL?, fallbackURL: URL?, completion: @escaping (UIImage?) -> Void) {
        guard let url = url else {
            DispatchQueue.main.async { completion(nil) }
            return
        }
        let cacheKey = url.absoluteString as NSString
        if let cached = cache.object(forKey: cacheKey) {
            DispatchQueue.main.async { completion(cached) }
            return
        }

        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")

        session.dataTask(with: request) { [weak self] data, response, error in
            let httpOK = (response as? HTTPURLResponse)?.statusCode ?? 200 < 400
            if error == nil, httpOK, let data = data, let rawImage = UIImage(data: data), rawImage.size.width > 1 {
                let image = self?.squareCroppedImage(rawImage, from: url) ?? rawImage
                self?.cache.setObject(image, forKey: cacheKey, cost: data.count)
                DispatchQueue.main.async { completion(image) }
            } else if let fb = fallbackURL, fb != url {
                self?.fetchURL(fb, fallbackURL: nil, completion: completion)
            } else {
                DispatchQueue.main.async { completion(nil) }
            }
        }.resume()
    }

    func cancelLoad(for imageView: UIImageView) {
        let key = ObjectIdentifier(imageView)
        lock.lock()
        runningTasks[key]?.cancel()
        runningTasks.removeValue(forKey: key)
        lock.unlock()
    }

    func clearCache() {
        cache.removeAllObjects()
    }
}

extension UIColor {
    convenience init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: UInt64
        switch cleaned.count {
        case 6:
            (r, g, b) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            (r, g, b) = (29, 185, 84)
        }
        self.init(red: CGFloat(r) / 255.0, green: CGFloat(g) / 255.0, blue: CGFloat(b) / 255.0, alpha: 1.0)
    }

    static let spotifyGreen = UIColor(hex: "1DB954")
}
