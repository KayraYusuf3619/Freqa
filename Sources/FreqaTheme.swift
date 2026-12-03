import UIKit

// MARK: - Freqa v3.3 Unified Design System
// Inspired by the craft, elevation discipline, and dynamic color immersion of modern
// flagship music apps, tailored into Freqa's own studio-obsidian visual identity.

enum FreqaTheme {
    // MARK: Adaptive Surface Ladder (Encore-inspired Obsidian Dark + Crisp Editorial Light)
    static let canvas = UIColor { trait in
        trait.userInterfaceStyle == .dark ? UIColor(hex: "121212") : UIColor(hex: "F6F6F8")
    }

    static let surface = UIColor { trait in
        trait.userInterfaceStyle == .dark ? UIColor(hex: "181818") : UIColor(hex: "FFFFFF")
    }

    static let surfaceElevated = UIColor { trait in
        trait.userInterfaceStyle == .dark ? UIColor(hex: "242424") : UIColor(hex: "ECEEF2")
    }

    static let surfaceHighlight = UIColor { trait in
        trait.userInterfaceStyle == .dark ? UIColor(hex: "2E2E2E") : UIColor(hex: "DFE2E8")
    }

    static let surfaceCard = UIColor { trait in
        trait.userInterfaceStyle == .dark ? UIColor(hex: "1C1C1E") : UIColor(hex: "FFFFFF")
    }

