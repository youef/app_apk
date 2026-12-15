#if DEBUG
import Foundation

enum UITestSupport {
    private static let arguments = ProcessInfo.processInfo.arguments
    static var isRunning: Bool {
        arguments.contains("--ui-testing") || isAuthenticatedScenario
    }
    static var isAuthenticatedScenario: Bool {
        arguments.contains("--ui-testing-authenticated")
    }
}

@MainActor
struct UITestCatalogRepository: CatalogRepository {
    func loadCatalog(accessToken: String) async throws -> CatalogSnapshot {
        CatalogSnapshot(
            movies: [PreviewFixtures.featuredMovie],
            series: [],
            channels: [PreviewFixtures.liveChannel],
            seasons: [],
            episodes: []
        )
    }
}
#endif
