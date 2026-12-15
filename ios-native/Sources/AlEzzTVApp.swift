import SwiftUI
import Kingfisher

@main
struct AlEzzTVApp: App {
    @StateObject private var session = SessionStore()
    @StateObject private var catalog: CatalogStore
    @StateObject private var connectivity = NetworkStatusMonitor()
    @State private var showSplash = true
    @State private var logoVisible = false
    @State private var shineOffset: CGFloat = -230

    init() {
#if DEBUG
        if UITestSupport.isAuthenticatedScenario {
            _catalog = StateObject(wrappedValue: CatalogStore(
                repository: UITestCatalogRepository(),
                onCatalogUpdated: { _, _, _ in }
            ))
        } else {
            _catalog = StateObject(wrappedValue: CatalogStore())
        }
#else
        _catalog = StateObject(wrappedValue: CatalogStore())
#endif
        ImageCache.default.memoryStorage.config.totalCostLimit = 100 * 1024 * 1024
        ImageCache.default.diskStorage.config.sizeLimit = 500 * 1024 * 1024
        ImageCache.default.diskStorage.config.expiration = .days(7)
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                RootView()
                    .environmentObject(session)
                    .environmentObject(catalog)
                    .environmentObject(connectivity)
                    .environment(\.layoutDirection, .rightToLeft)
                    .environment(\.locale, Locale(identifier: "ar-SA"))
                if showSplash {
                    ZStack {
                        LinearGradient(colors: [Color(red: 0.025, green: 0.028, blue: 0.038), Color(red: 0.10, green: 0.015, blue: 0.035)], startPoint: .topLeading, endPoint: .bottomTrailing)
                            .ignoresSafeArea()
                        Circle().fill(Color(red: 0.91, green: 0.055, blue: 0.16).opacity(0.13))
                            .frame(width: 260, height: 260).blur(radius: 55)
                        VStack(spacing: 18) {
                            Image("AlEzzLogo")
                                .resizable().scaledToFit().frame(width: 156, height: 156)
                                .overlay {
                                    GeometryReader { proxy in
                                        LinearGradient(stops: [
                                            .init(color: .clear, location: 0),
                                            .init(color: .white.opacity(0.12), location: 0.34),
                                            .init(color: .white.opacity(0.92), location: 0.50),
                                            .init(color: .white.opacity(0.12), location: 0.66),
                                            .init(color: .clear, location: 1)
                                        ], startPoint: .leading, endPoint: .trailing)
                                        .frame(width: proxy.size.width * 0.62)
                                        .rotationEffect(.degrees(18))
                                        .offset(x: shineOffset)
                                        .blendMode(.screen)
                                        .mask(Image("AlEzzLogo").resizable().scaledToFit())
                                    }
                                }
                                .scaleEffect(logoVisible ? 1 : 0.72)
                                .opacity(logoVisible ? 1 : 0)
                                .shadow(color: Color(red: 0.91, green: 0.055, blue: 0.16).opacity(0.45), radius: 28, y: 8)
                            Text("العز TV")
                                .font(.system(size: 28, weight: .black, design: .rounded))
                                .foregroundStyle(.white)
                                .opacity(logoVisible ? 1 : 0)
                                .offset(y: logoVisible ? 0 : 12)
                            Text("عالمك الترفيهي")
                                .font(.system(size: 11, weight: .semibold)).tracking(3)
                                .foregroundStyle(Color(red: 0.91, green: 0.72, blue: 0.42))
                                .opacity(logoVisible ? 1 : 0)
                        }
                    }
                    .transition(.opacity)
                    .zIndex(10)
                }
            }
            .task {
#if DEBUG
                if UITestSupport.isRunning {
                    if UITestSupport.isAuthenticatedScenario {
                        await catalog.refresh(accessToken: "ui-testing")
                    } else {
                        session.signOut()
                    }
                    showSplash = false
                    return
                }
#endif
                withAnimation(.spring(response: 0.85, dampingFraction: 0.78)) { logoVisible = true }
                withAnimation(.linear(duration: 1.7).repeatForever(autoreverses: false)) { shineOffset = 260 }
                await session.restoreSession()
                if session.isSignedIn { await catalog.refresh(using: session) }
                try? await Task.sleep(nanoseconds: 1_650_000_000)
                withAnimation(.easeOut(duration: 0.55)) { showSplash = false }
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
