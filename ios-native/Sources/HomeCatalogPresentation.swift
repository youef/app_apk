import Foundation

struct HomeCatalogPresentation {
    let movies: [CatalogItem]
    let series: [CatalogItem]
    let channels: [CatalogItem]
    let favoriteIDs: Set<String>
    let continueIDs: [String]

    var allItems: [CatalogItem] { movies + series + channels }

    var continueWatchingItems: [CatalogItem] {
        continueIDs.compactMap { id in allItems.first(where: { $0.id == id }) }
    }

    var recentlyAddedItems: [CatalogItem] {
        (movies + series).sorted { ($0.created_at ?? "") > ($1.created_at ?? "") }
    }

    var profileRecommendations: [CatalogItem] {
        let seeds = allItems.filter { favoriteIDs.contains($0.id) } + continueWatchingItems
        let interests = Set(seeds.flatMap { ($0.genre_tags ?? []) + ($0.auto_tags ?? []) })
        guard !interests.isEmpty else { return [] }

        let seen = Set(seeds.map(\.id))
        return allItems.filter { item in
            !seen.contains(item.id) && !favoriteIDs.contains(item.id) &&
                !Set((item.genre_tags ?? []) + (item.auto_tags ?? [])).isDisjoint(with: interests)
        }.sorted {
            let left = Set(($0.genre_tags ?? []) + ($0.auto_tags ?? [])).intersection(interests).count
            let right = Set(($1.genre_tags ?? []) + ($1.auto_tags ?? [])).intersection(interests).count
            return left > right
        }.prefix(12).map { $0 }
    }

    var featured: CatalogItem? {
        movies.first(where: { $0.featured == true }) ?? series.first ?? movies.first
    }
}
