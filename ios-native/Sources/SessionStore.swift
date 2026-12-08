import Foundation
import Combine

@MainActor
final class SessionStore: ObservableObject {
    @Published private(set) var isSignedIn = false
    @Published private(set) var username = ""
    @Published private(set) var message: String?
    @Published private(set) var isBusy = false
    private let vault = TokenVault()
    private var accessToken = ""
    private var refreshToken = ""

    func signIn(username: String, password: String) async {
        guard !isBusy else { return }
        isBusy = true
        message = nil
        defer { isBusy = false }
        do {
            let (tokens, _) = try await Backend.shared.signIn(username: username, password: password)
            try vault.save(tokens.refresh_token, account: "refresh")
            try vault.save(tokens.access_token, account: "access")
            self.username = username.trimmingCharacters(in: .whitespacesAndNewlines)
            accessToken = tokens.access_token
            refreshToken = tokens.refresh_token
            isSignedIn = true
        } catch { message = error.localizedDescription }
    }

    func restoreSession() async {
        guard let saved = vault.read("refresh"), !saved.isEmpty else { return }
        do {
            let (tokens, _) = try await Backend.shared.refresh(refreshToken: saved)
            try vault.save(tokens.refresh_token, account: "refresh")
            try vault.save(tokens.access_token, account: "access")
            refreshToken = tokens.refresh_token
            accessToken = tokens.access_token
            isSignedIn = true
        } catch {
            signOut()
            message = error.localizedDescription
        }
    }

    func validAccessToken() async throws -> String {
        if accessToken.isEmpty {
            guard let saved = vault.read("refresh") else { throw BackendError.missingSession }
            let (tokens, _) = try await Backend.shared.refresh(refreshToken: saved)
            try vault.save(tokens.refresh_token, account: "refresh")
            try vault.save(tokens.access_token, account: "access")
            refreshToken = tokens.refresh_token
            accessToken = tokens.access_token
        }
        return accessToken
    }

    func signOut() {
        vault.clear()
        accessToken = ""
        refreshToken = ""
        username = ""
        isSignedIn = false
    }
}
