import XCTest
@testable import AlEzzTV

@MainActor
final class CatalogStoreTests: XCTestCase {
    func testRefreshPublishesRelatedCatalogDataAndClearsLoadingState() async {
        let expected = CatalogSnapshot(
            movies: [],
            series: [],
            channels: [],
            seasons: [CatalogSeason(id: "season-1", series_id: "series-1", number: 1, title_ar: nil)],
            episodes: [CatalogEpisode(
                id: "episode-1",
                season_id: "season-1",
                number: 1,
                title_ar: "الحلقة الأولى",
                description: nil,
                poster_url: nil,
                duration_minutes: 30,
                stream_url: nil,
                status: "published",
                link_health_status: nil,
                rights_status: "approved"
            )],
            programs: [CatalogProgram(
                id: "program-1",
                channel_id: "channel-1",
                title_ar: "البرنامج الحالي",
                description: nil,
                starts_at: "2026-12-15T11:00:00Z",
                ends_at: "2026-12-15T12:00:00Z"
            )]
        )
        let repository = StubCatalogRepository(result: .success(expected))
        let store = CatalogStore(repository: repository, onCatalogUpdated: { _, _, _ in })

        await store.refresh(accessToken: "test-token")

        XCTAssertEqual(repository.receivedAccessToken, "test-token")
        XCTAssertEqual(store.seasons, expected.seasons)
        XCTAssertEqual(store.episodes, expected.episodes)
        XCTAssertEqual(store.programs, expected.programs)
        XCTAssertNil(store.programsErrorMessage)
        XCTAssertNotNil(store.lastSuccessfulRefreshAt)
        XCTAssertNil(store.errorMessage)
        XCTAssertFalse(store.isLoading)
    }

    func testRefreshHidesCatalogItemsAndEpisodesWithoutApprovedRights() async {
        let movie = CatalogItem(
            id: "movie-1", title_ar: "مصرح", poster_url: nil, backdrop_url: nil, description: nil,
            stream_url: "https://example.com/movie.mp4", quality: nil, release_year: nil, playback_mode: nil,
            link_health_status: nil, status: "published", featured: nil, genre_tags: nil, auto_tags: nil,
            duration_minutes: nil, display_order: nil, is_kids: nil, created_at: nil, rights_status: "approved"
        )
        let unverifiedMovie = CatalogItem(
            id: "movie-2", title_ar: "غير مؤكد", poster_url: nil, backdrop_url: nil, description: nil,
            stream_url: "https://example.com/unverified.mp4", quality: nil, release_year: nil, playback_mode: nil,
            link_health_status: nil, status: "published", featured: nil, genre_tags: nil, auto_tags: nil,
            duration_minutes: nil, display_order: nil, is_kids: nil, created_at: nil, rights_status: nil
        )
        let approvedChannel = CatalogItem(
            id: "channel-1", title_ar: "قناة مصرّح بها", poster_url: nil, backdrop_url: nil, description: nil,
            stream_url: "https://example.com/channel.m3u8", quality: nil, release_year: nil, playback_mode: nil,
            link_health_status: "healthy", status: "published", featured: nil, genre_tags: nil, auto_tags: nil,
            duration_minutes: nil, display_order: nil, is_kids: nil, created_at: nil, rights_status: "approved"
        )
        let unverifiedChannel = CatalogItem(
            id: "channel-2", title_ar: "قناة غير مصرّح بها", poster_url: nil, backdrop_url: nil, description: nil,
            stream_url: "https://example.com/unverified.m3u8", quality: nil, release_year: nil, playback_mode: nil,
            link_health_status: "healthy", status: "published", featured: nil, genre_tags: nil, auto_tags: nil,
            duration_minutes: nil, display_order: nil, is_kids: nil, created_at: nil, rights_status: "pending"
        )
        let approvedSeries = CatalogItem(
            id: "series-1", title_ar: "مسلسل مصرّح", poster_url: nil, backdrop_url: nil, description: nil,
            stream_url: nil, quality: nil, release_year: nil, playback_mode: nil,
            link_health_status: nil, status: "published", featured: nil, genre_tags: nil, auto_tags: nil,
            duration_minutes: nil, display_order: nil, is_kids: nil, created_at: nil, rights_status: nil
        )
        let unverifiedSeries = CatalogItem(
            id: "series-2", title_ar: "مسلسل غير مصرّح", poster_url: nil, backdrop_url: nil, description: nil,
            stream_url: nil, quality: nil, release_year: nil, playback_mode: nil,
            link_health_status: nil, status: "published", featured: nil, genre_tags: nil, auto_tags: nil,
            duration_minutes: nil, display_order: nil, is_kids: nil, created_at: nil, rights_status: nil
        )
        let approvedEpisode = CatalogEpisode(
            id: "episode-1", season_id: "season-1", number: 1, title_ar: "مصرح",
            description: nil, poster_url: nil, duration_minutes: nil, stream_url: "https://example.com/episode.mp4",
            status: "published", link_health_status: nil, rights_status: "approved"
        )
        let unverifiedEpisode = CatalogEpisode(
            id: "episode-2", season_id: "season-2", number: 1, title_ar: "غير مؤكد",
            description: nil, poster_url: nil, duration_minutes: nil, stream_url: "https://example.com/unverified.mp4",
            status: "published", link_health_status: nil, rights_status: "pending"
        )
        let snapshot = CatalogSnapshot(
            movies: [movie, unverifiedMovie],
            series: [approvedSeries, unverifiedSeries],
            channels: [approvedChannel, unverifiedChannel],
            seasons: [
                CatalogSeason(id: "season-1", series_id: "series-1", number: 1, title_ar: nil),
                CatalogSeason(id: "season-2", series_id: "series-2", number: 1, title_ar: nil)
            ],
            episodes: [approvedEpisode, unverifiedEpisode]
        )
        let store = CatalogStore(repository: StubCatalogRepository(result: .success(snapshot)), onCatalogUpdated: { _, _, _ in })

        await store.refresh(accessToken: "test-token")

        XCTAssertEqual(store.movies.map(\.id), ["movie-1"])
        XCTAssertEqual(store.movies.first?.playableURL?.absoluteString, "https://example.com/movie.mp4")
        XCTAssertNil(unverifiedMovie.playableURL)
        XCTAssertEqual(store.series.map(\.id), ["series-1"])
        XCTAssertEqual(store.channels.map(\.id), ["channel-1"])
        XCTAssertNil(unverifiedChannel.playableURL)
        XCTAssertEqual(store.episodes.map(\.id), ["episode-1"])
        XCTAssertEqual(store.episodes.first?.playableURL?.absoluteString, "https://example.com/episode.mp4")
        XCTAssertNil(unverifiedEpisode.playableURL)
        XCTAssertEqual(store.seasons.map(\.id), ["season-1"])
    }

