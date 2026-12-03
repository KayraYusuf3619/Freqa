import UIKit

/// Reusable flagship song row cell with crisp 48x48 artwork, optional track index number,
/// living equalizer badge when playing, tactile press highlight, status badge, and ••• menu button.
class SongRowCell: UITableViewCell {
    static let reuseId = "SongRowCell"

    private let highlightBackdrop = UIView()
    private let selectIconView = UIImageView()
    private let indexLabel = UILabel()
    private let artworkView = UIImageView()
    private let eqOverlay = UIView()
    private let eqView = AnimatedEqualizerView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let badgeView = UIImageView()
    private let moreButton = UIButton(type: .system)

    private var artworkLeadingConstraint: NSLayoutConstraint!
    var onMoreTapped: (() -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        setupUI()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func setupUI() {
        backgroundColor = .clear
        contentView.backgroundColor = .clear
        selectionStyle = .none

        highlightBackdrop.translatesAutoresizingMaskIntoConstraints = false
        highlightBackdrop.backgroundColor = FreqaTheme.surfaceHighlight
        highlightBackdrop.layer.cornerRadius = 10
        highlightBackdrop.layer.cornerCurve = .continuous
        highlightBackdrop.alpha = 0
        contentView.addSubview(highlightBackdrop)

        selectIconView.translatesAutoresizingMaskIntoConstraints = false
        selectIconView.contentMode = .scaleAspectFit
        selectIconView.isHidden = true
        contentView.addSubview(selectIconView)

        indexLabel.translatesAutoresizingMaskIntoConstraints = false
        indexLabel.font = FreqaType.mono(13.5, weight: .semibold)
        indexLabel.textColor = FreqaTheme.textSecondary
        indexLabel.textAlignment = .center
        indexLabel.isHidden = true
        contentView.addSubview(indexLabel)

        artworkView.translatesAutoresizingMaskIntoConstraints = false
        FreqaTheme.styleArtworkImageView(artworkView, radius: FreqaTheme.tileRadius)
        artworkView.tintColor = FreqaTheme.textTertiary
        contentView.addSubview(artworkView)

        eqOverlay.translatesAutoresizingMaskIntoConstraints = false
        eqOverlay.backgroundColor = UIColor.black.withAlphaComponent(0.56)
        eqOverlay.isHidden = true
        artworkView.addSubview(eqOverlay)

        eqView.translatesAutoresizingMaskIntoConstraints = false
        eqView.barColor = FreqaTheme.accent
        eqOverlay.addSubview(eqView)

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = FreqaType.rowTitle(15.5)
        titleLabel.textColor = FreqaTheme.textPrimary
        titleLabel.numberOfLines = 1

        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        subtitleLabel.font = FreqaType.subtitle(12.5)
        subtitleLabel.textColor = FreqaTheme.textSecondary
        subtitleLabel.numberOfLines = 1

        badgeView.translatesAutoresizingMaskIntoConstraints = false
        badgeView.contentMode = .scaleAspectFit
        badgeView.widthAnchor.constraint(equalToConstant: 13).isActive = true
        badgeView.heightAnchor.constraint(equalToConstant: 13).isActive = true

        let subRow = UIStackView(arrangedSubviews: [badgeView, subtitleLabel])
        subRow.axis = .horizontal
        subRow.spacing = 4
        subRow.alignment = .center

        let textStack = UIStackView(arrangedSubviews: [titleLabel, subRow])
        textStack.translatesAutoresizingMaskIntoConstraints = false
        textStack.axis = .vertical
        textStack.spacing = 3
        contentView.addSubview(textStack)

        moreButton.translatesAutoresizingMaskIntoConstraints = false
        let dotsCfg = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        moreButton.setImage(UIImage(systemName: "ellipsis", withConfiguration: dotsCfg), for: .normal)
        moreButton.tintColor = FreqaTheme.textSecondary
        moreButton.addTarget(self, action: #selector(morePressed), for: .touchUpInside)
        contentView.addSubview(moreButton)

        artworkLeadingConstraint = artworkView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16)

        NSLayoutConstraint.activate([
            highlightBackdrop.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 2),
            highlightBackdrop.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -2),
            highlightBackdrop.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 8),
            highlightBackdrop.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -8),

            selectIconView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
            selectIconView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            selectIconView.widthAnchor.constraint(equalToConstant: 24),
            selectIconView.heightAnchor.constraint(equalToConstant: 24),

            indexLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 12),
            indexLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            indexLabel.widthAnchor.constraint(equalToConstant: 24),

            artworkLeadingConstraint,
            artworkView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            artworkView.widthAnchor.constraint(equalToConstant: 48),
            artworkView.heightAnchor.constraint(equalToConstant: 48),
            artworkView.topAnchor.constraint(greaterThanOrEqualTo: contentView.topAnchor, constant: 8),
            artworkView.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -8),

            eqOverlay.topAnchor.constraint(equalTo: artworkView.topAnchor),
            eqOverlay.bottomAnchor.constraint(equalTo: artworkView.bottomAnchor),
            eqOverlay.leadingAnchor.constraint(equalTo: artworkView.leadingAnchor),
            eqOverlay.trailingAnchor.constraint(equalTo: artworkView.trailingAnchor),

            eqView.centerXAnchor.constraint(equalTo: eqOverlay.centerXAnchor),
            eqView.centerYAnchor.constraint(equalTo: eqOverlay.centerYAnchor),
            eqView.widthAnchor.constraint(equalToConstant: 16),
            eqView.heightAnchor.constraint(equalToConstant: 16),

            textStack.leadingAnchor.constraint(equalTo: artworkView.trailingAnchor, constant: 12),
            textStack.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            textStack.trailingAnchor.constraint(equalTo: moreButton.leadingAnchor, constant: -6),

            moreButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -8),
            moreButton.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            moreButton.widthAnchor.constraint(equalToConstant: 38),
            moreButton.heightAnchor.constraint(equalToConstant: 38)
        ])
    }

    override func setHighlighted(_ highlighted: Bool, animated: Bool) {
        super.setHighlighted(highlighted, animated: animated)
        FreqaSpring.snappy {
            self.highlightBackdrop.alpha = highlighted ? 0.85 : 0
            self.contentView.transform = highlighted ? CGAffineTransform(scaleX: 0.98, y: 0.98) : .identity
        }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        ImageLoader.shared.cancelLoad(for: artworkView)
        artworkView.image = nil
        eqOverlay.isHidden = true
        eqView.setAnimating(false)
        selectIconView.isHidden = true
        indexLabel.isHidden = true
        artworkLeadingConstraint.constant = 16
        highlightBackdrop.alpha = 0
        contentView.transform = .identity
        onMoreTapped = nil
    }

    func configure(
        with song: Song,
        isNowPlaying: Bool = false,
        showMoreButton: Bool = true,
        trackNumber: Int? = nil,
        isMultiSelectMode: Bool = false,
        isMultiSelected: Bool = false,
        onMore: (() -> Void)? = nil
    ) {
        let activePlaying = isNowPlaying || (HiddenPlayerManager.shared.currentSong?.id == song.id)
        titleLabel.text = song.title
        titleLabel.textColor = activePlaying ? FreqaTheme.accent : FreqaTheme.textPrimary

        if isMultiSelectMode {
            selectIconView.isHidden = false
            indexLabel.isHidden = true
            let cfg = UIImage.SymbolConfiguration(pointSize: 20, weight: .semibold)
            selectIconView.image = UIImage(systemName: isMultiSelected ? "checkmark.circle.fill" : "circle", withConfiguration: cfg)
            selectIconView.tintColor = isMultiSelected ? FreqaTheme.accent : FreqaTheme.textSecondary
            artworkLeadingConstraint.constant = 48
            highlightBackdrop.alpha = isMultiSelected ? 0.55 : 0
        } else if let num = trackNumber {
            selectIconView.isHidden = true
            indexLabel.isHidden = false
            indexLabel.text = "\(num)"
            indexLabel.textColor = activePlaying ? FreqaTheme.accent : FreqaTheme.textSecondary
            artworkLeadingConstraint.constant = 42
            highlightBackdrop.alpha = 0
        } else {
            selectIconView.isHidden = true
            indexLabel.isHidden = true
            artworkLeadingConstraint.constant = 16
            highlightBackdrop.alpha = 0
        }

        eqOverlay.isHidden = !activePlaying
        eqView.setAnimating(activePlaying && HiddenPlayerManager.shared.isPlaying)

        if let album = song.album, !album.isEmpty, album.caseInsensitiveCompare(song.title) != .orderedSame {
            subtitleLabel.text = "\(song.artist) • \(album)"
        } else {
            subtitleLabel.text = song.artist
        }

        let isDownloaded = DownloadManager.shared.isSongDownloaded(song.id)
        let isLiked = LibraryStore.shared.isLiked(song.id)
        if isDownloaded {
            badgeView.isHidden = false
            badgeView.image = UIImage(systemName: "arrow.down.circle.fill")
            badgeView.tintColor = FreqaTheme.accent
        } else if isLiked {
            badgeView.isHidden = false
            badgeView.image = UIImage(systemName: "heart.fill")
            badgeView.tintColor = FreqaTheme.accent
        } else {
            badgeView.isHidden = true
        }

        moreButton.isHidden = isMultiSelectMode || !showMoreButton
        onMoreTapped = onMore

        ImageLoader.shared.load(
            song: song,
            size: 160,
            into: artworkView,
            placeholder: UIImage(systemName: "music.note")
        )
    }

    @objc private func morePressed() {
        FreqaHaptics.light()
        onMoreTapped?()
    }
}
