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
    var currentUserID: String { userID }

    func signIn(username: String, password: String) async {
        guard !isBusy else { return }
        isBusy = true
        message = nil
        defer { isBusy = false }
        do {
            let (tokens, user) = try await Backend.shared.signIn(username: username, password: password)
            try vault.save(tokens.refresh_token, account: "refresh")
            try vault.save(tokens.access_token, account: "access")
            self.username = username.trimmingCharacters(in: .whitespacesAndNewlines)
            accessToken = tokens.access_token
            refreshToken = tokens.refresh_token
            userID = user.id
            authUser = user
            isSignedIn = true
            try? await Backend.shared.registerCurrentDevice(userID: user.id, accessToken: tokens.access_token)
            await refreshAccountOverview()
        } catch { message = error.localizedDescription }
    }

    func restoreSession() async {
        guard let saved = vault.read("refresh"), !saved.isEmpty else { return }
        do {
            let (tokens, user) = try await Backend.shared.refresh(refreshToken: saved)
            try vault.save(tokens.refresh_token, account: "refresh")
            try vault.save(tokens.access_token, account: "access")
            refreshToken = tokens.refresh_token
            accessToken = tokens.access_token
            userID = user.id
            authUser = user
            username = user.app_metadata?["preferred_username"]?.string ?? ""
            isSignedIn = true
            try? await Backend.shared.registerCurrentDevice(userID: user.id, accessToken: tokens.access_token)
            await refreshAccountOverview()
        } catch {
            signOut()
            message = error.localizedDescription
        }
    }

    func validAccessToken() async throws -> String {
        if accessToken.isEmpty {
            guard let saved = vault.read("refresh") else { throw BackendError.missingSession }
            let (tokens, user) = try await Backend.shared.refresh(refreshToken: saved)
            try vault.save(tokens.refresh_token, account: "refresh")
            try vault.save(tokens.access_token, account: "access")
            refreshToken = tokens.refresh_token
            accessToken = tokens.access_token
            userID = user.id
            authUser = user
        }
        return accessToken
    }

    func refreshAccountOverview() async {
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
            message = error.localizedDescription
        }
    }

    func signOut() {
        vault.clear()
        accessToken = ""
        refreshToken = ""
        userID = ""
        authUser = nil
        username = ""
        accountOverview = nil
        isSignedIn = false
    }
}