    static let hairline = UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor.white.withAlphaComponent(0.08)
            : UIColor.black.withAlphaComponent(0.08)
    }

    static let separator = UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor.white.withAlphaComponent(0.06)
            : UIColor.black.withAlphaComponent(0.07)
    }

    // MARK: Typography Colors
    static let textPrimary = UIColor { trait in
        trait.userInterfaceStyle == .dark ? UIColor.white : UIColor(hex: "111113")
    }

    static let textSecondary = UIColor { trait in
        trait.userInterfaceStyle == .dark ? UIColor(hex: "A7A7A7") : UIColor(hex: "5E6068")
    }

    static let textTertiary = UIColor { trait in
        trait.userInterfaceStyle == .dark ? UIColor(hex: "6E6E73") : UIColor(hex: "8E9099")
    }

    // MARK: Brand Accents (Reserved strictly for active playback, CTAs, and confirmations)
    static let accent = UIColor { trait in
        trait.userInterfaceStyle == .dark ? UIColor(hex: "1ED760") : UIColor(hex: "169C46")
    }

    static let accentPressed = UIColor { trait in
        trait.userInterfaceStyle == .dark ? UIColor(hex: "19B851") : UIColor(hex: "127E38")
    }

    static let accentSoft = UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(hex: "1ED760").withAlphaComponent(0.16)
            : UIColor(hex: "169C46").withAlphaComponent(0.14)
    }

    static let danger = UIColor { trait in
        trait.userInterfaceStyle == .dark ? UIColor(hex: "F3727F") : UIColor(hex: "D93848")
    }

    static let warning = UIColor(hex: "F5A623")

    // MARK: Spacing & Radius Constants (4pt / 8pt grid)
    static let pageMargin: CGFloat = 16
    static let tileRadius: CGFloat = 6
    static let coverRadius: CGFloat = 8
    static let cardRadius: CGFloat = 16

    // MARK: Global UIKit Appearance Setup
    static func configureGlobalAppearance() {
        // Clean, borderless obsidian navigation bar
        let navAppearance = UINavigationBarAppearance()
        navAppearance.configureWithTransparentBackground()
        navAppearance.backgroundColor = canvas.withAlphaComponent(0.92)
        navAppearance.backgroundEffect = UIBlurEffect(style: .systemChromeMaterial)
        navAppearance.shadowColor = .clear
        navAppearance.titleTextAttributes = [
            .foregroundColor: textPrimary,
            .font: UIFont.systemFont(ofSize: 17, weight: .bold)
        ]
        navAppearance.largeTitleTextAttributes = [
            .foregroundColor: textPrimary,
            .font: UIFont.systemFont(ofSize: 28, weight: .heavy)
        ]

        let scrollEdgeAppearance = UINavigationBarAppearance()
        scrollEdgeAppearance.configureWithTransparentBackground()
        scrollEdgeAppearance.backgroundColor = .clear
        scrollEdgeAppearance.shadowColor = .clear
        scrollEdgeAppearance.titleTextAttributes = navAppearance.titleTextAttributes
        scrollEdgeAppearance.largeTitleTextAttributes = navAppearance.largeTitleTextAttributes

        let navProxy = UINavigationBar.appearance()
        navProxy.standardAppearance = navAppearance
        navProxy.compactAppearance = navAppearance
        navProxy.scrollEdgeAppearance = scrollEdgeAppearance
        navProxy.tintColor = textPrimary

        // Spotify-inspired restraint on Tab Bar: crisp white active icon, muted gray inactive
        let tabAppearance = UITabBarAppearance()
        tabAppearance.configureWithTransparentBackground()
        tabAppearance.backgroundColor = canvas.withAlphaComponent(0.94)
        tabAppearance.backgroundEffect = UIBlurEffect(style: .systemMaterial)
        tabAppearance.shadowColor = separator

        let normalAttrs: [NSAttributedString.Key: Any] = [
            .foregroundColor: textSecondary,
            .font: UIFont.systemFont(ofSize: 10.5, weight: .medium)
        ]
        let selectedAttrs: [NSAttributedString.Key: Any] = [
            .foregroundColor: textPrimary,
            .font: UIFont.systemFont(ofSize: 10.5, weight: .bold)
        ]

        for itemAppearance in [tabAppearance.stackedLayoutAppearance, tabAppearance.inlineLayoutAppearance, tabAppearance.compactInlineLayoutAppearance] {
            itemAppearance.normal.iconColor = textSecondary
            itemAppearance.normal.titleTextAttributes = normalAttrs
            itemAppearance.selected.iconColor = textPrimary
            itemAppearance.selected.titleTextAttributes = selectedAttrs
        }

        let tabProxy = UITabBar.appearance()
        tabProxy.standardAppearance = tabAppearance
        if #available(iOS 15.0, *) {
            tabProxy.scrollEdgeAppearance = tabAppearance
        }
        tabProxy.tintColor = textPrimary
        tabProxy.unselectedItemTintColor = textSecondary

        // Search bar polish
        let searchField = UITextField.appearance(whenContainedInInstancesOf: [UISearchBar.self])
        searchField.defaultTextAttributes = [
            .foregroundColor: textPrimary,
            .font: UIFont.systemFont(ofSize: 15, weight: .medium)
        ]
    }

    static func styleArtworkImageView(_ iv: UIImageView, radius: CGFloat = coverRadius) {
        iv.contentMode = .scaleAspectFill
        iv.layer.cornerRadius = radius
        iv.layer.cornerCurve = .continuous
        iv.clipsToBounds = true
        iv.backgroundColor = surfaceElevated
        iv.layer.borderWidth = 0.5
        iv.layer.borderColor = hairline.cgColor
    }

    static func configureTableView(_ tableView: UITableView, bottomInset: CGFloat = 104) {
        tableView.backgroundColor = .clear
        tableView.separatorStyle = .none
        tableView.showsVerticalScrollIndicator = false
        tableView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: bottomInset, right: 0)
        tableView.scrollIndicatorInsets = tableView.contentInset
    }
}

// MARK: - Typography Helpers

enum FreqaType {
    static func display(_ size: CGFloat = 28) -> UIFont {
        return .systemFont(ofSize: size, weight: .heavy)
    }

    static func sectionTitle(_ size: CGFloat = 21) -> UIFont {
        return .systemFont(ofSize: size, weight: .bold)
    }

    static func cardTitle(_ size: CGFloat = 14) -> UIFont {
        return .systemFont(ofSize: size, weight: .bold)
    }

    static func rowTitle(_ size: CGFloat = 15.5) -> UIFont {
        return .systemFont(ofSize: size, weight: .semibold)
    }

    static func subtitle(_ size: CGFloat = 12.5) -> UIFont {
        return .systemFont(ofSize: size, weight: .regular)
    }

    static func chip(_ size: CGFloat = 13) -> UIFont {
        return .systemFont(ofSize: size, weight: .semibold)
    }

    static func caption(_ size: CGFloat = 11) -> UIFont {
        return .systemFont(ofSize: size, weight: .semibold)
    }

    static func mono(_ size: CGFloat = 11.5, weight: UIFont.Weight = .semibold) -> UIFont {
        return .monospacedDigitSystemFont(ofSize: size, weight: weight)
    }

