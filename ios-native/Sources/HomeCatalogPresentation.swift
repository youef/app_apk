import Foundation

enum HomeMood: String, CaseIterable, Identifiable, Equatable {
    case all
    case family
    case short
    case documentary
    case live

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "الكل"
        case .family: return "للعائلة"
        case .short: return "قصير"
        case .documentary: return "وثائقي"
        case .live: return "مباشر"
        }
    }
}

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

    var availableMoods: [HomeMood] {
        HomeMood.allCases.filter { mood in
            mood == .all || !items(for: mood).isEmpty
        }
    }

    func items(for mood: HomeMood) -> [CatalogItem] {
        let library = movies + series
        switch mood {
        case .all:
            return library
        case .family:
            return library.filter { $0.is_kids == true }
        case .short:
            return library.filter { !$0.isChannel && ($0.duration_minutes ?? .max) <= 45 }
        case .documentary:
            return library.filter { item in
                ((item.genre_tags ?? []) + (item.auto_tags ?? []))
                    .contains { tag in
                        let normalized = tag.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                        return normalized.contains("وثائ") || normalized.contains("document")
                    }
            }
        case .live:
            return channels
        }
    }

    func similarItems(to item: CatalogItem, limit: Int = 8) -> [CatalogItem] {
        let tags = Set((item.genre_tags ?? []) + (item.auto_tags ?? []))
        guard !tags.isEmpty, limit > 0 else { return [] }
        return allItems
            .filter { $0.id != item.id }
            .map { candidate in
                let overlap = Set((candidate.genre_tags ?? []) + (candidate.auto_tags ?? []))
                    .intersection(tags).count
                return (candidate, overlap)
            }
            .filter { $0.1 > 0 }
            .sorted {
                if $0.1 != $1.1 { return $0.1 > $1.1 }
                return $0.0.title.localizedStandardCompare($1.0.title) == .orderedAscending
            }
            .prefix(limit)
            .map { $0.0 }
    }
}
