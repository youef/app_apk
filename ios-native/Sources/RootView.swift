import SwiftUI
import AVKit

private enum Cinema {
    static let bg = Color(red: 0.035, green: 0.035, blue: 0.045)
    static let panel = Color(red: 0.105, green: 0.105, blue: 0.125)
    static let red = Color(red: 0.88, green: 0.055, blue: 0.15)
    static let muted = Color(red: 0.68, green: 0.68, blue: 0.72)
}

struct RootView: View {
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var catalog: CatalogStore
    @Environment(\.openURL) private var openURL
    @StateObject private var updater = AutoUpdateService()
    @State private var showUpdateAlert = false
    @State private var selectedTab = 0
    @State private var selectedItem: CatalogItem?
    @State private var searchText = ""
    @State private var favorites = Set<String>()
    @State private var showSettings = false
    @State private var showProfile = false
    @AppStorage("alezz_dark_mode") private var darkMode = true

    private var allItems: [CatalogItem] { catalog.movies + catalog.series + catalog.channels }
    private var featured: CatalogItem? {
        catalog.movies.first(where: { $0.featured == true }) ?? catalog.series.first ?? catalog.movies.first
    }

    var body: some View {
        Group {
            if session.isSignedIn { mainScreen } else { LoginView() }
        }
        .background(Cinema.bg.ignoresSafeArea())
        .preferredColorScheme(darkMode ? .dark : .light)
        .tint(Cinema.red)
        .task {
            await updater.check()
            if updater.hasUpdate { showUpdateAlert = true }
        }
        .alert("يتوفر تحديث جديد للعز TV", isPresented: $showUpdateAlert) {
            Button("عرض التحديث") {
                if let release = updater.release { openURL(release.html_url) }
            }
            Button("لاحقاً", role: .cancel) {}
        } message: {
            Text(updater.message ?? "تتوفر نسخة أحدث من التطبيق.")
        }
        .sheet(isPresented: $showSettings) { SettingsView(onRefresh: { Task { await catalog.refresh(using: session) } }) }
        .sheet(isPresented: $showProfile) { ProfileView(username: session.username, onSignOut: { session.signOut() }) }
    }

