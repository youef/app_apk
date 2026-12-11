import Foundation
import Combine

@MainActor
final class CatalogStore: ObservableObject {
    @Published private(set) var movies: [CatalogItem] = []
    @Published private(set) var series: [CatalogItem] = []
    @Published private(set) var channels: [CatalogItem] = []
    @Published private(set) var seasons: [CatalogSeason] = []
    @Published private(set) var episodes: [CatalogEpisode] = []
    @Published private(set) var isLoading = false
    @Published var errorMessage: String?
    private(set) var lastSuccessfulRefreshAt: Date?

    func refreshIfStale(using session: SessionStore? = nil, minimumInterval: TimeInterval = 20) async {
        if let lastSuccessfulRefreshAt,
           Date().timeIntervalSince(lastSuccessfulRefreshAt) < minimumInterval {
            return
        }
        await refresh(using: session)
    }

    func refresh(using session: SessionStore? = nil) async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let token: String
            if let session { token = try await session.validAccessToken() }
            else { throw BackendError.missingSession }
            async let m = Backend.shared.catalog(table: "aseel_movies", accessToken: token)
            async let s = Backend.shared.catalog(table: "aseel_series", accessToken: token)
            async let c = Backend.shared.catalog(table: "aseel_channels", accessToken: token)
            async let se = Backend.shared.seasons(accessToken: token)
            async let ep = Backend.shared.episodes(accessToken: token)
            let result = try await (m, s, c, se, ep)
            movies = result.0
            series = result.1
            channels = result.2
            seasons = result.3
            episodes = result.4
            AlezzNotifications.compareAndNotify(items: movies + series, episodes: episodes, channels: channels)
            lastSuccessfulRefreshAt = Date()
            errorMessage = nil
        } catch { errorMessage = error.localizedDescription }
    }

    func seasons(for item: CatalogItem) -> [CatalogSeason] {
        seasons.filter { $0.series_id == item.id }.sorted { $0.number < $1.number }
    }

    func episodes(for season: CatalogSeason) -> [CatalogEpisode] {
        episodes.filter { $0.season_id == season.id }.sorted { $0.number < $1.number }
    }
}

struct CatalogSeason: Identifiable, Decodable, Hashable {
    let id: String
    let series_id: String
    let number: Int
    let title_ar: String?
    var title: String { title_ar?.isEmpty == false ? title_ar! : "الموسم \(number)" }
}

struct CatalogEpisode: Identifiable, Decodable, Hashable {
    let id: String
    let season_id: String
    let number: Int
    let title_ar: String
    let description: String?
    let poster_url: String?
    let duration_minutes: Int?
    let stream_url: String?
    let status: String?
    let link_health_status: String?
    var title: String { title_ar.isEmpty ? "الحلقة \(number)" : title_ar }
    var artwork: URL? { URL(string: poster_url ?? "") }
    var playableURL: URL? {
        guard let raw = stream_url, let url = URL(string: raw), url.scheme?.lowercased() == "https" else { return nil }
        return url
    }
}
