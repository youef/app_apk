import XCTest
@testable import AlEzzTV

final class HomeCatalogPresentationTests: XCTestCase {
    func testFeaturedPrefersFeaturedMovieThenSeriesThenMovie() {
        let ordinaryMovie = item(id: "movie", title: "فيلم")
        let featuredMovie = item(id: "featured", title: "مختار", featured: true)
        let series = item(id: "series", title: "مسلسل")
        let presentation = HomeCatalogPresentation(
            movies: [ordinaryMovie, featuredMovie],
            series: [series],
            channels: [],
            favoriteIDs: [],
            continueIDs: []
        )

        XCTAssertEqual(presentation.featured?.id, "featured")
    }

    func testFeaturedFallsBackToSeriesThenFirstMovie() {
        let movie = item(id: "movie", title: "فيلم")
        let series = item(id: "series", title: "مسلسل")
        let seriesPresentation = HomeCatalogPresentation(
            movies: [movie],
            series: [series],
            channels: [],
            favoriteIDs: [],
            continueIDs: []
        )
        let moviePresentation = HomeCatalogPresentation(
            movies: [movie],
            series: [],
            channels: [],
            favoriteIDs: [],
            continueIDs: []
        )

        XCTAssertEqual(seriesPresentation.featured?.id, "series")
        XCTAssertEqual(moviePresentation.featured?.id, "movie")
    }

    func testMoodFiltersUseOnlyAvailableCatalogMetadata() {
        let family = item(id: "family", title: "عائلي", tags: ["مغامرة"], isKids: true)
        let short = item(id: "short", title: "قصير", tags: ["دراما"], durationMinutes: 45)
        let featureLength = item(id: "feature-length", title: "طويل", tags: ["دراما"], durationMinutes: 46)
        let documentary = item(id: "documentary", title: "وثائقي", tags: ["وثائقيات"])
        let presentation = HomeCatalogPresentation(
            movies: [family, short, featureLength, documentary],
            series: [],
            channels: [PreviewFixtures.liveChannel],
            favoriteIDs: [],
            continueIDs: []
        )

        XCTAssertEqual(presentation.items(for: .family).map(\.id), ["family"])
        XCTAssertEqual(presentation.items(for: .short).map(\.id), ["short"])
        XCTAssertEqual(presentation.items(for: .documentary).map(\.id), ["documentary"])
        XCTAssertEqual(presentation.items(for: .live).map(\.id), ["preview-channel"])
        XCTAssertEqual(presentation.availableMoods, HomeMood.allCases)
    }

    func testAgeRatingUsesTheCatalogClassificationWithoutInventingAStarScore() {
        var allAges = item(id: "all-ages", title: "للجميع")
        allAges.age_rating = "all"
        var olderAudience = item(id: "older-audience", title: "للكبار")
        olderAudience.age_rating = "16+"

        XCTAssertEqual(allAges.ageRatingLabel, "مناسب للجميع")
        XCTAssertEqual(olderAudience.ageRatingLabel, "التصنيف 16+")
    }

    func testSimilarItemsRequireSharedTagsAndExcludeCurrentItem() {
        let current = item(id: "current", title: "الأصل", tags: ["دراما"])
        let similar = item(id: "similar", title: "قريب", tags: ["دراما", "غموض"])
        let unrelated = item(id: "unrelated", title: "بعيد", tags: ["كوميديا"])
        let presentation = HomeCatalogPresentation(
            movies: [current, similar, unrelated],
            series: [],
            channels: [],
            favoriteIDs: [],
            continueIDs: []
        )

        XCTAssertEqual(presentation.similarItems(to: current).map(\.id), ["similar"])
    }

    func testRecommendationsExcludeSavedAndWatchedItemsAndMatchInterests() {
        let saved = item(id: "saved", title: "محفوظ", tags: ["دراما"])
        let watched = item(id: "watched", title: "بدأته", tags: ["دراما"])
        let recommended = item(id: "recommended", title: "مناسب", tags: ["دراما", "غموض"])
        let unrelated = item(id: "unrelated", title: "مختلف", tags: ["كوميديا"])
        let presentation = HomeCatalogPresentation(
            movies: [saved, watched, recommended, unrelated],
            series: [],
            channels: [],
            favoriteIDs: ["saved"],
            continueIDs: ["watched"]
        )

        XCTAssertEqual(presentation.continueWatchingItems.map(\.id), ["watched"])
        XCTAssertEqual(presentation.profileRecommendations.map(\.id), ["recommended"])
    }

    private func item(
        id: String,
        title: String,
        featured: Bool? = false,
        tags: [String] = [],
        createdAt: String? = nil,
        isKids: Bool = false,
        durationMinutes: Int? = 90
    ) -> CatalogItem {
        CatalogItem(
            id: id,
            title_ar: title,
            poster_url: nil,
            backdrop_url: nil,
            description: nil,
            stream_url: nil,
            quality: nil,
            release_year: nil,
            playback_mode: nil,
            link_health_status: nil,
            status: nil,
            featured: featured,
            genre_tags: tags,
            auto_tags: nil,
            duration_minutes: durationMinutes,
            display_order: nil,
            is_kids: isKids,
            created_at: createdAt,
            rights_status: "approved"
        )
    }
}