    private var mainScreen: some View {
        VStack(spacing: 0) {
            topBar
            categoryBar
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 28) {
                    if selectedTab == 0 {
                        if let item = featured { hero(item) }
                        shelf("أكمل المشاهدة", items: allItems.filter { favorites.contains($0.id) })
                        shelf("أحدث الإضافات", items: catalog.movies + catalog.series)
                        shelf("أفلام مختارة", items: filtered(catalog.movies))
                        shelf("مسلسلات تستحق المشاهدة", items: filtered(catalog.series))
                        channelShelf
                    } else if selectedTab == 1 {
                        sectionHeading("الأفلام", subtitle: "اختيارات سينمائية تناسب ذوقك")
                        shelf("كل الأفلام", items: filtered(catalog.movies), large: true)
                    } else if selectedTab == 2 {
                        sectionHeading("المسلسلات", subtitle: "مواسم وحلقات في مكان واحد")
                        shelf("كل المسلسلات", items: filtered(catalog.series), large: true)
                    } else if selectedTab == 3 {
                        sectionHeading("البث المباشر", subtitle: "قنواتك المفضلة أينما كنت")
                        shelf("القنوات المتاحة", items: filtered(catalog.channels), large: true)
                    } else if selectedTab == 4 {
                        sectionHeading("قائمتي", subtitle: "المحتوى الذي أضفته إلى المفضلة")
                        shelf("المفضلة", items: allItems.filter { favorites.contains($0.id) }, large: true)
                    } else {
                        searchResults
                    }
                    if catalog.isLoading { ProgressView("نجهّز مكتبتك…").frame(maxWidth: .infinity).padding() }
                    if let error = catalog.errorMessage {
                        Text(error).font(.footnote).foregroundStyle(.orange).padding(.horizontal, 20)
                    }
                    Color.clear.frame(height: 22)
                }
                .padding(.top, 12)
            }
            bottomBar
        }
        .task { if allItems.isEmpty { await catalog.refresh(using: session) } }
        .refreshable { await catalog.refresh(using: session) }
        .sheet(item: $selectedItem) { item in
            DetailView(item: item, seasons: catalog.seasons(for: item),
                       episodesFor: { catalog.episodes(for: $0) },
                       isFavorite: Binding(
                           get: { favorites.contains(item.id) },
                           set: { value in
                               if value { favorites.insert(item.id) }
                               else { favorites.remove(item.id) }
                           }
                       ),
                       toggleFavorite: { toggleFavorite(item.id) })
        }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Text("العز").font(.system(size: 32, weight: .black, design: .rounded)).foregroundStyle(.white)
                Text("AL EZZ  •  ENTERTAINMENT").font(.system(size: 8, weight: .heavy)).tracking(2.2).foregroundStyle(Cinema.red)
            }
            Spacer()
            Button { showProfile = true } label: {
                Image(systemName: "person.crop.circle").font(.system(size: 18, weight: .semibold))
                    .frame(width: 38, height: 38).background(Cinema.panel, in: Circle())
            }.accessibilityLabel("الملف الشخصي")
            Button { showSettings = true } label: {
                Image(systemName: "gearshape.fill").font(.system(size: 16, weight: .semibold))
                    .frame(width: 38, height: 38).background(Cinema.panel, in: Circle())
            }.accessibilityLabel("الإعدادات")
            Button { selectedTab = 5 } label: {
                Image(systemName: "magnifyingglass").font(.system(size: 18, weight: .semibold))
                    .frame(width: 38, height: 38).background(Cinema.panel, in: Circle())
            }
            Button { Task { await catalog.refresh(using: session) } } label: {
                Image(systemName: "arrow.clockwise").font(.system(size: 15, weight: .semibold))
                    .frame(width: 38, height: 38).background(Cinema.panel, in: Circle())
            }
        }
        .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 14)
    }

    private var categoryBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 9) {
                category("لك", 0); category("أفلام", 1); category("مسلسلات", 2)
                category("مباشر", 3); category("قائمتي", 4)
            }.padding(.horizontal, 18).padding(.bottom, 12)
        }
    }

    private func category(_ title: String, _ index: Int) -> some View {
        Button { selectedTab = index } label: {
            Text(title).font(.subheadline.weight(.bold))
                .foregroundStyle(selectedTab == index ? .white : Cinema.muted)
                .padding(.horizontal, 17).padding(.vertical, 9)
                .background(selectedTab == index ? Cinema.red : Cinema.panel, in: Capsule())
        }
    }

    private func hero(_ item: CatalogItem) -> some View {
        ZStack(alignment: .bottomLeading) {
            AsyncImage(url: item.artwork) { phase in
                if let image = phase.image { image.resizable().scaledToFill() }
                else { LinearGradient(colors: [Cinema.panel, Cinema.bg], startPoint: .topLeading, endPoint: .bottomTrailing) }
            }
            .frame(height: 430).frame(maxWidth: .infinity).clipped()
            LinearGradient(stops: [.init(color: .clear, location: 0.05), .init(color: Cinema.bg.opacity(0.55), location: 0.48), .init(color: Cinema.bg, location: 1)], startPoint: .top, endPoint: .bottom)
            VStack(alignment: .trailing, spacing: 12) {
                HStack(spacing: 7) {
                    Text(item.quality ?? "HD").font(.caption2.weight(.heavy))
                    Circle().fill(Cinema.red).frame(width: 5, height: 5)
                    Text("اختيار العز").font(.caption2.weight(.heavy))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .trailing)

                Text(item.title)
                    .font(.system(size: 30, weight: .black))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.trailing)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .trailing)

                if let description = item.description, !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(description)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.82))
                        .multilineTextAlignment(.trailing)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }

                HStack(spacing: 10) {
                    Button { selectedItem = item } label: {
                        Label("شاهد الآن", systemImage: "play.fill")
                            .font(.subheadline.bold())
                            .foregroundStyle(.white)
                            .frame(minHeight: 46)
                            .padding(.horizontal, 20)
                            .background(Cinema.red, in: Capsule())
                    }
                    .buttonStyle(.plain)

                    Button { toggleFavorite(item.id) } label: {
                        Label(favorites.contains(item.id) ? "أُضيفت لقائمتي" : "أضف لقائمتي",
                              systemImage: favorites.contains(item.id) ? "checkmark" : "plus")
                            .font(.subheadline.bold())
                            .foregroundStyle(.white)
                            .frame(minHeight: 46)
                            .padding(.horizontal, 16)
                            .background(.white.opacity(0.18), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(22)
        }
        .frame(height: 430).clipShape(RoundedRectangle(cornerRadius: 22))
        .padding(.horizontal, 14)
        .contentShape(Rectangle())
    }

    private func sectionHeading(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 28, weight: .black))
            Text(subtitle).font(.subheadline).foregroundStyle(Cinema.muted)
        }.padding(.horizontal, 20)
    }

    private func shelf(_ title: String, items: [CatalogItem], large: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text(title).font(.system(size: 19, weight: .bold))
                Spacer()
                Text("\(items.count)").font(.caption.weight(.semibold)).foregroundStyle(Cinema.muted)
            }.padding(.horizontal, 20)
            if items.isEmpty {
                Text("ستظهر الأعمال هنا عند توفرها في المكتبة.")
                    .font(.footnote).foregroundStyle(Cinema.muted).padding(.horizontal, 20)
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], alignment: .center, spacing: 18) {
                    ForEach(items) { item in
                        Button { selectedItem = item } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                ZStack(alignment: .bottomLeading) {
                                    AsyncImage(url: item.poster) { phase in
                                        if let image = phase.image { image.resizable().scaledToFill() }
                                        else { Rectangle().fill(Cinema.panel).overlay(Image(systemName: item.isChannel ? "dot.radiowaves.left.and.right" : "film").font(.largeTitle).foregroundStyle(Cinema.muted)) }
                                    }
                                    .frame(maxWidth: .infinity)
                                    .aspectRatio(0.72, contentMode: .fit)
                                    .clipped()
                                    if item.isChannel {
                                        Text("مباشر").font(.system(size: 9, weight: .heavy)).padding(.horizontal, 8).padding(.vertical, 5)
                                            .background(Cinema.red, in: Capsule()).padding(8)
                                    } else if let quality = item.quality {
                                        Text(quality).font(.system(size: 9, weight: .heavy)).padding(.horizontal, 7).padding(.vertical, 4)
                                            .background(.black.opacity(0.72), in: Capsule()).padding(7)
                                    }
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                Text(item.title).font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(2)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                if let year = item.release_year {
                                    Text(String(year)).font(.caption2).foregroundStyle(Cinema.muted)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20)
            }
        }
    }

    private var channelShelf: some View {
        shelf("القنوات المباشرة", items: catalog.channels)
    }

    private var searchResults: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeading("ابحث في العز", subtitle: "أفلام ومسلسلات وقنوات")
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(Cinema.muted)
                TextField("اكتب اسم العمل…", text: $searchText).textInputAutocapitalization(.never)
            }.padding(14).background(Cinema.panel, in: RoundedRectangle(cornerRadius: 14)).padding(.horizontal, 20)
            shelf("نتائج البحث", items: filtered(allItems), large: true)
        }
    }

    private var bottomBar: some View {
        HStack {
            bottomItem("house.fill", "الرئيسية", 0)
            bottomItem("film", "أفلام", 1)
            bottomItem("play.rectangle.on.rectangle", "مسلسلات", 2)
            bottomItem("dot.radiowaves.left.and.right", "مباشر", 3)
            bottomItem("bookmark", "قائمتي", 4)
        }
        .padding(.top, 10).padding(.bottom, 5)
        .background {
            Rectangle()
                .fill(.ultraThinMaterial)
                .environment(\.colorScheme, .dark)
                .overlay(Color.black.opacity(0.24))
                .ignoresSafeArea(edges: .bottom)
        }
        .overlay(alignment: .top) {
            Rectangle().fill(.white.opacity(0.16)).frame(height: 1)
        }
    }

    private func bottomItem(_ icon: String, _ label: String, _ index: Int) -> some View {
        Button { selectedTab = index } label: {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 21, weight: .semibold))
                Text(label).font(.system(size: 10, weight: .semibold))
            }
            .foregroundStyle(selectedTab == index ? Cinema.red : Cinema.muted)
            .frame(maxWidth: .infinity)
        }
    }

    private var filteredAll: [CatalogItem] {
        guard !searchText.isEmpty else { return allItems }
        return allItems.filter { $0.title.localizedCaseInsensitiveContains(searchText) }
    }
    private func filtered(_ items: [CatalogItem]) -> [CatalogItem] {
        guard !searchText.isEmpty else { return items }
        return items.filter { $0.title.localizedCaseInsensitiveContains(searchText) }
    }
    private func toggleFavorite(_ id: String) {
        if favorites.contains(id) { favorites.remove(id) } else { favorites.insert(id) }
    }
}

