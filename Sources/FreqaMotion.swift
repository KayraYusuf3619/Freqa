import UIKit

/// Shared physics-based spring presets, haptics, and living UI micro-components for Freqa v3.0.
enum FreqaSpring {
    static func snappy(_ animations: @escaping () -> Void, completion: ((Bool) -> Void)? = nil) {
        UIView.animate(
            withDuration: 0.36,
            delay: 0,
            usingSpringWithDamping: 0.76,
            initialSpringVelocity: 0.65,
            options: [.allowUserInteraction, .beginFromCurrentState],
            animations: animations,
            completion: completion
        )
    }

    static func fluid(_ animations: @escaping () -> Void, delay: TimeInterval = 0, completion: ((Bool) -> Void)? = nil) {
        UIView.animate(
            withDuration: 0.52,
            delay: delay,
            usingSpringWithDamping: 0.82,
            initialSpringVelocity: 0.35,
            options: [.allowUserInteraction, .beginFromCurrentState],
            animations: animations,
            completion: completion
        )
    }

    static func bouncy(_ animations: @escaping () -> Void, completion: ((Bool) -> Void)? = nil) {
        UIView.animate(
            withDuration: 0.46,
            delay: 0,
            usingSpringWithDamping: 0.60,
            initialSpringVelocity: 0.85,
            options: [.allowUserInteraction, .beginFromCurrentState],
            animations: animations,
            completion: completion
        )
    }
}

enum FreqaHaptics {
    static func select() {
        UISelectionFeedbackGenerator().selectionChanged()
    }
    static func light() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
    static func medium() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }
    static func soft() {
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
    }
}

/// Smooth 3-bar living equalizer indicator for Now Playing rows, home cards, and mini-player.
final class AnimatedEqualizerView: UIView {
    private var barLayers: [CALayer] = []
    private let barCount = 3
    private var isAnimatingBars = false

    var barColor: UIColor = .spotifyGreen {
        didSet {
            barLayers.forEach { $0.backgroundColor = barColor.cgColor }
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        for _ in 0..<barCount {
            let bar = CALayer()
            bar.backgroundColor = barColor.cgColor
            bar.cornerRadius = 1.5
            bar.anchorPoint = CGPoint(x: 0.5, y: 1.0)
            layer.addSublayer(bar)
            barLayers.append(bar)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let totalW = bounds.width
        let totalH = bounds.height
        guard totalW > 0, totalH > 0 else { return }
        let spacing: CGFloat = max(2, totalW * 0.16)
        let barW = max(2, (totalW - spacing * CGFloat(barCount - 1)) / CGFloat(barCount))
        for (i, bar) in barLayers.enumerated() {
            let x = CGFloat(i) * (barW + spacing) + barW / 2.0
            bar.bounds = CGRect(x: 0, y: 0, width: barW, height: totalH)
            bar.position = CGPoint(x: x, y: totalH)
        }
        if isAnimatingBars {
            applyBarAnimations()
        }
    }

    func setAnimating(_ active: Bool) {
        isAnimatingBars = active
        if active {
            isHidden = false
            applyBarAnimations()
        } else {
            for bar in barLayers {
                bar.removeAllAnimations()
                bar.transform = CATransform3DMakeScale(1.0, 0.25, 1.0)
            }
        }
    }

    private func applyBarAnimations() {
        let durations: [CFTimeInterval] = [0.58, 0.44, 0.66]
        let minScales: [CGFloat] = [0.22, 0.30, 0.18]
        let maxScales: [CGFloat] = [0.95, 1.00, 0.85]
        let offsets: [CFTimeInterval] = [0.0, 0.16, 0.31]

        for (i, bar) in barLayers.enumerated() {
            bar.removeAnimation(forKey: "eqPulse")
            let anim = CABasicAnimation(keyPath: "transform.scale.y")
            anim.fromValue = minScales[i % minScales.count]
            anim.toValue = maxScales[i % maxScales.count]
            anim.duration = durations[i % durations.count]
            anim.timeOffset = offsets[i % offsets.count]
            anim.autoreverses = true
            anim.repeatCount = .infinity
            anim.isRemovedOnCompletion = false
            anim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            bar.add(anim, forKey: "eqPulse")
        }
    }
}