    static func trackedUppercase(_ text: String, size: CGFloat = 10.5, weight: UIFont.Weight = .bold, color: UIColor) -> NSAttributedString {
        return NSAttributedString(
            string: text.uppercased(),
            attributes: [
                .font: UIFont.systemFont(ofSize: size, weight: weight),
                .foregroundColor: color,
                .kern: 1.3
            ]
        )
    }
}

// MARK: - UIColor Extensions (Backward-compatible + HSB Utilities)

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
            (r, g, b) = (30, 215, 96)
        }
        self.init(red: CGFloat(r) / 255.0, green: CGFloat(g) / 255.0, blue: CGFloat(b) / 255.0, alpha: 1.0)
    }

    static var spotifyGreen: UIColor {
        return FreqaTheme.accent
    }

    func adjustedHSB(saturationRange: ClosedRange<CGFloat>, brightnessRange: ClosedRange<CGFloat>) -> UIColor {
        var h: CGFloat = 0
        var s: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        guard getHue(&h, saturation: &s, brightness: &b, alpha: &a) else { return self }
        let clampedS = min(max(s, saturationRange.lowerBound), saturationRange.upperBound)
        let clampedB = min(max(b, brightnessRange.lowerBound), brightnessRange.upperBound)
        return UIColor(hue: h, saturation: clampedS, brightness: clampedB, alpha: 1.0)
    }
}

// MARK: - Dynamic Artwork Palette Extractor (Cached, <0.5ms CoreGraphics sampling)

struct ArtworkPalette {
    let primary: UIColor      // Rich mid-dark tint for Mini-Player & Hero headers (always legible under white text)
    let vibrant: UIColor      // Expressive highlight for Now Playing top glow & Lyrics card
    let deep: UIColor         // Deep atmospheric undertone bridging into #121212
    let isDefault: Bool

    static let fallback = ArtworkPalette(
        primary: UIColor(hex: "24342B"),
        vibrant: UIColor(hex: "1C4A33"),
        deep: UIColor(hex: "141D18"),
        isDefault: true
    )
}

final class ArtworkPaletteCache {
    static let shared = ArtworkPaletteCache()
    private final class Box: NSObject {
        let palette: ArtworkPalette
        init(_ palette: ArtworkPalette) { self.palette = palette }
    }

    private let cache = NSCache<NSString, Box>()
    private let queue = DispatchQueue(label: "com.freqa.palette", qos: .userInitiated)

    private init() {
        cache.countLimit = 200
    }

    func cachedPalette(forKey key: String) -> ArtworkPalette? {
        return cache.object(forKey: key as NSString)?.palette
    }

    func extract(from image: UIImage?, cacheKey: String?, completion: @escaping (ArtworkPalette) -> Void) {
        if let key = cacheKey, let cached = cachedPalette(forKey: key) {
            DispatchQueue.main.async { completion(cached) }
            return
        }
        guard let cgImage = image?.cgImage else {
            DispatchQueue.main.async { completion(.fallback) }
            return
        }
        queue.async { [weak self] in
            let palette = Self.computePalette(from: cgImage)
            if let key = cacheKey {
                self?.cache.setObject(Box(palette), forKey: key as NSString)
            }
            DispatchQueue.main.async {
                completion(palette)
            }
        }
    }

