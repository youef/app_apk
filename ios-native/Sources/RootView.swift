import SwiftUI
import AVKit
import Kingfisher
import UIKit

enum Cinema {
    private static func adaptive(dark: UIColor, light: UIColor) -> Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? dark : light
        })
    }
    static let bg = adaptive(dark: UIColor(red: 0.025, green: 0.028, blue: 0.038, alpha: 1), light: UIColor(red: 0.965, green: 0.969, blue: 0.978, alpha: 1))
    static let surface = adaptive(dark: UIColor(red: 0.075, green: 0.082, blue: 0.105, alpha: 1), light: .white)
    static let panel = adaptive(dark: UIColor(red: 0.105, green: 0.115, blue: 0.14, alpha: 1), light: UIColor(red: 0.925, green: 0.936, blue: 0.952, alpha: 1))
    static let elevated = adaptive(dark: UIColor(red: 0.15, green: 0.16, blue: 0.19, alpha: 1), light: UIColor(red: 0.88, green: 0.90, blue: 0.93, alpha: 1))
    static let primaryText = adaptive(dark: .white, light: UIColor(red: 0.09, green: 0.105, blue: 0.14, alpha: 1))
    static let red = Color(red: 0.91, green: 0.055, blue: 0.16)
    static let gold = Color(red: 0.91, green: 0.72, blue: 0.42)
    static let muted = adaptive(dark: UIColor(red: 0.62, green: 0.65, blue: 0.71, alpha: 1), light: UIColor(red: 0.36, green: 0.39, blue: 0.45, alpha: 1))
    static let stroke = adaptive(dark: UIColor.white.withAlphaComponent(0.085), light: UIColor(red: 0.12, green: 0.15, blue: 0.20, alpha: 0.12))
}


private struct AlezzPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.965 : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.72), value: configuration.isPressed)
    }
}

private struct AlezzScrollOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}
private struct AlezzGlassModifier: ViewModifier {
    var radius: CGFloat = 22
    func body(content: Content) -> some View {
        content.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(Cinema.stroke, lineWidth: 1))
            .shadow(color: .black.opacity(0.08), radius: 18, y: 7)
    }
}
private extension View {
    func alezzGlass(radius: CGFloat = 22) -> some View { modifier(AlezzGlassModifier(radius: radius)) }
}
private struct AlezzBrandMark: View {
    var size: CGFloat = 48
    var watermark = false

    var body: some View {
        Image("AlEzzLogo")
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .shadow(color: watermark ? .clear : Cinema.red.opacity(0.20), radius: size * 0.14, y: size * 0.06)
            .accessibilityLabel("شعار العز TV")
            .accessibilityAddTraits(.isImage)
    }
}

private final class AlezzVideoWatermark: UIView {
    private let logoImage = UIImageView(image: UIImage(named: "AlEzzLogo"))

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        logoImage.translatesAutoresizingMaskIntoConstraints = false
        logoImage.contentMode = .scaleAspectFit
        logoImage.backgroundColor = .clear
        addSubview(logoImage)
        NSLayoutConstraint.activate([
            logoImage.leadingAnchor.constraint(equalTo: leadingAnchor),
            logoImage.trailingAnchor.constraint(equalTo: trailingAnchor),
            logoImage.topAnchor.constraint(equalTo: topAnchor),
            logoImage.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        isAccessibilityElement = true
        accessibilityLabel = "شعار العز TV"
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

private struct CinemaCachedImage: View {
    let url: URL?
    let contentMode: SwiftUI.ContentMode
    private let placeholder: AnyView

    init<Placeholder: View>(url: URL?, contentMode: SwiftUI.ContentMode,
                            @ViewBuilder placeholder: () -> Placeholder) {
        self.url = url
        self.contentMode = contentMode
        self.placeholder = AnyView(placeholder())
    }

    var body: some View {
        KFImage(url)
            .placeholder { ZStack { placeholder; AlezzBrandMark(size: 58, watermark: true).opacity(0.88) } }
            .resizable()
            .aspectRatio(contentMode: contentMode)
    }
}

struct RootView: View {
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var catalog: CatalogStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @StateObject private var updater = AutoUpdateService()
    @State private var selectedTab = 0
    @State private var selectedItem: CatalogItem?
    @State private var livePlayback: LivePlaybackSelection?
    @State private var searchText = ""
    @State private var showSettings = false
    @State private var showProfile = false
    @State private var showDownloads = false
    @State private var showViewerProfiles = false
    @State private var needsProfileSelection = false
    @State private var showWatchHistory = false
    @State private var showWatchParty = false
    @State private var pendingWatchInviteCode: String?
    @State private var showNotifications = false
    @State private var pendingNotificationContent: CatalogItem?
    @State private var showUpdateAlert = false
    @AppStorage("alezz_favorites_by_profile_v1") private var favoriteProfileMapData = "{}"
    @AppStorage("alezz_continue_by_profile_v1") private var continueProfileMapData = "{}"
    @AppStorage("alezz_active_profile_id") private var activeProfileID = ""
    @AppStorage("alezz_active_profile_owner_id") private var activeProfileOwnerID = ""
    @State private var isTabBarVisible = true
    @State private var lastScrollOffset: CGFloat = 0
    @State private var scrollRevealTask: Task<Void, Never>?
    @AppStorage("alezz_dark_mode") private var darkMode = true

    private var favorites: Set<String> {
        let map = (try? JSONDecoder().decode([String: String].self, from: Data(favoriteProfileMapData.utf8))) ?? [:]
        return Set((map[activeProfileID.isEmpty ? "default" : activeProfileID] ?? "").split(separator: "|").map(String.init))
    }
    private var continueIDs: String {
        let map = (try? JSONDecoder().decode([String: String].self, from: Data(continueProfileMapData.utf8))) ?? [:]
        return map[activeProfileID.isEmpty ? "default" : activeProfileID] ?? ""
    }
    private func profileMapData(_ value: String, current: String) -> String {
        var map = (try? JSONDecoder().decode([String: String].self, from: Data(current.utf8))) ?? [:]
        map[activeProfileID.isEmpty ? "default" : activeProfileID] = value
        guard let data = try? JSONEncoder().encode(map), let json = String(data: data, encoding: .utf8) else { return current }
        return json
    }
    private var allItems: [CatalogItem] { catalog.movies + catalog.series + catalog.channels }
    private var continueWatchingItems: [CatalogItem] {
        continueIDs.split(separator: "|").compactMap { id in allItems.first(where: { $0.id == String(id) }) }
    }
    private var recentlyAddedItems: [CatalogItem] {
        (catalog.movies + catalog.series).sorted {
            ($0.created_at ?? "") > ($1.created_at ?? "")
        }
    }
    private var profileRecommendations: [CatalogItem] {
        let seeds = favoriteItems + continueWatchingItems
        let interests = Set(seeds.flatMap { ($0.genre_tags ?? []) + ($0.auto_tags ?? []) })
        guard !interests.isEmpty else { return [] }
        let seen = Set(seeds.map { $0.id })
        return allItems.filter { item in
            !seen.contains(item.id) && !favorites.contains(item.id) &&
            !Set((item.genre_tags ?? []) + (item.auto_tags ?? [])).isDisjoint(with: interests)
        }.sorted {
            let left = Set(($0.genre_tags ?? []) + ($0.auto_tags ?? [])).intersection(interests).count
            let right = Set(($1.genre_tags ?? []) + ($1.auto_tags ?? [])).intersection(interests).count
            return left > right
        }.prefix(12).map { $0 }
    }

    private var featured: CatalogItem? {
        catalog.movies.first(where: { $0.featured == true }) ?? catalog.series.first ?? catalog.movies.first
    }
    private var isSearching: Bool { selectedTab == 5 }

    var body: some View {
        Group {
            if session.isSignedIn { mainScreen } else { LoginView(onShowDownloads: { showDownloads = true }) }
        }
        .background(Cinema.bg.ignoresSafeArea())
        .onOpenURL { url in
            guard url.scheme == "alezz", url.host == "watch-party", url.path == "/join",
                  let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
                  let code = components.queryItems?.first(where: { $0.name == "code" })?.value,
                  !code.isEmpty else { return }
            pendingWatchInviteCode = code.uppercased()
            showWatchParty = true
        }
        .preferredColorScheme(darkMode ? .dark : .light)
        .animation(.easeInOut(duration: 0.28), value: darkMode)
        .tint(Cinema.red)
        .environment(\.layoutDirection, .rightToLeft)
        .onChange(of: scenePhase) { phase in
            guard phase == .active, session.isSignedIn else { return }
            Task { await catalog.refreshIfStale(using: session, minimumInterval: 20) }
        }
        .task {
            await updater.check()
            if updater.hasUpdate { showUpdateAlert = true }
        }
        .alert("نسخة جديدة من العز TV", isPresented: $showUpdateAlert) {
            Button("عرض التحديث") { if let release = updater.release { openURL(release.html_url) } }
            Button("لاحقاً", role: .cancel) {}
        } message: { Text(updater.message ?? "يتوفر إصدار أحدث.") }
        .sheet(isPresented: $showSettings) {
            SettingsView(onRefresh: { Task { await catalog.refresh(using: session) } })
        }
        .sheet(isPresented: $showProfile) {
            ProfileView(onSignOut: { session.signOut() })
        }
        .sheet(isPresented: $showDownloads) {
            DownloadsLibraryView()
        }
        .sheet(isPresented: $showViewerProfiles) {
            ViewerProfilesView(session: session, requiresSelection: needsProfileSelection, onSelected: { needsProfileSelection = false; showViewerProfiles = false })
        }
        .sheet(isPresented: $showWatchHistory) {
            ViewerWatchHistoryView(session: session, userID: session.currentUserID, profileID: activeProfileID, items: allItems, episodes: catalog.episodes)
        }
        .sheet(isPresented: $showWatchParty, onDismiss: { pendingWatchInviteCode = nil }) {
            WatchPartyHubView(session: session, items: allItems, episodes: catalog.episodes, seasons: catalog.seasons, seriesIDs: Set(catalog.series.map(\.id)), channelIDs: Set(catalog.channels.map(\.id)), initialInviteCode: pendingWatchInviteCode)
        }
        .sheet(isPresented: $showNotifications, onDismiss: {
            guard let item = pendingNotificationContent else { return }
            pendingNotificationContent = nil
            if item.isChannel, item.playableURL != nil {
                livePlayback = LivePlaybackSelection(item: item)
            } else {
                selectedItem = item
            }
        }) {
            ViewerNotificationsView(
                session: session,
                items: allItems,
                episodes: catalog.episodes,
                seasons: catalog.seasons,
                onOpenContent: { item in
                    pendingNotificationContent = item
                    showNotifications = false
                }
            )
        }
    }

    private var mainScreen: some View {
        VStack(spacing: 0) {
            topBar
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 30) {
                    if isSearching {
                        searchPage
                    } else {
                        switch selectedTab {
                        case 0: homePage
                        case 1: catalogPage(title: "الأفلام", subtitle: "حكايات تستحق أن تعيشها", items: filtered(catalog.movies), kind: .poster)
                        case 2: catalogPage(title: "المسلسلات", subtitle: "مواسمك وحلقاتك في مكان واحد", items: filtered(catalog.series), kind: .poster)
                        case 3:
                            LiveTVView(
                                channels: catalog.channels.sorted { ($0.display_order ?? Int.max) < ($1.display_order ?? Int.max) },
                                favorites: favorites,
                                onToggleFavorite: { toggleFavorite($0) },
                                onPlay: { livePlayback = LivePlaybackSelection(item: $0) }
                            )
                        case 6: morePage
                        default: favoritesPage
                        }
                    }
                    if catalog.isLoading { loadingState }
                    if let error = catalog.errorMessage { errorState(error) }
                    Color.clear.frame(height: 16)
                }
                .padding(.top, 8)
                .padding(.bottom, 14)
                .background(GeometryReader { proxy in
                    Color.clear.preference(key: AlezzScrollOffsetKey.self, value: proxy.frame(in: .named("alezz-main-scroll")).minY)
                })
            }
            .coordinateSpace(name: "alezz-main-scroll")
            .refreshable { await catalog.refresh(using: session) }
            .onPreferenceChange(AlezzScrollOffsetKey.self, perform: handleScroll)
            if isTabBarVisible { bottomBar.transition(.move(edge: .bottom).combined(with: .opacity)) }
        }
        .background(Cinema.bg.ignoresSafeArea())
        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: isTabBarVisible)
        .animation(.easeInOut(duration: 0.30), value: selectedTab)
        .task {
            AlezzDownloads.cleanupExpired()
            if allItems.isEmpty { await catalog.refresh(using: session) }
            await ensureDefaultViewerProfile()
        }
        .sheet(item: $selectedItem) { item in
            DetailView(session: session, historyItemType: catalog.movies.contains(item) ? "movie" : (catalog.series.contains(item) ? "series" : "channel"), activeProfileID: activeProfileID, item: item, seasons: catalog.seasons(for: item),
                       episodesFor: { catalog.episodes(for: $0) },
                       isFavorite: Binding(get: { favorites.contains(item.id) },
                                           set: { setFavorite(item.id, enabled: $0) }),
                       toggleFavorite: { toggleFavorite(item.id) },
                       onPlaybackStarted: { _ in recordContinueWatching(item.id) })
        }
        .fullScreenCover(item: $livePlayback) { selection in
            NativePlayerView(
                url: selection.item.playableURL!,
                title: selection.item.title,
                contentID: selection.item.id,
                nextURL: nil,
                nextTitle: nil,
                watchHistorySession: session,
                watchHistoryItemType: "channel",
                watchHistoryItemID: selection.item.id,
                watchHistoryProfileID: activeProfileID.isEmpty ? nil : activeProfileID,
                isLiveContent: true
            )
        }
    }

    private var topBar: some View {
        ZStack {
            AlezzBrandMark(size: 42)
                .frame(maxWidth: .infinity, alignment: .center)
            HStack {
                Spacer(minLength: 0)
                headerButton("magnifyingglass", label: "بحث") { selectedTab = 5 }
            }
        }
        .frame(height: 54)
        .padding(.horizontal, 18)
        .padding(.top, 4)
        .padding(.bottom, 3)
    }

