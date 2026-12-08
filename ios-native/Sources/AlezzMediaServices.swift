import Foundation
import CryptoKit
import UserNotifications

enum AlezzNotifications {
    static let enabledKey = "alezz_new_content_notifications"

    static func requestPermission() async -> Bool {
        do {
            return try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        } catch { return false }
    }

    static func compareAndNotify(items: [CatalogItem], episodes: [CatalogEpisode]) {
        let defaults = UserDefaults.standard
        let current = Dictionary(uniqueKeysWithValues: items.map { ("item:\($0.id)", $0.title) } + episodes.map { ("episode:\($0.id)", "\($0.title)") })
        let key = "alezz_catalog_snapshot_v1"
        guard let data = defaults.data(forKey: key),
              let previous = try? JSONDecoder().decode([String: String].self, from: data) else {
            if let data = try? JSONEncoder().encode(current) { defaults.set(data, forKey: key) }
            return
        }
        if let data = try? JSONEncoder().encode(current) { defaults.set(data, forKey: key) }
        guard defaults.bool(forKey: enabledKey) else { return }
        let added = current.filter { previous[$0.key] == nil }.map(\.value).prefix(4)
        guard !added.isEmpty else { return }
        let content = UNMutableNotificationContent()
        content.title = "محتوى جديد على العز TV"
        content.body = added.count == 1 ? "تمت إضافة \(added.first!) إلى مكتبتك." : "تمت إضافة \(added.count) أعمال جديدة إلى مكتبتك."
        content.sound = .default
        let request = UNNotificationRequest(identifier: "alezz-new-content-\(UUID().uuidString)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}

enum AlezzDownloads {
    static func localURL(for remoteURL: URL) -> URL? {
        let name = SHA256.hash(data: Data(remoteURL.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
        let ext = remoteURL.pathExtension.isEmpty ? "mp4" : remoteURL.pathExtension
        let url = directory.appendingPathComponent(name).appendingPathExtension(ext)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    static func download(_ remoteURL: URL) async throws -> URL {
        let path = remoteURL.path.lowercased()
        guard !path.hasSuffix(".m3u8") && !path.hasSuffix(".mpd") else {
            throw DownloadError.unsupportedStream
        }
        guard ["https"].contains(remoteURL.scheme?.lowercased() ?? ""),
              ["mp4", "mov", "m4v", "mp3", "m4a"].contains(remoteURL.pathExtension.lowercased()) else {
            throw DownloadError.unsupportedFile
        }
        if let existing = localURL(for: remoteURL) { return existing }
        let (temporary, response) = try await URLSession.shared.download(from: remoteURL)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw DownloadError.serverRejected
        }
        let name = SHA256.hash(data: Data(remoteURL.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
        let destination = directory.appendingPathComponent(name).appendingPathExtension(remoteURL.pathExtension)
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: temporary, to: destination)
        return destination
    }

    private static var directory: URL {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("AlezzDownloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    enum DownloadError: LocalizedError {
        case unsupportedStream, unsupportedFile, serverRejected
        var errorDescription: String? {
            switch self {
            case .unsupportedStream: return "هذا مصدر بث HLS أو DASH ولا يدعم التنزيل المباشر داخل التطبيق."
            case .unsupportedFile: return "صيغة هذا الرابط غير مدعومة للتنزيل."
            case .serverRejected: return "رفض خادم المحتوى طلب التنزيل."
            }
        }
    }
}
