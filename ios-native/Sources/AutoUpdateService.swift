import Foundation
import SwiftUI

@MainActor
final class AutoUpdateService: ObservableObject {
    struct Release: Decodable {
        let tag_name: String
        let name: String?
        let html_url: URL
        let body: String?
        let draft: Bool
        let prerelease: Bool
    }

    @Published private(set) var release: Release?
    @Published private(set) var isChecking = false
    @Published private(set) var message: String?
    @Published private(set) var hasUpdate = false

    // GitHub's global latest release may belong to Android or the web portal.
    // Only compare against releases explicitly tagged for the native iOS app.
    private let releasesURL = URL(string: "https://api.github.com/repos/youef/app_apk/releases?per_page=100")!

    var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    func check() async {
        guard !isChecking else { return }
        isChecking = true
        message = nil
        defer { isChecking = false }

        do {
            var request = URLRequest(url: releasesURL)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("AlEzzTV-iOS", forHTTPHeaderField: "User-Agent")
            request.cachePolicy = .reloadIgnoringLocalCacheData
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw URLError(.badServerResponse)
            }
            let releases = try JSONDecoder().decode([Release].self, from: data)
            guard let latest = releases
                .filter({ !$0.draft && !$0.prerelease && $0.tag_name.hasPrefix("ios-build-") })
                .max(by: { (Self.buildNumber(from: $0.tag_name) ?? 0) < (Self.buildNumber(from: $1.tag_name) ?? 0) }),
                  let latestBuild = Self.buildNumber(from: latest.tag_name) else {
                release = nil
                hasUpdate = false
                message = "لا توجد نسخة مستقرة مخصصة لتطبيق iOS حالياً."
                return
            }
            release = latest
            let installedBuild = Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0") ?? 0
            hasUpdate = latestBuild > installedBuild
            message = hasUpdate ? "تتوفر نسخة أحدث: \(latest.name ?? latest.tag_name)" : "أنت تستخدم أحدث نسخة."
        } catch {
            message = "تعذر التحقق الآن. تأكد من اتصال الإنترنت وحاول مرة أخرى."
        }
    }

    private static func buildNumber(from tag: String) -> Int? {
        guard tag.hasPrefix("ios-build-") else { return nil }
        return Int(tag.dropFirst("ios-build-".count))
    }
}