    private func headerButton(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Cinema.primaryText)
                .frame(width: 42, height: 42)
                .background(Cinema.surface, in: Circle())
                .overlay(Circle().stroke(Cinema.stroke, lineWidth: 1))
        }
        .buttonStyle(AlezzPressStyle())
        .accessibilityLabel(label)
    }

    private var homePage: some View {
        VStack(alignment: .leading, spacing: 26) {
            homeQuickLinks
            if let item = featured { hero(item) }
            if !continueWatchingItems.isEmpty { horizontalShelf("أكمل المشاهدة", subtitle: "تابع الأعمال التي بدأت بمشاهدتها", items: continueWatchingItems) }
            if !profileRecommendations.isEmpty { horizontalShelf("مقترحات ملفك", subtitle: "اقتراحات مبنية على اهتمامات هذا الملف", items: profileRecommendations) }
            if !recentlyAddedItems.isEmpty {
                horizontalShelf("جديد العز", subtitle: "أحدث الأفلام والمسلسلات المضافة إلى مكتبتك", items: Array(recentlyAddedItems.prefix(18)))
            }
            if !catalog.movies.isEmpty {
                horizontalShelf("اختيارات سينمائية", subtitle: "أفلام اخترناها لك", items: Array(catalog.movies.prefix(12)))
            }
            if !catalog.series.isEmpty {
                horizontalShelf("مسلسلات تستحق وقتك", subtitle: "ابدأ حكاية جديدة", items: Array(catalog.series.prefix(12)))
            }
            if !catalog.channels.isEmpty { channelStrip }
            if allItems.isEmpty && !catalog.isLoading { emptyState(icon: "sparkles.tv", title: "مكتبتك بانتظارك", message: "اسحب للأسفل لتحديث المحتوى.") }
        }
    }

    private var homeQuickLinks: some View {
        HStack(spacing: 9) {
            homeShortcut("أفلام", icon: "film.fill", tab: 1)
            homeShortcut("مسلسلات", icon: "play.rectangle.fill", tab: 2)
            homeShortcut("مباشر", icon: "dot.radiowaves.left.and.right", tab: 3)
            homeShortcut("قائمتي", icon: "bookmark.fill", tab: 4)
        }
        .padding(.horizontal, 16)
    }

    private func homeShortcut(_ title: String, icon: String, tab: Int) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.22)) { selectedTab = tab }
        } label: {
            VStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Cinema.gold)
                    .frame(width: 42, height: 42)
                    .background(Cinema.gold.opacity(0.11), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                Text(title)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Cinema.primaryText)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(Cinema.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Cinema.stroke, lineWidth: 1))
        }
        .buttonStyle(AlezzPressStyle())
    }

    private func hero(_ item: CatalogItem) -> some View {
        ZStack(alignment: .bottomTrailing) {
            GeometryReader { proxy in
                CinemaCachedImage(url: item.artwork, contentMode: .fill) { heroPlaceholder }
                .frame(width: proxy.size.width, height: proxy.size.height)
                .clipped()
            }
            LinearGradient(stops: [
                .init(color: .black.opacity(0.02), location: 0),
                .init(color: Cinema.bg.opacity(0.20), location: 0.35),
                .init(color: Cinema.bg.opacity(0.94), location: 1)
            ], startPoint: .top, endPoint: .bottom)
            LinearGradient(colors: [.clear, .black.opacity(0.18)], startPoint: .leading, endPoint: .trailing)
            VStack(alignment: .trailing, spacing: 12) {
                HStack(spacing: 7) {
                    Text("اختيار العز").font(.system(size: 10, weight: .heavy))
                    Circle().fill(Cinema.gold).frame(width: 5, height: 5)
                    Text(item.quality ?? "HD").font(.system(size: 10, weight: .bold)).foregroundStyle(Cinema.gold)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 11).padding(.vertical, 7)
                .background(.black.opacity(0.38), in: Capsule())
                Text(item.title)
                    .font(.system(size: 29, weight: .black, design: .rounded))
                    .foregroundStyle(Cinema.primaryText).multilineTextAlignment(.trailing).lineLimit(2)
                if let description = item.description, !description.isEmpty {
                    Text(description).font(.subheadline).foregroundStyle(Cinema.muted)
                        .multilineTextAlignment(.trailing).lineLimit(2)
                }
                HStack(spacing: 10) {
                    Button { selectedItem = item } label: {
                        Label("اكتشف الآن", systemImage: "play.fill")
                            .font(.subheadline.weight(.bold)).foregroundStyle(.white)
                            .padding(.horizontal, 20).frame(height: 46)
                            .background(Cinema.red, in: Capsule())
                    }
                    Button { toggleFavorite(item.id) } label: {
                        Image(systemName: favorites.contains(item.id) ? "bookmark.fill" : "bookmark")
                            .font(.headline).foregroundStyle(Cinema.primaryText)
                            .frame(width: 46, height: 46)
                            .background(.white.opacity(0.16), in: Circle())
                    }
                    .accessibilityLabel(favorites.contains(item.id) ? "إزالة من قائمتي" : "إضافة إلى قائمتي")
                }
            }
            .padding(22)
        }
        .frame(height: min(max(UIScreen.main.bounds.width * 1.02, 350), 440))
        .background(Cinema.surface)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(.white.opacity(0.10), lineWidth: 1))
        .padding(.horizontal, 16)
    }

    private var heroPlaceholder: some View {
        LinearGradient(colors: [Cinema.elevated, Cinema.surface, Cinema.bg], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private func horizontalShelf(_ title: String, subtitle: String, items: [CatalogItem]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            shelfHeading(title, subtitle: subtitle, count: items.count)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 13) {
                    ForEach(items) { item in
                        Button { selectedItem = item } label: { posterCard(item, width: 142) }
                            .buttonStyle(AlezzPressStyle())
                    }
                }
                .padding(.horizontal, 18)
            }
        }
    }

    private func shelfHeading(_ title: String, subtitle: String, count: Int? = nil) -> some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 19, weight: .black)).foregroundStyle(Cinema.primaryText)
                Text(subtitle).font(.caption).foregroundStyle(Cinema.muted)
            }
            Spacer()
            if let count {
                Text(String(format: "%02d", count))
                    .font(.system(size: 12, weight: .bold, design: .rounded)).foregroundStyle(Cinema.gold)
            }
        }
        .padding(.horizontal, 20)
    }

    private func posterCard(_ item: CatalogItem, width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topTrailing) {
                CinemaCachedImage(url: item.poster, contentMode: .fill) { posterPlaceholder }
                .frame(width: width, height: width * 1.43)
                .clipped()
                if let quality = item.quality, !item.isChannel {
                    Text(quality.uppercased()).font(.system(size: 8, weight: .heavy))
                        .foregroundStyle(.white).padding(.horizontal, 7).padding(.vertical, 5)
                        .background(.black.opacity(0.72), in: Capsule()).padding(8)
                }
                if favorites.contains(item.id) {
                    Image(systemName: "bookmark.fill").font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Cinema.gold).padding(8).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                }
                if let progress = WatchProgress.fraction(for: item) {
                    VStack {
                        Spacer()
                        GeometryReader { proxy in
                            Capsule().fill(.white.opacity(0.28))
                                .overlay(alignment: .leading) {
                                    Capsule().fill(Cinema.red).frame(width: max(4, proxy.size.width * progress))
                                }
                        }.frame(height: 3)
                    }.padding(.horizontal, 9).padding(.bottom, 7)
                }
            }
            .frame(width: width, height: width * 1.43)
            .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
            Text(item.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Cinema.primaryText)
                .lineLimit(2).multilineTextAlignment(.leading).frame(width: width, alignment: .leading)
            if let year = item.release_year {
                Text(String(year)).font(.system(size: 10, weight: .medium)).foregroundStyle(Cinema.muted)
            }
        }
        .contentShape(Rectangle())
        .padding(7).alezzGlass(radius: 18)
    }

    private var posterPlaceholder: some View {
        Rectangle().fill(LinearGradient(colors: [Cinema.elevated, Cinema.surface], startPoint: .topLeading, endPoint: .bottomTrailing))
    }

    private var channelStrip: some View {
        VStack(alignment: .leading, spacing: 14) {
            shelfHeading("على الهواء", subtitle: "قنوات البث المباشر", count: catalog.channels.count)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(catalog.channels.prefix(12)) { item in
                        Button { selectedItem = item } label: {
                            VStack(spacing: 10) {
                                CinemaCachedImage(url: item.poster, contentMode: .fit) {
                                    Image(systemName: "dot.radiowaves.left.and.right").font(.largeTitle).foregroundStyle(Cinema.red)
                                }
                                .frame(width: 62, height: 62)
                                Text(item.title).font(.caption.weight(.semibold)).foregroundStyle(Cinema.primaryText).lineLimit(1)
                                HStack(spacing: 5) {
                                    Circle().fill(Cinema.red).frame(width: 6, height: 6)
                                    Text("مباشر").font(.system(size: 9, weight: .bold)).foregroundStyle(Cinema.red)
                                }
                            }
                            .frame(width: 116, height: 132)
                            .background(Cinema.surface, in: RoundedRectangle(cornerRadius: 18))
                            .overlay(RoundedRectangle(cornerRadius: 18).stroke(Cinema.stroke, lineWidth: 1))
                        }.buttonStyle(AlezzPressStyle())
                    }
                }.padding(.horizontal, 18)
            }
        }
    }

    private enum GridKind { case poster, channel }

    private func catalogPage(title: String, subtitle: String, items: [CatalogItem], kind: GridKind) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            pageHeading(title, subtitle: subtitle, count: items.count)
            if items.isEmpty {
                emptyState(icon: kind == .channel ? "dot.radiowaves.left.and.right" : "film", title: "لا يوجد محتوى حالياً", message: "سيظهر المحتوى هنا عند توفره في المكتبة.")
            } else if kind == .channel {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 13) {
                    ForEach(items) { item in
                        Button { selectedItem = item } label: { channelCard(item) }.buttonStyle(AlezzPressStyle())
                    }
                }.padding(.horizontal, 18)
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 13), GridItem(.flexible(), spacing: 13)], alignment: .center, spacing: 22) {
                    ForEach(items) { item in
                        Button { selectedItem = item } label: {
                            posterCard(item, width: cardWidth)
                        }.buttonStyle(AlezzPressStyle())
                    }
                }.padding(.horizontal, 18)
            }
        }
    }

    private var cardWidth: CGFloat { (UIScreen.main.bounds.width - 18 * 2 - 13) / 2.0 }

    private func channelCard(_ item: CatalogItem) -> some View {
        HStack(spacing: 12) {
            CinemaCachedImage(url: item.poster, contentMode: .fit) {
                Image(systemName: "tv").font(.title).foregroundStyle(Cinema.red)
            }
            .frame(width: 62, height: 62)
            .background(Cinema.elevated, in: RoundedRectangle(cornerRadius: 14))
            VStack(alignment: .leading, spacing: 7) {
                Text(item.title).font(.subheadline.weight(.bold)).foregroundStyle(Cinema.primaryText).lineLimit(2)
                Label("مباشر", systemImage: "circle.fill").font(.system(size: 10, weight: .bold)).foregroundStyle(Cinema.red)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Cinema.surface, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Cinema.stroke, lineWidth: 1))
    }

    private func pageHeading(_ title: String, subtitle: String, count: Int? = nil) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.system(size: 31, weight: .black, design: .rounded)).foregroundStyle(Cinema.primaryText)
                Spacer()
                if let count { Text("\(count) عمل").font(.caption.weight(.bold)).foregroundStyle(Cinema.gold) }
            }
            Text(subtitle).font(.subheadline).foregroundStyle(Cinema.muted)
            Rectangle().fill(LinearGradient(colors: [Cinema.red, Cinema.red.opacity(0)], startPoint: .leading, endPoint: .trailing))
                .frame(height: 2).frame(maxWidth: 72, alignment: .leading)
        }.padding(.horizontal, 20)
    }

    private var morePage: some View {
        VStack(alignment: .trailing, spacing: 22) {
            VStack(alignment: .trailing, spacing: 14) {
                HStack(spacing: 12) {
                    VStack(alignment: .trailing, spacing: 5) {
                        Text("كل شيء في مكانه")
                            .font(.system(size: 23, weight: .black, design: .rounded))
                            .foregroundStyle(Cinema.primaryText)
                        Text("إدارة حسابك وتجربة المشاهدة بسهولة")
                            .font(.subheadline)
                            .foregroundStyle(Cinema.muted)
                    }
                    Spacer(minLength: 8)
                    AlezzBrandMark(size: 58)
                }
                HStack(spacing: 8) {
                    moreStat(value: catalog.movies.count, title: "فيلم", icon: "film")
                    moreStat(value: catalog.series.count, title: "مسلسل", icon: "play.rectangle")
                    moreStat(value: catalog.channels.count, title: "قناة", icon: "dot.radiowaves.left.and.right")
                }
            }
            .padding(18)
            .background(
                LinearGradient(
                    colors: [Cinema.surface, Cinema.panel.opacity(0.82)],
                    startPoint: .topTrailing,
                    endPoint: .bottomLeading
                ),
                in: RoundedRectangle(cornerRadius: 25, style: .continuous)
            )
            .overlay(RoundedRectangle(cornerRadius: 25, style: .continuous).stroke(Cinema.stroke, lineWidth: 1))
            .padding(.horizontal, 16)

            moreSection(title: "الحساب والتفضيلات", subtitle: "تحكم بحسابك وطريقة استخدام التطبيق") {
                moreRow(icon: "person.crop.circle", title: "الملف الشخصي", subtitle: "بيانات الحساب والأجهزة المرتبطة") { showProfile = true }
                moreDivider
                moreRow(icon: "person.2.crop.square.stack", title: "الملفات الشخصية", subtitle: "ملف مستقل لكل فرد ومفضلاته") { showViewerProfiles = true }
                moreDivider
                moreRow(icon: "slider.horizontal.3", title: "الإعدادات", subtitle: "المظهر والإشعارات والتفضيلات") { showSettings = true }
                moreDivider
                moreRow(icon: "bell.badge.fill", title: "الإشعارات", subtitle: "تنبيهات الإدارة والتحديثات") { showNotifications = true }
            }

            moreSection(title: "مكتبة المشاهدة", subtitle: "تابع ما شاهدته وأدر محتواك المحفوظ") {
                moreRow(icon: "clock.arrow.circlepath", title: "سجل المشاهدة", subtitle: "آخر ما شاهده الملف الحالي") { showWatchHistory = true }
                moreDivider
                moreRow(icon: "person.3.sequence.fill", title: "المشاهدة الجماعية", subtitle: "غرف خاصة ومزامنة المشاهدة والدردشة") { showWatchParty = true }
                moreDivider
                moreRow(icon: "arrow.down.circle.fill", title: "التنزيلات", subtitle: "المحتوى المحفوظ على جهازك") { showDownloads = true }
            }

            moreSection(title: "الاشتراك والمساعدة", subtitle: "نحن هنا لمساعدتك") {
                moreRow(icon: "creditcard.fill", title: "الاشتراك وتجديد الاشتراك", subtitle: "إرسال بيانات اشتراكك عبر واتساب") { openSubscriptionWhatsApp() }
                moreDivider
                moreRow(icon: "message.fill", title: "التواصل مع المطور", subtitle: "الدعم والتواصل عبر واتساب") { openDeveloperWhatsApp() }
            }

            HStack(spacing: 8) {
                AlezzBrandMark(size: 25, watermark: true)
                VStack(alignment: .trailing, spacing: 3) {
                    Text("العز TV").font(.caption.weight(.black)).foregroundStyle(Cinema.primaryText)
                    Text("تجربة مشاهدة تتطور باستمرار").font(.caption2).foregroundStyle(Cinema.muted)
                }
                Spacer()
                Text("نستمتع معك").font(.caption2.weight(.semibold)).foregroundStyle(Cinema.gold)
            }
            .padding(.horizontal, 22)
            .padding(.top, 2)
            .padding(.bottom, 8)
        }
    }

    private var moreDivider: some View {
        Rectangle()
            .fill(Cinema.stroke)
            .frame(height: 1)
            .padding(.leading, 58)
    }

    private func moreStat(value: Int, title: String, icon: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Cinema.gold)
            Text("\(value)")
                .font(.system(size: 13, weight: .black, design: .rounded))
                .foregroundStyle(Cinema.primaryText)
                .monospacedDigit()
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Cinema.muted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 11)
        .background(Cinema.bg.opacity(0.72), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
    }

    private func moreSection<Content: View>(
        title: String,
        subtitle: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .trailing, spacing: 10) {
            VStack(alignment: .trailing, spacing: 3) {
                Text(title)
                    .font(.system(size: 17, weight: .black))
                    .foregroundStyle(Cinema.primaryText)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(Cinema.muted)
            }
            .padding(.horizontal, 4)
            VStack(spacing: 0, content: content)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(Cinema.surface, in: RoundedRectangle(cornerRadius: 21, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 21, style: .continuous).stroke(Cinema.stroke, lineWidth: 1))
        }
        .padding(.horizontal, 16)
    }

    private func moreRow(icon: String, title: String, subtitle: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Cinema.muted)
                Spacer(minLength: 2)
                VStack(alignment: .trailing, spacing: 4) {
                    Text(title)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Cinema.primaryText)
                    Text(subtitle)
                        .font(.system(size: 11, weight: .regular))
                        .foregroundStyle(Cinema.muted)
                        .lineLimit(2)
                }
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Cinema.red)
                    .frame(width: 43, height: 43)
                    .background(Cinema.red.opacity(0.09), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(AlezzPressStyle())
    }

    private func handleScroll(_ offset: CGFloat) {
        let delta = offset - lastScrollOffset
        if abs(delta) > 1.5 {
            isTabBarVisible = false
            scrollRevealTask?.cancel()
            scrollRevealTask = Task {
                try? await Task.sleep(nanoseconds: 420_000_000)
                if !Task.isCancelled { isTabBarVisible = true }
            }
        }
        lastScrollOffset = offset
    }

    private func ensureDefaultViewerProfile() async {
        guard session.isSignedIn else { return }
        if activeProfileOwnerID != session.currentUserID {
            activeProfileID = ""
            activeProfileOwnerID = session.currentUserID
        }
        do {
            let token = try await session.validAccessToken()
            let profiles = try await Backend.shared.viewerProfiles(accessToken: token)
            if let selected = profiles.first(where: { $0.id == activeProfileID }) {
                activeProfileID = selected.id
            } else {
                activeProfileID = ""
            }
            needsProfileSelection = true
            showViewerProfiles = true
        } catch {
            needsProfileSelection = true
            showViewerProfiles = true
        }
    }

    private func recordContinueWatching(_ id: String) {
        var ids = continueIDs.split(separator: "|").map(String.init).filter { $0 != id }
        ids.insert(id, at: 0)
        continueProfileMapData = profileMapData(ids.prefix(18).joined(separator: "|"), current: continueProfileMapData)
        guard let item = allItems.first(where: { $0.id == id }) else { return }
        let itemType = catalog.movies.contains(item) ? "movie" : (catalog.series.contains(item) ? "series" : "channel")
        let duration = Int64(max(0, (item.duration_minutes ?? 0) * 60_000))
        Task {
            do {
                let token = try await session.validAccessToken()
                try await Backend.shared.recordWatchStart(userID: session.currentUserID,
                    profileID: activeProfileID.isEmpty ? nil : activeProfileID,
                    itemType: itemType, itemID: id, durationMS: duration, accessToken: token)
            } catch { /* local continue-watching remains available if history sync fails */ }
        }
    }

    private func subscriptionWhatsAppMessage(purpose: String) -> String {
        let accountNumber = session.accountOverview?.username ?? session.username
        let expiry = session.accountOverview?.expiresAt.map {
            DateFormatter.localizedString(from: $0, dateStyle: .medium, timeStyle: .none)
        } ?? "غير متوفر"
        let number = accountNumber.isEmpty ? "غير متوفر" : accountNumber
        return "مرحباً، أود \(purpose) في العز TV.\nرقم الاشتراك: \(number)\nتاريخ انتهاء الاشتراك: \(expiry)\n\nسأكمل بقية التفاصيل هنا."
    }

    private func openSubscriptionWhatsApp() {
        openWhatsApp(subscriptionWhatsAppMessage(purpose: "تجديد اشتراكي"))
    }

    private func openDeveloperWhatsApp() {
        openWhatsApp(subscriptionWhatsAppMessage(purpose: "التواصل مع المطور"))
    }

    private func openWhatsApp(_ message: String) {
        var components = URLComponents(string: "https://wa.me/966538243481")
        components?.queryItems = [URLQueryItem(name: "text", value: message)]
        if let url = components?.url { openURL(url) }
    }

    private var favoritesPage: some View {
        VStack(alignment: .leading, spacing: 20) {
            pageHeading("قائمتي", subtitle: "كل ما حفظته لتعود إليه لاحقاً", count: favoriteItems.count)
            if favoriteItems.isEmpty {
                emptyState(icon: "bookmark", title: "قائمتك فارغة", message: "أضف الأفلام والمسلسلات والقنوات إلى قائمتك لتجدها هنا.")
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 145, maximum: 220), spacing: 14)], spacing: 22) {
                    ForEach(favoriteItems) { item in
                        Button { selectedItem = item } label: { posterCard(item, width: cardWidth) }
                            .buttonStyle(AlezzPressStyle())
                    }
                }.padding(.horizontal, 18)
            }
        }
    }

    private var favoriteItems: [CatalogItem] { allItems.filter { favorites.contains($0.id) } }

    private var searchPage: some View {
        VStack(alignment: .leading, spacing: 20) {
            pageHeading("اكتشف", subtitle: "ابحث عن فيلم أو مسلسل أو قناة", count: filtered(allItems).count)
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").foregroundStyle(Cinema.gold)
                TextField("اكتب اسم العمل هنا…", text: $searchText)
                    .font(.body).foregroundStyle(Cinema.primaryText).textInputAutocapitalization(.never).autocorrectionDisabled()
                if !searchText.isEmpty {
                    Button { searchText = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Cinema.muted) }
                }
            }
            .padding(16).background(Cinema.surface, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Cinema.stroke, lineWidth: 1))
            .padding(.horizontal, 18)
            if filtered(allItems).isEmpty {
                emptyState(icon: "magnifyingglass", title: searchText.isEmpty ? "ابدأ البحث" : "لم نجد نتائج", message: searchText.isEmpty ? "اكتب اسم عمل لتظهر النتائج هنا." : "جرّب كلمة أخرى أو اسماً أقصر.")
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 145, maximum: 220), spacing: 14)], spacing: 22) {
                    ForEach(filtered(allItems)) { item in
                        Button { selectedItem = item } label: {
                            if item.isChannel { channelCard(item) } else { posterCard(item, width: cardWidth) }
                        }.buttonStyle(AlezzPressStyle())
                    }
                }.padding(.horizontal, 18)
            }
        }
    }

    private var loadingState: some View {
        HStack(spacing: 12) {
            ProgressView().tint(Cinema.gold)
            Text("نجهّز لك مكتبة العز…").font(.footnote.weight(.medium)).foregroundStyle(Cinema.muted)
        }.frame(maxWidth: .infinity).padding(22)
    }

    private func errorState(_ message: String) -> some View {
        VStack(alignment: .trailing, spacing: 8) {
            Label("تعذر تحديث المكتبة", systemImage: "wifi.exclamationmark").font(.subheadline.bold()).foregroundStyle(.orange)
            Text(message).font(.caption).foregroundStyle(Cinema.muted).multilineTextAlignment(.trailing)
        }.padding(16).frame(maxWidth: .infinity, alignment: .trailing)
            .background(Cinema.surface, in: RoundedRectangle(cornerRadius: 16)).padding(.horizontal, 18)
    }

    private func emptyState(icon: String, title: String, message: String) -> some View {
        VStack(spacing: 13) {
            Image(systemName: icon).font(.system(size: 35, weight: .light)).foregroundStyle(Cinema.gold)
                .frame(width: 78, height: 78).background(Cinema.gold.opacity(0.09), in: Circle())
            Text(title).font(.title3.weight(.black)).foregroundStyle(Cinema.primaryText)
            Text(message).font(.subheadline).foregroundStyle(Cinema.muted).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 44).padding(.horizontal, 32)
    }

    private var bottomBar: some View {
        HStack(spacing: 2) {
            bottomItem("house.fill", "الرئيسية", 0)
            bottomItem("film", "أفلام", 1)
            bottomItem("play.rectangle.on.rectangle.fill", "مسلسلات", 2)
            bottomItem("dot.radiowaves.left.and.right", "مباشر", 3)
            bottomItem("bookmark.fill", "قائمتي", 4)
            bottomItem("square.grid.2x2.fill", "المزيد", 6)
        }
        .padding(.horizontal, 7).padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(Cinema.stroke, lineWidth: 1))
        .shadow(color: .black.opacity(0.14), radius: 20, y: 8)
        .padding(.horizontal, 13).padding(.top, 5).padding(.bottom, 7)
    }

    private func bottomItem(_ icon: String, _ label: String, _ index: Int) -> some View {
        Button { selectedTab = index } label: {
            VStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 18, weight: .semibold))
                Text(label).font(.system(size: 9, weight: .bold))
            }
            .foregroundStyle(selectedTab == index ? Cinema.gold : Cinema.muted)
            .frame(maxWidth: .infinity).frame(height: 43)
            .contentShape(Rectangle())
        }.buttonStyle(AlezzPressStyle())
    }

    private func filtered(_ items: [CatalogItem]) -> [CatalogItem] {
        guard !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return items }
        return items.filter { $0.title.localizedCaseInsensitiveContains(searchText) }
    }

    private func setFavorite(_ id: String, enabled: Bool) {
        var next = favorites
        if enabled { next.insert(id) } else { next.remove(id) }
        favoriteProfileMapData = profileMapData(next.sorted().joined(separator: "|"), current: favoriteProfileMapData)
    }

    private func toggleFavorite(_ id: String) { setFavorite(id, enabled: !favorites.contains(id)) }
}


