import Foundation
import Security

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
    let app_metadata: [String: JSONValue]?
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
    case invalidCredentials, inactive, expired, missingSession, badResponse, server(String)
    var errorDescription: String? {
        switch self {
        case .invalidCredentials: return "اسم المستخدم أو كلمة المرور غير صحيحة."
        case .inactive: return "هذا الحساب غير نشط. تواصل مع إدارة العز."
        case .expired: return "انتهت صلاحية الاشتراك. تواصل مع الإدارة لتجديده."
        case .missingSession: return "يلزم تسجيل الدخول من جديد."
        case .badResponse: return "استجابة غير مفهومة من الخادم."
        case .server(let message): return message
        }
    }
}

final class TokenVault {
    private let service = "com.youef.alezz.tv.session"
    func save(_ token: String, account: String) throws {
        let data = Data(token.utf8)
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service,
                                    kSecAttrAccount as String: account]
        SecItemDelete(query as CFDictionary)
        var insert = query
        insert[kSecValueData as String] = data
        insert[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(insert as CFDictionary, nil)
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
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service]
        SecItemDelete(query as CFDictionary)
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
    let duration_minutes: Int?
    let display_order: Int?
    let is_kids: Bool?

    var title: String { title_ar?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? title_ar! : "بدون عنوان" }
    var artwork: URL? { URL(string: backdrop_url?.isEmpty == false ? backdrop_url! : (poster_url ?? "")) }
    var playableURL: URL? {
        guard let raw = stream_url, let url = URL(string: raw),
              url.scheme?.lowercased() == "https" else { return nil }
        return url
    }
}

final class Backend {
    static let shared = Backend()
    private let decoder = JSONDecoder()
    private init() {}

    private func request(path: String, method: String = "GET", token: String? = nil,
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
            if http.statusCode == 400 || http.statusCode == 401 || http.statusCode == 403 {
                throw BackendError.invalidCredentials
            }
            if http.statusCode == 429 { throw BackendError.server("محاولات كثيرة. أعد المحاولة لاحقًا.") }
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
        try validate(user)
        return (tokens, user)
    }

    func refresh(refreshToken: String) async throws -> (AuthTokens, AuthUser) {
        let body = try JSONSerialization.data(withJSONObject: ["refresh_token": refreshToken])
        let data = try await request(path: "auth/v1/token?grant_type=refresh_token", method: "POST", body: body)
        let tokens = try decoder.decode(AuthTokens.self, from: data)
        let user = try await currentUser(accessToken: tokens.access_token)
        try validate(user)
        return (tokens, user)
    }

    func currentUser(accessToken: String) async throws -> AuthUser {
        let data = try await request(path: "auth/v1/user", token: accessToken)
        return try decoder.decode(AuthUser.self, from: data)
    }

    private func validate(_ user: AuthUser) throws {
        let metadata = user.app_metadata ?? [:]
        guard metadata["alezz_customer"]?.string == "active" else { throw BackendError.inactive }
        if let raw = metadata["alezz_expires_at"]?.string, !raw.isEmpty {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let date = formatter.date(from: raw) ?? {
                formatter.formatOptions = [.withInternetDateTime]
                return formatter.date(from: raw)
            }()
            guard let date, date > Date() else { throw BackendError.expired }
        }
    }

    func catalog(table: String, accessToken: String, limit: Int = 3000) async throws -> [CatalogItem] {
        let allowed = ["aseel_movies", "aseel_series", "aseel_channels"]
        guard allowed.contains(table) else { throw BackendError.server("طلب بيانات غير مسموح.") }
        var components = URLComponents(url: BackendConfig.projectURL.appendingPathComponent("rest/v1/\(table)"), resolvingAgainstBaseURL: false)!
        var query = [URLQueryItem(name: "select", value: "*"),
                     URLQueryItem(name: "status", value: "eq.published"),
                     URLQueryItem(name: "order", value: "created_at.desc"),
                     URLQueryItem(name: "limit", value: String(min(max(limit, 1), 3000)))]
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
            query: [URLQueryItem(name: "select", value: "id,season_id,number,title_ar,description,poster_url,duration_minutes,stream_url,status,link_health_status"),
                    URLQueryItem(name: "status", value: "eq.published"),
                    URLQueryItem(name: "order", value: "number.asc"),
                    URLQueryItem(name: "limit", value: "5000")])
        return try decoder.decode([CatalogEpisode].self, from: data)
    }

    private func relatedTableData(_ table: String, accessToken: String, query: [URLQueryItem]) async throws -> Data {
        var components = URLComponents(url: BackendConfig.projectURL.appendingPathComponent("rest/v1/\\(table)"), resolvingAgainstBaseURL: false)!
        components.queryItems = query
        var request = URLRequest(url: components.url!)
        request.timeoutInterval = 30
        request.setValue(BackendConfig.publishableKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \\(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw BackendError.server("تعذر تحميل بيانات المواسم والحلقات.")
        }
        return data
    }