    func testRefreshSurfacesRepositoryFailureAndAlwaysStopsLoading() async {
        let repository = StubCatalogRepository(result: .failure(StubError.unavailable))
        let store = CatalogStore(repository: repository, onCatalogUpdated: { _, _, _ in })

        await store.refresh(accessToken: "test-token")

        XCTAssertEqual(store.errorMessage, "catalog unavailable")
        XCTAssertNil(store.lastSuccessfulRefreshAt)
        XCTAssertFalse(store.isLoading)
    }

    func testProgramScheduleChoosesCurrentAndNextProgramInTimeOrder() {
        let programs = [
            CatalogProgram(
                id: "next", channel_id: "channel-1", title_ar: "التالي",
                description: nil, starts_at: "2026-12-15T11:45:00Z", ends_at: "2026-12-15T12:30:00Z"
            ),
            CatalogProgram(
                id: "past", channel_id: "channel-1", title_ar: "السابق",
                description: nil, starts_at: "2026-12-15T10:00:00Z", ends_at: "2026-12-15T11:00:00Z"
            ),
            CatalogProgram(
                id: "current", channel_id: "channel-1", title_ar: "الحالي",
                description: nil, starts_at: "2026-12-15T11:00:00Z", ends_at: "2026-12-15T11:45:00Z"
            )
        ]
        let now = ISO8601DateFormatter().date(from: "2026-12-15T11:20:00Z")!
        let schedule = ChannelProgramSchedule(programs: programs, at: now)

        XCTAssertEqual(schedule.current?.id, "current")
        XCTAssertEqual(schedule.next?.id, "next")
    }

    func testEPGErrorIsKeptSeparateFromTheLoadedCatalog() async {
        let expected = CatalogSnapshot(
            movies: [PreviewFixtures.featuredMovie],
            series: [],
            channels: [],
            seasons: [],
            episodes: [],
            programsError: "دليل البرامج غير متاح"
        )
        let store = CatalogStore(repository: StubCatalogRepository(result: .success(expected)), onCatalogUpdated: { _, _, _ in })

        await store.refresh(accessToken: "test-token")

        XCTAssertEqual(store.movies.map(\.id), ["preview-featured"])
        XCTAssertEqual(store.programsErrorMessage, "دليل البرامج غير متاح")
        XCTAssertNil(store.errorMessage)
    }
}

@MainActor
private final class StubCatalogRepository: CatalogRepository {
    enum Result {
        case success(CatalogSnapshot)
        case failure(Error)
    }

    let result: Result
    private(set) var receivedAccessToken: String?

    init(result: Result) {
        self.result = result
    }

    func loadCatalog(accessToken: String) async throws -> CatalogSnapshot {
        receivedAccessToken = accessToken
        switch result {
        case .success(let snapshot): return snapshot
        case .failure(let error): throw error
        }
    }
}

private enum StubError: LocalizedError {
    case unavailable

    var errorDescription: String? { "catalog unavailable" }
}
