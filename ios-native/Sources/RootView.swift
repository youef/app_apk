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
    @State private var selectedTab = 0
    @State private var selectedItem: CatalogItem?
    @State private var selectedEpisode: CatalogEpisode?
    @State private var searchText = ""
    @State private var favorites = Set<String>()

    private var allItems: [CatalogItem] { catalog.movies + catalog.series + catalog.channels }
    private var featured: CatalogItem? {
        catalog.movies.first(where: { $0.featured == true }) ?? catalog.series.first ?? catalog.movies.first
    }

    var body: some View {
        Group {
            if session.isSignedIn { mainScreen } else { LoginView() }
        }
        .background(Cinema.bg.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .tint(Cinema.red)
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
                       toggleFavorite: { toggleFavorite(item.id) },
                       playEpisode: { selectedEpisode = $0 })
        }
        .fullScreenCover(item: $selectedEpisode) { episode in
            if let url = episode.playableURL { NativePlayerView(url: url, title: episode.title) }
        }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Text("العز").font(.system(size: 32, weight: .black, design: .rounded)).foregroundStyle(.white)
                Text("AL EZZ  •  ENTERTAINMENT").font(.system(size: 8, weight: .heavy)).tracking(2.2).foregroundStyle(Cinema.red)
            }
            Spacer()
            Button { selectedTab = 5 } label: {
                Image(systemName: "magnifyingglass").font(.system(size: 19, weight: .semibold))
                    .frame(width: 42, height: 42).background(Cinema.panel, in: Circle())
            }
            Button { Task { await catalog.refresh(using: session) } } label: {
                Image(systemName: "arrow.clockwise").font(.system(size: 16, weight: .semibold))
                    .frame(width: 42, height: 42).background(Cinema.panel, in: Circle())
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
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(items) { item in
                            Button { selectedItem = item } label: {
                                VStack(alignment: .leading, spacing: 8) {
                                    ZStack(alignment: .bottomLeading) {
                                        AsyncImage(url: item.poster) { phase in
                                            if let image = phase.image { image.resizable().scaledToFill() }
                                            else { Rectangle().fill(Cinema.panel).overlay(Image(systemName: item.isChannel ? "dot.radiowaves.left.and.right" : "film").font(.largeTitle).foregroundStyle(Cinema.muted)) }
                                        }
                                        .frame(width: large ? 158 : 126, height: large ? 224 : 180)
                                        .clipped()
                                        if item.isChannel {
                                            Text("مباشر").font(.system(size: 9, weight: .heavy)).padding(.horizontal, 8).padding(.vertical, 5)
                                                .background(Cinema.red, in: Capsule()).padding(8)
                                        } else if item.quality != nil {
                                            Text(item.quality!).font(.system(size: 9, weight: .heavy)).padding(.horizontal, 7).padding(.vertical, 4)
                                                .background(.black.opacity(0.72), in: Capsule()).padding(7)
                                        }
                                    }
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                                    Text(item.title).font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(2)
                                        .frame(width: large ? 158 : 126, alignment: .leading)
                                    if let year = item.release_year {
                                        Text(String(year)).font(.caption2).foregroundStyle(Cinema.muted)
                                    }
                                }
                            }.buttonStyle(.plain)
                        }
                    }.padding(.horizontal, 20)
                }
            }
        }
    }

    private var channelShelf: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("القنوات المباشرة").font(.system(size: 19, weight: .bold)).padding(.horizontal, 20)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(catalog.channels) { channel in
                        Button { selectedItem = channel } label: {
                            VStack(spacing: 9) {
                                AsyncImage(url: channel.poster) { phase in
                                    if let image = phase.image { image.resizable().scaledToFit() }
                                    else { Image(systemName: "tv").font(.largeTitle).foregroundStyle(Cinema.muted) }
                                }
                                .frame(width: 94, height: 68).padding(10)
                                .background(Cinema.panel, in: RoundedRectangle(cornerRadius: 16))
                                Text(channel.title).font(.caption.weight(.semibold)).foregroundStyle(.white).lineLimit(1).frame(width: 110)
                            }
                        }.buttonStyle(.plain)
                    }
                }.padding(.horizontal, 20)
            }
        }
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
                Image(systemName: icon).font(.system(size: 18, weight: .semibold))
                Text(label).font(.system(size: 9, weight: .semibold))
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

