import Hanami
import SwiftUI

/// Columns filled in turn, so items of differing heights stack without gaps.
struct ContentMasonryGrid<Item: View>: View {

    let articles: [Article]
    @ViewBuilder let item: (Article) -> Item
    @State private var columnCount = 3

    var body: some View {
        let columns = articlesByColumn
        HStack(alignment: .top, spacing: 18) {
            ForEach(columns.indices, id: \.self) { column in
                LazyVStack(spacing: 18) {
                    ForEach(columns[column]) { article in
                        item(article)
                    }
                }
            }
        }
        .onGeometryChange(for: Int.self) { proxy in
            max(1, Int(proxy.size.width / 260))
        } action: { count in
            columnCount = count
        }
    }

    private var articlesByColumn: [[Article]] {
        var columns = [[Article]](repeating: [], count: columnCount)
        for (offset, article) in articles.enumerated() {
            columns[offset % columnCount].append(article)
        }
        return columns
    }
}