    private static func computePalette(from cgImage: CGImage) -> ArtworkPalette {
        let size = 24
        let bytesPerRow = size * 4
        var pixels = [UInt8](repeating: 0, count: size * size * 4)

        guard let ctx = CGContext(
            data: &pixels,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        ) else {
            return .fallback
        }

        ctx.interpolationQuality = .low
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: size, height: size))

        // 12 hue buckets to find the richest representative hue
        struct Bucket {
            var weight: CGFloat = 0
            var r: CGFloat = 0
            var g: CGFloat = 0
            var b: CGFloat = 0
        }
        var buckets = Array(repeating: Bucket(), count: 12)
        var fallbackR: CGFloat = 0, fallbackG: CGFloat = 0, fallbackB: CGFloat = 0, fallbackCount: CGFloat = 0

        for i in stride(from: 0, to: pixels.count, by: 4) {
            let r = CGFloat(pixels[i]) / 255.0
            let g = CGFloat(pixels[i + 1]) / 255.0
            let b = CGFloat(pixels[i + 2]) / 255.0
            let a = CGFloat(pixels[i + 3]) / 255.0
            guard a > 0.5 else { continue }

            fallbackR += r; fallbackG += g; fallbackB += b; fallbackCount += 1

            let maxC = max(r, max(g, b))
            let minC = min(r, min(g, b))
            let delta = maxC - minC
            let brightness = maxC
            let saturation = maxC > 0 ? delta / maxC : 0

            // Ignore pure dark shadows, blown highlights, and flat grays
            guard brightness > 0.14, brightness < 0.94, saturation > 0.18 else { continue }

            var hue: CGFloat = 0
            if delta > 0 {
                if maxC == r {
                    hue = ((g - b) / delta).truncatingRemainder(dividingBy: 6)
                } else if maxC == g {
                    hue = ((b - r) / delta) + 2
                } else {
                    hue = ((r - g) / delta) + 4
                }
                hue /= 6.0
                if hue < 0 { hue += 1 }
            }

            let idx = min(11, Int(hue * 12.0))
            // Favor saturated, mid-bright colors
            let weight = (saturation * saturation) * (1.0 - abs(brightness - 0.55)) + 0.15
            buckets[idx].weight += weight
            buckets[idx].r += r * weight
            buckets[idx].g += g * weight
            buckets[idx].b += b * weight
        }

        let best = buckets.max(by: { $0.weight < $1.weight })
        let baseColor: UIColor
        if let best = best, best.weight > 0.6 {
            baseColor = UIColor(
                red: best.r / best.weight,
                green: best.g / best.weight,
                blue: best.b / best.weight,
                alpha: 1.0
            )
        } else if fallbackCount > 0 {
            baseColor = UIColor(
                red: fallbackR / fallbackCount,
                green: fallbackG / fallbackCount,
                blue: fallbackB / fallbackCount,
                alpha: 1.0
            )
        } else {
            return .fallback
        }

        let primary = baseColor.adjustedHSB(saturationRange: 0.36...0.72, brightnessRange: 0.28...0.42)
        let vibrant = baseColor.adjustedHSB(saturationRange: 0.44...0.78, brightnessRange: 0.38...0.56)
        let deep = baseColor.adjustedHSB(saturationRange: 0.30...0.65, brightnessRange: 0.13...0.22)
        return ArtworkPalette(primary: primary, vibrant: vibrant, deep: deep, isDefault: false)
    }
}

// MARK: - Reusable Scrollable Capsule Filter Pill Bar (Replaces clunky UISegmentedControl)

final class FreqaPillBar: UIView {
    private let scrollView = UIScrollView()
    private let stackView = UIStackView()
    private var buttons: [UIButton] = []
    private(set) var selectedIndex: Int = 0
    var onSelectionChanged: ((Int) -> Void)?

    init(items: [String], horizontalInset: CGFloat = 16) {
        super.init(frame: .zero)
        setup(items: items, horizontalInset: horizontalInset)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func setup(items: [String], horizontalInset: CGFloat) {
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.alwaysBounceHorizontal = true
        addSubview(scrollView)

        stackView.translatesAutoresizingMaskIntoConstraints = false
        stackView.axis = .horizontal
        stackView.spacing = 8
        stackView.alignment = .center
        scrollView.addSubview(stackView)

        for (idx, title) in items.enumerated() {
            let btn = UIButton(type: .system)
            btn.tag = idx
            btn.setTitle(title, for: .normal)
            btn.titleLabel?.font = FreqaType.chip(13)
            btn.layer.cornerRadius = 16
            btn.layer.cornerCurve = .continuous
            btn.contentEdgeInsets = UIEdgeInsets(top: 7, left: 16, bottom: 7, right: 16)
            btn.addTarget(self, action: #selector(pillTapped(_:)), for: .touchUpInside)
            stackView.addArrangedSubview(btn)
            buttons.append(btn)
        }

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),

            stackView.topAnchor.constraint(equalTo: scrollView.topAnchor),
            stackView.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor),
            stackView.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor, constant: horizontalInset),
            stackView.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor, constant: -horizontalInset),
            stackView.heightAnchor.constraint(equalTo: scrollView.heightAnchor)
        ])

        updateAppearance(animated: false)
    }

    func select(index: Int, animated: Bool = true, notify: Bool = false) {
        guard index >= 0 && index < buttons.count else { return }
        selectedIndex = index
        updateAppearance(animated: animated)
        if notify {
            onSelectionChanged?(index)
        }
    }

    @objc private func pillTapped(_ sender: UIButton) {
        guard sender.tag != selectedIndex else { return }
        FreqaHaptics.select()
        selectedIndex = sender.tag
        sender.transform = CGAffineTransform(scaleX: 0.92, y: 0.92)
        FreqaSpring.bouncy { sender.transform = .identity }
        updateAppearance(animated: true)
        onSelectionChanged?(selectedIndex)
    }

    private func updateAppearance(animated: Bool) {
        let apply = {
            for (idx, btn) in self.buttons.enumerated() {
                let active = (idx == self.selectedIndex)
                btn.backgroundColor = active ? FreqaTheme.accent : FreqaTheme.surfaceElevated
                btn.setTitleColor(active ? .black : FreqaTheme.textPrimary, for: .normal)
                btn.layer.borderWidth = active ? 0 : 0.5
                btn.layer.borderColor = FreqaTheme.hairline.cgColor
            }
        }
        if animated {
            FreqaSpring.snappy(apply)
        } else {
            apply()
        }
    }
}

