import Foundation

struct CatalogSnapshot {
    let movies: [CatalogItem]
    let series: [CatalogItem]
    let channels: [CatalogItem]
    let seasons: [CatalogSeason]
    let episodes: [CatalogEpisode]
    let programs: [CatalogProgram]
    let programsError: String?

    init(
        movies: [CatalogItem],
        series: [CatalogItem],
        channels: [CatalogItem],
        seasons: [CatalogSeason],
        episodes: [CatalogEpisode],
        programs: [CatalogProgram] = [],
        programsError: String? = nil
    ) {
        self.movies = movies
        self.series = series
        self.channels = channels
        self.seasons = seasons
        self.episodes = episodes
        self.programs = programs
        self.programsError = programsError
    }
}

@MainActor
protocol CatalogRepository {
    func loadCatalog(accessToken: String) async throws -> CatalogSnapshot
}

@MainActor
struct BackendCatalogRepository: CatalogRepository {
    func loadCatalog(accessToken: String) async throws -> CatalogSnapshot {
        async let movies = Backend.shared.catalog(table: "aseel_movies", accessToken: accessToken)
        async let channels = Backend.shared.catalog(table: "aseel_channels", accessToken: accessToken)
        async let seasons = Backend.shared.seasons(accessToken: accessToken)
        async let episodes = Backend.shared.episodes(accessToken: accessToken)
        let initial = try await (movies, channels, seasons, episodes)
        let approvedSeasonIDs = Set(initial.3
            .filter { $0.status == "published" && DistributionPolicy.hasApprovedRights($0.rights_status) }
            .map(\.season_id))
        let eligibleSeriesIDs = Set(initial.2
            .filter { approvedSeasonIDs.contains($0.id) }
            .map(\.series_id))
        let series = try await Backend.shared.catalog(
            table: "aseel_series",
            accessToken: accessToken,
            itemIDs: Array(eligibleSeriesIDs)
        )
        let programs: [CatalogProgram]
        let programsError: String?
        do {
            programs = try await Backend.shared.catalogPrograms(
                channelIDs: initial.1.map(\.id),
                accessToken: accessToken
            )
            programsError = nil
        } catch {
            AppDiagnostics.record(error, operation: .catalogRefresh)
            programs = []
            programsError = error.localizedDescription
        }
        return CatalogSnapshot(
            movies: initial.0,
            series: series,
            channels: initial.1,
            seasons: initial.2,
            episodes: initial.3,
            programs: programs,
            programsError: programsError
        )
    }
}
