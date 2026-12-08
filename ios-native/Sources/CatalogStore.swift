import Foundation
import Combine

@MainActor
final class CatalogStore: ObservableObject {
    @Published private(set) var movies: [CatalogItem] = []
    @Published private(set) var series: [CatalogItem] = []
    @Published private(set) var channels: [CatalogItem] = []
    @Published private(set) var isLoading = false
    @Published var errorMessage: String?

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
            let result = try await (m, s, c)
            movies = result.0
            series = result.1
            channels = result.2
            errorMessage = nil
        } catch { errorMessage = error.localizedDescription }
    }
}