// MARK: - Editorial Interactive Scrubber (Spotify-style expanding pill track)

final class FreqaScrubber: UIControl {
    var minimumValue: Float = 0 { didSet { setNeedsLayout() } }
    var maximumValue: Float = 1 { didSet { setNeedsLayout() } }
    var value: Float = 0 {
        didSet {
            let clamped = min(max(value, minimumValue), max(minimumValue, maximumValue))
            if value != clamped { value = clamped }
            setNeedsLayout()
        }
    }

    var fillColor: UIColor = .white {
        didSet { fillView.backgroundColor = fillColor }
    }
    var trackColor: UIColor = UIColor.white.withAlphaComponent(0.22) {
        didSet { trackView.backgroundColor = trackColor }
    }

    private let trackView = UIView()
    private let fillView = UIView()
    private let thumbView = UIView()
    private var isScrubbing = false

    override var intrinsicContentSize: CGSize {
        return CGSize(width: UIView.noIntrinsicMetric, height: 28)
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isMultipleTouchEnabled = false

        trackView.backgroundColor = trackColor
        trackView.isUserInteractionEnabled = false
        trackView.clipsToBounds = true
        addSubview(trackView)

        fillView.backgroundColor = fillColor
        fillView.isUserInteractionEnabled = false
        trackView.addSubview(fillView)

        thumbView.backgroundColor = .white
        thumbView.isUserInteractionEnabled = false
        thumbView.layer.shadowColor = UIColor.black.cgColor
        thumbView.layer.shadowOpacity = 0.35
        thumbView.layer.shadowRadius = 4
        thumbView.layer.shadowOffset = CGSize(width: 0, height: 1)
        addSubview(thumbView)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private var fraction: CGFloat {
        let span = maximumValue - minimumValue
        guard span > 0 else { return 0 }
        return CGFloat(min(1, max(0, (value - minimumValue) / span)))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let trackH: CGFloat = isScrubbing ? 6.5 : 3.5
        let thumbD: CGFloat = isScrubbing ? 15.0 : 10.0
        let cy = bounds.midY

        trackView.frame = CGRect(x: 0, y: cy - trackH / 2.0, width: bounds.width, height: trackH)
        trackView.layer.cornerRadius = trackH / 2.0

        let fillW = bounds.width * fraction
        fillView.frame = CGRect(x: 0, y: 0, width: fillW, height: trackH)
        fillView.layer.cornerRadius = trackH / 2.0

        let thumbX = min(max(fillW, thumbD / 2.0), max(thumbD / 2.0, bounds.width - thumbD / 2.0))
        thumbView.bounds = CGRect(x: 0, y: 0, width: thumbD, height: thumbD)
        thumbView.center = CGPoint(x: thumbX, y: cy)
        thumbView.layer.cornerRadius = thumbD / 2.0
    }

    private func updateValue(for touch: UITouch) {
        let x = touch.location(in: self).x
        let pct = Float(min(1, max(0, x / max(1, bounds.width))))
        value = minimumValue + pct * (maximumValue - minimumValue)
        sendActions(for: .valueChanged)
    }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        isScrubbing = true
        updateValue(for: touch)
        FreqaSpring.snappy {
            self.setNeedsLayout()
            self.layoutIfNeeded()
        }
        sendActions(for: .touchDown)
        return true
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        updateValue(for: touch)
        return true
    }

    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        if let touch = touch { updateValue(for: touch) }
        isScrubbing = false
        FreqaSpring.snappy {
            self.setNeedsLayout()
            self.layoutIfNeeded()
        }
        sendActions(for: .touchUpInside)
    }

    override func cancelTracking(with event: UIEvent?) {
        isScrubbing = false
        FreqaSpring.snappy {
            self.setNeedsLayout()
            self.layoutIfNeeded()
        }
        sendActions(for: .touchUpOutside)
    }
}

