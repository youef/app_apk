import Foundation

enum DistributionPolicy {
    private static var isSideStore: Bool {
        (Bundle.main.object(forInfoDictionaryKey: "ALEZZ_DISTRIBUTION") as? String)?
            .caseInsensitiveCompare("sidestore") == .orderedSame
    }

    static var allowsExternalSubscriptionLinks: Bool {
        isSideStore
    }

    static var allowsUnmoderatedSocialFeatures: Bool { isSideStore }

    static func hasApprovedRights(_ status: String?) -> Bool {
        status?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "approved"
    }
}