private struct LivePlaybackSelection: Identifiable {
    let item: CatalogItem
    var id: String { item.id }
}

private struct LiveTVView: View {
    let channels: [CatalogItem]
    let favorites: Set<String>
    let onToggleFavorite: (String) -> Void
    let onPlay: (CatalogItem) -> Void

    @State private var searchText = ""
    @State private var selectedCategory = "الكل"
    @State private var unavailableTitle: String?

    private var categories: [String] {
        let tags = Set(channels.flatMap { ($0.genre_tags ?? []) + ($0.auto_tags ?? []) }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty })
        return ["الكل", "المفضلة"] + tags.sorted()
    }

    private var filteredChannels: [CatalogItem] {
        channels.filter { item in
            let matchesSearch = searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || item.title.localizedCaseInsensitiveContains(searchText)
            let tags = (item.genre_tags ?? []) + (item.auto_tags ?? [])
            let matchesCategory = selectedCategory == "الكل"
                || (selectedCategory == "المفضلة" ? favorites.contains(item.id) : tags.contains(selectedCategory))
            return matchesSearch && matchesCategory
        }
    }

    private var featuredChannel: CatalogItem? {
        filteredChannels.first(where: { $0.featured == true }) ?? filteredChannels.first
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .trailing, spacing: 22) {
                header
                if let featuredChannel { featuredCard(featuredChannel) }
                searchField
                categoryRail
                channelSection
            }
            .padding(.top, 10)
            .padding(.bottom, 30)
        }
        .background(Cinema.bg.ignoresSafeArea())
        .alert("البث غير متاح", isPresented: Binding(
            get: { unavailableTitle != nil },
            set: { if !$0 { unavailableTitle = nil } }
        )) {
            Button("حسناً", role: .cancel) { unavailableTitle = nil }
        } message: {
            Text("لا يوجد رابط تشغيل صالح لقناة \(unavailableTitle ?? "") حالياً.")
        }
    }

    private var header: some View {
        VStack(alignment: .trailing, spacing: 12) {
            HStack(spacing: 8) {
                AlezzBrandMark(size: 38)
                Spacer()
                HStack(spacing: 7) {
                    Circle().fill(Cinema.red).frame(width: 7, height: 7)
                    Text("دليل البث المباشر")
                        .font(.system(size: 11, weight: .heavy))
                        .foregroundStyle(Cinema.red)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(Cinema.red.opacity(0.10), in: Capsule())
            }
            Text("عِش البث لحظة بلحظة")
                .font(.system(size: 29, weight: .black, design: .rounded))
                .foregroundStyle(Cinema.primaryText)
                .frame(maxWidth: .infinity, alignment: .trailing)
            HStack(spacing: 7) {
                Text("\(channels.count) قناة في مكتبتك")
                Circle().fill(Cinema.muted.opacity(0.55)).frame(width: 3, height: 3)
                Text("اختر قناتك وابدأ المشاهدة")
            }
            .font(.caption).foregroundStyle(Cinema.muted)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 18)
    }

    private func featuredCard(_ item: CatalogItem) -> some View {
        ZStack(alignment: .bottomTrailing) {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(LinearGradient(
                    colors: [Color(red: 0.22, green: 0.035, blue: 0.07), Color(red: 0.055, green: 0.06, blue: 0.085)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                ))
            CinemaCachedImage(url: item.artwork, contentMode: .fill) {
                LinearGradient(colors: [Cinema.red.opacity(0.22), .black], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            .frame(maxWidth: .infinity)
            .opacity(0.42)
            .clipped()
            LinearGradient(colors: [.clear, .black.opacity(0.88)], startPoint: .top, endPoint: .bottom)
            VStack(alignment: .trailing, spacing: 13) {
                HStack(spacing: 7) {
                    Text("على الهواء الآن").font(.system(size: 10, weight: .black))
                    Circle().fill(Cinema.red).frame(width: 6, height: 6)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 11).padding(.vertical, 7)
                .background(.black.opacity(0.35), in: Capsule())
                HStack(alignment: .bottom, spacing: 12) {
                    Button { play(item) } label: {
                        Label("شاهد الآن", systemImage: "play.fill")
                            .font(.subheadline.weight(.black))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 17).frame(height: 46)
                            .background(Cinema.red, in: Capsule())
                    }
                    .buttonStyle(AlezzPressStyle())
                    Spacer(minLength: 0)
                    VStack(alignment: .trailing, spacing: 5) {
                        Text(item.title)
                            .font(.system(size: 23, weight: .black, design: .rounded))
                            .foregroundStyle(.white).lineLimit(2)
                        Text(item.quality ?? "بث مباشر")
                            .font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.72))
                    }
                }
            }
            .padding(18)
        }
        .frame(height: 218)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(.white.opacity(0.10), lineWidth: 1))
        .padding(.horizontal, 18)
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Cinema.muted)
            TextField("ابحث عن قناة أو شبكة…", text: $searchText)
                .font(.subheadline).foregroundStyle(Cinema.primaryText)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .multilineTextAlignment(.trailing)
            if !searchText.isEmpty {
                Button { searchText = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Cinema.muted)
                }
                .accessibilityLabel("مسح البحث")
            }
        }
        .padding(.horizontal, 15).frame(height: 52)
        .background(Cinema.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Cinema.stroke, lineWidth: 1))
        .padding(.horizontal, 18)
    }

    private var categoryRail: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(categories, id: \.self) { category in
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { selectedCategory = category }
                    } label: {
                        Text(category)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(selectedCategory == category ? .white : Cinema.muted)
                            .padding(.horizontal, 16).padding(.vertical, 10)
                            .background(Capsule().fill(selectedCategory == category ? Cinema.red : Cinema.surface))
                            .overlay(Capsule().stroke(selectedCategory == category ? Cinema.red : Cinema.stroke, lineWidth: 1))
                    }
                    .buttonStyle(AlezzPressStyle())
                }
            }
            .padding(.horizontal, 18)
        }
    }

    private var channelSection: some View {
        VStack(alignment: .trailing, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(filteredChannels.count) قناة")
                    .font(.caption.weight(.bold)).foregroundStyle(Cinema.gold)
                Spacer()
                Text(selectedCategory == "الكل" ? "كل القنوات" : selectedCategory)
                    .font(.headline.weight(.black)).foregroundStyle(Cinema.primaryText)
            }
            .padding(.horizontal, 18)

            if filteredChannels.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "antenna.radiowaves.left.and.right")
                        .font(.system(size: 34)).foregroundStyle(Cinema.muted)
                    Text("لا توجد قنوات هنا")
                        .font(.headline.weight(.bold)).foregroundStyle(Cinema.primaryText)
                    Text("جرّب تصنيفاً آخر أو غيّر عبارة البحث.")
                        .font(.caption).foregroundStyle(Cinema.muted)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 42)
                .background(Cinema.surface, in: RoundedRectangle(cornerRadius: 22))
                .padding(.horizontal, 18)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 145, maximum: 220), spacing: 12)], spacing: 12) {
                    ForEach(filteredChannels) { item in channelCard(item) }
                }
                .padding(.horizontal, 18)
            }
        }
    }

    private func channelCard(_ item: CatalogItem) -> some View {
        VStack(alignment: .trailing, spacing: 12) {
            HStack(alignment: .top) {
                Button { onToggleFavorite(item.id) } label: {
                    Image(systemName: favorites.contains(item.id) ? "heart.fill" : "heart")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(favorites.contains(item.id) ? Cinema.red : Cinema.muted)
                        .frame(width: 34, height: 34)
                        .background(Cinema.panel, in: Circle())
                }
                .buttonStyle(AlezzPressStyle())
                .accessibilityLabel(favorites.contains(item.id) ? "إزالة من المفضلة" : "إضافة إلى المفضلة")
                Spacer()
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Cinema.panel)
                    CinemaCachedImage(url: item.poster, contentMode: .fit) {
                        Image(systemName: "tv").font(.system(size: 27, weight: .medium)).foregroundStyle(Cinema.red)
                    }
                    .padding(10)
                }
                .frame(width: 72, height: 72)
            }
            VStack(alignment: .trailing, spacing: 5) {
                Text(item.title)
                    .font(.subheadline.weight(.black)).foregroundStyle(Cinema.primaryText)
                    .lineLimit(2).frame(maxWidth: .infinity, alignment: .trailing)
                HStack(spacing: 6) {
                    Text(item.quality ?? "مباشر")
                    Circle().fill(Cinema.muted.opacity(0.55)).frame(width: 3, height: 3)
                    Text(item.link_health_status == "healthy" ? "متاح" : "قناة تلفزيونية")
                }
                .font(.system(size: 10, weight: .medium)).foregroundStyle(Cinema.muted)
            }
            Button { play(item) } label: {
                HStack(spacing: 7) {
                    Image(systemName: "play.fill")
                    Text("تشغيل القناة")
                }
                .font(.caption.weight(.heavy)).foregroundStyle(.white)
                .frame(maxWidth: .infinity).frame(height: 39)
                .background(LinearGradient(colors: [Cinema.red, Color(red: 0.62, green: 0.02, blue: 0.10)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(AlezzPressStyle())
        }
        .padding(12)
        .background(Cinema.surface, in: RoundedRectangle(cornerRadius: 21, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 21, style: .continuous).stroke(Cinema.stroke, lineWidth: 1))
    }

    private func play(_ item: CatalogItem) {
        guard item.playableURL != nil else {
            unavailableTitle = item.title
            return
        }
        onPlay(item)
    }
}

private extension CatalogItem {
    var poster: URL? { URL(string: poster_url?.isEmpty == false ? poster_url! : (backdrop_url ?? "")) }
    var isChannel: Bool { playback_mode != nil }
}

struct LoginView: View {
    let onShowDownloads: () -> Void
    @EnvironmentObject private var session: SessionStore
    @State private var username = ""
    @State private var password = ""
    @State private var savedDownloadsCount = 0

    var body: some View {
        ZStack {
            Cinema.bg.ignoresSafeArea()
            RadialGradient(colors: [Cinema.red.opacity(0.20), .clear], center: .top, startRadius: 20, endRadius: 420)
                .ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    Spacer(minLength: 65)
                    ZStack {
                        Circle().fill(Cinema.red.opacity(0.10)).frame(width: 132, height: 132)
                        Circle().stroke(Cinema.gold.opacity(0.22), lineWidth: 1).frame(width: 116, height: 116)
                        AlezzBrandMark(size: 92)
                    }
                    .padding(.bottom, 22)
                    Text("عالمك الترفيهي يبدأ هنا")
                        .font(.system(size: 25, weight: .black, design: .rounded)).foregroundStyle(Cinema.primaryText)
                    Text("سجّل دخولك واستمتع بمكتبة العز")
                        .font(.subheadline).foregroundStyle(Cinema.muted).padding(.top, 8)
                    VStack(spacing: 14) {
                        HStack(spacing: 12) {
                            Image(systemName: "person.fill").foregroundStyle(Cinema.gold).frame(width: 22)
                            TextField("اسم المستخدم", text: $username)
                                .textInputAutocapitalization(.never).autocorrectionDisabled().textContentType(.username)
                                .foregroundStyle(Cinema.primaryText)
                        }
                        .padding(17).background(Cinema.bg.opacity(0.55), in: RoundedRectangle(cornerRadius: 15))
                        .overlay(RoundedRectangle(cornerRadius: 15).stroke(Cinema.stroke, lineWidth: 1))
                        HStack(spacing: 12) {
                            Image(systemName: "lock.fill").foregroundStyle(Cinema.gold).frame(width: 22)
                            SecureField("كلمة المرور", text: $password).textContentType(.password).foregroundStyle(Cinema.primaryText)
                        }
                        .padding(17).background(Cinema.bg.opacity(0.55), in: RoundedRectangle(cornerRadius: 15))
                        .overlay(RoundedRectangle(cornerRadius: 15).stroke(Cinema.stroke, lineWidth: 1))
                        Button {
                            Task { await session.signIn(username: username, password: password); password = "" }
                        } label: {
                            HStack {
                                if session.isBusy { ProgressView().tint(.white) }
                                Text("دخول إلى العز").font(.headline.weight(.black))
                                Spacer()
                                Image(systemName: "arrow.left").font(.headline.bold())
                            }
                            .foregroundStyle(.white).padding(.horizontal, 20).frame(height: 56)
                            .background(LinearGradient(colors: [Cinema.red, Color(red: 0.62, green: 0.02, blue: 0.10)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 16))
                        }
                        .disabled(session.isBusy || username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || password.isEmpty)
                        .opacity(session.isBusy || username.isEmpty || password.isEmpty ? 0.65 : 1)
                    }
                    .padding(20).alezzGlass(radius: 24)
                    .padding(.top, 30)
                    if let message = session.message {
                        Text(message).font(.footnote.weight(.medium)).foregroundStyle(.orange)
                            .multilineTextAlignment(.center).padding(.top, 14)
                    }
                    Button(action: onShowDownloads) {
                        HStack(spacing: 12) {
                            Image(systemName: "arrow.down.circle.fill")
                                .font(.system(size: 23, weight: .semibold))
                                .foregroundStyle(Cinema.gold)
                            VStack(alignment: .trailing, spacing: 4) {
                                Text("التنزيلات المحفوظة")
                                    .font(.subheadline.weight(.bold)).foregroundStyle(Cinema.primaryText)
                                Text(savedDownloadsCount > 0
                                     ? "\(savedDownloadsCount) ملف متاح على هذا الجهاز دون إنترنت"
                                     : "افتح مكتبتك المحفوظة حتى عند انقطاع الإنترنت")
                                    .font(.caption).foregroundStyle(Cinema.muted)
                            }
                            Spacer()
                            Image(systemName: "chevron.left").font(.caption.bold()).foregroundStyle(Cinema.muted)
                        }
                        .padding(15).background(Cinema.surface, in: RoundedRectangle(cornerRadius: 16))
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Cinema.stroke, lineWidth: 1))
                    }
                    .buttonStyle(AlezzPressStyle())
                    .padding(.top, 22)

                    HStack(spacing: 7) {
                        Image(systemName: "lock.shield.fill").foregroundStyle(Cinema.gold)
                        Text("دخول آمن • حسابات العز المعتمدة").foregroundStyle(Cinema.muted)
                    }
                    .font(.caption2).padding(.top, 20)
                    Spacer(minLength: 60)
                }
                .padding(.horizontal, 24)
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity)
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .onAppear { savedDownloadsCount = AlezzDownloads.records().count }
    }
}

