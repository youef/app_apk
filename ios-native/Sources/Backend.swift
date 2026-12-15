import Foundation
import Security
import CryptoKit
import UIKit

enum BackendConfig {
    static let projectURL = URL(string: "https://qyzmlwtvzzgooccqxglq.supabase.co")!
    // Public publishable key from the existing Android app configuration.
    // Never place a Supabase service_role key in a client app.
    static let publishableKey = "sb_publishable_Mcev7qFw9oLWgKO7GBT8Kg_nHvaQ3ES"
    static let aliasDomain = "members.alezz.invalid"
}

struct AuthTokens: Codable {
    let access_token: String
    let refresh_token: String
    let expires_in: Int?
}

struct AuthUser: Decodable {
    let id: String
    let created_at: String?
    let app_metadata: [String: JSONValue]?
}

struct CustomerAccountRecord: Decodable {
    let user_id: String
    let username: String
    let is_active: Bool
    let expires_at: String?
    let created_at: String
    let last_login_at: String?
}

struct DeviceSessionRecord: Decodable {
    let id: String
    let device_hash: String
    let platform: String
    let device_model: String?
    let app_version: String?
    let last_seen_at: String
    let created_at: String
}

struct AccountDevice: Identifiable {
    let id: String
    let platform: String
    let model: String
    let lastSeenAt: Date?
    let isCurrent: Bool
}

struct AccountOverview {
    let username: String
    let isActive: Bool?
    let hasAccountRecord: Bool
    let expiresAt: Date?
    let startedAt: Date?
    let lastLoginAt: Date?
    let devices: [AccountDevice]
    var deviceCount: Int { devices.count }
}

enum JSONValue: Decodable {
    case string(String), number(Double), bool(Bool), object([String: JSONValue]), array([JSONValue]), null
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([String: JSONValue].self) { self = .object(v) }
        else if let v = try? c.decode([JSONValue].self) { self = .array(v) }
        else { self = .null }
    }
    var string: String? { if case .string(let s) = self { return s }; return nil }
}

enum BackendError: LocalizedError {
    case invalidCredentials, invalidRefreshToken, inactive, expired, missingSession, badResponse, server(String)
    var errorDescription: String? {
        switch self {
        case .invalidCredentials: return "اسم المستخدم أو كلمة المرور غير صحيحة."
        case .invalidRefreshToken: return "انتهت جلسة الدخول أو أُلغيت. سجّل الدخول مجددًا."
        case .inactive: return "هذا الحساب غير نشط. تواصل مع إدارة العز."
        case .expired: return "انتهت صلاحية الاشتراك. تواصل مع الإدارة لتجديده."
        case .missingSession: return "يلزم تسجيل الدخول من جديد."
        case .badResponse: return "استجابة غير مفهومة من الخادم."
        case .server(let message): return message
        }
    }
}

final class TokenVault {
    private let service: String

    init(service: String = "com.youef.alezz.tv.session") {
        self.service = service
    }

    func save(_ token: String, account: String) throws {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service,
                                    kSecAttrAccount as String: account]
        let attributes: [String: Any] = [
            kSecValueData as String: Data(token.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        let status: OSStatus
        if updateStatus == errSecItemNotFound {
            var insert = query
            attributes.forEach { insert[$0.key] = $0.value }
            status = SecItemAdd(insert as CFDictionary, nil)
        } else {
            status = updateStatus
        }
        guard status == errSecSuccess else { throw BackendError.server("تعذر حفظ جلسة الدخول في Keychain.") }
    }
    func read(_ account: String) -> String? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service,
                                    kSecAttrAccount as String: account,
                                    kSecReturnData as String: true,
                                    kSecMatchLimit as String: kSecMatchLimitOne]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    func clear() {
        for account in ["refresh", "access"] {
            let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                        kSecAttrService as String: service,
                                        kSecAttrAccount as String: account]
            SecItemDelete(query as CFDictionary)
        }
    }
    func remove(_ account: String) throws {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service,
                                    kSecAttrAccount as String: account]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw BackendError.server("تعذر حذف معرّف الجهاز من Keychain.")
        }
    }
}

struct CatalogItem: Identifiable, Decodable, Hashable {
    let id: String
    let title_ar: String?
    let poster_url: String?
    let backdrop_url: String?
    let description: String?
    let stream_url: String?
    let quality: String?
    let release_year: Int?
    let playback_mode: String?
    let link_health_status: String?
    let status: String?
    let featured: Bool?
    let genre_tags: [String]?
    let auto_tags: [String]?
    var age_rating: String? = nil
    let duration_minutes: Int?
    let display_order: Int?
    let is_kids: Bool?
    let created_at: String?
    let rights_status: String?

