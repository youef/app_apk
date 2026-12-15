import XCTest
@testable import AlEzzTV

final class WatchProgressTests: XCTestCase {
    func testWatchProgressIsIsolatedPerProfile() throws {
        let suiteName = "WatchProgressTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        WatchProgress.save(125, for: "movie-1", profileID: "profile-a", defaults: defaults)
        WatchProgress.save(45, for: "movie-1", profileID: "profile-b", defaults: defaults)
        WatchProgress.markCompleted("movie-1", profileID: "profile-a", defaults: defaults)

        XCTAssertEqual(WatchProgress.seconds(for: "movie-1", profileID: "profile-a", defaults: defaults), 125)
        XCTAssertEqual(WatchProgress.seconds(for: "movie-1", profileID: "profile-b", defaults: defaults), 45)
        XCTAssertTrue(WatchProgress.isCompleted("movie-1", profileID: "profile-a", defaults: defaults))
        XCTAssertFalse(WatchProgress.isCompleted("movie-1", profileID: "profile-b", defaults: defaults))
    }
}