struct SettingsView: View {
    let onRefresh: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @AppStorage("alezz_dark_mode") private var darkMode = true
    @StateObject private var updater = AutoUpdateService()

    private var notificationsEnabled: Binding<Bool> {
        Binding(
            get: { UserDefaults.standard.bool(forKey: AlezzNotifications.enabledKey) },
            set: { enabled in
                UserDefaults.standard.set(enabled, forKey: AlezzNotifications.enabledKey)
                if enabled { Task { _ = await AlezzNotifications.requestPermission() } }
            }
        )
    }

    var body: some View {
        NavigationView {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .trailing, spacing: 18) {
                    settingsHero

                    settingsSection(title: "التجربة والمظهر", subtitle: "خصص طريقة عرض التطبيق", icon: "paintpalette.fill") {
                        settingsRow(icon: "moon.stars.fill", title: darkMode ? "الوضع الداكن" : "الوضع الفاتح",
                                    subtitle: darkMode ? "مظهر سينمائي مريح للمشاهدة" : "مظهر فاتح وواضح",
                                    tint: Cinema.gold) {
                            Toggle("الوضع الداكن", isOn: $darkMode).labelsHidden().tint(Cinema.red)
                        }
                        settingsLine
                        Button(action: onRefresh) {
                            settingsActionRow(icon: "arrow.triangle.2.circlepath", title: "تحديث المكتبة",
                                              subtitle: "مزامنة أحدث الأفلام والمسلسلات والقنوات",
                                              tint: Cinema.red)
                        }
                        .buttonStyle(AlezzPressStyle())
                    }

                    settingsSection(title: "التنبيهات", subtitle: "اختر ما تريد أن يصلك من التطبيق", icon: "bell.badge.fill") {
                        settingsRow(icon: "film.stack.fill", title: "المحتوى الجديد",
                                    subtitle: "تنبيه عند اكتشاف أفلام أو مسلسلات جديدة",
                                    tint: Cinema.gold) {
                            Toggle("إشعارات المحتوى الجديد", isOn: notificationsEnabled)
                                .labelsHidden().tint(Cinema.red)
                        }
                    }

                    settingsSection(title: "التحديثات", subtitle: "ابقَ على أحدث نسخة من العز TV", icon: "arrow.down.app.fill") {
                        HStack(spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 14).fill(Cinema.red.opacity(0.14))
                                Image(systemName: "play.rectangle.fill").font(.system(size: 21, weight: .semibold)).foregroundStyle(Cinema.red)
                            }
                            .frame(width: 48, height: 48)
                            VStack(alignment: .trailing, spacing: 5) {
                                Text("العز TV").font(.headline.weight(.black)).foregroundStyle(Cinema.primaryText)
                                Text("الإصدار الحالي  \(updater.currentVersion)")
                                    .font(.caption).foregroundStyle(Cinema.muted)
                            }
                            Spacer()
                            updateStatus
                        }

                        if let message = updater.message {
                            Text(message)
                                .font(.caption).foregroundStyle(updater.hasUpdate ? Cinema.gold : Cinema.muted)
                                .multilineTextAlignment(.trailing).frame(maxWidth: .infinity, alignment: .trailing)
                                .padding(11).background(Cinema.surface, in: RoundedRectangle(cornerRadius: 12))
                        }

                        Button { Task { await updater.check() } } label: {
                            HStack(spacing: 8) {
                                if updater.isChecking { ProgressView().tint(.white) }
                                else { Image(systemName: "arrow.clockwise") }
                                Text(updater.isChecking ? "جارٍ التحقق..." : "التحقق من وجود تحديث")
                            }
                            .font(.subheadline.bold()).foregroundStyle(Cinema.primaryText)
                            .frame(maxWidth: .infinity).frame(height: 48)
                            .background(Cinema.surface, in: RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Cinema.stroke, lineWidth: 1))
                        }
                        .disabled(updater.isChecking)

                        if updater.hasUpdate, let release = updater.release {
                            Button { openURL(release.html_url) } label: {
                                Label("عرض الإصدار الجديد", systemImage: "arrow.up.right.square")
                                    .font(.subheadline.weight(.black)).foregroundStyle(.white)
                                    .frame(maxWidth: .infinity).frame(height: 50)
                                    .background(Cinema.red, in: RoundedRectangle(cornerRadius: 14))
                            }
                            Text("سياسة iOS تتطلب إكمال التثبيت عبر قناة توزيع معتمدة؛ لا يمكن للتطبيق تثبيت نفسه بصمت.")
                                .font(.caption2).foregroundStyle(Cinema.muted).multilineTextAlignment(.trailing)
                        }
                    }

                    settingsFooter
                }
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, 28)
            }
            .background(Cinema.bg.ignoresSafeArea())
            .navigationTitle("الإعدادات")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.caption.bold()).foregroundStyle(Cinema.primaryText)
                            .frame(width: 34, height: 34)
                            .background(Cinema.surface, in: Circle())
                            .overlay(Circle().stroke(Cinema.stroke, lineWidth: 1))
                    }
                    .accessibilityLabel("إغلاق الإعدادات")
                }
            }
        }
        .navigationViewStyle(.stack)
        .environment(\.layoutDirection, .rightToLeft)
        .task { await updater.check() }
    }

    private var settingsHero: some View {
        VStack(alignment: .trailing, spacing: 13) {
            HStack {
                Spacer()
                Image("AlEzzLogo").resizable().scaledToFit().frame(width: 76, height: 58)
            }
            Text("كل شيء على ذوقك").font(.system(size: 27, weight: .black, design: .rounded)).foregroundStyle(.white)
            Text("تحكم بتجربة العز TV، خصص تفضيلاتك وتابع آخر التحديثات من مكان واحد.")
                .font(.subheadline).foregroundStyle(.white.opacity(0.76))
                .multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 7) {
                Image(systemName: "sparkles")
                Text("تجربة مشاهدة أكثر خصوصية وراحة")
            }
            .font(.caption.weight(.bold)).foregroundStyle(Cinema.gold)
            .padding(.horizontal, 11).padding(.vertical, 8)
            .background(.white.opacity(0.09), in: Capsule())
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(19)
        .background {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 23).fill(
                    LinearGradient(colors: [Color(red: 0.30, green: 0.035, blue: 0.055), Cinema.bg],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                )
                Circle().fill(Cinema.red.opacity(0.24)).frame(width: 150, height: 150).blur(radius: 30).offset(x: -35, y: -55)
                RoundedRectangle(cornerRadius: 23).stroke(.white.opacity(0.10), lineWidth: 1)
            }
            .clipShape(RoundedRectangle(cornerRadius: 23))
        }
    }

    private var updateStatus: some View {
        Group {
            if updater.isChecking {
                ProgressView().tint(Cinema.gold)
                    .frame(width: 38, height: 38)
                    .background(Cinema.gold.opacity(0.10), in: Circle())
            } else {
                Image(systemName: updater.hasUpdate ? "arrow.down.circle.fill" : "checkmark.seal.fill")
                    .font(.title2).foregroundStyle(updater.hasUpdate ? Cinema.gold : .green)
                    .frame(width: 38, height: 38)
                    .background((updater.hasUpdate ? Cinema.gold : Color.green).opacity(0.10), in: Circle())
            }
        }
    }

    private var settingsFooter: some View {
        VStack(spacing: 8) {
            Image("AlEzzLogo").resizable().scaledToFit().frame(width: 66, height: 48)
            Text("AL EZZ • ENTERTAINMENT")
                .font(.system(size: 8, weight: .heavy)).tracking(2.2).foregroundStyle(Cinema.gold)
            Text("صُمم لعشاق الترفيه").font(.caption2).foregroundStyle(Cinema.muted)
            Text("العز TV  •  \(updater.currentVersion)")
                .font(.caption2.monospacedDigit()).foregroundStyle(Cinema.muted.opacity(0.8)).padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
    }

    private var settingsLine: some View {
        Rectangle().fill(Cinema.stroke).frame(height: 1).padding(.leading, 58)
    }

    private func settingsSection<Content: View>(title: String, subtitle: String, icon: String,
                                                 @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .trailing, spacing: 13) {
            HStack(spacing: 9) {
                Image(systemName: icon).foregroundStyle(Cinema.red).font(.system(size: 15, weight: .bold))
                VStack(alignment: .trailing, spacing: 3) {
                    Text(title).font(.subheadline.weight(.black)).foregroundStyle(Cinema.primaryText)
                    Text(subtitle).font(.caption2).foregroundStyle(Cinema.muted)
                }
                Spacer()
            }
            content()
        }
        .padding(16)
        .background(Cinema.surface.opacity(0.72), in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Cinema.stroke, lineWidth: 1))
    }

    private func settingsRow<Control: View>(icon: String, title: String, subtitle: String,
                                             tint: Color, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 12) {
            settingsSymbol(icon, tint: tint)
            VStack(alignment: .trailing, spacing: 4) {
                Text(title).font(.subheadline.bold()).foregroundStyle(Cinema.primaryText)
                Text(subtitle).font(.caption2).foregroundStyle(Cinema.muted)
                    .multilineTextAlignment(.trailing)
            }
            Spacer(minLength: 8)
            control()
        }
        .frame(minHeight: 54)
    }

    private func settingsActionRow(icon: String, title: String, subtitle: String, tint: Color) -> some View {
        HStack(spacing: 12) {
            settingsSymbol(icon, tint: tint)
            VStack(alignment: .trailing, spacing: 4) {
                Text(title).font(.subheadline.bold()).foregroundStyle(Cinema.primaryText)
                Text(subtitle).font(.caption2).foregroundStyle(Cinema.muted)
            }
            Spacer()
            Image(systemName: "chevron.left").font(.caption.bold()).foregroundStyle(Cinema.muted)
        }
        .frame(minHeight: 54)
        .contentShape(Rectangle())
    }

    private func settingsSymbol(_ symbol: String, tint: Color) -> some View {
        Image(systemName: symbol).font(.system(size: 16, weight: .semibold)).foregroundStyle(tint)
            .frame(width: 42, height: 42)
            .background(tint.opacity(0.11), in: RoundedRectangle(cornerRadius: 13))
    }
}

struct ProfileView: View {
    let onSignOut: () -> Void
    @EnvironmentObject private var session: SessionStore
    @Environment(\.dismiss) private var dismiss
    @State private var confirmSignOut = false

    private var overview: AccountOverview? { session.accountOverview }
    private var displayName: String {
        if let name = overview?.username, !name.isEmpty { return name }
        return session.username.isEmpty ? "حساب العز" : session.username
    }