private extension CatalogItem {
    var poster: URL? { URL(string: poster_url?.isEmpty == false ? poster_url! : (backdrop_url ?? "")) }
    var isChannel: Bool { playback_mode != nil }
}

struct LoginView: View {
    @EnvironmentObject private var session: SessionStore
    @State private var username = ""
    @State private var password = ""
    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            Text("العز").font(.system(size: 58, weight: .black, design: .rounded)).foregroundStyle(.white)
            Text("AL EZZ TV").font(.caption.weight(.heavy)).tracking(5).foregroundStyle(Cinema.red)
            Text("كل الترفيه في مكان واحد").font(.title3.bold()).padding(.top, 20)
            VStack(spacing: 12) {
                TextField("اسم المستخدم", text: $username)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().textContentType(.username)
                    .padding(16).background(Cinema.panel, in: RoundedRectangle(cornerRadius: 14))
                SecureField("كلمة المرور", text: $password).textContentType(.password)
                    .padding(16).background(Cinema.panel, in: RoundedRectangle(cornerRadius: 14))
                Button {
                    Task { await session.signIn(username: username, password: password); password = "" }
                } label: {
                    HStack { if session.isBusy { ProgressView().tint(.white) }; Text("تسجيل الدخول").fontWeight(.bold) }
                        .frame(maxWidth: .infinity).padding(16).background(Cinema.red, in: RoundedRectangle(cornerRadius: 14))
                }.disabled(session.isBusy || username.isEmpty || password.isEmpty)
            }.padding(.top, 8)
            if let message = session.message { Text(message).font(.footnote).foregroundStyle(.orange).multilineTextAlignment(.center) }
            Spacer()
            Text("دخول آمن • حسابات العز المعتمدة").font(.caption2).foregroundStyle(Cinema.muted)
        }
        .padding(24).frame(maxWidth: 480).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Cinema.bg.ignoresSafeArea())
    }
}


