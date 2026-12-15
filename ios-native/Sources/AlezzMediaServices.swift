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

    static func compareAndNotify(items: [CatalogItem], episodes: [CatalogEpisode], channels: [CatalogItem] = []) {
        let defaults = UserDefaults.standard
        let current = Dictionary(uniqueKeysWithValues: items.map { ("item:\($0.id)", $0.title) } + channels.map { ("channel:\($0.id)", $0.title) } + episodes.map { ("episode:\($0.id)", "\($0.title)") })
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
    let rights_status: String?
    let downloadedAt: Date
    let expiresAt: Date
}

enum AlezzDownloads {
    private static let recordsKey = "alezz_download_records_v2"
    private static let lifetime: TimeInterval = 30 * 24 * 60 * 60
    private static let maximumFileBytes: Int64 = 2 * 1024 * 1024 * 1024
    private static let maximumLibraryBytes: Int64 = 4 * 1024 * 1024 * 1024

    static func localURL(for remoteURL: URL) -> URL? {
        let name = fileStem(for: remoteURL)
        let ext = remoteURL.pathExtension.isEmpty ? "mp4" : remoteURL.pathExtension
        let url = directory.appendingPathComponent(name).appendingPathExtension(ext)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    static func download(_ remoteURL: URL, title: String = "محتوى محفوظ", collectionTitle: String? = nil,
                         kind: String = "فيلم", id: String? = nil, rightsStatus: String?) async throws -> URL {
        cleanupExpired()
        guard DistributionPolicy.hasApprovedRights(rightsStatus) else {
            throw DownloadError.unverifiedRights
        }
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
            defer { try? FileManager.default.removeItem(at: temporary) }
            guard response.url?.scheme?.lowercased() == "https" else {
                throw DownloadError.insecureRedirect
            }
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw DownloadError.serverRejected
            }
            let attributes = try FileManager.default.attributesOfItem(atPath: temporary.path)
            let fileBytes = (attributes[.size] as? NSNumber)?.int64Value ?? 0
            guard fileBytes > 0 else { throw DownloadError.serverRejected }
            guard fileBytes <= maximumFileBytes else { throw DownloadError.fileTooLarge }

            let libraryBytes = directoryFileBytes()
            guard libraryBytes + fileBytes <= maximumLibraryBytes else {
                throw DownloadError.libraryLimitReached
            }

            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: temporary, to: destination)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var protectedURL = destination
            try? protectedURL.setResourceValues(values)
            try? FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                ofItemAtPath: destination.path
            )
        }
        let previousRecords = loadRecords()
        let recordID = id ?? UUID().uuidString
        let recordsToKeep = previousRecords.filter {
            $0.localFileName != destination.lastPathComponent && (id == nil || $0.id != recordID)
        }
        let now = Date()
        let updatedRecords = recordsToKeep + [AlezzDownloadRecord(id: recordID, title: title,
            collectionTitle: collectionTitle, kind: kind, localFileName: destination.lastPathComponent,
            remoteURL: sanitizedURLString(remoteURL), rights_status: rightsStatus,
            downloadedAt: now, expiresAt: now.addingTimeInterval(lifetime))]
        save(updatedRecords)

        // Remove files whose records were replaced, but never remove the newly saved destination.
        let retainedFileNames = Set(updatedRecords.map(\.localFileName))
        for oldRecord in previousRecords where !retainedFileNames.contains(oldRecord.localFileName) {
            if isSafeLocalFileName(oldRecord.localFileName) {
                try? FileManager.default.removeItem(at: directory.appendingPathComponent(oldRecord.localFileName))
            }
        }
        return destination
    }

    static func localURL(for record: AlezzDownloadRecord) -> URL? {
        guard isSafeLocalFileName(record.localFileName) else { return nil }
        let url = directory.appendingPathComponent(record.localFileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    static func fileSizeBytes(for record: AlezzDownloadRecord) -> Int64? {
        guard let url = localURL(for: record),
              let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attributes[.size] as? NSNumber else { return nil }
        return size.int64Value
    }

    static func records() -> [AlezzDownloadRecord] {
        cleanupExpired()
        return loadRecords()
            .filter { DistributionPolicy.hasApprovedRights($0.rights_status) }
            .sorted { $0.downloadedAt > $1.downloadedAt }
    }

    static func reconcileRights(approvedContentIDs: Set<String>) -> Bool {
        let records = loadRecords()
        let retained = records.filter {
            approvedContentIDs.contains($0.id) && DistributionPolicy.hasApprovedRights($0.rights_status)
        }
        let retainedIDs = Set(retained.map(\.id))
        var cleanupSucceeded = true
        for record in records where !retainedIDs.contains(record.id) {
            guard isSafeLocalFileName(record.localFileName) else { continue }
            let file = directory.appendingPathComponent(record.localFileName)
            guard FileManager.default.fileExists(atPath: file.path) else { continue }
            do {
                try FileManager.default.removeItem(at: file)
            } catch {
                cleanupSucceeded = false
                AppDiagnostics.record(error, operation: .catalogRefresh)
            }
        }
        save(retained)
        return cleanupSucceeded
    }

    static func storageUsageBytes() -> Int64 {
        directoryFileBytes()
    }

    static func availableDeviceBytes() -> Int64? {
        guard let values = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory()),
              let free = values[.systemFreeSize] as? NSNumber else { return nil }
        return free.int64Value
    }

    static func delete(_ record: AlezzDownloadRecord) {
        if isSafeLocalFileName(record.localFileName) {
            let file = directory.appendingPathComponent(record.localFileName)
            try? FileManager.default.removeItem(at: file)
        }
        save(loadRecords().filter { $0.id != record.id })
    }

    @discardableResult
    static func deleteAll() -> Bool {
        do {
            try FileManager.default.removeItem(at: directory)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            AppDiagnostics.record(error, operation: .accountDeletion)
            save([])
            return false
        }
        save([])
        return true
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
        var changed = false
        let sanitized = records.compactMap { record -> AlezzDownloadRecord? in
            guard isSafeLocalFileName(record.localFileName),
                  FileManager.default.fileExists(atPath: directory.appendingPathComponent(record.localFileName).path),
                  let url = URL(string: record.remoteURL) else {
                changed = true
                return nil
            }
            let safeURL = sanitizedURLString(url)
            guard safeURL != record.remoteURL else { return record }
            changed = true
            return AlezzDownloadRecord(id: record.id, title: record.title,
                collectionTitle: record.collectionTitle, kind: record.kind,
                localFileName: record.localFileName, remoteURL: safeURL, rights_status: record.rights_status,
                downloadedAt: record.downloadedAt, expiresAt: record.expiresAt)
        }
        if changed { save(sanitized) }
        return sanitized
    }

    private static func save(_ records: [AlezzDownloadRecord]) {
        guard let data = try? JSONEncoder().encode(records) else { return }
        UserDefaults.standard.set(data, forKey: recordsKey)
    }

    private static func isSafeLocalFileName(_ name: String) -> Bool {
        guard !name.isEmpty, name != ".", name != "..",
              URL(fileURLWithPath: name).lastPathComponent == name,
              !name.contains("/") && !name.contains("\\") else { return false }
        return true
    }

    private static func fileStem(for remoteURL: URL) -> String {
        let stableIdentity = (remoteURL.host ?? "") + remoteURL.path
        return SHA256.hash(data: Data(stableIdentity.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private static func sanitizedURLString(_ remoteURL: URL) -> String {
        guard var components = URLComponents(url: remoteURL, resolvingAgainstBaseURL: false) else {
            return "\(remoteURL.scheme ?? "https")://\(remoteURL.host ?? "")\(remoteURL.path)"
        }
        components.query = nil
        components.fragment = nil
        return components.string ?? "\(remoteURL.scheme ?? "https")://\(remoteURL.host ?? "")\(remoteURL.path)"
    }

    private static func directoryFileBytes() -> Int64 {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles]
        )) ?? []
        return urls.reduce(Int64(0)) { total, url in
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return total + Int64(size)
        }
    }

    private static var directory: URL {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("AlezzDownloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var protectedURL = url
        try? protectedURL.setResourceValues(values)
        try? FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
            ofItemAtPath: url.path
        )
        return url
    }

    enum DownloadError: LocalizedError {
        case unsupportedStream, unsupportedFile, serverRejected, fileTooLarge, libraryLimitReached, insecureRedirect, unverifiedRights
        var errorDescription: String? {
            switch self {
            case .unverifiedRights: return "التنزيل غير متاح لأن حقوق هذا المحتوى لم تُعتمد."
            case .unsupportedStream: return "هذا مصدر بث HLS أو DASH ولا يدعم التنزيل المباشر داخل التطبيق."
            case .unsupportedFile: return "صيغة هذا الرابط غير مدعومة للتنزيل."
            case .serverRejected: return "رفض خادم المحتوى طلب التنزيل."
            case .fileTooLarge: return "حجم الملف يتجاوز الحد المسموح به للتنزيل."
            case .libraryLimitReached: return "وصلت مساحة التنزيلات إلى الحد المسموح. احذف بعض الملفات ثم أعد المحاولة."
            case .insecureRedirect: return "تم رفض التحويل إلى رابط تنزيل غير آمن."
            }
        }
    }
}
