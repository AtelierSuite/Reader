import AppIntents
import CoreSpotlight
import Hanami

extension ArticleEntity: IndexedEntity {

    var attributeSet: CSSearchableItemAttributeSet {
        let attributes = defaultAttributeSet
        attributes.title = indexedTitle
        if let indexedDescription {
            attributes.contentDescription = indexedDescription
        }
        attributes.containerTitle = feedTitle
        attributes.url = url
        attributes.contentCreationDate = publishedDate
        if let author {
            attributes.authorNames = [author]
        }
        return attributes
    }

    static func linkSpotlightItems() {
        SpotlightIndexer.setItemDecorator { item, article, feedTitle in
            item.associateAppEntity(ArticleEntity(article: article, feedTitle: feedTitle))
        }
    }
}