struct DetailView: View {
    let item: CatalogItem
    let seasons: [CatalogSeason]
    let episodesFor: (CatalogSeason) -> [CatalogEpisode]
    @Binding var isFavorite: Bool
    let toggleFavorite: () -> Void
    let playEpisode: (CatalogEpisode) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var showPlayer = false
    @State private var selectedSeason = 0

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ZStack(alignment: .bottomLeading) {
                        AsyncImage(url: item.artwork) { phase in
                            if let image = phase.image { image.resizable().scaledToFill() }
                            else { LinearGradient(colors: [Cinema.panel, Cinema.bg], startPoint: .top, endPoint: .bottom) }
                        }.frame(height: 300).frame(maxWidth: .infinity).clipped()
                        LinearGradient(colors: [.clear, Cinema.bg], startPoint: .center, endPoint: .bottom)
                    }
                    VStack(alignment: .leading, spacing: 13) {
                        Text(item.title)
                            .font(.system(size: 28, weight: .black))
                            .multilineTextAlignment(.trailing)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .trailing)

                        HStack(spacing: 8) {
                            if let year = item.release_year { metadata(String(year)) }
                            if let quality = item.quality { metadata(quality) }
                            if let duration = item.duration_minutes { metadata("\(duration) دقيقة") }
                            if item.is_kids == true { metadata("للأطفال") }
                        }
                        .frame(maxWidth: .infinity, alignment: .trailing)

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
                        .lineSpacing(5)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .trailing)

                        HStack(spacing: 12) {
                            if item.playableURL != nil {
                                Button { showPlayer = true } label: {
                                    Label(item.isChannel ? "مشاهدة مباشرة" : "تشغيل العمل", systemImage: "play.fill")
                                        .font(.headline)
                                        .frame(maxWidth: .infinity, minHeight: 50)
                                        .background(Cinema.red, in: Capsule())
                                }
                                .buttonStyle(.plain)
                            } else if !seasons.isEmpty {
                                Label("اختر حلقة من المواسم أدناه", systemImage: "list.bullet")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Cinema.muted)
                                    .frame(maxWidth: .infinity, minHeight: 50)
                                    .background(Cinema.panel, in: Capsule())
                            }

                            Button(action: toggleFavorite) {
                                Image(systemName: isFavorite ? "bookmark.fill" : "bookmark")
                                    .font(.headline)
                                    .frame(width: 50, height: 50)
                                    .background(Cinema.panel, in: Circle())
                            }
                            .buttonStyle(.plain)
                        }
                        if !seasons.isEmpty {
                            Text("المواسم والحلقات").font(.title2.bold()).padding(.top, 8)
                            Picker("الموسم", selection: $selectedSeason) {
                                ForEach(Array(seasons.enumerated()), id: \.offset) { index, season in
                                    Text(season.title).tag(index)
                                }
                            }.pickerStyle(.menu).tint(.white)
                            if seasons.indices.contains(selectedSeason) {
                                ForEach(episodesFor(seasons[selectedSeason])) { episode in
                                    Button { playEpisode(episode) } label: {
                                        HStack(spacing: 12) {
                                            AsyncImage(url: episode.artwork ?? item.artwork) { phase in
                                                if let image = phase.image { image.resizable().scaledToFill() }
                                                else { Rectangle().fill(Cinema.panel).overlay(Image(systemName: "play.fill").foregroundStyle(Cinema.muted)) }
                                            }.frame(width: 116, height: 72).clipShape(RoundedRectangle(cornerRadius: 9))
                                            VStack(alignment: .leading, spacing: 5) {
                                                Text("\(episode.number). \(episode.title)").font(.subheadline.bold()).foregroundStyle(.white).lineLimit(2)
                                                if let duration = episode.duration_minutes {
                                                    Text("\(duration) دقيقة").font(.caption).foregroundStyle(Cinema.muted)
                                                }
                                            }
                                            Spacer()
                                            Image(systemName: "play.circle.fill").font(.title2).foregroundStyle(Cinema.red)
                                        }.padding(.vertical, 5)
                                    }.buttonStyle(.plain).disabled(episode.playableURL == nil)
                                }
                            }
                        }
                        if item.isChannel == false && seasons.isEmpty && item.playableURL == nil {
                            Text("تفاصيل الحلقات غير متاحة حاليًا لهذا المسلسل.").font(.footnote).foregroundStyle(Cinema.muted)
                        }
                    }.padding(.horizontal, 20)
                }.padding(.bottom, 28)
            }
            .background(Cinema.bg)
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("إغلاق") { dismiss() } } }
            .fullScreenCover(isPresented: $showPlayer) {
                if let url = item.playableURL { NativePlayerView(url: url, title: item.title) }
            }
        }
    }

    private func metadata(_ value: String) -> some View {
        Text(value).font(.caption.weight(.bold)).foregroundStyle(.white)
            .padding(.horizontal, 10).padding(.vertical, 6).background(Cinema.panel, in: Capsule())
    }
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
