import Foundation

enum AlezzLocalAccountData {
    static func clear() -> Bool {
        let defaults = UserDefaults.standard
        [
            "alezz_favorites_by_profile_v1",
            "alezz_continue_by_profile_v1",
            "alezz_active_profile_id",
            "alezz_active_profile_owner_id",
        ].forEach { defaults.removeObject(forKey: $0) }

        let watchKeys = defaults.dictionaryRepresentation().keys.filter {
            $0.hasPrefix("alezz_watch_seconds_") || $0.hasPrefix("alezz_watch_completed_")
        }
        watchKeys.forEach { defaults.removeObject(forKey: $0) }
        return AlezzDownloads.deleteAll()
    }
}
