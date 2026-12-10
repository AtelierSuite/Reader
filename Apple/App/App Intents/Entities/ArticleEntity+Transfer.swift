import CoreTransferable
import Foundation
import UniformTypeIdentifiers

extension ArticleEntity: Transferable {

    static var transferRepresentation: some TransferRepresentation {
        ProxyRepresentation { (entity: ArticleEntity) in
            entity.url ?? URL(string: "about:blank")!
        }
        .exportingCondition { $0.url != nil }
        DataRepresentation(exportedContentType: .plainText) { entity in
            Data(entity.sharedText.utf8)
        }
    }

    private var sharedText: String {
        [title, feedTitle, url?.absoluteString, summary]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")
    }
}
