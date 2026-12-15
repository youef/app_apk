import Foundation
import Combine

@MainActor
final class SessionStore: ObservableObject {
    @Published private(set) var isSignedIn = false
    @Published private(set) var username = ""
    @Published private(set) var message: String?
    @Published private(set) var isBusy = false
    @Published private(set) var accountOverview: AccountOverview?
    @Published private(set) var isLoadingAccount = false

    private let vault = TokenVault()
    private var accessToken = ""
    private var refreshToken = ""
    private var userID = ""
    private var authUser: AuthUser?
    private var accessTokenExpiresAt = Date.distantPast
    private var refreshTask: Task<(AuthTokens, AuthUser), Error>?
    private var sessionGeneration = 0
    var currentUserID: String { userID }

    init() {
#if DEBUG
        if UITestSupport.isAuthenticatedScenario {
            username = "حساب تجريبي"
            userID = "ui-testing-user"
            isSignedIn = true
            accountOverview = AccountOverview(
                username: username,
                isActive: true,
                hasAccountRecord: true,
                expiresAt: nil,
                startedAt: nil,
                lastLoginAt: nil,
                devices: []
            )
        }
#endif
    }

    private func store(_ tokens: AuthTokens, user: AuthUser) throws {
        try vault.save(tokens.refresh_token, account: "refresh")
        try vault.save(tokens.access_token, account: "access")
        refreshToken = tokens.refresh_token
        accessToken = tokens.access_token
        accessTokenExpiresAt = Date().addingTimeInterval(TimeInterval(max(60, tokens.expires_in ?? 3600)))
        userID = user.id
        authUser = user
    }

    private func refreshOnce(using token: String) async throws -> (AuthTokens, AuthUser) {
        let generation = sessionGeneration
        if let pending = refreshTask {
            let result = try await pending.value
            guard generation == sessionGeneration else { throw BackendError.missingSession }
            // Another waiter may finish first; persist once before allowing a new refresh.
            if accessTokenExpiresAt <= Date().addingTimeInterval(60) {
                try store(result.0, user: result.1)
            }
            return result
        }
        let pending = Task { try await Backend.shared.refresh(refreshToken: token) }
        refreshTask = pending
        do {
            let result = try await pending.value
            guard generation == sessionGeneration else { throw BackendError.missingSession }
            try store(result.0, user: result.1)
            refreshTask = nil
            return result
        } catch {
            refreshTask = nil
            throw error
        }
    }

    func signIn(username: String, password: String) async {
        guard !isBusy else { return }
        sessionGeneration += 1
        refreshTask = nil
        isBusy = true
        message = nil
        defer { isBusy = false }
        do {
            let (tokens, user) = try await Backend.shared.signIn(username: username, password: password)
            try store(tokens, user: user)
            self.username = username.trimmingCharacters(in: .whitespacesAndNewlines)
            isSignedIn = true
            try? await Backend.shared.registerCurrentDevice(userID: user.id, accessToken: tokens.access_token)
            await refreshAccountOverview()
        } catch {
            AppDiagnostics.record(error, operation: .sessionSignIn)
            message = error.localizedDescription
        }
    }

    func restoreSession() async {
        guard let saved = vault.read("refresh"), !saved.isEmpty else { return }
        refreshToken = saved
        do {
            let (tokens, user) = try await refreshOnce(using: saved)
            username = user.app_metadata?["preferred_username"]?.string ?? ""
            isSignedIn = true
            try? await Backend.shared.registerCurrentDevice(userID: user.id, accessToken: tokens.access_token)
            await refreshAccountOverview()
        } catch BackendError.invalidRefreshToken {
            signOut()
            message = BackendError.missingSession.localizedDescription
        } catch BackendError.inactive {
            message = BackendError.inactive.localizedDescription
        } catch BackendError.expired {
            message = BackendError.expired.localizedDescription
        } catch {
            // A temporary network/server failure must not erase a valid stored session.
            AppDiagnostics.record(error, operation: .sessionRestore)
            message = "تعذر استعادة الجلسة بسبب الاتصال. ستبقى بيانات الدخول محفوظة؛ أعد المحاولة."
        }
    }

    func validAccessToken() async throws -> String {
        if !accessToken.isEmpty && accessTokenExpiresAt > Date().addingTimeInterval(60) {
            return accessToken
        }
        guard let saved = (refreshToken.isEmpty ? nil : refreshToken) ?? vault.read("refresh"),
              !saved.isEmpty else { throw BackendError.missingSession }
        do {
            _ = try await refreshOnce(using: saved)
            return accessToken
        } catch BackendError.invalidRefreshToken {
            signOut()
            throw BackendError.missingSession
        }
    }

    func refreshAccountOverview() async {
#if DEBUG
        if UITestSupport.isAuthenticatedScenario { return }
#endif
        guard isSignedIn, !userID.isEmpty else { return }
        isLoadingAccount = true
        defer { isLoadingAccount = false }
        do {
            let token = try await validAccessToken()
            accountOverview = try await Backend.shared.accountOverview(
                userID: userID,
                fallbackCreatedAt: authUser?.created_at,
                accessToken: token
            )
        } catch {
            AppDiagnostics.record(error, operation: .accountRefresh)
            message = error.localizedDescription
        }
    }

    func deleteAccount() async throws {
        guard isSignedIn else { throw BackendError.missingSession }
        let token = try await validAccessToken()
        try await Backend.shared.deleteAccount(accessToken: token)
        let localDataCleared = AlezzLocalAccountData.clear()
        var deviceIdentityCleared = true
        do {
            try vault.remove("device")
        } catch {
            AppDiagnostics.record(error, operation: .accountDeletion)
            deviceIdentityCleared = false
        }
        signOut()
        if !localDataCleared || !deviceIdentityCleared {
            message = "تم حذف الحساب من الخادم، لكن تعذر حذف بعض البيانات المحلية. احذف التطبيق من الجهاز لإزالتها."
        }
    }

    func signOut() {
        sessionGeneration += 1
        vault.clear()
        accessToken = ""
        refreshToken = ""
        userID = ""
        authUser = nil
        accessTokenExpiresAt = .distantPast
        refreshTask = nil
        username = ""
        accountOverview = nil
        isSignedIn = false
    }
}
