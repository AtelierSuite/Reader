import Hanami
import SwiftUI

struct ArticleEngagementRow: View {

    let score: Int?
    let commentCount: Int?
    var font: Font = .caption

    var body: some View {
        if score != nil || commentCount != nil {
            HStack(spacing: 10) {
                if let score {
                    Label {
                        Text(score, format: .number)
                    } icon: {
                        Image(systemName: "arrow.up")
                    }
                    .accessibilityLabel(String(localized: "Engagement.Points \(score)", table: "Articles"))
                }
                if let commentCount {
                    Label {
                        Text(commentCount, format: .number)
                    } icon: {
                        Image(systemName: "bubble.right")
                    }
                    .accessibilityLabel(String(localized: "Engagement.Comments \(commentCount)", table: "Articles"))
                }
            }
            .labelStyle(CompactEngagementLabelStyle())
            .font(font)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
    }
}

private struct CompactEngagementLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon
            configuration.title
        }
    }
}
