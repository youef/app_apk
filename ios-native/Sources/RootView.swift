import SwiftUI
import AVKit
import Kingfisher
import UIKit

private struct AlezzScrollOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}
struct RootView: View {
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var catalog: CatalogStore
    @EnvironmentObject private var connectivity: NetworkStatusMonitor
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var updater = AutoUpdateService()
    @State private var selectedTab = 0
    @State private var selectedItem: CatalogItem?
    @State private var playerSelection: PlaybackSelection?
    @State private var homeMood = HomeMood.all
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
    private var homePresentation: HomeCatalogPresentation {
        HomeCatalogPresentation(
            movies: catalog.movies,
            series: catalog.series,
            channels: catalog.channels,
            favoriteIDs: favorites,
            continueIDs: continueIDs.split(separator: "|").map(String.init)
        )
    }
    private var allItems: [CatalogItem] { homePresentation.allItems }
    private var continueWatchingItems: [CatalogItem] { homePresentation.continueWatchingItems }
    private var recentlyAddedItems: [CatalogItem] { homePresentation.recentlyAddedItems }
    private var profileRecommendations: [CatalogItem] { homePresentation.profileRecommendations }
    private var featured: CatalogItem? { homePresentation.featured }
    private var isSearching: Bool { selectedTab == 5 }

