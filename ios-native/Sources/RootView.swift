import SwiftUI
import AVKit

struct RootView: View {
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var catalog: CatalogStore
    @State private var selectedTab = 0
    @State private var selectedItem: CatalogItem?
    @State private var searchText = ""
    @State private var favorites = Set<String>()

    var body: some View {
        Group {
            if session.isSignedIn {
                mainScreen
            } else {
                LoginView()
            }
        }
        .background(AlEzzTheme.background.ignoresSafeArea())
        .tint(AlEzzTheme.red)
    }

    private var mainScreen: some View {
        VStack(spacing: 0) {
            header
            Picker("القسم", selection: $selectedTab) {
                Text("الرئيسية").tag(0)
                Text("أفلام").tag(1)
                Text("مسلسلات").tag(2)
                Text("مباشر").tag(3)
                Text("مفضلتي").tag(4)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.bottom, 12)

            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if selectedTab == 0 { hero }
                    if selectedTab == 0 || selectedTab == 1 { shelf("أحدث الأفلام", items: filtered(catalog.movies)) }
                    if selectedTab == 0 || selectedTab == 2 { shelf("المسلسلات", items: filtered(catalog.series)) }
                    if selectedTab == 0 || selectedTab == 3 { shelf("القنوات المباشرة", items: filtered(catalog.channels)) }
                    if selectedTab == 4 { shelf("قائمتي", items: allItems.filter { favorites.contains($0.id) }) }
                    if catalog.isLoading { ProgressView("جارٍ تحميل مكتبة العز…").padding() }
                    if let error = catalog.errorMessage { Text(error).font(.footnote).foregroundStyle(.orange).padding(.horizontal) }
                }
                .padding(.vertical, 12)
            }
            .refreshable { await catalog.refresh(using: session) }
        }
        .safeAreaInset(edge: .bottom) {
            HStack {
                Image(systemName: "magnifyingglass")
                TextField("ابحث عن فيلم أو مسلسل", text: $searchText)
                    .textInputAutocapitalization(.never)
            }
            .padding(12)
            .background(AlEzzTheme.surface, in: Capsule())
            .padding(.horizontal)
            .padding(.bottom, 6)
        }
        .task { if catalog.movies.isEmpty { await catalog.refresh(using: session) } }
        .sheet(item: $selectedItem) { item in DetailView(item: item, isFavorite: favorites.contains(item.id), toggleFavorite: {
            if favorites.contains(item.id) { favorites.remove(item.id) } else { favorites.insert(item.id) }
        }) }
    }

    private var allItems: [CatalogItem] { catalog.movies + catalog.series + catalog.channels }
    private func filtered(_ items: [CatalogItem]) -> [CatalogItem] {
        guard !searchText.isEmpty else { return items }
        return items.filter { $0.title.localizedCaseInsensitiveContains(searchText) }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text("العز").font(.system(size: 30, weight: .black, design: .rounded)).foregroundStyle(.white)
                Text("AL EZZ TV  •  عالم من الترفيه").font(.caption2.weight(.semibold)).foregroundStyle(AlEzzTheme.muted)
            }
            Spacer()
            Button { Task { await catalog.refresh(using: session) } } label: {
                Image(systemName: "arrow.clockwise").font(.title3.bold())
                    .padding(12).background(AlEzzTheme.surface, in: Circle())
            }
            Button { session.signOut() } label: {
                Image(systemName: "rectangle.portrait.and.arrow.right").padding(12)
                    .background(AlEzzTheme.surface, in: Circle())
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 8)
        .padding(.bottom, 16)
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("تجربة مشاهدة بطابع سينمائي").font(.system(size: 24, weight: .black))
            Text("أفلام ومسلسلات وقنوات مباشرة في تطبيق واحد.")
                .foregroundStyle(AlEzzTheme.muted)
            Button { selectedTab = 1 } label: {
                Label("اكتشف المكتبة", systemImage: "play.fill")
                    .font(.headline).foregroundStyle(.white)
                    .padding(.horizontal, 18).padding(.vertical, 11)
                    .background(AlEzzTheme.red, in: Capsule())
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(22)
        .background(LinearGradient(colors: [Color(red: 0.34, green: 0.035, blue: 0.08), AlEzzTheme.surface], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 22))
        .padding(.horizontal)
    }

    private func shelf(_ title: String, items: [CatalogItem]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title).font(.title3.bold())
                Spacer()
                Text("\(items.count)").font(.caption).foregroundStyle(AlEzzTheme.muted)
            }.padding(.horizontal)
            if items.isEmpty {
                Text("لا يوجد محتوى منشور حاليًا.").font(.footnote).foregroundStyle(AlEzzTheme.muted).padding(.horizontal)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(items) { item in
                            Button { selectedItem = item } label: {
                                VStack(alignment: .leading, spacing: 7) {
                                    AsyncImage(url: item.artwork) { phase in
                                        if let image = phase.image { image.resizable().scaledToFill() }
                                        else { Rectangle().fill(AlEzzTheme.elevated).overlay(Image(systemName: "film").font(.largeTitle).foregroundStyle(AlEzzTheme.muted)) }
                                    }
                                    .frame(width: 132, height: 190)
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                                    Text(item.title).font(.subheadline.bold()).foregroundStyle(.white).lineLimit(2).frame(width: 132, alignment: .leading)
                                }
                            }.buttonStyle(.plain)
                        }
                    }.padding(.horizontal)
                }
            }
        }
    }
}

