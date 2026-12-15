import SwiftUI
import AVKit
import Kingfisher
import UIKit

struct EpisodeQueueItem: Identifiable {
    let id: String
    let url: URL
    let title: String
}
enum WatchProgress {
    static func key(_ id: String, profileID explicitProfileID: String? = nil, defaults: UserDefaults = .standard) -> String {
        let profileID = explicitProfileID ?? (defaults.string(forKey: "alezz_active_profile_id") ?? "")
        return profileID.isEmpty ? "alezz_watch_seconds_\(id)" : "alezz_watch_seconds_\(profileID)_\(id)"
    }
    static func seconds(for id: String, profileID: String? = nil, defaults: UserDefaults = .standard) -> Double {
        defaults.double(forKey: key(id, profileID: profileID, defaults: defaults))
    }
    static func save(_ seconds: Double, for id: String, profileID: String? = nil, defaults: UserDefaults = .standard) {
        defaults.set(seconds, forKey: key(id, profileID: profileID, defaults: defaults))
    }
    static func markCompleted(_ id: String, profileID: String? = nil, defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: "alezz_watch_completed_\(key(id, profileID: profileID, defaults: defaults))")
    }
    static func isCompleted(_ id: String, profileID: String? = nil, defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: "alezz_watch_completed_\(key(id, profileID: profileID, defaults: defaults))")
    }
    static func fraction(for item: CatalogItem) -> CGFloat? {
        guard let minutes = item.duration_minutes, minutes > 0 else { return nil }
        let fraction = seconds(for: item.id) / (Double(minutes) * 60)
        return fraction > 0 ? CGFloat(min(0.98, fraction)) : nil
    }
}
