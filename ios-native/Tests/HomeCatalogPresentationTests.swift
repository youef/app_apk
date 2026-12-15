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
        createdAt: String? = nil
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
            duration_minutes: 90,
            display_order: nil,
            is_kids: nil,
            created_at: createdAt,
            rights_status: "approved"
        )
    }
}
