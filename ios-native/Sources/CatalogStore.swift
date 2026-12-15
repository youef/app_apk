import Foundation
import Combine

@MainActor
final class CatalogStore: ObservableObject {
    @Published private(set) var movies: [CatalogItem] = []
    @Published private(set) var series: [CatalogItem] = []
    @Published private(set) var channels: [CatalogItem] = []
    @Published private(set) var seasons: [CatalogSeason] = []
    @Published private(set) var episodes: [CatalogEpisode] = []
    @Published private(set) var programs: [CatalogProgram] = []
    @Published private(set) var programsByChannel: [String: [CatalogProgram]] = [:]
    @Published private(set) var programsErrorMessage: String?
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
            programs = snapshot.programs
            programsByChannel = Dictionary(grouping: snapshot.programs, by: \.channel_id)
            programsErrorMessage = snapshot.programsError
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

    func programSchedule(for channelID: String, at date: Date = Date()) -> ChannelProgramSchedule {
        ChannelProgramSchedule(programs: programsByChannel[channelID] ?? [], at: date)
    }
}

struct CatalogProgram: Decodable, Identifiable, Hashable {
    let id: String
    let channel_id: String
    let title_ar: String
    let description: String?
    let starts_at: String
    let ends_at: String

    var title: String {
        let trimmed = title_ar.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "برنامج بلا عنوان" : trimmed
    }
    var startsAt: Date? { Self.parseDate(starts_at) }
    var endsAt: Date? { Self.parseDate(ends_at) }

    private static func parseDate(_ value: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: value) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: value)
    }
}

struct ChannelProgramSchedule {
    let current: CatalogProgram?
    let next: CatalogProgram?

    init(programs: [CatalogProgram], at date: Date = Date()) {
        let ordered = programs.compactMap { program -> (CatalogProgram, Date, Date)? in
            guard let start = program.startsAt, let end = program.endsAt, end > start else { return nil }
            return (program, start, end)
        }.sorted { $0.1 < $1.1 }
        let currentProgram = ordered.first { $0.1 <= date && date < $0.2 }
        current = currentProgram.map { $0.0 }
        let nextStart = currentProgram.map { $0.2 } ?? date
        let nextProgram = ordered.first { $0.1 >= nextStart && $0.1 > date }
        next = nextProgram.map { $0.0 }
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
