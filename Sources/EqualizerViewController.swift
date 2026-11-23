import UIKit

/// Spotify-style Audio & Equalizer Controls:
/// 6-band interactive EQ, 13 presets, Crossfade (0–12s), Gapless, Normalization, and Playback Speed.
class EqualizerViewController: UIViewController {

    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()
    private let eqSwitch = UISwitch()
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
        view.backgroundColor = .systemGroupedBackground
        if navigationController?.viewControllers.first == self {
            navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(closeTapped))
        }
        setupUI()
        syncFromSettings()
    }

    @objc private func closeTapped() { dismiss(animated: true) }

    private func setupUI() {
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)

        contentStack.translatesAutoresizingMaskIntoConstraints = false
        contentStack.axis = .vertical
        contentStack.spacing = 18
        scrollView.addSubview(contentStack)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            contentStack.topAnchor.constraint(equalTo: scrollView.topAnchor, constant: 16),
            contentStack.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor, constant: 16),
            contentStack.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor, constant: -16),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor, constant: -40),
            contentStack.widthAnchor.constraint(equalTo: scrollView.widthAnchor, constant: -32)
        ])

        // 1. Equalizer Toggle Card
        let eqCard = makeCard()
        let eqHeader = makeToggleRow(title: "Equalizer", subtitle: "Shape bass, mids & treble", toggle: eqSwitch, action: #selector(eqToggleChanged))
        eqCard.addArrangedSubview(eqHeader)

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
            btn.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
            btn.layer.cornerRadius = 16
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
            freqLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
            freqLabel.textColor = .secondaryLabel
            freqLabel.widthAnchor.constraint(equalToConstant: 46).isActive = true

            let slider = UISlider()
            slider.tag = index
            slider.minimumValue = -12.0
            slider.maximumValue = 12.0
            slider.minimumTrackTintColor = .spotifyGreen
            slider.addTarget(self, action: #selector(bandSliderChanged(_:)), for: .valueChanged)

            let valLabel = UILabel()
            valLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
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
        cfTitle.font = .systemFont(ofSize: 16, weight: .semibold)
        crossfadeValueLabel.font = .monospacedDigitSystemFont(ofSize: 14, weight: .bold)
        crossfadeValueLabel.textColor = .spotifyGreen
        cfHeader.addArrangedSubview(cfTitle)
        cfHeader.addArrangedSubview(UIView())
        cfHeader.addArrangedSubview(crossfadeValueLabel)

        let cfSub = UILabel()
        cfSub.text = "Smoothly blends songs together (0s = Off, up to 12s)"
        cfSub.font = .systemFont(ofSize: 12)
        cfSub.textColor = .secondaryLabel
        cfSub.numberOfLines = 0

        crossfadeSlider.minimumValue = 0
        crossfadeSlider.maximumValue = 12
        crossfadeSlider.minimumTrackTintColor = .spotifyGreen
        crossfadeSlider.addTarget(self, action: #selector(crossfadeChanged), for: .valueChanged)

        transitionCard.addArrangedSubview(cfHeader)
        transitionCard.addArrangedSubview(cfSub)
        transitionCard.addArrangedSubview(crossfadeSlider)

        transitionCard.addArrangedSubview(makeDivider())
        transitionCard.addArrangedSubview(makeToggleRow(title: "Gapless Playback", subtitle: "Eliminate silence between tracks", toggle: gaplessSwitch, action: #selector(gaplessChanged)))
        transitionCard.addArrangedSubview(makeDivider())
        transitionCard.addArrangedSubview(makeToggleRow(title: "Audio Normalization", subtitle: "Set the same volume level for all tracks", toggle: normalizeSwitch, action: #selector(normalizeChanged)))
        transitionCard.addArrangedSubview(makeDivider())
        transitionCard.addArrangedSubview(makeToggleRow(title: "Autoplay Similar Songs", subtitle: "Keep playing similar music when your queue ends", toggle: autoplaySwitch, action: #selector(autoplayChanged)))

        contentStack.addArrangedSubview(transitionCard)
    }

    private func makeCard() -> UIStackView {
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 12
        stack.backgroundColor = .secondarySystemGroupedBackground
        stack.layer.cornerRadius = 14
        stack.layer.cornerCurve = .continuous
        stack.isLayoutMarginsRelativeArrangement = true
        stack.layoutMargins = UIEdgeInsets(top: 14, left: 16, bottom: 14, right: 16)
        return stack
    }

    private func makeDivider() -> UIView {
        let v = UIView()
        v.backgroundColor = .separator
        v.heightAnchor.constraint(equalToConstant: 0.5).isActive = true
        return v
    }

    private func makeToggleRow(title: String, subtitle: String, toggle: UISwitch, action: Selector) -> UIStackView {
        let titleLbl = UILabel()
        titleLbl.text = title
        titleLbl.font = .systemFont(ofSize: 15, weight: .semibold)

        let subLbl = UILabel()
        subLbl.text = subtitle
        subLbl.font = .systemFont(ofSize: 12)
        subLbl.textColor = .secondaryLabel
        subLbl.numberOfLines = 0

        let textStack = UIStackView(arrangedSubviews: [titleLbl, subLbl])
        textStack.axis = .vertical
        textStack.spacing = 2

        toggle.onTintColor = .spotifyGreen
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
        }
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
            btn.backgroundColor = isSelected ? .spotifyGreen : .tertiarySystemFill
            btn.setTitleColor(isSelected ? .black : .label, for: .normal)
        }
    }

    @objc private func eqToggleChanged() {
        AudioSettingsManager.shared.isEQEnabled = eqSwitch.isOn
        syncFromSettings()
    }

    @objc private func presetTapped(_ sender: UIButton) {
        let preset = EQPreset.allPresets[sender.tag]
        AudioSettingsManager.shared.isEQEnabled = true
        AudioSettingsManager.shared.selectEQPreset(preset)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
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
