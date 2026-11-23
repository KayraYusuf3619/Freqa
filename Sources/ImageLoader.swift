import UIKit

/// Thread-safe, memory-cached image loader with cell-reuse safety.
final class ImageLoader {
    static let shared = ImageLoader()

    private let cache = NSCache<NSString, UIImage>()
    private var runningTasks: [ObjectIdentifier: URLSessionDataTask] = [:]
    private let lock = NSLock()

    private init() {
        cache.countLimit = 300
        cache.totalCostLimit = 60 * 1024 * 1024 // 60 MB
    }

    func normalizedThumbnailURL(from urlString: String?, size: Int) -> URL? {
        guard let urlString = urlString, !urlString.isEmpty else { return nil }
        if urlString.contains("googleusercontent.com") || urlString.contains("ggpht.com") {
            let base = urlString.components(separatedBy: "=").first ?? urlString
            return URL(string: "\(base)=w\(size)-h\(size)")
        }
        return URL(string: urlString)
    }

    func load(urlString: String?, size: Int = 300, into imageView: UIImageView, placeholder: UIImage? = nil) {
        let key = ObjectIdentifier(imageView)
        cancelLoad(for: imageView)

        guard let url = normalizedThumbnailURL(from: urlString, size: size) else {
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
            if let placeholder = placeholder {
                imageView.image = placeholder
            }
        }

        let task = URLSession.shared.dataTask(with: url) { [weak self, weak imageView] data, _, _ in
            guard let self = self else { return }
            self.lock.lock()
            self.runningTasks.removeValue(forKey: key)
            self.lock.unlock()

            guard let data = data, let image = UIImage(data: data) else { return }
            self.cache.setObject(image, forKey: cacheKey, cost: data.count)

            DispatchQueue.main.async {
                imageView?.image = image
            }
        }

        lock.lock()
        runningTasks[key] = task
        lock.unlock()
        task.resume()
    }

    func fetchImage(urlString: String?, size: Int = 600, completion: @escaping (UIImage?) -> Void) {
        guard let url = normalizedThumbnailURL(from: urlString, size: size) else {
            DispatchQueue.main.async { completion(nil) }
            return
        }
        let cacheKey = url.absoluteString as NSString
        if let cached = cache.object(forKey: cacheKey) {
            DispatchQueue.main.async { completion(cached) }
            return
        }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let data = data, let image = UIImage(data: data) else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            self?.cache.setObject(image, forKey: cacheKey, cost: data.count)
            DispatchQueue.main.async { completion(image) }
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