    var title: String { title_ar?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? title_ar! : "بدون عنوان" }
    var artwork: URL? { URL(string: backdrop_url?.isEmpty == false ? backdrop_url! : (poster_url ?? "")) }
    var playableURL: URL? {
        guard status == "published", DistributionPolicy.hasApprovedRights(rights_status),
              let raw = stream_url, let url = URL(string: raw),
              url.scheme?.lowercased() == "https" else { return nil }
        return url
    }
}

final class Backend {
    static let shared = Backend()
    private let decoder = JSONDecoder()
    private init() {}

    func request(path: String, method: String = "GET", token: String? = nil,
                         body: Data? = nil, extraHeaders: [String: String] = [:]) async throws -> Data {
        let parts = path.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        var endpoint = URLComponents(url: BackendConfig.projectURL, resolvingAgainstBaseURL: false)!
        endpoint.path = "/" + String(parts[0])
        endpoint.query = parts.count > 1 ? String(parts[1]) : nil
        guard let url = endpoint.url else { throw BackendError.badResponse }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 25
        request.setValue(BackendConfig.publishableKey, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("AlEzzTV-iOS/1.0", forHTTPHeaderField: "User-Agent")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        extraHeaders.forEach { request.setValue($0.value, forHTTPHeaderField: $0.key) }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw BackendError.badResponse }
        guard (200..<300).contains(http.statusCode) else {
            // Only the password-token endpoint represents a failed username/password login.
            // RPC and database authorization errors must not be mislabeled as login failures.
            if path.hasPrefix("auth/v1/token?grant_type=password") && (http.statusCode == 400 || http.statusCode == 401) {
                throw BackendError.invalidCredentials
            }
            if path.hasPrefix("auth/v1/token?grant_type=refresh_token") && (http.statusCode == 400 || http.statusCode == 401) {
                throw BackendError.invalidRefreshToken
            }
            if http.statusCode == 429 { throw BackendError.server("محاولات كثيرة. أعد المحاولة لاحقًا.") }
            if http.statusCode == 400 || http.statusCode == 401 || http.statusCode == 403 || http.statusCode == 404 {
                let serverMessage: String
                if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    let message = (object["message"] as? String) ?? (object["msg"] as? String)
                    let hint = object["hint"] as? String
                    let details = object["details"] as? String
                    serverMessage = [message, details, hint].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                } else {
                    serverMessage = String(data: data, encoding: .utf8) ?? "لم يرسل الخادم تفاصيل إضافية."
                }
                if http.statusCode == 404 {
                    throw BackendError.server("مسار الخدمة أو دالة قاعدة البيانات غير متاحة (HTTP 404): \(serverMessage)")
                }
                throw BackendError.server("رفض الخادم الطلب (HTTP \(http.statusCode)): \(serverMessage)")
            }
            throw BackendError.server("تعذر الاتصال بالخادم (\(http.statusCode)).")
        }
        return data
    }

    func signIn(username: String, password: String) async throws -> (AuthTokens, AuthUser) {
        let name = username.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard name.range(of: "^[a-z0-9][a-z0-9_.-]{2,39}$", options: .regularExpression) != nil,
              !password.isEmpty, password.count <= 128 else { throw BackendError.invalidCredentials }
        let body = try JSONSerialization.data(withJSONObject: [
            "email": "\(name)@\(BackendConfig.aliasDomain)", "password": password
        ])
        let data = try await request(path: "auth/v1/token?grant_type=password", method: "POST", body: body)
        let tokens = try decoder.decode(AuthTokens.self, from: data)
        let user = try await currentUser(accessToken: tokens.access_token)
        try await validate(user, accessToken: tokens.access_token)
        return (tokens, user)
    }

    func refresh(refreshToken: String) async throws -> (AuthTokens, AuthUser) {
        let body = try JSONSerialization.data(withJSONObject: ["refresh_token": refreshToken])
        let data = try await request(path: "auth/v1/token?grant_type=refresh_token", method: "POST", body: body)
        let tokens = try decoder.decode(AuthTokens.self, from: data)
        let user = try await currentUser(accessToken: tokens.access_token)
        try await validate(user, accessToken: tokens.access_token)
        return (tokens, user)
    }

    func currentUser(accessToken: String) async throws -> AuthUser {
        let data = try await request(path: "auth/v1/user", token: accessToken)
        return try decoder.decode(AuthUser.self, from: data)
    }

    private func validate(_ user: AuthUser, accessToken: String) async throws {
        let metadata = user.app_metadata ?? [:]
        guard metadata["alezz_customer"]?.string == "active" else { throw BackendError.inactive }
        if let raw = metadata["alezz_expires_at"]?.string, let date = parseISODate(raw), date <= Date() {
            throw BackendError.expired
        }
        let accounts: [CustomerAccountRecord] = try await getRows(
            table: "aseel_customer_accounts",
            query: "select=user_id,username,is_active,expires_at,created_at,last_login_at&user_id=eq.\(user.id)&limit=1",
            accessToken: accessToken
        )
        if let account = accounts.first {
            guard account.is_active else { throw BackendError.inactive }
            if let raw = account.expires_at, let expiry = parseISODate(raw), expiry <= Date() {
                throw BackendError.expired
            }
        }
    }

    func registerCurrentDevice(userID: String, accessToken: String) async throws {
        let hash = currentDeviceHash()
        let existing: [DeviceSessionRecord] = try await getRows(
            table: "aseel_device_sessions",
            query: "select=id,device_hash,platform,device_model,app_version,last_seen_at,created_at&user_id=eq.\(userID)&device_hash=eq.\(hash)&limit=1",
            accessToken: accessToken
        )
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let body: [String: Any] = [
            "user_id": userID,
            "device_hash": hash,
            "platform": "ios",
            "device_model": UIDevice.current.model,
            "app_version": version,
            "last_seen_at": ISO8601DateFormatter().string(from: Date())
        ]
        let data = try JSONSerialization.data(withJSONObject: body)
        if let device = existing.first {
            _ = try await request(path: "rest/v1/aseel_device_sessions?id=eq.\(device.id)",
                                  method: "PATCH", token: accessToken, body: data,
                                  extraHeaders: ["Prefer": "return=minimal"])
        } else {
            _ = try await request(path: "rest/v1/aseel_device_sessions",
                                  method: "POST", token: accessToken, body: data,
                                  extraHeaders: ["Prefer": "return=minimal"])
        }
    }

    func accountOverview(userID: String, fallbackCreatedAt: String?, accessToken: String) async throws -> AccountOverview {
        let accounts: [CustomerAccountRecord] = try await getRows(
            table: "aseel_customer_accounts",
            query: "select=user_id,username,is_active,expires_at,created_at,last_login_at&user_id=eq.\(userID)&limit=1",
            accessToken: accessToken
        )
        let rows: [DeviceSessionRecord] = try await getRows(
            table: "aseel_device_sessions",
            query: "select=id,device_hash,platform,device_model,app_version,last_seen_at,created_at&user_id=eq.\(userID)&order=last_seen_at.desc&limit=1000",
            accessToken: accessToken
        )
        let devices = Dictionary(grouping: rows, by: \.device_hash).compactMap { hash, values -> AccountDevice? in
            guard let latest = values.max(by: {
                (parseISODate($0.last_seen_at) ?? .distantPast) < (parseISODate($1.last_seen_at) ?? .distantPast)
            }) else { return nil }
            return AccountDevice(id: hash, platform: latest.platform.uppercased(),
                                 model: latest.device_model ?? latest.platform.capitalized,
                                 lastSeenAt: parseISODate(latest.last_seen_at),
                                 isCurrent: hash == currentDeviceHash())
        }.sorted { ($0.lastSeenAt ?? .distantPast) > ($1.lastSeenAt ?? .distantPast) }

        let account = accounts.first
        let expiry = account.flatMap { $0.expires_at.flatMap(parseISODate) }
        let active = account.map { $0.is_active && (expiry.map { $0 > Date() } ?? true) }
        return AccountOverview(username: account?.username ?? "", isActive: active,
                                hasAccountRecord: account != nil, expiresAt: expiry,
                                startedAt: account.flatMap { parseISODate($0.created_at) } ?? fallbackCreatedAt.flatMap(parseISODate),
                                lastLoginAt: account.flatMap { $0.last_login_at.flatMap(parseISODate) },
                                devices: devices)
    }

    private func getRows<T: Decodable>(table: String, query: String, accessToken: String) async throws -> [T] {
        let data = try await request(path: "rest/v1/\(table)?\(query)", token: accessToken)
        return try decoder.decode([T].self, from: data)
    }

    private func currentDeviceHash() -> String {
        let vault = TokenVault()
        let identifier: String
        if let saved = vault.read("device"), !saved.isEmpty {
            identifier = saved
        } else {
            let created = UUID().uuidString
            try? vault.save(created, account: "device")
            identifier = created
        }
        return SHA256.hash(data: Data(identifier.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    func watchPartyDeviceID() -> String { currentDeviceHash() }

    private func parseISODate(_ raw: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: raw) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: raw)
    }

    func catalog(table: String, accessToken: String, limit: Int = 3000,
                 itemIDs: [String]? = nil) async throws -> [CatalogItem] {
        let allowed = ["aseel_movies", "aseel_series", "aseel_channels"]
        guard allowed.contains(table) else { throw BackendError.server("طلب بيانات غير مسموح.") }
        let safeItemIDs = itemIDs?.filter { UUID(uuidString: $0) != nil }
        if itemIDs != nil && safeItemIDs?.isEmpty != false { return [] }
        var components = URLComponents(url: BackendConfig.projectURL.appendingPathComponent("rest/v1/\(table)"), resolvingAgainstBaseURL: false)!
        var query = [URLQueryItem(name: "select", value: "*"),
                     URLQueryItem(name: "status", value: "eq.published"),
                     URLQueryItem(name: "order", value: "created_at.desc"),
                     URLQueryItem(name: "limit", value: String(min(max(limit, 1), 3000)))]
        if let safeItemIDs {
            query.append(URLQueryItem(name: "id", value: "in.(\(safeItemIDs.joined(separator: ",")))"))
        }
        if table == "aseel_movies" || table == "aseel_channels" {
            query.append(URLQueryItem(name: "rights_status", value: "eq.approved"))
        }
        if table == "aseel_channels" {
            query.append(URLQueryItem(name: "link_health_status", value: "eq.healthy"))
        }
        components.queryItems = query
        var request = URLRequest(url: components.url!)
        request.timeoutInterval = 30
        request.setValue(BackendConfig.publishableKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw BackendError.server("تعذر تحميل المكتبة.")
        }
        return try decoder.decode([CatalogItem].self, from: data)
    }

    func catalogPrograms(channelIDs: [String], accessToken: String) async throws -> [CatalogProgram] {
        let safeIDs = channelIDs.filter { UUID(uuidString: $0) != nil }
        guard !safeIDs.isEmpty else { return [] }
        let now = ISO8601DateFormatter().string(from: Date())
        var programs: [CatalogProgram] = []
        for offset in stride(from: 0, to: safeIDs.count, by: 100) {
            let batch = safeIDs[offset..<min(offset + 100, safeIDs.count)]
            let data = try await relatedTableData(
                "aseel_epg_programs",
                accessToken: accessToken,
                query: [
                    URLQueryItem(name: "select", value: "id,channel_id,title_ar,description,starts_at,ends_at"),
                    URLQueryItem(name: "channel_id", value: "in.(\(batch.joined(separator: ",")))"),
                    URLQueryItem(name: "ends_at", value: "gt.\(now)"),
                    URLQueryItem(name: "order", value: "starts_at.asc"),
                    URLQueryItem(name: "limit", value: "5000")
                ]
            )
            programs.append(contentsOf: try decoder.decode([CatalogProgram].self, from: data))
        }
        return programs
    }
    
    func seasons(accessToken: String) async throws -> [CatalogSeason] {
        let data = try await relatedTableData("aseel_seasons", accessToken: accessToken,
            query: [URLQueryItem(name: "select", value: "id,series_id,number,title_ar"),
                    URLQueryItem(name: "order", value: "number.asc"),
                    URLQueryItem(name: "limit", value: "3000")])
        return try decoder.decode([CatalogSeason].self, from: data)
    }

    func episodes(accessToken: String) async throws -> [CatalogEpisode] {
        let data = try await relatedTableData("aseel_episodes", accessToken: accessToken,
            query: [URLQueryItem(name: "select", value: "id,season_id,number,title_ar,description,poster_url,duration_minutes,stream_url,status,link_health_status,rights_status"),
                    URLQueryItem(name: "status", value: "eq.published"),
                    URLQueryItem(name: "rights_status", value: "eq.approved"),
                    URLQueryItem(name: "order", value: "number.asc"),
                    URLQueryItem(name: "limit", value: "5000")])
        return try decoder.decode([CatalogEpisode].self, from: data)
    }

    func deleteAccount(accessToken: String) async throws {
        _ = try await request(path: "functions/v1/delete-account", method: "POST",
                              token: accessToken, body: Data("{}".utf8))
    }

    private func relatedTableData(_ table: String, accessToken: String, query: [URLQueryItem]) async throws -> Data {
        var components = URLComponents(url: BackendConfig.projectURL.appendingPathComponent("rest/v1/\(table)"), resolvingAgainstBaseURL: false)!
        components.queryItems = query
        var request = URLRequest(url: components.url!)
        request.timeoutInterval = 30
        request.setValue(BackendConfig.publishableKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw BackendError.server("تعذر تحميل بيانات المواسم والحلقات.")
        }
        return data
    }
}
