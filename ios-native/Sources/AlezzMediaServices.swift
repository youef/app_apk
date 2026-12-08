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

struct AlezzDownloadRecord: Codable, Identifiable {
    let id: String
    let title: String
    let collectionTitle: String?
    let kind: String
    let localFileName: String
    let remoteURL: String
    let downloadedAt: Date
    let expiresAt: Date
}

enum AlezzDownloads {
    private static let recordsKey = "alezz_download_records_v2"
    private static let lifetime: TimeInterval = 30 * 24 * 60 * 60

    static func localURL(for remoteURL: URL) -> URL? {
        let name = fileStem(for: remoteURL)
        let ext = remoteURL.pathExtension.isEmpty ? "mp4" : remoteURL.pathExtension
        let url = directory.appendingPathComponent(name).appendingPathExtension(ext)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    static func download(_ remoteURL: URL, title: String = "محتوى محفوظ", collectionTitle: String? = nil,
                         kind: String = "فيلم", id: String? = nil) async throws -> URL {
        cleanupExpired()
        let path = remoteURL.path.lowercased()
        guard !path.hasSuffix(".m3u8") && !path.hasSuffix(".mpd") else {
            throw DownloadError.unsupportedStream
        }
        guard remoteURL.scheme?.lowercased() == "https",
              ["mp4", "mov", "m4v", "mp3", "m4a"].contains(remoteURL.pathExtension.lowercased()) else {
            throw DownloadError.unsupportedFile
        }
        let name = fileStem(for: remoteURL)
        let ext = remoteURL.pathExtension.isEmpty ? "mp4" : remoteURL.pathExtension
        let destination = directory.appendingPathComponent(name).appendingPathExtension(ext)
        if !FileManager.default.fileExists(atPath: destination.path) {
            let (temporary, response) = try await URLSession.shared.download(from: remoteURL)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw DownloadError.serverRejected
            }
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: temporary, to: destination)
        }
        var records = loadRecords().filter { $0.localFileName != destination.lastPathComponent }
        let now = Date()
        records.append(AlezzDownloadRecord(id: id ?? UUID().uuidString, title: title,
            collectionTitle: collectionTitle, kind: kind, localFileName: destination.lastPathComponent,
            remoteURL: remoteURL.absoluteString, downloadedAt: now, expiresAt: now.addingTimeInterval(lifetime)))
        save(records)
        return destination
    }

    static func localURL(for record: AlezzDownloadRecord) -> URL? {
        let url = directory.appendingPathComponent(record.localFileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    static func records() -> [AlezzDownloadRecord] {
        cleanupExpired()
        return loadRecords().sorted { $0.downloadedAt > $1.downloadedAt }
    }

    static func delete(_ record: AlezzDownloadRecord) {
        let file = directory.appendingPathComponent(record.localFileName)
        try? FileManager.default.removeItem(at: file)
        save(loadRecords().filter { $0.id != record.id })
    }

    static func deleteAll() {
        for record in loadRecords() {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(record.localFileName))
        }
        save([])
    }

    static func cleanupExpired() {
        let now = Date()
        let records = loadRecords()
        let expired = records.filter { $0.expiresAt <= now }
        for record in expired {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(record.localFileName))
        }
        if !expired.isEmpty { save(records.filter { $0.expiresAt > now }) }
    }

    private static func loadRecords() -> [AlezzDownloadRecord] {
        guard let data = UserDefaults.standard.data(forKey: recordsKey),
              let records = try? JSONDecoder().decode([AlezzDownloadRecord].self, from: data) else { return [] }
        return records
    }

    private static func save(_ records: [AlezzDownloadRecord]) {
        guard let data = try? JSONEncoder().encode(records) else { return }
        UserDefaults.standard.set(data, forKey: recordsKey)
    }

    private static func fileStem(for remoteURL: URL) -> String {
        SHA256.hash(data: Data(remoteURL.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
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
