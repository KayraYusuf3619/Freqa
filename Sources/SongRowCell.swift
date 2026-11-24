import UIKit

/// Reusable song row cell with 48x48 rounded album artwork on the left, title, artist/album subtitle,
/// status icon (liked/downloaded), and an inline ••• menu button.
class SongRowCell: UITableViewCell {
    static let reuseId = "SongRowCell"

    private let artworkView = UIImageView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let badgeView = UIImageView()
    private let moreButton = UIButton(type: .system)
    var onMoreTapped: (() -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        setupUI()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func setupUI() {
        artworkView.translatesAutoresizingMaskIntoConstraints = false
        artworkView.contentMode = .scaleAspectFill
        artworkView.layer.cornerRadius = 8
        artworkView.layer.cornerCurve = .continuous
        artworkView.clipsToBounds = true
        artworkView.backgroundColor = .secondarySystemFill
        artworkView.tintColor = .secondaryLabel
        contentView.addSubview(artworkView)

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        titleLabel.textColor = .label
        titleLabel.numberOfLines = 1

        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        subtitleLabel.font = .systemFont(ofSize: 12, weight: .regular)
        subtitleLabel.textColor = .secondaryLabel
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
        moreButton.setImage(UIImage(systemName: "ellipsis"), for: .normal)
        moreButton.tintColor = .secondaryLabel
        moreButton.addTarget(self, action: #selector(morePressed), for: .touchUpInside)
        contentView.addSubview(moreButton)

        NSLayoutConstraint.activate([
            artworkView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
            artworkView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            artworkView.widthAnchor.constraint(equalToConstant: 48),
            artworkView.heightAnchor.constraint(equalToConstant: 48),
            artworkView.topAnchor.constraint(greaterThanOrEqualTo: contentView.topAnchor, constant: 8),
            artworkView.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -8),

            textStack.leadingAnchor.constraint(equalTo: artworkView.trailingAnchor, constant: 12),
            textStack.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            textStack.trailingAnchor.constraint(equalTo: moreButton.leadingAnchor, constant: -6),

            moreButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -8),
            moreButton.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            moreButton.widthAnchor.constraint(equalToConstant: 36),
            moreButton.heightAnchor.constraint(equalToConstant: 36)
        ])
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        ImageLoader.shared.cancelLoad(for: artworkView)
        artworkView.image = nil
        onMoreTapped = nil
    }

    func configure(with song: Song, isNowPlaying: Bool = false, showMoreButton: Bool = true, onMore: (() -> Void)? = nil) {
        titleLabel.text = song.title
        titleLabel.textColor = isNowPlaying ? .spotifyGreen : .label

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
            badgeView.tintColor = .spotifyGreen
        } else if isLiked {
            badgeView.isHidden = false
            badgeView.image = UIImage(systemName: "heart.fill")
            badgeView.tintColor = .spotifyGreen
        } else {
            badgeView.isHidden = true
        }

        moreButton.isHidden = !showMoreButton
        onMoreTapped = onMore

        ImageLoader.shared.load(
            song: song,
            size: 160,
            into: artworkView,
            placeholder: UIImage(systemName: "music.note")
        )
    }

    @objc private func morePressed() {
        onMoreTapped?()
    }
}
