import CoreTransferable
import Foundation

extension ArticleEntity: Transferable {

    static var transferRepresentation: some TransferRepresentation {
        ProxyRepresentation { (entity: ArticleEntity) in
            entity.sharedText
        }
        ProxyRepresentation { (entity: ArticleEntity) in
            entity.url ?? URL(string: "about:blank")!
        }
        .exportingCondition { $0.url != nil }
    }

    private var sharedText: String {
        [title, feedTitle, url?.absoluteString, summary]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")
    }
}
