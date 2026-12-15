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
    private let repository: CatalogRepository
    private let onCatalogUpdated: ([CatalogItem], [CatalogEpisode], [CatalogItem]) -> Void

    init(
        repository: CatalogRepository? = nil,
        onCatalogUpdated: @escaping ([CatalogItem], [CatalogEpisode], [CatalogItem]) -> Void = {
            AlezzNotifications.compareAndNotify(items: $0, episodes: $1, channels: $2)
        }
    ) {
        self.repository = repository ?? BackendCatalogRepository()
        self.onCatalogUpdated = onCatalogUpdated
    }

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
            await loadCatalog(accessToken: token)
        } catch {
            AppDiagnostics.record(error, operation: .catalogRefresh)
            errorMessage = error.localizedDescription
        }
    }

    func refresh(accessToken: String) async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        await loadCatalog(accessToken: accessToken)
    }

    private func loadCatalog(accessToken: String) async {
        do {
            let snapshot = CatalogRightsPolicy.approvedSnapshot(
                try await repository.loadCatalog(accessToken: accessToken)
            )
            let approvedDownloadIDs = Set((snapshot.movies + snapshot.series + snapshot.channels).map(\.id)
                + snapshot.episodes.map(\.id))
            let downloadsCleaned = AlezzDownloads.reconcileRights(approvedContentIDs: approvedDownloadIDs)
            movies = snapshot.movies
            series = snapshot.series
            channels = snapshot.channels
            seasons = snapshot.seasons
            episodes = snapshot.episodes
            onCatalogUpdated(movies + series, episodes, channels)
            lastSuccessfulRefreshAt = Date()
            errorMessage = downloadsCleaned ? nil : "تعذر حذف بعض التنزيلات التي لم تعد مصرحاً بها."
        } catch {
            AppDiagnostics.record(error, operation: .catalogRefresh)
            errorMessage = error.localizedDescription
        }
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
    let rights_status: String?
    var title: String { title_ar.isEmpty ? "الحلقة \(number)" : title_ar }
    var artwork: URL? { URL(string: poster_url ?? "") }
    var playableURL: URL? {
        guard status == "published", DistributionPolicy.hasApprovedRights(rights_status),
              let raw = stream_url, let url = URL(string: raw), url.scheme?.lowercased() == "https" else { return nil }
        return url
    }
}
