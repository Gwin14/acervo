import AcervoKit
import CoreSpotlight
import Foundation

/// Every item is findable from the system search.
enum Spotlight {
    private static func entry(_ item: Item) -> CSSearchableItem {
        let a = CSSearchableItemAttributeSet(contentType: .content)
        a.title = item.displayTitle
        a.contentDescription = item.summary.nilIfBlank ?? item.excerpt.nilIfBlank ?? item.subtitle
        a.keywords = item.tags + [item.kind.title, item.siteName]
        a.thumbnailURL = CoverStore.exists(item.id) ? CoverStore.url(for: item.id) : nil
        a.contentURL = item.url
        return CSSearchableItem(uniqueIdentifier: item.id.uuidString, domainIdentifier: "items", attributeSet: a)
    }

    static func index(_ item: Item) {
        if item.isInTrash { remove([item.id]); return }
        CSSearchableIndex.default().indexSearchableItems([entry(item)])
    }

    static func remove(_ ids: [UUID]) { CSSearchableIndex.default().deleteSearchableItems(withIdentifiers: ids.map(\.uuidString)) }

    static func indexAll(_ library: Library) async {
        let count = library.allItems().count
        guard AppGroup.defaults.integer(forKey: "spotlightCount") != count else { return }
        try? await CSSearchableIndex.default().deleteAllSearchableItems()
        try? await CSSearchableIndex.default().indexSearchableItems(library.allItems().map(entry))
        AppGroup.defaults.set(count, forKey: "spotlightCount")
    }
}