// MARK: - Stylized Liked Songs Gradient Badge & Freqa Monogram

enum FreqaArtworkFactory {
    static func likedSongsImage(size: CGFloat = 120) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size))
        return renderer.image { ctx in
            let colors = [
                UIColor(hex: "4A3AFF").cgColor,
                UIColor(hex: "7B5EFF").cgColor,
                UIColor(hex: "1ED760").cgColor
            ] as CFArray
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 0.55, 1.0]) {
                ctx.cgContext.drawLinearGradient(grad, start: .zero, end: CGPoint(x: size, y: size), options: [])
            }
            let iconSize = size * 0.44
            let cfg = UIImage.SymbolConfiguration(pointSize: iconSize, weight: .bold)
            if let heart = UIImage(systemName: "heart.fill", withConfiguration: cfg)?.withTintColor(.white, renderingMode: .alwaysOriginal) {
                let imgSize = heart.size
                let origin = CGPoint(x: (size - imgSize.width) / 2.0, y: (size - imgSize.height) / 2.0)
                heart.draw(in: CGRect(origin: origin, size: imgSize))
            }
        }
    }

    static func brandAvatarView(size: CGFloat = 32) -> UIView {
        let container = UIView()
        container.translatesAutoresizingMaskIntoConstraints = false
        container.widthAnchor.constraint(equalToConstant: size).isActive = true
        container.heightAnchor.constraint(equalToConstant: size).isActive = true
        container.layer.cornerRadius = size / 2.0
        container.clipsToBounds = true

        let grad = CAGradientLayer()
        grad.frame = CGRect(x: 0, y: 0, width: size, height: size)
        grad.colors = [UIColor(hex: "1ED760").cgColor, UIColor(hex: "0F7A42").cgColor]
        grad.startPoint = CGPoint(x: 0, y: 0)
        grad.endPoint = CGPoint(x: 1, y: 1)
        container.layer.addSublayer(grad)

        let label = UILabel()
        label.translatesAutoresizingMaskIntoConstraints = false
        label.text = "F"
        label.font = .systemFont(ofSize: size * 0.52, weight: .black)
        label.textColor = .black
        container.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: container.centerYAnchor)
        ])
        return container
    }
}

// MARK: - Editorial Empty State Card

final class FreqaEmptyStateView: UIView {
    init(icon: String, title: String, subtitle: String) {
        super.init(frame: .zero)
        let iconBg = UIView()
        iconBg.translatesAutoresizingMaskIntoConstraints = false
        iconBg.backgroundColor = FreqaTheme.surfaceElevated
        iconBg.layer.cornerRadius = 28
        iconBg.widthAnchor.constraint(equalToConstant: 56).isActive = true
        iconBg.heightAnchor.constraint(equalToConstant: 56).isActive = true

        let iconView = UIImageView(image: UIImage(systemName: icon, withConfiguration: UIImage.SymbolConfiguration(pointSize: 22, weight: .semibold)))
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.tintColor = FreqaTheme.textSecondary
        iconView.contentMode = .scaleAspectFit
        iconBg.addSubview(iconView)
        NSLayoutConstraint.activate([
            iconView.centerXAnchor.constraint(equalTo: iconBg.centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: iconBg.centerYAnchor)
        ])

        let titleLbl = UILabel()
        titleLbl.text = title
        titleLbl.font = FreqaType.sectionTitle(17)
        titleLbl.textColor = FreqaTheme.textPrimary
        titleLbl.textAlignment = .center
        titleLbl.numberOfLines = 0

        let subLbl = UILabel()
        subLbl.text = subtitle
        subLbl.font = FreqaType.subtitle(13.5)
        subLbl.textColor = FreqaTheme.textSecondary
        subLbl.textAlignment = .center
        subLbl.numberOfLines = 0

        let stack = UIStackView(arrangedSubviews: [iconBg, titleLbl, subLbl])
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 10
        stack.setCustomSpacing(14, after: iconBg)
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 32),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -32)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}