    var body: some View {
        Group {
            if session.isSignedIn { mainScreen } else { LoginView(onShowDownloads: { showDownloads = true }) }
        }
        .background(Cinema.bg.ignoresSafeArea())
        .onOpenURL { url in
            guard DistributionPolicy.allowsUnmoderatedSocialFeatures,
                  url.scheme == "alezz", url.host == "watch-party", url.path == "/join",
                  let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
                  let code = components.queryItems?.first(where: { $0.name == "code" })?.value,
                  !code.isEmpty else { return }
            pendingWatchInviteCode = code.uppercased()
            showWatchParty = true
        }
        .preferredColorScheme(darkMode ? .dark : .light)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.28), value: darkMode)
        .tint(Cinema.red)
        .environment(\.layoutDirection, .rightToLeft)
        .environment(\.locale, Locale(identifier: "ar-SA"))
        .onChange(of: scenePhase) { phase in
#if DEBUG
            if UITestSupport.isRunning { return }
#endif
            guard phase == .active, session.isSignedIn else { return }
            Task { await catalog.refreshIfStale(using: session, minimumInterval: 20) }
        }
        .onChange(of: connectivity.isConnected) { isConnected in
#if DEBUG
            if UITestSupport.isRunning { return }
#endif
            guard isConnected, session.isSignedIn else { return }
            Task { await catalog.refreshIfStale(using: session, minimumInterval: 0) }
        }
        .task {
#if DEBUG
            if UITestSupport.isRunning { return }
#endif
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
                startPlayback(item)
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
                    if !connectivity.isConnected { offlineBanner }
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
                                programsByChannel: catalog.programsByChannel,
                                programsError: catalog.programsErrorMessage,
                                favorites: favorites,
                                onToggleFavorite: { toggleFavorite($0) },
                                onPlay: { startPlayback($0) }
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
                .alezzContentWidth(horizontalSizeClass == .regular ? 980 : 760)
                .background(GeometryReader { proxy in
                    Color.clear.preference(key: AlezzScrollOffsetKey.self, value: proxy.frame(in: .named("alezz-main-scroll")).minY)
                })
            }
            .coordinateSpace(name: "alezz-main-scroll")
            .refreshable { await catalog.refresh(using: session) }
            .onPreferenceChange(AlezzScrollOffsetKey.self, perform: handleScroll)
            if isTabBarVisible {
                bottomBar.transition(reduceMotion ? .identity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .background(Cinema.bg.ignoresSafeArea())
        .animation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.86), value: isTabBarVisible)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.30), value: selectedTab)
        .task {
#if DEBUG
            if UITestSupport.isRunning { return }
#endif
            AlezzDownloads.cleanupExpired()
            if allItems.isEmpty { await catalog.refresh(using: session) }
            await ensureDefaultViewerProfile()
        }
        .sheet(item: $selectedItem) { item in
            DetailView(session: session, historyItemType: catalog.movies.contains(item) ? "movie" : (catalog.series.contains(item) ? "series" : "channel"), activeProfileID: activeProfileID, item: item, seasons: catalog.seasons(for: item),
                       episodesFor: { catalog.episodes(for: $0) },
                       recommendations: homePresentation.similarItems(to: item),
                       isFavorite: Binding(get: { favorites.contains(item.id) },
                                           set: { setFavorite(item.id, enabled: $0) }),
                       toggleFavorite: { toggleFavorite(item.id) },
                       onPlaybackStarted: { _ in recordContinueWatching(item.id) },
                       onOpenRelated: { selectedItem = $0 })
        }
        .fullScreenCover(item: $playerSelection) { selection in
            NativePlayerView(
                url: selection.url,
                title: selection.title,
                contentID: selection.contentID,
                nextURL: selection.nextURL,
                nextTitle: selection.nextTitle,
                queue: selection.queue,
                introGroupID: selection.introGroupID,
                watchHistorySession: session,
                watchHistoryItemType: selection.historyItemType,
                watchHistoryItemID: selection.historyItemID,
                watchHistoryProfileID: activeProfileID.isEmpty ? nil : activeProfileID,
                initialPositionSeconds: selection.initialPositionSeconds,
                isLiveContent: selection.isLive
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
        .frame(height: horizontalSizeClass == .regular ? 68 : 54)
        .padding(.horizontal, horizontalSizeClass == .regular ? 28 : 18)
        .padding(.top, 4)
        .padding(.bottom, 3)
    }

    private func headerButton(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Cinema.primaryText)
                .frame(width: 44, height: 44)
                .background(Cinema.surface, in: Circle())
                .overlay(Circle().stroke(Cinema.stroke, lineWidth: 1))
        }
        .buttonStyle(AlezzPressStyle())
        .accessibilityLabel(label)
    }

    private var homePage: some View {
        VStack(alignment: .leading, spacing: 26) {
            if homeMood == .all, let item = featured { hero(item) }
            homeMoodPicker
            if homeMood == .all {
                if !continueWatchingItems.isEmpty { continueWatchingShelf }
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
                if !catalog.channels.isEmpty { channelStrip(items: catalog.channels) }
            } else if homeMood == .live {
                channelStrip(items: homePresentation.items(for: .live))
            } else {
                let moodItems = homePresentation.items(for: homeMood)
                if moodItems.isEmpty {
                    emptyState(icon: "sparkles.tv", title: "لا توجد أعمال في هذا التصنيف", message: "جرّب تصنيفاً آخر أو حدّث مكتبتك.")
                } else {
                    horizontalShelf(homeMood.title, subtitle: "اختيارات من مكتبتك حسب هذا التصنيف", items: moodItems)
                }
            }
            if allItems.isEmpty && !catalog.isLoading { emptyState(icon: "sparkles.tv", title: "مكتبتك بانتظارك", message: "اسحب للأسفل لتحديث المحتوى.") }
        }
    }

    private var homeMoodPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 9) {
                ForEach(homePresentation.availableMoods) { mood in
                    Button {
                        if reduceMotion {
                            homeMood = mood
                        } else {
                            withAnimation(.easeInOut(duration: 0.2)) { homeMood = mood }
                        }
                    } label: {
                        Text(mood.title)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(homeMood == mood ? .white : Cinema.primaryText)
                            .padding(.horizontal, 17)
                            .frame(minHeight: 44)
                            .background(homeMood == mood ? Cinema.red : Cinema.surface, in: Capsule())
                            .overlay(Capsule().stroke(homeMood == mood ? Cinema.red : Cinema.stroke, lineWidth: 1))
                    }
                    .buttonStyle(AlezzPressStyle())
                    .accessibilityLabel("تصنيف \(mood.title)")
                    .accessibilityValue(homeMood == mood ? "محدد" : "")
                }
            }
            .padding(.horizontal, 18)
        }
    }

    private var continueWatchingShelf: some View {
        VStack(alignment: .leading, spacing: 14) {
            shelfHeading("أكمل المشاهدة", subtitle: "استأنف من حيث توقفت", count: continueWatchingItems.count)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 13) {
                    ForEach(continueWatchingItems) { item in
                        VStack(spacing: 8) {
                            Button { selectedItem = item } label: { posterCard(item, width: posterShelfWidth) }
                                .buttonStyle(AlezzPressStyle())
                            Button { startPlayback(item, resuming: true) } label: {
                                Label("استئناف", systemImage: "play.fill")
                                    .font(.caption.weight(.black))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .background(Cinema.red, in: Capsule())
                            }
                            .buttonStyle(AlezzPressStyle())
                            .accessibilityLabel("استئناف مشاهدة \(item.title)")
                        }
                        .frame(width: posterShelfWidth + 14)
                    }
                }
                .padding(.horizontal, 18)
            }
        }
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
                    .alezzScaledFont(size: 29, weight: .black, design: .rounded, relativeTo: .largeTitle)
                    .foregroundStyle(Cinema.primaryText).multilineTextAlignment(.trailing).lineLimit(2)
                if let description = item.description, !description.isEmpty {
                    Text(description).font(.subheadline).foregroundStyle(Cinema.muted)
                        .multilineTextAlignment(.trailing).lineLimit(2)
                }
                HStack(spacing: 10) {
                    Button { startPlayback(item) } label: {
                        Label("شاهد الآن", systemImage: "play.fill")
                            .font(.subheadline.weight(.bold)).foregroundStyle(.white)
                            .padding(.horizontal, 16).frame(minHeight: 46)
                            .background(Cinema.red, in: Capsule())
                    }
                    .buttonStyle(AlezzPressStyle())
                    .accessibilityIdentifier("content.featured.play")
                    Button { selectedItem = item } label: {
                        Label("التفاصيل", systemImage: "info.circle")
                            .font(.subheadline.weight(.bold)).foregroundStyle(Cinema.primaryText)
                            .padding(.horizontal, 14).frame(minHeight: 46)
                            .background(.white.opacity(0.17), in: Capsule())
                    }
                    .buttonStyle(AlezzPressStyle())
                    .accessibilityIdentifier("content.featured")
                    Button { toggleFavorite(item.id) } label: {
                        Image(systemName: favorites.contains(item.id) ? "bookmark.fill" : "bookmark")
                            .font(.headline).foregroundStyle(Cinema.primaryText)
                            .frame(width: 46, height: 46)
                            .background(.white.opacity(0.16), in: Circle())
                    }
                    .buttonStyle(AlezzPressStyle())
                    .accessibilityLabel(favorites.contains(item.id) ? "إزالة من قائمتي" : "إضافة إلى قائمتي")
                }
            }
            .padding(22)
        }
        .frame(height: horizontalSizeClass == .regular
               ? min(max(UIScreen.main.bounds.width * 0.48, 420), 520)
               : min(max(UIScreen.main.bounds.width * 1.02, 350), 440))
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
                        Button { selectedItem = item } label: { posterCard(item, width: posterShelfWidth) }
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
            Text(item.title).alezzScaledFont(size: 12, weight: .semibold, relativeTo: .caption).foregroundStyle(Cinema.primaryText)
                .lineLimit(2).multilineTextAlignment(.leading).frame(width: width, alignment: .leading)
            if let year = item.release_year {
                Text(String(year)).alezzScaledFont(size: 10, weight: .medium, relativeTo: .caption2).foregroundStyle(Cinema.muted)
            }
        }
        .contentShape(Rectangle())
        .padding(7).alezzGlass(radius: 18)
    }

    private var posterPlaceholder: some View {
        Rectangle().fill(LinearGradient(colors: [Cinema.elevated, Cinema.surface], startPoint: .topLeading, endPoint: .bottomTrailing))
    }

    private func channelStrip(items: [CatalogItem]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                Button("كل القنوات") { selectedTab = 3 }
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Cinema.gold)
                    .frame(minHeight: 44)
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text("على الهواء").font(.system(size: 19, weight: .black)).foregroundStyle(Cinema.primaryText)
                    Text("البرنامج الحالي والتالي في دليل القنوات").font(.caption).foregroundStyle(Cinema.muted)
                }
            }
            .padding(.horizontal, 20)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(items.prefix(12)) { item in
                        let schedule = catalog.programSchedule(for: item.id)
                        VStack(alignment: .trailing, spacing: 8) {
                            Button { selectedItem = item } label: {
                                HStack(spacing: 8) {
                                    CinemaCachedImage(url: item.poster, contentMode: .fit) {
                                        Image(systemName: "dot.radiowaves.left.and.right").font(.title2).foregroundStyle(Cinema.red)
                                    }
                                    .frame(width: 48, height: 48)
                                    Text(item.title)
                                        .font(.caption.weight(.black))
                                        .foregroundStyle(Cinema.primaryText)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.trailing)
                                }
                                .frame(maxWidth: .infinity, minHeight: 52, alignment: .trailing)
                            }
                            .buttonStyle(AlezzPressStyle())
                            .accessibilityLabel("تفاصيل قناة \(item.title)")
                            programRow("الآن", program: schedule.current, error: catalog.programsErrorMessage != nil)
                            programRow("التالي", program: schedule.next, error: catalog.programsErrorMessage != nil)
                            Button { startPlayback(item) } label: {
                                Label("شاهد الآن", systemImage: "play.fill")
                                    .font(.caption.weight(.black))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .background(Cinema.red, in: Capsule())
                            }
                            .buttonStyle(AlezzPressStyle())
                            .accessibilityLabel("شاهد قناة \(item.title) الآن")
                        }
                        .padding(12)
                        .frame(width: 220)
                        .background(Cinema.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Cinema.stroke, lineWidth: 1))
                    }
                }.padding(.horizontal, 18)
            }
        }
    }

    private func programRow(_ label: String, program: CatalogProgram?, error: Bool) -> some View {
        HStack(spacing: 5) {
            if let program, let startsAt = program.startsAt {
                Text(alezzArabicTime(startsAt))
                    .alezzScaledFont(size: 9, weight: .bold, relativeTo: .caption2)
                    .foregroundStyle(Cinema.gold)
            }
            Text(program?.title ?? (error ? "تعذر تحميل الدليل" : "لا يوجد برنامج مدرج"))
                .alezzScaledFont(size: 10, weight: .medium, relativeTo: .caption)
                .foregroundStyle(program == nil ? Cinema.muted : Cinema.primaryText)
                .lineLimit(1)
            Text(label)
                .alezzScaledFont(size: 9, weight: .heavy, relativeTo: .caption2)
                .foregroundStyle(Cinema.gold)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .accessibilityElement(children: .combine)
    }

    private enum GridKind { case poster, channel }

    private func catalogPage(title: String, subtitle: String, items: [CatalogItem], kind: GridKind) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            pageHeading(title, subtitle: subtitle, count: items.count)
            if items.isEmpty {
                emptyState(icon: kind == .channel ? "dot.radiowaves.left.and.right" : "film", title: "لا يوجد محتوى حالياً", message: "سيظهر المحتوى هنا عند توفره في المكتبة.")
            } else if kind == .channel {
                LazyVGrid(columns: channelGridColumns, spacing: 13) {
                    ForEach(items) { item in
                        Button { selectedItem = item } label: { channelCard(item) }.buttonStyle(AlezzPressStyle())
                    }
                }.padding(.horizontal, 18)
            } else {
                LazyVGrid(columns: posterGridColumns, alignment: .center, spacing: 22) {
                    ForEach(items) { item in
                        Button { selectedItem = item } label: {
                            posterCard(item, width: cardWidth)
                        }.buttonStyle(AlezzPressStyle())
                    }
                }.padding(.horizontal, 18)
            }
        }
    }

    private var posterShelfWidth: CGFloat {
        horizontalSizeClass == .regular ? 178 : 142
    }

    private var cardWidth: CGFloat {
        let width = UIScreen.main.bounds.width
        let columns: CGFloat = horizontalSizeClass == .regular
            ? (width > 1100 ? 5 : 4)
            : 2
        return max(130, (width - 36 - ((columns - 1) * 13)) / columns)
    }

    private var posterGridColumns: [GridItem] {
        let count = horizontalSizeClass == .regular
            ? (UIScreen.main.bounds.width > 1100 ? 5 : 4)
            : 2
        return Array(repeating: GridItem(.flexible(), spacing: 13), count: count)
    }

    private var channelGridColumns: [GridItem] {
        let count = horizontalSizeClass == .regular
            ? (UIScreen.main.bounds.width > 1100 ? 4 : 3)
            : 2
        return Array(repeating: GridItem(.flexible()), count: count)
    }

    private var itemSearchGridColumns: [GridItem] {
        horizontalSizeClass == .regular ? posterGridColumns : [GridItem(.flexible()), GridItem(.flexible())]
    }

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
                Text(title)
                    .alezzScaledFont(size: 31, weight: .black, design: .rounded, relativeTo: .largeTitle)
                    .foregroundStyle(Cinema.primaryText)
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
                if DistributionPolicy.allowsUnmoderatedSocialFeatures {
                    moreRow(icon: "person.3.sequence.fill", title: "المشاهدة الجماعية", subtitle: "غرف خاصة ومزامنة المشاهدة والدردشة") { showWatchParty = true }
                }
                moreDivider
                moreRow(icon: "arrow.down.circle.fill", title: "التنزيلات", subtitle: "المحتوى المحفوظ على جهازك") { showDownloads = true }
            }

            moreSection(title: "الاشتراك والمساعدة", subtitle: "نحن هنا لمساعدتك") {
                if DistributionPolicy.allowsExternalSubscriptionLinks {
                    moreRow(icon: "creditcard.fill", title: "الاشتراك وتجديد الاشتراك", subtitle: "التواصل بشأن الاشتراك عبر واتساب") { openSubscriptionWhatsApp() }
                    moreDivider
                }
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
        .accessibilityIdentifier("more.\(title)")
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
#if DEBUG
        if UITestSupport.isRunning { return }
#endif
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

    private func startPlayback(_ item: CatalogItem, resuming: Bool = false) {
        let profileID = activeProfileID.isEmpty ? nil : activeProfileID
        if item.isChannel {
            guard let url = item.playableURL else {
                selectedItem = item
                return
            }
            playerSelection = PlaybackSelection(
                url: url,
                title: item.title,
                contentID: item.id,
                nextURL: nil,
                nextTitle: nil,
                queue: [],
                introGroupID: item.id,
                historyItemType: "channel",
                historyItemID: item.id,
                isLive: true,
                initialPositionSeconds: 0
            )
            return
        }

        if catalog.series.contains(where: { $0.id == item.id }) {
            let playableEpisodes = catalog.seasons(for: item)
                .flatMap { catalog.episodes(for: $0) }
                .filter { $0.playableURL != nil }
            let episode = (resuming
                ? playableEpisodes.first(where: {
                    !WatchProgress.isCompleted($0.id, profileID: profileID) &&
                        WatchProgress.seconds(for: $0.id, profileID: profileID) > 0
                })
                : nil)
                ?? playableEpisodes.first(where: { !WatchProgress.isCompleted($0.id, profileID: profileID) })
            guard let episode, let url = episode.playableURL else {
                selectedItem = item
                return
            }
            let queue = playableEpisodes
                .drop(while: { $0.id != episode.id })
                .dropFirst()
                .compactMap { next -> EpisodeQueueItem? in
                    guard let nextURL = next.playableURL else { return nil }
                    return EpisodeQueueItem(id: next.id, url: nextURL, title: next.title)
                }
            playerSelection = PlaybackSelection(
                url: AlezzDownloads.localURL(for: url) ?? url,
                title: episode.title,
                contentID: episode.id,
                nextURL: queue.first?.url,
                nextTitle: queue.first?.title,
                queue: queue,
                introGroupID: item.id,
                historyItemType: "series",
                historyItemID: item.id,
                isLive: false,
                initialPositionSeconds: resuming ? WatchProgress.seconds(for: episode.id, profileID: profileID) : 0
            )
            recordContinueWatching(item.id)
            return
        }

        guard let url = item.playableURL else {
            selectedItem = item
            return
        }
        playerSelection = PlaybackSelection(
            url: AlezzDownloads.localURL(for: url) ?? url,
            title: item.title,
            contentID: item.id,
            nextURL: nil,
            nextTitle: nil,
            queue: [],
            introGroupID: item.id,
            historyItemType: "movie",
            historyItemID: item.id,
            isLive: false,
            initialPositionSeconds: resuming ? WatchProgress.seconds(for: item.id, profileID: profileID) : 0
        )
        recordContinueWatching(item.id)
    }

    private func recordContinueWatching(_ id: String) {
        guard let item = allItems.first(where: { $0.id == id }), !item.isChannel else { return }
        var ids = continueIDs.split(separator: "|").map(String.init).filter { $0 != id }
        ids.insert(id, at: 0)
        continueProfileMapData = profileMapData(ids.prefix(18).joined(separator: "|"), current: continueProfileMapData)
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
            alezzArabicDate($0)
        } ?? "غير متوفر"
        let number = accountNumber.isEmpty ? "غير متوفر" : accountNumber
        return "مرحباً، أود \(purpose) في العز TV.\nرقم الاشتراك: \(number)\nتاريخ انتهاء الاشتراك: \(expiry)\n\nسأكمل بقية التفاصيل هنا."
    }

    private func openSubscriptionWhatsApp() {
        guard DistributionPolicy.allowsExternalSubscriptionLinks else { return }
        openWhatsApp(subscriptionWhatsAppMessage(purpose: "تجديد اشتراكي"))
    }

    private func openDeveloperWhatsApp() {
        openWhatsApp("مرحباً، أحتاج إلى مساعدة بخصوص تطبيق العز TV.")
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
                LazyVGrid(columns: posterGridColumns, spacing: 22) {
                    ForEach(favoriteItems) { item in
                        Button { selectedItem = item } label: { posterCard(item, width: cardWidth) }
                            .buttonStyle(AlezzPressStyle())
                    }
                }.padding(.horizontal, 18)
            }
        }
        .alezzContentWidth(900)
    }

    private var favoriteItems: [CatalogItem] { allItems.filter { favorites.contains($0.id) } }

    private var searchPage: some View {
        VStack(alignment: .leading, spacing: 20) {
            pageHeading("اكتشف", subtitle: "ابحث عن فيلم أو مسلسل أو قناة", count: filtered(allItems).count)
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").foregroundStyle(Cinema.gold)
                TextField("اكتب اسم العمل هنا…", text: $searchText)
                    .font(.body).foregroundStyle(Cinema.primaryText).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .accessibilityLabel("ابحث عن فيلم أو مسلسل أو قناة")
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
                LazyVGrid(columns: itemSearchGridColumns, spacing: 22) {
                    ForEach(filtered(allItems)) { item in
                        Button { selectedItem = item } label: {
                            if item.isChannel { channelCard(item) } else { posterCard(item, width: cardWidth) }
                        }
                        .buttonStyle(AlezzPressStyle())
                    }
                }.padding(.horizontal, 18)
            }
        }
        .alezzContentWidth(900)
    }

    private var loadingState: some View {
        AlezzAsyncStateView(
            icon: "rectangle.stack",
            title: "نجهّز لك مكتبة العز…",
            message: "يتم تحميل الأفلام والمسلسلات والقنوات.",
            isLoading: true
        )
    }

    private func errorState(_ message: String) -> some View {
        AlezzAsyncStateView(
            icon: "wifi.exclamationmark",
            title: "تعذر تحديث المكتبة",
            message: message,
            actionTitle: connectivity.isConnected ? "إعادة المحاولة" : nil,
            action: connectivity.isConnected ? { Task { await catalog.refresh(using: session) } } : nil
        )
    }

    private var offlineBanner: some View {
        Label("أنت غير متصل بالإنترنت؛ قد لا تتوفر البيانات الحديثة.", systemImage: "wifi.slash")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Cinema.primaryText)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(13)
            .background(Cinema.gold.opacity(0.13), in: RoundedRectangle(cornerRadius: 14))
            .padding(.horizontal, 18)
            .accessibilityLabel("أنت غير متصل بالإنترنت. قد لا تتوفر البيانات الحديثة.")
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
        .frame(maxWidth: horizontalSizeClass == .regular ? 620 : .infinity)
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
            .frame(maxWidth: .infinity).frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(AlezzPressStyle())
        .accessibilityIdentifier(index == 6 ? "tab.more" : "tab.\(index)")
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


private struct PlaybackSelection: Identifiable {
    let id = UUID()
    let url: URL
    let title: String
    let contentID: String
    let nextURL: URL?
    let nextTitle: String?
    let queue: [EpisodeQueueItem]
    let introGroupID: String
    let historyItemType: String
    let historyItemID: String
    let isLive: Bool
    let initialPositionSeconds: Double
}