    var body: some View {
        NavigationView {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .trailing, spacing: 18) {
                    accountHero
                    VStack(alignment: .trailing, spacing: 12) {
                        sectionHeading("ملخص الاشتراك", subtitle: "حالة حسابك وتواريخ الصلاحية")
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 11) {
                            metricCard(icon: "checkmark.shield.fill", title: "حالة الحساب",
                                       value: statusText, detail: statusDetail,
                                       tint: (overview?.isActive == true) ? .green : Cinema.red)
                            metricCard(icon: "calendar.badge.clock", title: "ينتهي في",
                                       value: expiryText, detail: expiryDetail,
                                       tint: Cinema.gold)
                            metricCard(icon: "calendar", title: "تاريخ البداية",
                                       value: dateText(overview?.startedAt, withTime: false),
                                       detail: "تاريخ إنشاء الحساب", tint: Cinema.gold)
                            metricCard(icon: "desktopcomputer", title: "الأجهزة",
                                       value: "\(overview?.deviceCount ?? 0) جهاز",
                                       detail: "الأجهزة المسجلة على الحساب", tint: Cinema.gold)
                        }
                    }

                    VStack(alignment: .trailing, spacing: 13) {
                        HStack {
                            VStack(alignment: .trailing, spacing: 4) {
                                Text("الأجهزة المرتبطة").font(.headline.weight(.black)).foregroundStyle(Cinema.primaryText)
                                Text("الأجهزة التي استخدمت هذا الحساب").font(.caption).foregroundStyle(Cinema.muted)
                            }
                            Spacer()
                            Button {
                                Task { await session.refreshAccountOverview() }
                            } label: {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 13, weight: .bold)).foregroundStyle(Cinema.gold)
                                    .frame(width: 36, height: 36).background(Cinema.gold.opacity(0.10), in: Circle())
                            }
                            .disabled(session.isLoadingAccount)
                            .accessibilityLabel("تحديث بيانات الحساب والأجهزة")
                        }
                        if session.isLoadingAccount && overview == nil {
                            HStack { Spacer(); ProgressView().tint(Cinema.gold); Spacer() }
                                .padding(.vertical, 24)
                        } else if let devices = overview?.devices, !devices.isEmpty {
                            ForEach(devices) { device in
                                deviceRow(device)
                            }
                        } else {
                            emptyDevices
                        }
                    }
                    .padding(16)
                    .background(Cinema.surface, in: RoundedRectangle(cornerRadius: 22))
                    .overlay(RoundedRectangle(cornerRadius: 22).stroke(Cinema.stroke, lineWidth: 1))

                    if let lastLogin = overview?.lastLoginAt {
                        HStack(spacing: 8) {
                            Image(systemName: "clock.arrow.circlepath").foregroundStyle(Cinema.gold)
                            Text("آخر تسجيل دخول: \(dateText(lastLogin, withTime: true))")
                                .font(.caption).foregroundStyle(Cinema.muted)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 4)
                    }

                    Button { confirmSignOut = true } label: {
                        Label("تسجيل الخروج من الحساب", systemImage: "rectangle.portrait.and.arrow.right")
                            .font(.headline.bold()).foregroundStyle(.white)
                            .frame(maxWidth: .infinity).frame(height: 54)
                            .background(Cinema.red, in: RoundedRectangle(cornerRadius: 16))
                    }
                    .buttonStyle(AlezzPressStyle())
                    .alert("تسجيل الخروج؟", isPresented: $confirmSignOut) {
                        Button("إلغاء", role: .cancel) {}
                        Button("تسجيل الخروج", role: .destructive) { onSignOut(); dismiss() }
                    } message: { Text("ستحتاج إلى تسجيل الدخول مرة أخرى لاستخدام التطبيق.") }
                }
                .padding(18)
                .padding(.bottom, 24)
            }
            .background(Cinema.bg.ignoresSafeArea())
            .navigationTitle("حسابي")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.caption.bold()).foregroundStyle(Cinema.primaryText)
                            .frame(width: 32, height: 32).background(Cinema.surface, in: Circle())
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
        .environment(\.layoutDirection, .rightToLeft)
        .task { await session.refreshAccountOverview() }
    }

    private var accountHero: some View {
        ZStack(alignment: .trailing) {
            RoundedRectangle(cornerRadius: 25)
                .fill(LinearGradient(colors: [Color(red: 0.30, green: 0.035, blue: 0.075), Cinema.surface, Color(red: 0.09, green: 0.10, blue: 0.13)],
                                     startPoint: .topTrailing, endPoint: .bottomLeading))
            Circle().fill(Cinema.red.opacity(0.12)).frame(width: 180, height: 180).offset(x: -125, y: 38)
                .blur(radius: 3)
            VStack(alignment: .trailing, spacing: 13) {
                HStack {
                    Spacer()
                    Label(statusText, systemImage: overview == nil ? "hourglass" : (overview?.isActive == true ? "checkmark.seal.fill" : "exclamationmark.triangle.fill"))
                        .font(.caption.weight(.black))
                        .foregroundStyle(overview == nil ? Cinema.gold : (overview?.isActive == true ? .green : .orange))
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background((overview?.isActive == true ? Color.green : Cinema.gold).opacity(0.10), in: Capsule())
                }
                HStack(spacing: 13) {
                    VStack(alignment: .trailing, spacing: 5) {
                        Text(displayName).font(.system(size: 25, weight: .black, design: .rounded)).foregroundStyle(Cinema.primaryText)
                        Text("عضوية العز TV").font(.subheadline.weight(.medium)).foregroundStyle(Cinema.gold)
                    }
                    Spacer()
                    ZStack {
                        Circle().fill(.white.opacity(0.07)).frame(width: 64, height: 64)
                        Circle().stroke(Cinema.gold.opacity(0.28), lineWidth: 1).frame(width: 58, height: 58)
                        Image(systemName: "person.fill").font(.system(size: 25)).foregroundStyle(Cinema.gold)
                    }
                }
                Text("إدارة اشتراكك والأجهزة المرتبطة بحسابك")
                    .font(.caption).foregroundStyle(Cinema.muted)
            }
            .padding(20)
        }
        .frame(minHeight: 160)
        .overlay(RoundedRectangle(cornerRadius: 25).stroke(Cinema.gold.opacity(0.13), lineWidth: 1))
    }

    private var statusText: String {
        guard let overview else { return "جار التحقق" }
        guard overview.hasAccountRecord, let active = overview.isActive else { return "بيانات غير متاحة" }
        return active ? "الحساب نشط" : "الحساب غير نشط"
    }

    private var statusDetail: String {
        guard let overview else { return session.isLoadingAccount ? "يتم جلب الحالة" : "تعذر قراءة الحالة" }
        guard overview.hasAccountRecord else { return "لم يتم العثور على سجل الاشتراك" }
        return overview.isActive == true ? "يمكنك استخدام الخدمة" : "راجع إدارة الاشتراكات"
    }

    private var expiryText: String {
        guard let overview, overview.hasAccountRecord else { return "غير متوفر" }
        guard let expiry = overview.expiresAt else { return "مفتوح" }
        return dateText(expiry, withTime: false)
    }

    private var expiryDetail: String {
        guard let overview, overview.hasAccountRecord else { return "بيانات الاشتراك غير متاحة" }
        guard let expiry = overview.expiresAt else { return "لا يوجد تاريخ انتهاء مسجل" }
        let days = Calendar.current.dateComponents([.day], from: Date(), to: expiry).day ?? 0
        if days < 0 { return "انتهت الصلاحية" }
        if days == 0 { return "ينتهي اليوم" }
        return "متبقي \(days) يوم"
    }

    private func sectionHeading(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .trailing, spacing: 4) {
            Text(title).font(.headline.weight(.black)).foregroundStyle(Cinema.primaryText)
            Text(subtitle).font(.caption).foregroundStyle(Cinema.muted)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func metricCard(icon: String, title: String, value: String, detail: String, tint: Color) -> some View {
        VStack(alignment: .trailing, spacing: 10) {
            HStack {
                Spacer()
                Image(systemName: icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(tint)
                    .frame(width: 34, height: 34).background(tint.opacity(0.11), in: RoundedRectangle(cornerRadius: 11))
            }
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(Cinema.muted)
            Text(value).font(.system(size: 15, weight: .black, design: .rounded)).foregroundStyle(Cinema.primaryText)
                .lineLimit(1).minimumScaleFactor(0.75)
            Text(detail).font(.system(size: 10, weight: .medium)).foregroundStyle(Cinema.muted)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, minHeight: 125, alignment: .trailing)
        .padding(13)
        .background(Cinema.panel, in: RoundedRectangle(cornerRadius: 17))
        .overlay(RoundedRectangle(cornerRadius: 17).stroke(Cinema.stroke, lineWidth: 1))
    }

    private func deviceRow(_ device: AccountDevice) -> some View {
        HStack(spacing: 12) {
            Image(systemName: device.platform == "IOS" ? "iphone" : "tv")
                .font(.system(size: 18, weight: .semibold)).foregroundStyle(Cinema.gold)
                .frame(width: 43, height: 43).background(Cinema.gold.opacity(0.10), in: RoundedRectangle(cornerRadius: 13))
            VStack(alignment: .trailing, spacing: 5) {
                HStack(spacing: 7) {
                    if device.isCurrent {
                        Text("هذا الجهاز").font(.system(size: 9, weight: .black)).foregroundStyle(.green)
                            .padding(.horizontal, 7).padding(.vertical, 4).background(Color.green.opacity(0.10), in: Capsule())
                    }
                    Text(device.model).font(.subheadline.weight(.bold)).foregroundStyle(Cinema.primaryText)
                }
                Text("آخر نشاط: \(dateText(device.lastSeenAt, withTime: true))")
                    .font(.caption2).foregroundStyle(Cinema.muted)
            }
            Spacer(minLength: 0)
            Image(systemName: "checkmark.circle.fill").foregroundStyle(device.isCurrent ? .green : Cinema.muted.opacity(0.55))
        }
        .padding(11)
        .background(Cinema.bg.opacity(0.75), in: RoundedRectangle(cornerRadius: 15))
        .overlay(RoundedRectangle(cornerRadius: 15).stroke(Cinema.stroke, lineWidth: 1))
    }

    private var emptyDevices: some View {
        HStack(spacing: 12) {
            Image(systemName: "laptopcomputer.and.iphone").font(.title2).foregroundStyle(Cinema.gold)
            VStack(alignment: .trailing, spacing: 4) {
                Text(session.isLoadingAccount ? "جار تحميل الأجهزة" : "لم تسجل أجهزة بعد")
                    .font(.subheadline.bold()).foregroundStyle(Cinema.primaryText)
                Text("سيظهر هذا الجهاز بعد تسجيل الدخول وتحديث البيانات")
                    .font(.caption).foregroundStyle(Cinema.muted).multilineTextAlignment(.trailing)
            }
            Spacer(minLength: 0)
        }
        .padding(14).background(Cinema.bg.opacity(0.7), in: RoundedRectangle(cornerRadius: 15))
    }

    private func dateText(_ date: Date?, withTime: Bool) -> String {
        guard let date else { return "غير متوفر" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ar")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .current
        formatter.dateStyle = .medium
        formatter.timeStyle = withTime ? .short : .none
        return formatter.string(from: date)
    }
}

struct DetailView: View {
    @ObservedObject var session: SessionStore
    let historyItemType: String
    let activeProfileID: String
    let item: CatalogItem
    let seasons: [CatalogSeason]
    let episodesFor: (CatalogSeason) -> [CatalogEpisode]
    @Binding var isFavorite: Bool
    let toggleFavorite: () -> Void
    let onPlaybackStarted: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var selectedSeason = 0
    @State private var playback: EpisodePlayback?
    @State private var isDownloading = false
    @State private var downloadMessage: String?
    @State private var downloadingEpisodeIDs: Set<String> = []
    @State private var isDownloadingSeason = false
    @State private var seasonDownloadStatus: String?
    @State private var seasonDownloadTask: Task<Void, Never>?
    @State private var showResumeChoice = false
    @State private var pendingPlayback: EpisodePlayback?
    @State private var pendingResumeSeconds: Double = 0
    @State private var pendingResumeLabel = ""

    var body: some View {
        NavigationView {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    detailHero
                    VStack(alignment: .trailing, spacing: 22) {
                        titleBlock
                        metadataStrip
                        actionPanel
                        if let description = item.description, !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            VStack(alignment: .trailing, spacing: 9) {
                                sectionTitle("عن العمل", subtitle: "نبذة وتفاصيل")
                                Text(description).font(.body).foregroundStyle(Cinema.muted)
                                    .multilineTextAlignment(.trailing).lineSpacing(6)
                                    .frame(maxWidth: .infinity, alignment: .trailing)
                            }
                        }
                        if !seasons.isEmpty { seasonsSection }
                        else if !item.isChannel && item.playableURL == nil {
                            noticeCard(icon: "info.circle", title: "المشاهدة غير متاحة حالياً",
                                       message: "لا يوجد رابط تشغيل لهذا العمل في الوقت الحالي.")
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 34)
                }
            }
            .background(Cinema.bg.ignoresSafeArea())
            .ignoresSafeArea(edges: .top)
            .overlay(alignment: .topTrailing) {
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .black))
                        .foregroundStyle(Cinema.primaryText)
                        .frame(width: 40, height: 40)
                        .foregroundStyle(.white)
                        .background(.black.opacity(0.58), in: Circle())
                        .overlay(Circle().stroke(.white.opacity(0.18), lineWidth: 1))
                }
                .padding(.top, 12).padding(.trailing, 18)
                .accessibilityLabel("إغلاق التفاصيل")
            }
            .fullScreenCover(item: $playback) { selection in
                NativePlayerView(url: selection.url, title: selection.title, contentID: selection.contentID,
                                 nextURL: selection.nextURL, nextTitle: selection.nextTitle, queue: selection.queue,
                                 introGroupID: item.id, watchHistorySession: session,
                                 watchHistoryItemType: historyItemType, watchHistoryItemID: item.id,
                                 watchHistoryProfileID: activeProfileID.isEmpty ? nil : activeProfileID,
                                 initialPositionSeconds: selection.resumePositionSeconds,
                                 isLiveContent: historyItemType == "channel")
            }
        }
        .navigationViewStyle(.stack)
        .environment(\.layoutDirection, .rightToLeft)
        .confirmationDialog("لديك مشاهدة سابقة", isPresented: $showResumeChoice, titleVisibility: .visible) {
            Button("متابعة من \(timeLabel(pendingResumeSeconds))") {
                if let pendingPlayback { launchPlayback(pendingPlayback, from: pendingResumeSeconds) }
            }
            Button("المشاهدة من البداية") {
                if let pendingPlayback { launchPlayback(pendingPlayback, from: 0) }
            }
            Button("إلغاء", role: .cancel) { pendingPlayback = nil }
        } message: {
            Text("آخر توقف في \(pendingResumeLabel). هل تريد المتابعة أم البدء من البداية؟")
        }
    }

    private var detailHero: some View {
        ZStack(alignment: .bottomTrailing) {
            GeometryReader { proxy in
                CinemaCachedImage(url: item.artwork, contentMode: .fill) {
                    LinearGradient(colors: [Cinema.elevated, Cinema.surface, Cinema.bg], startPoint: .topLeading, endPoint: .bottomTrailing)
                        .overlay(Image(systemName: item.isChannel ? "tv" : "film").font(.system(size: 52)).foregroundStyle(Cinema.muted.opacity(0.28)))
                }
                .frame(width: proxy.size.width, height: proxy.size.height).clipped()
            }
            LinearGradient(stops: [
                .init(color: .black.opacity(0.18), location: 0),
                .init(color: Cinema.bg.opacity(0.32), location: 0.42),
                .init(color: Cinema.bg, location: 1)
            ], startPoint: .top, endPoint: .bottom)
            VStack(alignment: .trailing, spacing: 9) {
                if item.isChannel {
                    Label("بث مباشر", systemImage: "dot.radiowaves.left.and.right")
                        .font(.caption.bold()).foregroundStyle(Cinema.red)
                } else {
                    Text("AL EZZ ORIGINAL SELECTION")
                        .font(.system(size: 8, weight: .black)).tracking(2.4).foregroundStyle(Cinema.gold)
                }
                Text(item.title).font(.system(size: 31, weight: .black, design: .rounded))
                    .foregroundStyle(Cinema.primaryText).multilineTextAlignment(.trailing).lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 22).padding(.bottom, 25)
        }
        .frame(height: 390)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("تفاصيل \(item.title)")
    }

    private var titleBlock: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .trailing, spacing: 6) {
                Text(item.title).font(.system(size: 24, weight: .black, design: .rounded))
                    .foregroundStyle(Cinema.primaryText).multilineTextAlignment(.trailing)
                Text(item.isChannel ? "قناة تلفزيونية" : (seasons.isEmpty ? "فيلم" : "مسلسل"))
                    .font(.caption.weight(.semibold)).foregroundStyle(Cinema.gold)
            }
            Spacer(minLength: 0)
            Button(action: toggleFavorite) {
                Image(systemName: isFavorite ? "bookmark.fill" : "bookmark")
                    .font(.headline).foregroundStyle(isFavorite ? Cinema.gold : Cinema.primaryText)
                    .frame(width: 48, height: 48)
                    .background(Cinema.surface, in: RoundedRectangle(cornerRadius: 15))
                    .overlay(RoundedRectangle(cornerRadius: 15).stroke(Cinema.stroke, lineWidth: 1))
            }
            .accessibilityLabel(isFavorite ? "إزالة من قائمتي" : "إضافة إلى قائمتي")
        }
    }

    private var metadataStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if let year = item.release_year { metadataChip(String(year), icon: "calendar") }
                if let quality = item.quality { metadataChip(quality, icon: "4k.tv") }
                if let duration = item.duration_minutes { metadataChip("\(duration) دقيقة", icon: "clock") }
                if item.is_kids == true { metadataChip("مناسب للأطفال", icon: "figure.child") }
                if !seasons.isEmpty { metadataChip("\(seasons.count) مواسم", icon: "rectangle.stack") }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private var actionPanel: some View {
        VStack(spacing: 10) {
            if let url = item.playableURL {
                Button {
                    requestPlayback(EpisodePlayback(url: AlezzDownloads.localURL(for: url) ?? url, title: item.title, contentID: item.id))
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "play.fill")
                        Text(item.isChannel ? "شاهد البث الآن" : "ابدأ المشاهدة")
                    }
                    .font(.headline.weight(.black)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).frame(height: 56)
                    .background(LinearGradient(colors: [Cinema.red, Color(red: 0.62, green: 0.02, blue: 0.10)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 17))
                }.buttonStyle(AlezzPressStyle())
                if !item.isChannel {
                    Button {
                        guard !isDownloading else { return }
                        isDownloading = true
                        downloadMessage = nil
                        Task {
                            do {
                                _ = try await AlezzDownloads.download(url, title: item.title, kind: seasons.isEmpty ? "فيلم" : "مسلسل", id: item.id)
                                downloadMessage = "تم حفظ المحتوى لمدة 30 يوماً. يمكنك إدارته من المزيد ← التنزيلات."
                            } catch { downloadMessage = error.localizedDescription }
                            isDownloading = false
                        }
                    } label: {
                        HStack(spacing: 9) {
                            if isDownloading { ProgressView().tint(Cinema.primaryText) }
                            else { Image(systemName: AlezzDownloads.localURL(for: url) == nil ? "arrow.down.to.line" : "checkmark.circle.fill") }
                            Text(isDownloading ? "جارٍ التنزيل…" : (AlezzDownloads.localURL(for: url) == nil ? "تنزيل للمشاهدة دون إنترنت" : "متاح دون إنترنت"))
                        }
                        .font(.subheadline.weight(.bold)).foregroundStyle(Cinema.primaryText)
                        .frame(maxWidth: .infinity).frame(height: 50)
                        .background(Cinema.surface, in: RoundedRectangle(cornerRadius: 15))
                        .overlay(RoundedRectangle(cornerRadius: 15).stroke(Cinema.stroke, lineWidth: 1))
                    }
                    .disabled(isDownloading || AlezzDownloads.localURL(for: url) != nil)
                    if let downloadMessage {
                        Text(downloadMessage).font(.caption).foregroundStyle(Cinema.muted)
                            .multilineTextAlignment(.trailing).frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }
            } else if !seasons.isEmpty {
                Label("اختر حلقة من قائمة الحلقات", systemImage: "list.bullet")
                    .font(.subheadline.bold()).foregroundStyle(Cinema.primaryText)
                    .frame(maxWidth: .infinity).frame(height: 54)
                    .background(Cinema.surface, in: RoundedRectangle(cornerRadius: 16))
            } else {
                Label("لا يتوفر رابط مشاهدة", systemImage: "play.slash")
                    .font(.subheadline.bold()).foregroundStyle(Cinema.muted)
                    .frame(maxWidth: .infinity).frame(height: 54)
                    .background(Cinema.surface, in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .padding(12).alezzGlass(radius: 20)
    }

    private func requestPlayback(_ selection: EpisodePlayback) {
        Task {
            var saved: WatchHistoryRecord?
            if !activeProfileID.isEmpty {
                do {
                    let token = try await session.validAccessToken()
                    let history = try await Backend.shared.viewerWatchHistory(profileID: activeProfileID, accessToken: token)
                    saved = history.first(where: { row in
                        row.item_type == historyItemType && row.item_id == item.id &&
                        (historyItemType != "series" || row.episode_id == selection.contentID)
                    })
                } catch { /* Playback remains available if history lookup fails. */ }
            }
            if let saved, !saved.completed, saved.position_ms > 15_000 {
                pendingPlayback = selection
                pendingResumeSeconds = Double(saved.position_ms) / 1000
                pendingResumeLabel = selection.title
                showResumeChoice = true
            } else {
                launchPlayback(selection, from: 0)
            }
        }
    }

    private func launchPlayback(_ selection: EpisodePlayback, from seconds: Double) {
        onPlaybackStarted(item.id)
        playback = EpisodePlayback(url: selection.url, title: selection.title, contentID: selection.contentID,
                                   nextURL: selection.nextURL, nextTitle: selection.nextTitle, queue: selection.queue,
                                   resumePositionSeconds: max(0, seconds))
        pendingPlayback = nil
    }

    private func timeLabel(_ seconds: Double) -> String {
        let total = max(0, Int(seconds)), hours = total / 3600, minutes = (total % 3600) / 60, remainder = total % 60
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, remainder) : String(format: "%02d:%02d", minutes, remainder)
    }

    private var seasonsSection: some View {
        VStack(alignment: .trailing, spacing: 15) {
            HStack(spacing: 10) {
                if seasons.indices.contains(selectedSeason) {
                    let seasonEpisodes = episodesFor(seasons[selectedSeason])
                    let pendingEpisodes = seasonEpisodes.filter { episode in
                        guard let url = episode.playableURL else { return false }
                        return AlezzDownloads.localURL(for: url) == nil
                    }
                    Button {
                        guard !isDownloadingSeason, !pendingEpisodes.isEmpty else { return }
                        isDownloadingSeason = true
                        seasonDownloadStatus = nil
                        downloadMessage = nil
                        seasonDownloadTask = Task {
                            var failures: [String] = []
                            for (index, episode) in pendingEpisodes.enumerated() {
                                if Task.isCancelled { break }
                                guard let url = episode.playableURL else { continue }
                                downloadingEpisodeIDs.insert(episode.id)
                                seasonDownloadStatus = "تنزيل الحلقة \(index + 1) من \(pendingEpisodes.count)"
                                do {
                                    _ = try await AlezzDownloads.download(url, title: episode.title,
                                        collectionTitle: item.title, kind: "حلقة", id: episode.id)
                                } catch {
                                    if !Task.isCancelled {
                                        failures.append("\(episode.title): \(error.localizedDescription)")
                                    }
                                }
                                downloadingEpisodeIDs.remove(episode.id)
                                if Task.isCancelled { break }
                            }
                            let wasCancelled = Task.isCancelled
                            isDownloadingSeason = false
                            seasonDownloadTask = nil
                            if wasCancelled {
                                seasonDownloadStatus = "تم إيقاف قائمة التنزيل. الحلقات المكتملة محفوظة؛ أعد تشغيلها لإكمال الباقي."
                            } else {
                                seasonDownloadStatus = failures.isEmpty
                                    ? "اكتمل تنزيل الموسم."
                                    : "اكتمل مع تعذر تنزيل \(failures.count) حلقة."
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            if isDownloadingSeason { ProgressView().tint(Cinema.primaryText) }
                            else { Image(systemName: "arrow.down.to.line") }
                            Text(isDownloadingSeason ? "قيد التنزيل" : "تنزيل الموسم")
                        }
                        .font(.caption.weight(.bold))
                        .foregroundStyle(pendingEpisodes.isEmpty ? Cinema.muted : Cinema.primaryText)
                        .padding(.horizontal, 12).padding(.vertical, 10)
                        .background(Cinema.bg, in: Capsule())
                    }
                    .buttonStyle(AlezzPressStyle())
                    .disabled(isDownloadingSeason || pendingEpisodes.isEmpty)
                }
                if isDownloadingSeason {
                    Button {
                        seasonDownloadTask?.cancel()
                    } label: {
                        Label("إيقاف", systemImage: "stop.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 10).padding(.vertical, 9)
                            .background(Cinema.bg, in: Capsule())
                    }
                    .buttonStyle(AlezzPressStyle())
                }
                Spacer(minLength: 0)
                sectionTitle("الحلقات", subtitle: "اختر الموسم وابدأ المشاهدة")
            }
            if let seasonDownloadStatus {
                Text(seasonDownloadStatus)
                    .font(.caption.weight(.medium)).foregroundStyle(Cinema.muted)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 9) {
                    ForEach(Array(seasons.enumerated()), id: \.offset) { index, season in
                        Button { selectedSeason = index } label: {
                            Text(season.title)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(selectedSeason == index ? .white : Cinema.muted)
                                .padding(.horizontal, 16).padding(.vertical, 11)
                                .background(selectedSeason == index ? Cinema.red : Cinema.surface, in: Capsule())
                                .overlay(Capsule().stroke(selectedSeason == index ? Cinema.red : Cinema.stroke, lineWidth: 1))
                        }.buttonStyle(AlezzPressStyle())
                    }
                }
            }
            if seasons.indices.contains(selectedSeason) {
                let episodes = episodesFor(seasons[selectedSeason])
                let orderedEpisodes = seasons.flatMap { episodesFor($0) }
                if episodes.isEmpty {
                    noticeCard(icon: "rectangle.stack", title: "لا توجد حلقات",
                               message: "لم تتم إضافة حلقات لهذا الموسم بعد.")
                } else {
                    VStack(spacing: 10) {
                        ForEach(Array(episodes.enumerated()), id: \.offset) { pair in
                            let queue = orderedEpisodes.drop(while: { $0.id != pair.element.id }).dropFirst().compactMap { episode -> EpisodeQueueItem? in
                                guard let url = episode.playableURL else { return nil }
                                return EpisodeQueueItem(id: episode.id, url: url, title: episode.title)
                            }
                            episodeRow(pair.element, queue: queue)
                        }
                    }
                }
            }
        }
        .padding(16)
        .background(Cinema.surface.opacity(0.68), in: RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(Cinema.stroke, lineWidth: 1))
    }

    private func episodeRow(_ episode: CatalogEpisode, queue: [EpisodeQueueItem]) -> some View {
        HStack(spacing: 9) {
            Button {
                if let url = episode.playableURL {
                    requestPlayback(EpisodePlayback(url: AlezzDownloads.localURL(for: url) ?? url, title: episode.title, contentID: episode.id,
                                                    nextURL: queue.first?.url, nextTitle: queue.first?.title, queue: queue))
                }
            } label: {
                HStack(spacing: 12) {
                    CinemaCachedImage(url: episode.artwork ?? item.artwork, contentMode: .fill) { posterPlaceholder }
                        .frame(width: 104, height: 70).clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    VStack(alignment: .trailing, spacing: 6) {
                        Text("الحلقة \(episode.number)").font(.system(size: 9, weight: .heavy)).foregroundStyle(Cinema.gold)
                        Text(episode.title).font(.subheadline.weight(.bold)).foregroundStyle(Cinema.primaryText)
                            .multilineTextAlignment(.trailing).lineLimit(2)
                        HStack(spacing: 7) {
                            if let duration = episode.duration_minutes { Text("\(duration) دقيقة") }
                            if episode.playableURL == nil { Text("الرابط غير متاح").foregroundStyle(.orange) }
                        }
                        .font(.system(size: 10, weight: .medium)).foregroundStyle(Cinema.muted)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: episode.playableURL == nil ? "lock.fill" : "play.circle.fill")
                        .font(.system(size: 25)).foregroundStyle(episode.playableURL == nil ? Cinema.muted : Cinema.red)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(AlezzPressStyle())
            .disabled(episode.playableURL == nil)
            if let url = episode.playableURL {
                Button {
                    guard !downloadingEpisodeIDs.contains(episode.id), AlezzDownloads.localURL(for: url) == nil else { return }
                    downloadingEpisodeIDs.insert(episode.id)
                    Task {
                        do { _ = try await AlezzDownloads.download(url, title: episode.title, collectionTitle: item.title, kind: "حلقة", id: episode.id) }
                        catch { downloadMessage = error.localizedDescription }
                        downloadingEpisodeIDs.remove(episode.id)
                    }
                } label: {
                    Group {
                        if downloadingEpisodeIDs.contains(episode.id) { ProgressView().tint(Cinema.primaryText) }
                        else { Image(systemName: AlezzDownloads.localURL(for: url) == nil ? "arrow.down.to.line" : "checkmark.circle.fill") }
                    }
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(AlezzDownloads.localURL(for: url) == nil ? Cinema.primaryText : .green)
                    .frame(width: 38, height: 42)
                    .background(Cinema.surface, in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(AlezzPressStyle())
                .disabled(isDownloadingSeason || downloadingEpisodeIDs.contains(episode.id) || AlezzDownloads.localURL(for: url) != nil)
                .accessibilityLabel("تنزيل الحلقة للمشاهدة دون إنترنت")
            }
        }
        .padding(9)
        .background(Cinema.bg.opacity(0.72), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Cinema.stroke, lineWidth: 1))
        .accessibilityHint(episode.playableURL == nil ? "رابط تشغيل الحلقة غير متوفر" : "تشغيل الحلقة أو تنزيلها")
    }

    private var posterPlaceholder: some View {
        Rectangle().fill(Cinema.elevated).overlay(Image(systemName: "play.fill").foregroundStyle(Cinema.muted))
    }

    private func metadataChip(_ value: String, icon: String) -> some View {
        Label(value, systemImage: icon)
            .font(.caption.weight(.bold)).foregroundStyle(Cinema.primaryText)
            .padding(.horizontal, 11).padding(.vertical, 8)
            .background(Cinema.surface, in: Capsule())
            .overlay(Capsule().stroke(Cinema.stroke, lineWidth: 1))
    }

    private func sectionTitle(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .trailing, spacing: 4) {
            Text(title).font(.title3.weight(.black)).foregroundStyle(Cinema.primaryText)
            Text(subtitle).font(.caption).foregroundStyle(Cinema.muted)
        }.frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func noticeCard(icon: String, title: String, message: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.title3).foregroundStyle(Cinema.gold)
            VStack(alignment: .trailing, spacing: 4) {
                Text(title).font(.subheadline.bold()).foregroundStyle(Cinema.primaryText)
                Text(message).font(.caption).foregroundStyle(Cinema.muted).multilineTextAlignment(.trailing)
            }
            Spacer(minLength: 0)
        }
        .padding(15).alezzGlass(radius: 16)
    }
}

private extension Color {
    static var elevatedFallback: Color { Color(red: 0.15, green: 0.15, blue: 0.17) }
}

struct EpisodeQueueItem: Identifiable {
    let id: String
    let url: URL
    let title: String
}
private struct EpisodePlayback: Identifiable {
    let id = UUID()
    let url: URL
    let title: String
    let contentID: String
    var nextURL: URL? = nil
    var nextTitle: String? = nil
    var queue: [EpisodeQueueItem] = []
    var resumePositionSeconds: Double = 0
}

private enum WatchProgress {
    static func key(_ id: String, profileID explicitProfileID: String? = nil) -> String {
        let profileID = explicitProfileID ?? (UserDefaults.standard.string(forKey: "alezz_active_profile_id") ?? "")
        return profileID.isEmpty ? "alezz_watch_seconds_\(id)" : "alezz_watch_seconds_\(profileID)_\(id)"
    }
    static func seconds(for id: String) -> Double { UserDefaults.standard.double(forKey: key(id)) }
    static func markCompleted(_ id: String) {
        UserDefaults.standard.set(true, forKey: "alezz_watch_completed_\(key(id))")
    }
    static func isCompleted(_ id: String) -> Bool {
        UserDefaults.standard.bool(forKey: "alezz_watch_completed_\(key(id))")
    }
    static func fraction(for item: CatalogItem) -> CGFloat? {
        guard let minutes = item.duration_minutes, minutes > 0 else { return nil }
        let fraction = seconds(for: item.id) / (Double(minutes) * 60)
        return fraction > 0 ? CGFloat(min(0.98, fraction)) : nil
    }
}

struct NativePlayerView: View {
    let url: URL
    let title: String
    let contentID: String
    let nextURL: URL?
    let nextTitle: String?
    var queue: [EpisodeQueueItem] = []
    var introGroupID: String? = nil
    var watchRoomID: String? = nil
    var watchRoomHost: Bool = false
    var watchRoomSession: SessionStore? = nil
    @State private var lastRoomVersion: Int64 = -1
    @State private var lastHistoryWrite = Date.distantPast
    @State private var lastLocalProgressWrite = Date.distantPast
    @State private var lastPlaybackReportAt = Date.distantPast
    var watchHistorySession: SessionStore? = nil
    var watchHistoryItemType: String = "movie"
    var watchHistoryItemID: String? = nil
    var watchHistoryProfileID: String? = nil
    var initialPositionSeconds: Double = 0
    @Environment(\.dismiss) private var dismiss
    @State private var didApplyInitialSeek = false
    @State private var player: AVPlayer?
    @State private var isBuffering = true
    @State private var isLocked = false
    @State private var controlsVisible = true
    @State private var currentSeconds: Double = 0
    @State private var durationSeconds: Double = 0
    @State private var isPlaying = false
    @State private var playbackRate: Float = 1.0
    @State private var sleepTimerTask: Task<Void, Never>?
    @State private var sleepTimerLabel: String?
    @State private var lastInteraction = Date()
    @State private var currentTitle = ""
    @State private var currentID = ""
    @State private var activeNextURL: URL?
    @State private var activeNextTitle: String?
    @State private var activeNextID: String?
    @State private var activeQueue: [EpisodeQueueItem] = []
    @State private var activeURL: URL?
    @State private var autoNextCancelled = false
    @State private var showQueue = false
    @State private var showIntroSettings = false
    @State private var introStart: Double = 0
    @State private var introEnd: Double = 90
    @State private var retryCount = 0
    @State private var gestureText: String?
    @State private var gestureOriginTime: Double = 0
    @State private var isAdjustingGesture = false
    @State private var gestureOriginVolume: Float = 1
    @State private var gestureOriginBrightness: CGFloat = UIScreen.main.brightness

    var isLiveContent: Bool = false
    private var isLive: Bool {
        isLiveContent || (player?.currentItem?.duration.isIndefinite ?? false)
    }
    private var remainingSeconds: Double { max(0, durationSeconds - currentSeconds) }
    private var canAdvance: Bool { !isLive && activeNextURL != nil && !autoNextCancelled }
    private var introKeyID: String { introGroupID ?? contentID }
    private var introStartKey: String { "alezz_intro_start_\(introKeyID)" }
    private var introEndKey: String { "alezz_intro_end_\(introKeyID)" }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VideoController(url: url, contentID: contentID, profileID: watchHistoryProfileID, player: $player, isBuffering: $isBuffering).ignoresSafeArea()
            if isBuffering {
                VStack(spacing: 10) {
                    ProgressView().tint(.white).scaleEffect(1.3)
                    Text(retryCount > 0 ? "جارٍ استعادة الاتصال…" : "جاري تحميل البث…")
                        .font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.85))
                }.padding(18).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
                    .allowsHitTesting(false)
            }
            if let gestureText {
                Text(gestureText).font(.caption.bold()).foregroundStyle(.white)
                    .padding(12).background(.ultraThinMaterial, in: Capsule())
            }
            if isLocked {
                VStack { HStack { Spacer(); Button { isLocked = false; revealControls() } label: {
                    Label("فتح القفل", systemImage: "lock.open.fill").font(.caption.bold()).padding(12)
                        .background(.ultraThinMaterial, in: Capsule()).foregroundStyle(.white)
                }}; Spacer() }.padding()
            } else if controlsVisible { playerControls.transition(.opacity) }
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 16)
            .onChanged { value in
                guard !isLocked else { return }
                if !isAdjustingGesture {
                    gestureOriginTime = currentSeconds
                    gestureOriginVolume = player?.volume ?? 1
                    gestureOriginBrightness = UIScreen.main.brightness
                    isAdjustingGesture = true
                }
                if abs(value.translation.width) > abs(value.translation.height) {
                    guard !isLive else { return }
                    let target = max(0, min(durationSeconds, gestureOriginTime + Double(value.translation.width) * 0.45))
                    player?.seek(to: CMTime(seconds: target, preferredTimescale: 600))
                    currentSeconds = target
                    gestureText = "التقديم / التأخير  \(timeText(target))"
                } else {
                    let delta = Float(-value.translation.height / 260)
                    if value.startLocation.x > UIScreen.main.bounds.width * 0.52 {
                        let volume = max(0, min(1, gestureOriginVolume + delta))
                        player?.volume = volume
                        gestureText = "الصوت \(Int(volume * 100))٪"
                    } else {
                        let brightness = max(0.05, min(1, gestureOriginBrightness - value.translation.height / 500))
                        UIScreen.main.brightness = brightness
                        gestureText = "السطوع \(Int(brightness * 100))٪"
                    }
                }
            }
            .onEnded { _ in
                isAdjustingGesture = false
                gestureOriginTime = currentSeconds
                gestureOriginVolume = player?.volume ?? 1
                gestureOriginBrightness = UIScreen.main.brightness
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { gestureText = nil }
                revealControls()
            })
        .onTapGesture {
            guard !isLocked else { return }
            if controlsVisible { withAnimation(.easeInOut(duration: 0.2)) { controlsVisible = false } }
            else { revealControls() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime)) { note in
            guard let ended = note.object as? AVPlayerItem, ended === player?.currentItem else { return }
            WatchProgress.markCompleted(currentID)
            if canAdvance, let target = activeNextURL { playNext(target, title: activeNextTitle, id: activeNextID) }
            else { isPlaying = false; revealControls() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemPlaybackStalled)) { _ in retryPlayback(reason: "playback_stalled") }
        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemFailedToPlayToEndTime)) { _ in retryPlayback(reason: "failed_to_play_to_end") }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            saveProgress(force: true)
            Task { await syncWatchHistory(force: true) }
        }
        .onDisappear {
            saveProgress(force: true)
            Task { await syncWatchHistory(force: true) }
        }
        .task {
            currentTitle = title
            currentID = contentID
            activeURL = url
            activeNextURL = nextURL
            activeNextTitle = nextTitle
            activeNextID = queue.first?.id
            activeQueue = queue
            introStart = UserDefaults.standard.object(forKey: introStartKey) as? Double ?? 0
            introEnd = UserDefaults.standard.object(forKey: introEndKey) as? Double ?? 90
            while !Task.isCancelled {
                if let player {
                    if !didApplyInitialSeek {
                        let target = max(0, initialPositionSeconds)
                        if target > 0 {
                            await player.seek(to: CMTime(seconds: target, preferredTimescale: 600))
                            currentSeconds = target
                        }
                        didApplyInitialSeek = true
                    }
                    let t = player.currentTime().seconds
                    if t.isFinite { currentSeconds = max(0, t) }
                    let d = player.currentItem?.duration.seconds ?? 0
                    durationSeconds = d.isFinite && d > 0 ? d : 0
                    isPlaying = player.timeControlStatus == .playing
                    if isPlaying { retryCount = 0 }
                    isBuffering = player.timeControlStatus == .waitingToPlayAtSpecifiedRate
                    if canAdvance && !autoNextCancelled && remainingSeconds <= 10 && remainingSeconds > 0 {
                        // The displayed countdown follows the actual remaining playback time.
                    }
                }
                if isPlaying && controlsVisible && !isLocked && Date().timeIntervalSince(lastInteraction) >= 4 {
                    withAnimation(.easeOut(duration: 0.25)) { controlsVisible = false }
                }
                saveProgress()
                await syncWatchHistory()

                try? await Task.sleep(nanoseconds: 400_000_000)
            }
        }
        .task(id: watchRoomID) {
            guard let roomID = watchRoomID, let roomSession = watchRoomSession else { return }
            while !Task.isCancelled {
                do {
                    let token = try await roomSession.validAccessToken()
                    let room = try await Backend.shared.watchRoom(id: roomID, accessToken: token)
                    if watchRoomHost {
                        try await Backend.shared.updateWatchRoom(roomID: roomID, positionMS: Int64(max(0, currentSeconds) * 1000), playing: isPlaying, rate: 1.0, deviceID: Backend.shared.watchPartyDeviceID(), accessToken: token)
                    } else if room.state_version != lastRoomVersion {
                        lastRoomVersion = room.state_version
                        let target = Double(room.playback_position_ms) / 1000.0
                        if abs(currentSeconds - target) > 2.0 {
                            await player?.seek(to: CMTime(seconds: target, preferredTimescale: 600))
                            currentSeconds = target
                        }
                        if room.is_playing { player?.play() } else { player?.pause() }
                    }
                } catch { /* Keep local playback alive if room sync is temporarily unavailable. */ }
                try? await Task.sleep(nanoseconds: 1_500_000_000)
            }
        }
        .sheet(isPresented: $showQueue) { queueSheet }
        .sheet(isPresented: $showIntroSettings) { introSettings }
        .onDisappear { saveProgress(force: true); sleepTimerTask?.cancel() }
        .statusBarHidden(true)
        .preferredColorScheme(.dark)
    }

    private var playerControls: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button { saveProgress(force: true); dismiss() } label: { Image(systemName: "xmark.circle.fill").font(.title2) }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(currentTitle.isEmpty ? title : currentTitle).font(.subheadline.bold()).lineLimit(1)
                    Text(isLive ? "بث مباشر" : "العز TV").font(.caption2).foregroundStyle(isLive ? .red : .white.opacity(0.65))
                }
                if !isLive && !activeQueue.isEmpty {
                    Button { showQueue = true; revealControls() } label: {
                        Image(systemName: "list.bullet").font(.title3).padding(10).background(.ultraThinMaterial, in: Circle())
                    }.accessibilityLabel("قائمة الحلقات")
                }
                Button { isLocked = true; controlsVisible = false } label: {
                    Image(systemName: "lock.fill").font(.title3).padding(10).background(.ultraThinMaterial, in: Circle())
                }
            }.padding(.horizontal, 18).padding(.top, 18)
            Spacer()
            HStack(spacing: 18) {
                if !isLive { Button { seek(by: -10) } label: { Image(systemName: "gobackward.10").font(.system(size: 27)) } }
                Button { togglePlayback() } label: {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill").font(.system(size: 32, weight: .bold))
                        .frame(width: 62, height: 62).background(Cinema.red, in: Circle())
                }
                if !isLive { Button { seek(by: 10) } label: { Image(systemName: "goforward.10").font(.system(size: 27)) } }
            }
            Spacer()
            VStack(spacing: 10) {
                if !isLive {
                    HStack(spacing: 8) {
                        if currentSeconds >= introStart && currentSeconds <= introEnd {
                            Button { seek(to: introEnd) } label: { Label("تخطي المقدمة", systemImage: "forward.end.fill") }
                            Button { showIntroSettings = true } label: { Image(systemName: "slider.horizontal.3") }
                        }
                        if let target = activeNextURL, remainingSeconds <= 30 {
                            Button { playNext(target, title: activeNextTitle, id: activeNextID) } label: { Label("الحلقة التالية", systemImage: "play.fill") }
                        }
                    }.font(.caption.bold()).padding(.horizontal, 13).padding(.vertical, 9)
                        .background(.ultraThinMaterial, in: Capsule())
                    VStack(spacing: 5) {
                        Slider(value: Binding(get: { min(max(0, currentSeconds), max(durationSeconds, 1)) },
                                              set: { seek(to: $0) }), in: 0...max(durationSeconds, 1)).tint(Cinema.red)
                        HStack { Text(timeText(currentSeconds)); Spacer(); Text(timeText(durationSeconds)) }
                            .font(.caption2.monospacedDigit()).foregroundStyle(.white.opacity(0.85))
                    }
                    if canAdvance && isPlaying && remainingSeconds <= 10 && remainingSeconds > 0 {
                        HStack {
                            Button { autoNextCancelled = true } label: { Text("إلغاء الانتقال") }
                            Spacer()
                            Text("الحلقة التالية خلال \(max(1, Int(ceil(remainingSeconds)))) ثوانٍ").font(.caption.bold())
                        }.font(.caption).padding(10).background(.ultraThinMaterial, in: Capsule())
                    }
                } else {
                    Label("مباشر الآن", systemImage: "dot.radiowaves.left.and.right")
                        .font(.caption.bold()).padding(.horizontal, 13).padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: Capsule())
                }
                HStack(spacing: 10) {
                    if !isLive {
                        Menu {
                            Button("السرعة 0.5×") { setPlaybackRate(0.5) }
                            Button("السرعة 0.75×") { setPlaybackRate(0.75) }
                            Button("السرعة العادية 1×") { setPlaybackRate(1.0) }
                            Button("السرعة 1.25×") { setPlaybackRate(1.25) }
                            Button("السرعة 1.5×") { setPlaybackRate(1.5) }
                            Button("السرعة 2×") { setPlaybackRate(2.0) }
                        } label: { Label("السرعة \(playbackRate, specifier: "%.2g")×", systemImage: "speedometer") }
                        Menu {
                            Button("إيقاف المؤقت") { cancelSleepTimer() }
                            Button("إيقاف بعد 15 دقيقة") { scheduleSleepTimer(minutes: 15) }
                            Button("إيقاف بعد 30 دقيقة") { scheduleSleepTimer(minutes: 30) }
                            Button("إيقاف بعد 45 دقيقة") { scheduleSleepTimer(minutes: 45) }
                            Button("إيقاف بعد ساعة") { scheduleSleepTimer(minutes: 60) }
                        } label: { Label(sleepTimerLabel ?? "مؤقت النوم", systemImage: "moon.zzz") }
                        Menu {
                            Button("تلقائي (تكيّفي)") { player?.currentItem?.preferredPeakBitRate = 0 }
                            Button("منخفض") { player?.currentItem?.preferredPeakBitRate = 900_000 }
                            Button("متوسط") { player?.currentItem?.preferredPeakBitRate = 2_000_000 }
                            Button("عالٍ") { player?.currentItem?.preferredPeakBitRate = 5_000_000 }
                        } label: { Label("الجودة", systemImage: "4k.tv") }
                    }
                    if !mediaOptions(.legible).isEmpty {
                        Menu {
                            Button("إيقاف الترجمة") { selectMedia(nil, characteristic: .legible) }
                            ForEach(Array(mediaOptions(.legible).enumerated()), id: \.offset) { pair in
                                Button(pair.element.displayName) { selectMedia(pair.element, characteristic: .legible) }
                            }
                        } label: { Label("الترجمة", systemImage: "captions.bubble") }
                    }
                    if !mediaOptions(.audible).isEmpty {
                        Menu {
                            ForEach(Array(mediaOptions(.audible).enumerated()), id: \.offset) { pair in
                                Button(pair.element.displayName) { selectMedia(pair.element, characteristic: .audible) }
                            }
                        } label: { Label("الصوت", systemImage: "waveform") }
                    }
                }.font(.caption.bold()).padding(.horizontal, 14).padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: Capsule())
            }.padding(.horizontal, 16).padding(.bottom, 22)
        }
        .foregroundStyle(.white)
        .background { LinearGradient(colors: [.black.opacity(0.62), .clear, .clear, .black.opacity(0.78)],
                                     startPoint: .top, endPoint: .bottom).ignoresSafeArea() }
    }

    private var queueSheet: some View {
        NavigationView {
            List(activeQueue) { episode in
                Button {
                    playNext(episode.url, title: episode.title, id: episode.id)
                    showQueue = false
                } label: {
                    HStack {
                        Image(systemName: "play.circle.fill").foregroundStyle(Cinema.red)
                        Text(episode.title).foregroundStyle(Cinema.primaryText)
                        Spacer()
                    }
                }
            }
            .navigationTitle("الحلقات القادمة")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("إغلاق") { showQueue = false } } }
        }.environment(\.layoutDirection, .rightToLeft)
    }

    private var introSettings: some View {
        NavigationView {
            Form {
                Section("توقيت المقدمة") {
                    Text("البداية: \(Int(introStart)) ثانية")
                    Slider(value: $introStart, in: 0...600, step: 5)
                    Text("النهاية: \(Int(introEnd)) ثانية")
                    Slider(value: $introEnd, in: max(15, introStart + 15)...900, step: 5)
                    Button("حفظ التوقيت لهذا المسلسل") {
                        UserDefaults.standard.set(introStart, forKey: introStartKey)
                        UserDefaults.standard.set(max(introStart + 15, introEnd), forKey: introEndKey)
                        showIntroSettings = false
                    }
                }
            }
            .navigationTitle("تخصيص المقدمة")
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("إغلاق") { showIntroSettings = false } } }
        }.environment(\.layoutDirection, .rightToLeft)
    }

    private func revealControls() {
        lastInteraction = Date()
        withAnimation(.easeInOut(duration: 0.2)) { controlsVisible = true }
    }
    private func togglePlayback() {
        guard let player else { return }
        if player.timeControlStatus == .playing { player.pause() } else { player.playImmediately(atRate: playbackRate) }
        revealControls()
    }
    private func setPlaybackRate(_ rate: Float) {
        playbackRate = rate
        if player?.timeControlStatus == .playing { player?.rate = rate }
        revealControls()
    }
    private func scheduleSleepTimer(minutes: Int) {
        sleepTimerTask?.cancel()
        sleepTimerLabel = "الإيقاف بعد \(minutes) د"
        sleepTimerTask = Task {
            try? await Task.sleep(nanoseconds: UInt64(minutes) * 60 * 1_000_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                player?.pause()
                saveProgress()
                sleepTimerLabel = nil
                sleepTimerTask = nil
                revealControls()
            }
        }
    }
    private func cancelSleepTimer() {
        sleepTimerTask?.cancel()
        sleepTimerTask = nil
        sleepTimerLabel = nil
        revealControls()
    }
    private func seek(by seconds: Double) { seek(to: currentSeconds + seconds) }
    private func seek(to seconds: Double) {
        guard !isLive, let player else { return }
        let target = max(0, min(seconds, durationSeconds > 0 ? durationSeconds : seconds))
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600))
        currentSeconds = target
        revealControls()
    }
    private func playNext(_ nextURL: URL, title nextName: String?, id nextID: String?) {
        guard let player else { return }
        saveProgress(force: true)
        currentSeconds = 0; durationSeconds = 0; isBuffering = true; retryCount = 0; autoNextCancelled = false
        if let nextName { currentTitle = nextName }
        if let nextID { currentID = nextID }
        activeURL = nextURL
        if let nextID, let index = activeQueue.firstIndex(where: { $0.id == nextID }) {
            activeQueue = Array(activeQueue.dropFirst(index + 1))
        } else if let first = activeQueue.first, first.url == nextURL {
            activeQueue.removeFirst()
        }
        activeNextURL = activeQueue.first?.url
        activeNextTitle = activeQueue.first?.title
        activeNextID = activeQueue.first?.id
        let item = AVPlayerItem(url: nextURL)
        item.preferredForwardBufferDuration = 8
        player.replaceCurrentItem(with: item)
        let saved = UserDefaults.standard.double(forKey: WatchProgress.key(currentID, profileID: watchHistoryProfileID))
        if saved > 5 { player.seek(to: CMTime(seconds: saved, preferredTimescale: 600)) }
        player.playImmediately(atRate: playbackRate)
        revealControls()
    }
    private func retryPlayback(reason: String) {
        guard let player, retryCount < 3, let activeURL else { return }
        reportPlaybackIssue(reason)
        retryCount += 1
        let saved = player.currentTime().seconds
        let position = saved.isFinite ? max(0, saved) : currentSeconds
        isBuffering = true
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(retryCount) * 1.5) {
            let replacement = AVPlayerItem(url: activeURL)
            replacement.preferredForwardBufferDuration = 8
            player.replaceCurrentItem(with: replacement)
            if !isLive { player.seek(to: CMTime(seconds: position, preferredTimescale: 600)) }
            player.playImmediately(atRate: 1)
        }
    }
    private func reportPlaybackIssue(_ reason: String) {
        guard Date().timeIntervalSince(lastPlaybackReportAt) > 30,
              let historySession = watchHistorySession,
              let itemID = watchHistoryItemID else { return }
        lastPlaybackReportAt = Date()
        Task {
            do {
                let token = try await historySession.validAccessToken()
                try await Backend.shared.recordPlaybackIssue(userID: historySession.currentUserID,
                    itemType: watchHistoryItemType, itemID: itemID, errorCode: reason,
                    errorMessage: "AVPlayer reported a stall or playback failure.",
                    positionMS: Int64(max(0, currentSeconds) * 1000), accessToken: token)
            } catch { /* Failure telemetry must never interrupt playback. */ }
        }
    }

    private func syncWatchHistory(force: Bool = false) async {
        guard let historySession = watchHistorySession, !isLive,
              let historyItemID = watchHistoryItemID, !historyItemID.isEmpty,
              !currentID.isEmpty, currentSeconds.isFinite, currentSeconds > 0 else { return }
        guard force || (isPlaying && Date().timeIntervalSince(lastHistoryWrite) >= 15) else { return }
        lastHistoryWrite = Date()
        do {
            let token = try await historySession.validAccessToken()
            try await Backend.shared.recordWatchProgress(itemType: watchHistoryItemType,
                itemID: historyItemID,
                episodeID: watchHistoryItemType == "series" ? currentID : nil,
                profileID: watchHistoryProfileID,
                positionMS: Int64(max(0, currentSeconds) * 1000),
                durationMS: Int64(max(0, durationSeconds) * 1000),
                completed: durationSeconds > 0 && currentSeconds >= durationSeconds * 0.95,
                accessToken: token)
        } catch { /* History sync must never interrupt playback. */ }
    }

    private func saveProgress(force: Bool = false) {
        guard !isLive, currentSeconds.isFinite, currentSeconds > 0, !currentID.isEmpty else { return }
        guard force || Date().timeIntervalSince(lastLocalProgressWrite) >= 5 else { return }
        UserDefaults.standard.set(currentSeconds, forKey: WatchProgress.key(currentID, profileID: watchHistoryProfileID))
        lastLocalProgressWrite = Date()
    }
    private func mediaOptions(_ characteristic: AVMediaCharacteristic) -> [AVMediaSelectionOption] {
        guard let item = player?.currentItem,
              let group = try? item.asset.mediaSelectionGroup(forMediaCharacteristic: characteristic) else { return [] }
        return group.options
    }
    private func selectMedia(_ option: AVMediaSelectionOption?, characteristic: AVMediaCharacteristic) {
        guard let item = player?.currentItem,
              let group = try? item.asset.mediaSelectionGroup(forMediaCharacteristic: characteristic) else { return }
        item.select(option, in: group); revealControls()
    }
    private func timeText(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "00:00" }
        let total = Int(seconds)
        if total >= 3600 { return String(format: "%d:%02d:%02d", total / 3600, (total / 60) % 60, total % 60) }
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}
struct VideoController: UIViewControllerRepresentable {
    let url: URL
    let contentID: String
    var profileID: String? = nil
    @Binding var player: AVPlayer?
    @Binding var isBuffering: Bool

