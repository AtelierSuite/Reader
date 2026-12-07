import SwiftUI
import Hanami

struct AnalyticsTopicCloudCard: View {

    let topics: [AnalyticsTopicWeight]

    @State private var selectedTopic: AnalyticsTopicWeight?

    private var arrangedTopics: [AnalyticsTopicWeight] {
        var result: [AnalyticsTopicWeight] = []
        for (index, topic) in topics.enumerated() {
            if index.isMultiple(of: 2) {
                result.append(topic)
            } else {
                result.insert(topic, at: 0)
            }
        }
        return result
    }

    private var maximumCount: Int {
        topics.map(\.count).max() ?? 1
    }

    private var minimumCount: Int {
        topics.map(\.count).min() ?? 1
    }

    var body: some View {
        AnalyticsCard(
            title: String(localized: "TopicCloud.Title", table: "Analytics"),
            symbolName: "number",
            accentColor: .accentColor
        ) {
            if let selectedTopic {
                Text("\(selectedTopic.name) · \(selectedTopic.count.formatted())")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.accentColor.opacity(0.14), in: Capsule())
            }
        } content: {
            AnalyticsWordCloudLayout(horizontalSpacing: 12, verticalSpacing: 8) {
                ForEach(Array(arrangedTopics.enumerated()), id: \.element.id) { index, topic in
                    let isSelected = selectedTopic?.id == topic.id
                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            selectedTopic = isSelected ? nil : topic
                        }
                    } label: {
                        Text(topic.name)
                            .font(.system(size: fontSize(for: topic.count), weight: fontWeight(for: topic.count), design: .rounded))
                            .foregroundStyle(color(for: topic, index: index, isSelected: isSelected))
                            .opacity(selectedTopic == nil || isSelected ? 1.0 : 0.45)
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
    }

    private func normalizedWeight(for count: Int) -> Double {
        let span = max(1, maximumCount - minimumCount)
        return Double(count - minimumCount) / Double(span)
    }

    private func fontSize(for count: Int) -> CGFloat {
        let weight = normalizedWeight(for: count)
        return 13 + CGFloat(weight) * 15
    }

    private func fontWeight(for count: Int) -> Font.Weight {
        let weight = normalizedWeight(for: count)
        switch weight {
        case 0.75...: return .heavy
        case 0.45...: return .bold
        case 0.2...: return .semibold
        default: return .medium
        }
    }

    private func color(for topic: AnalyticsTopicWeight, index: Int, isSelected: Bool) -> Color {
        if isSelected {
            return .accentColor
        }
        let palette: [Color] = [.accentColor, .purple, .indigo, .teal, .orange, .pink]
        let baseColor = palette[index % palette.count]
        let weight = normalizedWeight(for: topic.count)
        return weight >= 0.4 ? baseColor : baseColor.opacity(0.75)
    }
}

struct AnalyticsWordCloudLayout: Layout {

    var horizontalSpacing: CGFloat = 10
    var verticalSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        let maxWidth = proposal.width ?? 320
        let rows = arrange(subviews, in: maxWidth)
        let height = rows.last.map { $0.originY + $0.height } ?? 0
        return CGSize(width: maxWidth, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        for row in arrange(subviews, in: bounds.width) {
            var currentX = bounds.minX + max(0, (bounds.width - row.width) / 2)
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                let centeredY = bounds.minY + row.originY + (row.height - size.height) / 2
                subviews[index].place(at: CGPoint(x: currentX, y: centeredY), proposal: .unspecified)
                currentX += size.width + horizontalSpacing
            }
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
        var originY: CGFloat = 0
    }

    private func arrange(_ subviews: Subviews, in maxWidth: CGFloat) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let proposedWidth = current.indices.isEmpty ? size.width : current.width + horizontalSpacing + size.width
            if proposedWidth > maxWidth, !current.indices.isEmpty {
                rows.append(current)
                current = Row(originY: current.originY + current.height + verticalSpacing)
            }
            current.width = current.indices.isEmpty ? size.width : current.width + horizontalSpacing + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty {
            rows.append(current)
        }
        return rows
    }
}