struct SettingsView: View {
    let onRefresh: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @AppStorage("alezz_dark_mode") private var darkMode = true
    @StateObject private var updater = AutoUpdateService()

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .trailing, spacing: 20) {
                    settingsHeader

                    VStack(spacing: 0) {
                        HStack(spacing: 12) {
                            Image(systemName: "moon.stars.fill")
                                .font(.title3).foregroundStyle(Cinema.red)
                                .frame(width: 42, height: 42)
                                .background(Cinema.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                            VStack(alignment: .trailing, spacing: 4) {
                                Text("الوضع الداكن").font(.headline).foregroundStyle(.white)
                                Text("واجهة سينمائية مريحة للعين").font(.caption).foregroundStyle(Cinema.muted)
                            }
                            Spacer()
                            Toggle("الوضع الداكن", isOn: $darkMode).labelsHidden().tint(Cinema.red)
                        }
                        .padding(16)
                        Divider().overlay(.white.opacity(0.06)).padding(.horizontal, 16)
                        Divider().overlay(.white.opacity(0.06)).padding(.horizontal, 16)
                        Button(action: onRefresh) {
                            HStack(spacing: 12) {
                                Image(systemName: "arrow.clockwise")
                                    .font(.title3).foregroundStyle(Cinema.red)
                                    .frame(width: 42, height: 42)
                                    .background(Cinema.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                                VStack(alignment: .trailing, spacing: 4) {
                                    Text("تحديث المحتوى").font(.headline).foregroundStyle(.white)
                                    Text("جلب أحدث الأفلام والمسلسلات والقنوات").font(.caption).foregroundStyle(Cinema.muted)
                                }
                                Spacer()
                                Image(systemName: "chevron.left").font(.caption.bold()).foregroundStyle(Cinema.muted)
                            }
                            .padding(16)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .background(Cinema.panel, in: RoundedRectangle(cornerRadius: 18))
                    .overlay(RoundedRectangle(cornerRadius: 18).stroke(.white.opacity(0.06), lineWidth: 1))

                    VStack(alignment: .trailing, spacing: 12) {
                        HStack(spacing: 12) {
                            Image(systemName: "arrow.down.circle.fill")
                                .font(.title3).foregroundStyle(Cinema.red)
                                .frame(width: 42, height: 42)
                                .background(Cinema.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                            VStack(alignment: .trailing, spacing: 4) {
                                Text("تحديث التطبيق").font(.headline).foregroundStyle(.white)
                                Text("النسخة الحالية: \(updater.currentVersion)").font(.caption).foregroundStyle(Cinema.muted)
                                if let message = updater.message {
                                    Text(message).font(.caption).foregroundStyle(updater.hasUpdate ? Cinema.red : Cinema.muted)
                                        .multilineTextAlignment(.trailing)
                                } else {
                                    Text("تحقق من وجود إصدار أحدث").font(.caption).foregroundStyle(Cinema.muted)
                                }
                            }
                            Spacer()
                            if updater.isChecking { ProgressView().tint(Cinema.red) }
                        }
                        Button {
                            Task { await updater.check() }
                        } label: {
                            Label("تحقق من التحديثات", systemImage: "arrow.clockwise")
                                .font(.subheadline.bold()).frame(maxWidth: .infinity).padding(13)
                                .background(Cinema.red.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
                        }
                        .disabled(updater.isChecking)
                        if updater.hasUpdate, let release = updater.release {
                            Button {
                                openURL(release.html_url)
                            } label: {
                                Label("فتح صفحة النسخة الجديدة", systemImage: "arrow.up.right.square")
                                    .font(.subheadline.bold()).foregroundStyle(.white)
                                    .frame(maxWidth: .infinity).padding(13)
                                    .background(Cinema.red, in: RoundedRectangle(cornerRadius: 12))
                            }
                            Text("على iPhone، تثبيت النسخة الخارجية يحتاج تأكيداً عبر أداة التثبيت؛ لا يمكن للتطبيق تثبيت نفسه بصمت.")
                                .font(.caption2).foregroundStyle(Cinema.muted)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                    .padding(16)
                    .background(Cinema.panel, in: RoundedRectangle(cornerRadius: 18))
                    .overlay(RoundedRectangle(cornerRadius: 18).stroke(.white.opacity(0.06), lineWidth: 1))
                    .task { await updater.check() }

                    Text("العز TV • إصدار iOS")
                        .font(.caption).foregroundStyle(Cinema.muted)
                        .frame(maxWidth: .infinity).padding(.top, 8)
                }
                .padding(20)
            }
            .background(Cinema.bg.ignoresSafeArea())
            .navigationTitle("الإعدادات")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("إغلاق") { dismiss() }.foregroundStyle(.white)
                }
            }
        }
        .preferredColorScheme(darkMode ? .dark : .light)
        .environment(\.layoutDirection, .rightToLeft)
    }

    private var settingsHeader: some View {
        VStack(alignment: .trailing, spacing: 7) {
            Text("تخصيص تجربتك").font(.system(size: 26, weight: .black)).foregroundStyle(.white)
            Text("تحكم بمظهر التطبيق وتفضيلاتك").font(.subheadline).foregroundStyle(Cinema.muted)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.vertical, 8)
    }
}

struct ProfileView: View {
    let username: String
    let onSignOut: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var confirmSignOut = false

    var body: some View {
        NavigationView {
            VStack(spacing: 22) {
                VStack(spacing: 12) {
                    ZStack {
                        Circle().fill(Cinema.red.opacity(0.16)).frame(width: 94, height: 94)
                        Image(systemName: "person.fill").font(.system(size: 38, weight: .medium)).foregroundStyle(Cinema.red)
                    }
                    Text(username.isEmpty ? "حساب العز" : username)
                        .font(.title2.weight(.black)).foregroundStyle(.white)
                    Text("عضو في العز TV").font(.subheadline).foregroundStyle(Cinema.muted)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
                .background(Cinema.panel, in: RoundedRectangle(cornerRadius: 22))

                VStack(spacing: 0) {
                    profileRow("حالة الحساب", value: "مسجل الدخول", icon: "checkmark.shield.fill")
                    Divider().overlay(.white.opacity(0.06))
                    profileRow("اسم المستخدم", value: username.isEmpty ? "—" : username, icon: "person.text.rectangle")
                }
                .padding(.horizontal, 16)
                .background(Cinema.panel, in: RoundedRectangle(cornerRadius: 18))

                Button { confirmSignOut = true } label: {
                    Label("تسجيل الخروج", systemImage: "rectangle.portrait.and.arrow.right")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(Cinema.red, in: RoundedRectangle(cornerRadius: 15))
                }
                .buttonStyle(.plain)
                .alert("تسجيل الخروج؟", isPresented: $confirmSignOut) {
                    Button("إلغاء", role: .cancel) {}
                    Button("تسجيل الخروج", role: .destructive) {
                        onSignOut()
                        dismiss()
                    }
                } message: {
                    Text("ستحتاج إلى تسجيل الدخول مرة أخرى لاستخدام التطبيق.")
                }
                Spacer(minLength: 0)
            }
            .padding(20)
            .background(Cinema.bg.ignoresSafeArea())
            .navigationTitle("الملف الشخصي")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("إغلاق") { dismiss() }.foregroundStyle(.white)
                }
            }
        }
        .preferredColorScheme(.dark)
        .environment(\.layoutDirection, .rightToLeft)
    }

    private func profileRow(_ title: String, value: String, icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(Cinema.red).frame(width: 28)
            VStack(alignment: .trailing, spacing: 3) {
                Text(title).font(.caption).foregroundStyle(Cinema.muted)
                Text(value).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
            }
            Spacer()
        }
        .padding(.vertical, 15)
    }
}

