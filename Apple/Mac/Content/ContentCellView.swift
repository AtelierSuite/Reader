import AppKit
import Hanami

final class ContentCellView: NSTableCellView {

    static let identifier = NSUserInterfaceItemIdentifier("ContentCell")

    private let unreadDot = NSView()
    private let titleField = NSTextField(wrappingLabelWithString: "")
    private let detailField = NSTextField(labelWithString: "")
    private let summaryField = NSTextField(wrappingLabelWithString: "")
    private let posterView = PostMediaView(cornerRadius: 6, badgeSize: 20, badgePointSize: 10)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        identifier = Self.identifier
        unreadDot.wantsLayer = true
        unreadDot.layer?.cornerRadius = 4
        detailField.font = .preferredFont(forTextStyle: .caption1)
        detailField.textColor = .secondaryLabelColor
        detailField.lineBreakMode = .byTruncatingTail
        summaryField.font = .preferredFont(forTextStyle: .subheadline)
        summaryField.textColor = .secondaryLabelColor
        summaryField.maximumNumberOfLines = 2
        for field in [titleField, detailField, summaryField] {
            field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        posterView.isHidden = true
        let textStack = NSStackView(views: [detailField, titleField, summaryField])
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 3
        let contentRow = NSStackView(views: [textStack, posterView])
        contentRow.orientation = .horizontal
        contentRow.alignment = .top
        contentRow.spacing = 10
        contentRow.detachesHiddenViews = true
        for view in [unreadDot, contentRow] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            unreadDot.widthAnchor.constraint(equalToConstant: 8),
            unreadDot.heightAnchor.constraint(equalToConstant: 8),
            unreadDot.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            unreadDot.centerYAnchor.constraint(equalTo: titleField.centerYAnchor),
            contentRow.leadingAnchor.constraint(equalTo: unreadDot.trailingAnchor, constant: 8),
            contentRow.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            contentRow.topAnchor.constraint(equalTo: topAnchor, constant: 9),
            contentRow.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -9),
            posterView.widthAnchor.constraint(equalToConstant: 44),
            posterView.heightAnchor.constraint(equalToConstant: 66)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func configure(article: Article, feedTitle: String?, isRead: Bool, titleLines: Int) {
        titleField.stringValue = InlineImageMarkup.strippingImages(article.filmMetadata?.filmTitle ?? article.displayTitle)
        titleField.maximumNumberOfLines = titleLines
        titleField.font = .systemFont(ofSize: NSFont.systemFontSize, weight: isRead ? .regular : .semibold)
        titleField.textColor = isRead ? .secondaryLabelColor : .labelColor
        let date = article.publishedDate?.formatted(.relative(presentation: .named))
        let filmDetail = article.filmMetadata.flatMap { metadata -> String? in
            let parts = [metadata.filmYear, metadata.formattedBadges].compactMap { $0 }
            return parts.isEmpty ? nil : parts.joined(separator: " · ")
        }
        detailField.stringValue = [feedTitle, filmDetail, article.formattedEngagementStats, date]
            .compactMap { $0 }
            .joined(separator: " · ")
        let summary = article.hasMeaningfulSummary ? article.summary.map(SummaryPreview.text(for:)) ?? "" : ""
        summaryField.stringValue = summary
        summaryField.isHidden = summary.isEmpty
        if article.usesPortraitPosterLayout, let imageURL = article.imageURL {
            posterView.isHidden = false
            posterView.configure(urlString: imageURL, showsPlayBadge: false, centersImage: true)
        } else {
            posterView.isHidden = true
        }
        unreadDot.layer?.backgroundColor = isRead ? NSColor.clear.cgColor : NSColor.controlAccentColor.cgColor
    }
}