    final class Coordinator {
        weak var player: AVPlayer?
        var observer: Any?
        init() {}
    }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let audioSession = AVAudioSession.sharedInstance()
        try? audioSession.setCategory(.playback, mode: .moviePlayback, options: [.allowAirPlay, .allowBluetoothA2DP])
        try? audioSession.setActive(true)

        let controller = AVPlayerViewController()
        let item = AVPlayerItem(url: url)
        item.preferredForwardBufferDuration = 8
        let avPlayer = AVPlayer(playerItem: item)
        avPlayer.automaticallyWaitsToMinimizeStalling = true
        avPlayer.actionAtItemEnd = .pause
        controller.loadViewIfNeeded()
        controller.player = avPlayer
        controller.allowsPictureInPicturePlayback = true
        controller.showsPlaybackControls = false
        context.coordinator.player = avPlayer
        DispatchQueue.main.async { player = avPlayer }

        let watermark = AlezzVideoWatermark()
        watermark.translatesAutoresizingMaskIntoConstraints = false
        watermark.isUserInteractionEnabled = false
        watermark.alpha = 0.92
        controller.contentOverlayView?.addSubview(watermark)
        if let overlay = controller.contentOverlayView {
            NSLayoutConstraint.activate([
                watermark.leftAnchor.constraint(equalTo: overlay.leftAnchor, constant: 18),
                watermark.topAnchor.constraint(equalTo: overlay.topAnchor, constant: 18),
                watermark.widthAnchor.constraint(equalToConstant: 46),
                watermark.heightAnchor.constraint(equalToConstant: 46)
            ])
        }