struct LoginView: View {
    @EnvironmentObject private var session: SessionStore
    @State private var username = ""
    @State private var password = ""
    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            Text("العز").font(.system(size: 54, weight: .black, design: .rounded)).foregroundStyle(.white)
            Text("AL EZZ TV").font(.caption.weight(.bold)).tracking(4).foregroundStyle(AlEzzTheme.red)
            Text("مرحباً بك من جديد").font(.title2.bold()).padding(.top, 24)
            VStack(spacing: 12) {
                TextField("اسم المستخدم", text: $username)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .textContentType(.username).padding(15)
                    .background(AlEzzTheme.surface, in: RoundedRectangle(cornerRadius: 12))
                SecureField("كلمة المرور", text: $password)
                    .textContentType(.password).padding(15)
                    .background(AlEzzTheme.surface, in: RoundedRectangle(cornerRadius: 12))
                Button {
                    Task { await session.signIn(username: username, password: password); password = "" }
                } label: {
                    HStack { if session.isBusy { ProgressView().tint(.white) }; Text("تسجيل الدخول").fontWeight(.bold) }
                        .frame(maxWidth: .infinity).padding(15)
                        .background(AlEzzTheme.red, in: RoundedRectangle(cornerRadius: 12))
                }.disabled(session.isBusy || username.isEmpty || password.isEmpty)
            }
            .padding(.top, 8)
            if let message = session.message {
                Text(message).font(.footnote).foregroundStyle(.orange).multilineTextAlignment(.center)
            }
            Spacer()
            Text("دخول آمن • حسابات العز المعتمدة").font(.caption2).foregroundStyle(AlEzzTheme.muted)
        }
        .padding(24)
        .frame(maxWidth: 480)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AlEzzTheme.background.ignoresSafeArea())
    }
}

struct DetailView: View {
    let item: CatalogItem
    let isFavorite: Bool
    let toggleFavorite: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var showPlayer = false
    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    AsyncImage(url: item.artwork) { phase in
                        if let image = phase.image { image.resizable().scaledToFill() }
                        else { Rectangle().fill(AlEzzTheme.elevated).overlay(Image(systemName: "film").font(.largeTitle)) }
                    }.frame(height: 310).clipped()
                    Text(item.title).font(.largeTitle.bold()).padding(.horizontal)
                    HStack(spacing: 12) {
                        if let year = item.release_year { Text(String(year)) }
                        if let quality = item.quality { Text(quality) }
                    }.font(.caption.bold()).foregroundStyle(AlEzzTheme.red).padding(.horizontal)
                    Text(item.description ?? "لا يتوفر وصف لهذا العمل.").foregroundStyle(AlEzzTheme.muted).padding(.horizontal)
                    HStack {
                        Button { showPlayer = true } label: {
                            Label("تشغيل", systemImage: "play.fill").frame(maxWidth: .infinity).padding(14)
                                .background(AlEzzTheme.red, in: Capsule())
                        }.disabled(item.playableURL == nil)
                        Button(action: toggleFavorite) {
                            Image(systemName: isFavorite ? "heart.fill" : "heart")
                                .padding(14).background(AlEzzTheme.surface, in: Circle())
                        }
                    }.padding(.horizontal)
                }.padding(.bottom, 28)
            }
            .background(AlEzzTheme.background)
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("إغلاق") { dismiss() } } }
            .fullScreenCover(isPresented: $showPlayer) { NativePlayerView(url: item.playableURL!, title: item.title) }
        }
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
                Image(systemName: "xmark.circle.fill").font(.largeTitle).foregroundStyle(.white)
                    .padding(18)
            }
        }
        .accessibilityLabel(title)
    }
}

struct VideoController: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = AVPlayer(url: url)
        controller.player?.play()
        controller.entersFullScreenWhenPlaybackBegins = true
        controller.exitsFullScreenWhenPlaybackEnds = true
        return controller
    }
    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {}
    static func dismantleUIViewController(_ controller: AVPlayerViewController, coordinator: ()) {
        controller.player?.pause()
        controller.player = nil
    }
}