struct DetailView: View {
    let item: CatalogItem
    let seasons: [CatalogSeason]
    let episodesFor: (CatalogSeason) -> [CatalogEpisode]
    @Binding var isFavorite: Bool
    let toggleFavorite: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var selectedSeason = 0
    @State private var playback: EpisodePlayback?

    var body: some View {
        NavigationView {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    artworkHeader
                    VStack(alignment: .trailing, spacing: 18) {
                        Text(item.title)
                            .font(.system(size: 28, weight: .black))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.trailing)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .trailing)

                        metadataRow

                        descriptionBlock

                        actionRow

                        if !seasons.isEmpty {
                            seasonsSection
                        } else if !item.isChannel && item.playableURL == nil {
                            Label("لا تتوفر حلقات أو روابط تشغيل لهذا العمل حاليًا", systemImage: "info.circle")
                                .font(.footnote)
                                .foregroundStyle(Cinema.muted)
                                .multilineTextAlignment(.trailing)
                                .frame(maxWidth: .infinity, alignment: .trailing)
                                .padding(14)
                                .background(Cinema.panel, in: RoundedRectangle(cornerRadius: 14))
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 32)
                }
            }
            .background(Cinema.bg.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(.white.opacity(0.12), in: Circle())
                    }
                    .accessibilityLabel("إغلاق")
                }
            }
            .fullScreenCover(item: $playback) { selection in
                NativePlayerView(url: selection.url, title: selection.title)
            }
        }
        .preferredColorScheme(.dark)
        .environment(\.layoutDirection, .rightToLeft)
    }

    private var artworkHeader: some View {
        ZStack(alignment: .topTrailing) {
            ZStack(alignment: .bottom) {
                AsyncImage(url: item.artwork) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        LinearGradient(colors: [Cinema.panel, Cinema.bg], startPoint: .topLeading, endPoint: .bottomTrailing)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 320)
                .clipped()

                LinearGradient(stops: [
                    .init(color: .clear, location: 0.25),
                    .init(color: Cinema.bg.opacity(0.55), location: 0.68),
                    .init(color: Cinema.bg, location: 1)
                ], startPoint: .top, endPoint: .bottom)
            }
            .frame(height: 320)
            .accessibilityLabel("صورة العمل: \(item.title)")
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(.black.opacity(0.58), in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.16), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("إغلاق صفحة المسلسل")
            .padding(.top, 12)
            .padding(.trailing, 16)
        }
        .frame(height: 320)
    }

    private var metadataRow: some View {
        HStack(spacing: 8) {
            if let year = item.release_year { metadata(String(year)) }
            if let quality = item.quality { metadata(quality) }
            if let duration = item.duration_minutes { metadata("\(duration) دقيقة") }
            if item.is_kids == true { metadata("للأطفال") }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private var descriptionBlock: some View {
        Group {
            if let description = item.description,
               !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(description)
            } else {
                Text("لا يتوفر وصف لهذا العمل حاليًا.")
            }
        }
        .font(.body)
        .foregroundStyle(Cinema.muted)
        .multilineTextAlignment(.trailing)
        .lineSpacing(6)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(15)
        .background(Cinema.panel.opacity(0.72), in: RoundedRectangle(cornerRadius: 16))
    }

    private var actionRow: some View {
        HStack(spacing: 12) {
            if item.playableURL != nil {
                Button { if let url = item.playableURL { playback = EpisodePlayback(url: url, title: item.title) } } label: {
                    Label(item.isChannel ? "شاهد البث الآن" : "شاهد الآن", systemImage: "play.fill")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(
                            LinearGradient(colors: [Cinema.red, Color(red: 0.68, green: 0.025, blue: 0.10)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: RoundedRectangle(cornerRadius: 16)
                        )
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(0.12), lineWidth: 1))
                }
                .buttonStyle(.plain)
            } else if !seasons.isEmpty {
                Label("اختر حلقة من القائمة", systemImage: "list.bullet")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(Cinema.panel, in: RoundedRectangle(cornerRadius: 16))
            }

            Button(action: toggleFavorite) {
                Image(systemName: isFavorite ? "bookmark.fill" : "bookmark")
                    .font(.headline)
                    .foregroundStyle(isFavorite ? Cinema.red : .white)
                    .frame(width: 54, height: 54)
                    .background(Cinema.panel, in: RoundedRectangle(cornerRadius: 16))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(0.08), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isFavorite ? "إزالة من قائمتي" : "أضف إلى قائمتي")
        }
        .frame(maxWidth: .infinity)
    }

    private var seasonsSection: some View {
        VStack(alignment: .trailing, spacing: 14) {
            HStack {
                Text("المواسم والحلقات")
                    .font(.title3.weight(.black))
                    .foregroundStyle(.white)
                Spacer()
                Text("\(seasons.count) مواسم")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Cinema.muted)
            }

            Picker("الموسم", selection: $selectedSeason) {
                ForEach(Array(seasons.enumerated()), id: \.offset) { index, season in
                    Text(season.title).tag(index)
                }
            }
            .pickerStyle(.menu)
            .tint(.white)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Cinema.panel, in: RoundedRectangle(cornerRadius: 12))

            if seasons.indices.contains(selectedSeason) {
                let episodes = episodesFor(seasons[selectedSeason])
                if episodes.isEmpty {
                    Text("لا توجد حلقات متاحة لهذا الموسم حاليًا.")
                        .font(.footnote)
                        .foregroundStyle(Cinema.muted)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(14)
                } else {
                    ForEach(episodes) { episode in
                        episodeRow(episode)
                    }
                }
            }
        }
        .padding(16)
        .background(Cinema.panel.opacity(0.48), in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(.white.opacity(0.06), lineWidth: 1))
    }

    private func episodeRow(_ episode: CatalogEpisode) -> some View {
        Button { if let url = episode.playableURL { playback = EpisodePlayback(url: url, title: episode.title) } } label: {
            HStack(spacing: 12) {
                AsyncImage(url: episode.artwork ?? item.artwork) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() }
                    else { Rectangle().fill(Color.elevatedFallback).overlay(Image(systemName: "play.fill").foregroundStyle(Cinema.muted)) }
                }
                .frame(width: 104, height: 68)
                .clipShape(RoundedRectangle(cornerRadius: 11))

                VStack(alignment: .trailing, spacing: 5) {
                    Text("\(episode.number). \(episode.title)")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.trailing)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    if let duration = episode.duration_minutes {
                        Text("\(duration) دقيقة")
                            .font(.caption)
                            .foregroundStyle(Cinema.muted)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    if episode.playableURL == nil {
                        Text("غير متاحة للمشاهدة")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }

                Image(systemName: episode.playableURL == nil ? "lock.fill" : "play.circle.fill")
                    .font(.title2)
                    .foregroundStyle(episode.playableURL == nil ? Cinema.muted : Cinema.red)
            }
            .padding(10)
            .background(Cinema.panel, in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .disabled(episode.playableURL == nil)
        .accessibilityHint(episode.playableURL == nil ? "رابط تشغيل الحلقة غير متوفر" : "تشغيل الحلقة")
    }

    private func metadata(_ value: String) -> some View {
        Text(value)
            .font(.caption.weight(.bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(Cinema.panel, in: Capsule())
            .overlay(Capsule().stroke(.white.opacity(0.07), lineWidth: 1))
    }
}

private extension Color {
    static var elevatedFallback: Color { Color(red: 0.15, green: 0.15, blue: 0.17) }
}

private struct EpisodePlayback: Identifiable {
    let id = UUID()
    let url: URL
    let title: String
}

struct NativePlayerView: View {
    let url: URL
    let title: String
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            VideoController(url: url).ignoresSafeArea()
            Button { dismiss() } label: {
                Image(systemName: "xmark.circle.fill").font(.largeTitle).foregroundStyle(.white).padding(18)
            }
        }.accessibilityLabel(title)
    }
}

struct VideoController: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        let player = AVPlayer(url: url)
        controller.player = player
        controller.allowsPictureInPicturePlayback = true
        controller.showsPlaybackControls = true
        player.play()
        return controller
    }
    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {}
    static func dismantleUIViewController(_ controller: AVPlayerViewController, coordinator: ()) {
        controller.player?.pause()
        controller.player = nil
    }
}