        let saved = UserDefaults.standard.double(forKey: WatchProgress.key(contentID, profileID: profileID))
        if saved > 5 && !["m3u8", "mpd"].contains(url.pathExtension.lowercased()) {
            avPlayer.seek(to: CMTime(seconds: saved, preferredTimescale: 600))
        }
        context.coordinator.observer = avPlayer.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 1, preferredTimescale: 600), queue: .main
        ) { time in
            isBuffering = avPlayer.timeControlStatus == .waitingToPlayAtSpecifiedRate
            // Progress is persisted by NativePlayerView so it follows episode changes.
        }
        avPlayer.playImmediately(atRate: 1)
        return controller
    }
    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {}
    static func dismantleUIViewController(_ controller: AVPlayerViewController, coordinator: Coordinator) {
        controller.player?.pause()
        if let observer = coordinator.observer, let player = coordinator.player { player.removeTimeObserver(observer) }
        coordinator.observer = nil
        controller.player = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

private struct DownloadedPlayback: Identifiable {
    let id: String
    let url: URL
    let title: String
}

struct DownloadsLibraryView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("alezz_active_profile_id") private var activeProfileID = ""
    @State private var downloads: [AlezzDownloadRecord] = []
    @State private var selectedDownload: DownloadedPlayback?
    @State private var storageUsageBytes: Int64 = 0
    @State private var availableDeviceBytes: Int64?

    private var groupedDownloads: [(String, [AlezzDownloadRecord])] {
        let grouped = Dictionary(grouping: downloads, by: { $0.collectionTitle ?? $0.title })
        return grouped.keys.sorted().compactMap { key in
            guard let values = grouped[key] else { return nil }
            return (key, values.sorted { $0.downloadedAt > $1.downloadedAt })
        }
    }

    var body: some View {
        NavigationView {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .trailing, spacing: 18) {
                    VStack(alignment: .trailing, spacing: 5) {
                        Text("تنزيلاتك").font(.system(size: 27, weight: .black)).foregroundStyle(Cinema.primaryText)
                        Text("تبقى الملفات على جهازك لمدة 30 يوماً من تاريخ التنزيل، ثم تُحذف تلقائياً").font(.caption).foregroundStyle(Cinema.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.horizontal, 18)

                    HStack(spacing: 12) {
                        Label("المساحة المستخدمة", systemImage: "externaldrive.fill")
                        Spacer()
                        Text(ByteCountFormatter.string(fromByteCount: storageUsageBytes, countStyle: .file))
                            .font(.subheadline.weight(.bold)).monospacedDigit()
                    }
                    .font(.caption).foregroundStyle(Cinema.primaryText)
                    .padding(14).background(Cinema.surface, in: RoundedRectangle(cornerRadius: 15))
                    .padding(.horizontal, 14)
                    if let availableDeviceBytes {
                        HStack {
                            Text("المساحة المتاحة على الجهاز")
                            Spacer()
                            Text(ByteCountFormatter.string(fromByteCount: availableDeviceBytes, countStyle: .file))
                                .fontWeight(.bold).monospacedDigit()
                        }
                        .font(.caption).foregroundStyle(Cinema.muted)
                        .padding(.horizontal, 18)
                    }
                    if availableDeviceBytes.map({ $0 < 1_000_000_000 }) == true {
                        Label("مساحة الجهاز منخفضة؛ احذف بعض التنزيلات لتوفير مساحة.", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption.weight(.bold)).foregroundStyle(.orange)
                            .padding(12).frame(maxWidth: .infinity, alignment: .trailing)
                            .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 13))
                            .padding(.horizontal, 14)
                    }

                    if downloads.contains(where: { WatchProgress.isCompleted($0.id) }) {
                        HStack {
                            Text("حذف المحتوى الذي اكتملت مشاهدته")
                                .font(.caption.weight(.bold))
                            Spacer()
                            Button(role: .destructive) {
                                let watched = downloads.filter { WatchProgress.isCompleted($0.id) }
                                watched.forEach { AlezzDownloads.delete($0) }
                                reload()
                            } label: {
                                Label("حذف المشاهَد", systemImage: "trash")
                                    .font(.caption.weight(.bold))
                            }
                        }
                        .padding(13).background(Cinema.surface, in: RoundedRectangle(cornerRadius: 14))
                        .padding(.horizontal, 14)
                    }

                    if downloads.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "arrow.down.to.line.compact").font(.system(size: 38)).foregroundStyle(Cinema.gold)
                            Text("لا توجد تنزيلات حالياً").font(.headline.weight(.bold)).foregroundStyle(Cinema.primaryText)
                            Text("يمكنك تنزيل الأفلام والحلقات من صفحة تفاصيل العمل").font(.caption).foregroundStyle(Cinema.muted)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 55)
                    } else {
                        ForEach(Array(groupedDownloads.enumerated()), id: \.offset) { pair in
                            let group = pair.element.0
                            let entries = pair.element.1
                            VStack(alignment: .trailing, spacing: 11) {
                                HStack {
                                    Button(role: .destructive) {
                                        entries.forEach { AlezzDownloads.delete($0) }
                                        reload()
                                    } label: {
                                        Label("حذف المجموعة", systemImage: "trash")
                                            .font(.caption.weight(.bold))
                                    }
                                    Spacer()
                                    VStack(alignment: .trailing, spacing: 3) {
                                        Text(group).font(.headline.weight(.black)).foregroundStyle(Cinema.primaryText)
                                        Text(entries.count == 1 ? entries[0].kind : "\(entries.count) حلقات محفوظة")
                                            .font(.caption).foregroundStyle(Cinema.muted)
                                    }
                                }
                                ForEach(entries) { entry in
                                    HStack(spacing: 12) {
                                        Button {
                                            if let url = AlezzDownloads.localURL(for: entry) {
                                                selectedDownload = DownloadedPlayback(id: entry.id, url: url, title: entry.title)
                                            }
                                        } label: {
                                            Image(systemName: "play.fill")
                                                .font(.system(size: 13, weight: .bold))
                                                .foregroundStyle(.white)
                                                .frame(width: 38, height: 38)
                                                .background(Cinema.red, in: Circle())
                                        }
                                        Button(role: .destructive) {
                                            AlezzDownloads.delete(entry)
                                            reload()
                                        } label: {
                                            Image(systemName: "trash")
                                                .font(.system(size: 14, weight: .bold))
                                                .foregroundStyle(Cinema.red)
                                                .frame(width: 38, height: 38)
                                                .background(Cinema.red.opacity(0.10), in: Circle())
                                        }
                                        VStack(alignment: .trailing, spacing: 4) {
                                            Text(entry.title).font(.subheadline.weight(.bold)).foregroundStyle(Cinema.primaryText)
                                            if let fileBytes = AlezzDownloads.fileSizeBytes(for: entry) {
                                                Text("الحجم: \(ByteCountFormatter.string(fromByteCount: fileBytes, countStyle: .file))")
                                                    .font(.caption2).foregroundStyle(Cinema.muted)
                                            }
                                            Text("ينتهي في \(DateFormatter.localizedString(from: entry.expiresAt, dateStyle: .medium, timeStyle: .none))")
                                                .font(.caption2).foregroundStyle(Cinema.muted)
                                            Text("متبقي \(max(0, Calendar.current.dateComponents([.day], from: Date(), to: entry.expiresAt).day ?? 0)) يوم")
                                                .font(.caption2.weight(.bold)).foregroundStyle(Cinema.gold)
                                        }
                                        Spacer(minLength: 0)
                                        Image(systemName: "arrow.down.circle.fill").font(.title2).foregroundStyle(.green)
                                    }
                                    .padding(11)
                                    .background(Cinema.bg.opacity(0.72), in: RoundedRectangle(cornerRadius: 15))
                                }
                            }
                            .padding(14)
                            .alezzGlass(radius: 21)
                            .padding(.horizontal, 14)
                        }
                    }
                }
                .padding(.top, 20)
                .padding(.bottom, 30)
            }
            .background(Cinema.bg.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("إغلاق") { dismiss() }.foregroundStyle(Cinema.primaryText)
                }
            }
        }
        .navigationViewStyle(.stack)
        .environment(\.layoutDirection, .rightToLeft)
        .fullScreenCover(item: $selectedDownload) { selection in
            NativePlayerView(url: selection.url, title: selection.title, contentID: selection.id,
                             nextURL: nil, nextTitle: nil,
                             watchHistoryProfileID: activeProfileID.isEmpty ? nil : activeProfileID)
        }
        .onAppear(perform: reload)
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 60_000_000_000)
                if !Task.isCancelled { reload() }
            }
        }
    }

    private func reload() {
        AlezzDownloads.cleanupExpired()
        downloads = AlezzDownloads.records()
        storageUsageBytes = AlezzDownloads.storageUsageBytes()
        availableDeviceBytes = AlezzDownloads.availableDeviceBytes()
    }
}
