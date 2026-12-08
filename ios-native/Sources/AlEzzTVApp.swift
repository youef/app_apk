import SwiftUI

@main
struct AlEzzTVApp: App {
    @StateObject private var session = SessionStore()
    @StateObject private var catalog = CatalogStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(session)
                .environmentObject(catalog)
                .preferredColorScheme(.dark)
                .environment(\.layoutDirection, .rightToLeft)
                .task {
                    await session.restoreSession()
                    if session.isSignedIn { await catalog.refresh(using: session) }
                }
        }
    }
}

enum AlEzzTheme {
    static let background = Color(red: 0.035, green: 0.035, blue: 0.045)
    static let surface = Color(red: 0.095, green: 0.095, blue: 0.11)
    static let elevated = Color(red: 0.14, green: 0.14, blue: 0.16)
    static let red = Color(red: 0.88, green: 0.12, blue: 0.22)
    static let muted = Color.white.opacity(0.62)
}
