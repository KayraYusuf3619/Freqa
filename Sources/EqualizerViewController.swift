import UIKit

/// Studio-Grade Audio & Equalizer Controls:
/// Live interactive 6-band frequency response curve visualizer, 13 presets, Crossfade (0–12s), Gapless, Normalization & Autoplay.
class EqualizerViewController: UIViewController {

    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()
    private let eqSwitch = UISwitch()
    private let curveGraphView = EQCurveGraphView()
    private let presetScroll = UIScrollView()
    private let presetStack = UIStackView()
    private var presetButtons: [UIButton] = []
    private var bandSliders: [UISlider] = []
    private var bandValueLabels: [UILabel] = []

    private let crossfadeSlider = UISlider()
    private let crossfadeValueLabel = UILabel()
    private let gaplessSwitch = UISwitch()
    private let normalizeSwitch = UISwitch()
    private let autoplaySwitch = UISwitch()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Playback & Equalizer"
        view.backgroundColor = FreqaTheme.canvas
        if navigationController?.viewControllers.first == self {
            navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(closeTapped))
        }
        setupUI()
        syncFromSettings()
    }

    @objc private func closeTapped() { dismiss(animated: true) }

    private func setupUI() {
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.showsVerticalScrollIndicator = false
        view.addSubview(scrollView)

        contentStack.translatesAutoresizingMaskIntoConstraints = false
        contentStack.axis = .vertical
        contentStack.spacing = 16
        scrollView.addSubview(contentStack)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            contentStack.topAnchor.constraint(equalTo: scrollView.topAnchor, constant: 16),
            contentStack.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor, constant: 16),
            contentStack.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor, constant: -16),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor, constant: -112),
            contentStack.widthAnchor.constraint(equalTo: scrollView.widthAnchor, constant: -32)
        ])

        // 1. Studio Equalizer Card with Live Frequency Curve Visualizer
        let eqCard = makeCard()
        let eqHeader = makeToggleRow(title: "Equalizer", subtitle: "Shape 6-band frequency response", toggle: eqSwitch, action: #selector(eqToggleChanged))
        eqCard.addArrangedSubview(eqHeader)

        curveGraphView.translatesAutoresizingMaskIntoConstraints = false
        curveGraphView.heightAnchor.constraint(equalToConstant: 126).isActive = true
        eqCard.addArrangedSubview(curveGraphView)

        // Preset Pills
        presetScroll.showsHorizontalScrollIndicator = false
        presetScroll.translatesAutoresizingMaskIntoConstraints = false
        presetScroll.heightAnchor.constraint(equalToConstant: 36).isActive = true

        presetStack.translatesAutoresizingMaskIntoConstraints = false
        presetStack.axis = .horizontal
        presetStack.spacing = 8
        presetScroll.addSubview(presetStack)

        NSLayoutConstraint.activate([
            presetStack.topAnchor.constraint(equalTo: presetScroll.topAnchor),
            presetStack.bottomAnchor.constraint(equalTo: presetScroll.bottomAnchor),
            presetStack.leadingAnchor.constraint(equalTo: presetScroll.leadingAnchor),
            presetStack.trailingAnchor.constraint(equalTo: presetScroll.trailingAnchor),
            presetStack.heightAnchor.constraint(equalTo: presetScroll.heightAnchor)
        ])

        for (index, preset) in EQPreset.allPresets.enumerated() {
            let btn = UIButton(type: .system)
            btn.tag = index
            btn.setTitle("  \(preset.name)  ", for: .normal)
            btn.titleLabel?.font = FreqaType.chip(12.5)
            btn.layer.cornerRadius = 16
            btn.layer.cornerCurve = .continuous
            btn.addTarget(self, action: #selector(presetTapped(_:)), for: .touchUpInside)
            presetButtons.append(btn)
            presetStack.addArrangedSubview(btn)
        }
        eqCard.addArrangedSubview(presetScroll)

        // 6-Band Sliders
        let bandsContainer = UIStackView()
        bandsContainer.axis = .vertical
        bandsContainer.spacing = 10

        for (index, freq) in EQPreset.frequencies.enumerated() {
            let row = UIStackView()
            row.axis = .horizontal
            row.spacing = 10
            row.alignment = .center

            let freqLabel = UILabel()
            freqLabel.text = freq
            freqLabel.font = FreqaType.mono(12, weight: .semibold)
            freqLabel.textColor = FreqaTheme.textSecondary
            freqLabel.widthAnchor.constraint(equalToConstant: 46).isActive = true

            let slider = UISlider()
            slider.tag = index
            slider.minimumValue = -12.0
            slider.maximumValue = 12.0
            slider.minimumTrackTintColor = FreqaTheme.accent
            slider.maximumTrackTintColor = FreqaTheme.surfaceHighlight
            slider.addTarget(self, action: #selector(bandSliderChanged(_:)), for: .valueChanged)

            let valLabel = UILabel()
            valLabel.font = FreqaType.mono(12, weight: .bold)
            valLabel.textColor = FreqaTheme.textPrimary
            valLabel.textAlignment = .right
            valLabel.widthAnchor.constraint(equalToConstant: 46).isActive = true

            bandSliders.append(slider)
            bandValueLabels.append(valLabel)

            row.addArrangedSubview(freqLabel)
            row.addArrangedSubview(slider)
            row.addArrangedSubview(valLabel)
            bandsContainer.addArrangedSubview(row)
        }
        eqCard.addArrangedSubview(bandsContainer)
        contentStack.addArrangedSubview(eqCard)

        // 2. Crossfade & Transitions Card
        let transitionCard = makeCard()

        let cfHeader = UIStackView()
        cfHeader.axis = .horizontal
        let cfTitle = UILabel()
        cfTitle.text = "Crossfade"
        cfTitle.font = FreqaType.rowTitle(16)
        cfTitle.textColor = FreqaTheme.textPrimary
        crossfadeValueLabel.font = FreqaType.mono(14, weight: .bold)
        crossfadeValueLabel.textColor = FreqaTheme.accent
        cfHeader.addArrangedSubview(cfTitle)
        cfHeader.addArrangedSubview(UIView())
        cfHeader.addArrangedSubview(crossfadeValueLabel)

        let cfSub = UILabel()
        cfSub.text = "Smoothly blends tracks together (0s = Off, up to 12s)"
        cfSub.font = FreqaType.subtitle(12.5)
        cfSub.textColor = FreqaTheme.textSecondary
        cfSub.numberOfLines = 0

        crossfadeSlider.minimumValue = 0
        crossfadeSlider.maximumValue = 12
        crossfadeSlider.minimumTrackTintColor = FreqaTheme.accent
        crossfadeSlider.maximumTrackTintColor = FreqaTheme.surfaceHighlight
        crossfadeSlider.addTarget(self, action: #selector(crossfadeChanged), for: .valueChanged)

        transitionCard.addArrangedSubview(cfHeader)
        transitionCard.addArrangedSubview(cfSub)
        transitionCard.addArrangedSubview(crossfadeSlider)

        transitionCard.addArrangedSubview(makeDivider())
        transitionCard.addArrangedSubview(makeToggleRow(title: "Gapless Playback", subtitle: "Eliminate silence between tracks", toggle: gaplessSwitch, action: #selector(gaplessChanged)))
        transitionCard.addArrangedSubview(makeDivider())
        transitionCard.addArrangedSubview(makeToggleRow(title: "Audio Normalization", subtitle: "Set a consistent volume level for all tracks", toggle: normalizeSwitch, action: #selector(normalizeChanged)))
        transitionCard.addArrangedSubview(makeDivider())
        transitionCard.addArrangedSubview(makeToggleRow(title: "Autoplay Similar Songs", subtitle: "Keep playing similar music when your queue ends", toggle: autoplaySwitch, action: #selector(autoplayChanged)))

        contentStack.addArrangedSubview(transitionCard)
    }

    private func makeCard() -> UIStackView {
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 14
        stack.backgroundColor = FreqaTheme.surface
        stack.layer.cornerRadius = FreqaTheme.cardRadius
        stack.layer.cornerCurve = .continuous
        stack.layer.borderWidth = 0.5
        stack.layer.borderColor = FreqaTheme.hairline.cgColor
        stack.isLayoutMarginsRelativeArrangement = true
        stack.layoutMargins = UIEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        return stack
    }

    private func makeDivider() -> UIView {
        let v = UIView()
        v.backgroundColor = FreqaTheme.separator
        v.heightAnchor.constraint(equalToConstant: 0.5).isActive = true
        return v
    }

    private func makeToggleRow(title: String, subtitle: String, toggle: UISwitch, action: Selector) -> UIStackView {
        let titleLbl = UILabel()
        titleLbl.text = title
        titleLbl.font = FreqaType.rowTitle(15)
        titleLbl.textColor = FreqaTheme.textPrimary

        let subLbl = UILabel()
        subLbl.text = subtitle
        subLbl.font = FreqaType.subtitle(12)
        subLbl.textColor = FreqaTheme.textSecondary
        subLbl.numberOfLines = 0

        let textStack = UIStackView(arrangedSubviews: [titleLbl, subLbl])
        textStack.axis = .vertical
        textStack.spacing = 2

        toggle.onTintColor = FreqaTheme.accent
        toggle.addTarget(self, action: action, for: .valueChanged)

        let row = UIStackView(arrangedSubviews: [textStack, toggle])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 12
        return row
    }

    private func syncFromSettings() {
        let mgr = AudioSettingsManager.shared
        eqSwitch.isOn = mgr.isEQEnabled
        let bands = mgr.eqBands
        for i in 0..<min(bands.count, bandSliders.count) {
            bandSliders[i].value = bands[i]
            bandSliders[i].isEnabled = mgr.isEQEnabled
            bandValueLabels[i].text = String(format: "%+.0fdB", bands[i])
            bandValueLabels[i].textColor = mgr.isEQEnabled ? FreqaTheme.textPrimary : FreqaTheme.textTertiary
        }
        curveGraphView.update(bands: bands, isActive: mgr.isEQEnabled)
        updatePresetHighlight()

        crossfadeSlider.value = Float(mgr.crossfadeSeconds)
        let cfInt = Int(round(mgr.crossfadeSeconds))
        crossfadeValueLabel.text = cfInt == 0 ? "Off" : "\(cfInt)s"

        gaplessSwitch.isOn = mgr.isGaplessEnabled
        normalizeSwitch.isOn = mgr.isAudioNormalizationEnabled
        autoplaySwitch.isOn = mgr.isAutoplayEnabled
    }

    private func updatePresetHighlight() {
        let current = AudioSettingsManager.shared.eqPresetName
        for (idx, btn) in presetButtons.enumerated() {
            let isSelected = EQPreset.allPresets[idx].name == current
            btn.backgroundColor = isSelected ? FreqaTheme.accent : FreqaTheme.surfaceElevated
            btn.setTitleColor(isSelected ? .black : FreqaTheme.textPrimary, for: .normal)
            btn.layer.borderWidth = isSelected ? 0 : 0.5
            btn.layer.borderColor = FreqaTheme.hairline.cgColor
        }
    }

    @objc private func eqToggleChanged() {
        FreqaHaptics.select()
        AudioSettingsManager.shared.isEQEnabled = eqSwitch.isOn
        syncFromSettings()
    }

    @objc private func presetTapped(_ sender: UIButton) {
        let preset = EQPreset.allPresets[sender.tag]
        AudioSettingsManager.shared.isEQEnabled = true
        AudioSettingsManager.shared.selectEQPreset(preset)
        FreqaHaptics.light()
        syncFromSettings()
    }

    @objc private func bandSliderChanged(_ sender: UISlider) {
        var bands = AudioSettingsManager.shared.eqBands
        let rounded = round(sender.value * 2) / 2
        if sender.tag < bands.count {
            bands[sender.tag] = rounded
            bandValueLabels[sender.tag].text = String(format: "%+.0fdB", rounded)
            AudioSettingsManager.shared.eqPresetName = "Custom"
            AudioSettingsManager.shared.eqBands = bands
            curveGraphView.update(bands: bands, isActive: AudioSettingsManager.shared.isEQEnabled)
            updatePresetHighlight()
        }
    }

    @objc private func crossfadeChanged() {
        let secs = Double(round(crossfadeSlider.value))
        crossfadeSlider.value = Float(secs)
        AudioSettingsManager.shared.crossfadeSeconds = secs
        crossfadeValueLabel.text = secs == 0 ? "Off" : "\(Int(secs))s"
    }

    @objc private func gaplessChanged() { AudioSettingsManager.shared.isGaplessEnabled = gaplessSwitch.isOn }
    @objc private func normalizeChanged() { AudioSettingsManager.shared.isAudioNormalizationEnabled = normalizeSwitch.isOn }
    @objc private func autoplayChanged() { AudioSettingsManager.shared.isAutoplayEnabled = autoplaySwitch.isOn }
}

// MARK: - Live Studio 6-Band Frequency Response Curve Visualizer

private final class EQCurveGraphView: UIView {
    private var bands: [Float] = [0, 0, 0, 0, 0, 0]
    private var isActive: Bool = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = FreqaTheme.surfaceElevated
        layer.cornerRadius = 12
        layer.cornerCurve = .continuous
        layer.borderWidth = 0.5
        layer.borderColor = FreqaTheme.hairline.cgColor
        clipsToBounds = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(bands: [Float], isActive: Bool) {
        self.bands = bands
        self.isActive = isActive
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(), bands.count >= 2 else { return }

        let insetX: CGFloat = 18
        let insetY: CGFloat = 20
        let w = rect.width - insetX * 2
        let h = rect.height - insetY * 2
        let midY = rect.midY

        // Subtle studio dB grid lines (+6, 0, -6 dB)
        ctx.setStrokeColor(FreqaTheme.separator.cgColor)
        ctx.setLineWidth(1)
        for frac in [CGFloat(0.25), CGFloat(0.5), CGFloat(0.75)] {
            let y = insetY + h * frac
            ctx.move(to: CGPoint(x: insetX, y: y))
            ctx.addLine(to: CGPoint(x: rect.width - insetX, y: y))
        }
        ctx.strokePath()

        let points: [CGPoint] = bands.enumerated().map { idx, db in
            let x = insetX + (w * CGFloat(idx) / CGFloat(bands.count - 1))
            let normalized = CGFloat(max(-12, min(12, db))) / 12.0
            let y = midY - normalized * (h * 0.44)
            return CGPoint(x: x, y: y)
        }

        // Smooth Catmull-Rom-like cubic Bezier spline
        let curve = UIBezierPath()
        curve.move(to: points[0])
        for i in 0..<(points.count - 1) {
            let p0 = points[i]
            let p1 = points[i + 1]
            let midX = (p0.x + p1.x) / 2.0
            curve.addCurve(to: p1, controlPoint1: CGPoint(x: midX, y: p0.y), controlPoint2: CGPoint(x: midX, y: p1.y))
        }

        let accentColor = isActive ? FreqaTheme.accent : FreqaTheme.textTertiary

        // Soft vertical gradient fill under the curve
        let fillPath = curve.copy() as! UIBezierPath
        fillPath.addLine(to: CGPoint(x: points.last!.x, y: rect.height))
        fillPath.addLine(to: CGPoint(x: points.first!.x, y: rect.height))
        fillPath.close()

        ctx.saveGState()
        fillPath.addClip()
        let colors = [
            accentColor.withAlphaComponent(isActive ? 0.32 : 0.12).cgColor,
            accentColor.withAlphaComponent(0.0).cgColor
        ] as CFArray
        if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 1.0]) {
            ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: insetY), end: CGPoint(x: 0, y: rect.height), options: [])
        }
        ctx.restoreGState()

        // Glowing stroke
        ctx.saveGState()
        if isActive {
            ctx.setShadow(offset: .zero, blur: 8, color: accentColor.withAlphaComponent(0.55).cgColor)
        }
        accentColor.setStroke()
        curve.lineWidth = 2.6
        curve.lineCapStyle = .round
        curve.stroke()
        ctx.restoreGState()

        // Band nodes + frequency labels
        let freqLabels = EQPreset.frequencies
        let labelAttrs: [NSAttributedString.Key: Any] = [
            .font: FreqaType.mono(9.5, weight: .semibold),
            .foregroundColor: FreqaTheme.textTertiary
        ]

        for (i, pt) in points.enumerated() {
            let dotRect = CGRect(x: pt.x - 4, y: pt.y - 4, width: 8, height: 8)
            accentColor.setFill()
            UIBezierPath(ovalIn: dotRect).fill()

            let innerRect = CGRect(x: pt.x - 1.8, y: pt.y - 1.8, width: 3.6, height: 3.6)
            FreqaTheme.canvas.setFill()
            UIBezierPath(ovalIn: innerRect).fill()

            if i < freqLabels.count {
                let text = freqLabels[i] as NSString
                let sz = text.size(withAttributes: labelAttrs)
                text.draw(at: CGPoint(x: pt.x - sz.width / 2.0, y: rect.height - 15), withAttributes: labelAttrs)
            }
        }
    }
}
