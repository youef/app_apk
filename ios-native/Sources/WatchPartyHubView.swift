import Foundation
import SwiftUI
import UIKit
import AVKit
import AVFAudio
import CoreLocation

struct WatchPartyHubView: View {
    @ObservedObject var session: SessionStore
    let items: [CatalogItem]
    let episodes: [CatalogEpisode]
    let seasons: [CatalogSeason]
    let seriesIDs: Set<String>
    let channelIDs: Set<String>
    var initialInviteCode: String? = nil
    @State private var selectedType = "movie"
    @State private var selectedItemID = ""
    @State private var selectedEpisodeID = ""
    @State private var roomTitle = "جلسة مشاهدة"
    @State private var inviteCode = ""
    @State private var showShareSheet = false
    @State private var shareText = ""
    @State private var roomID: String?
    @State private var activeInviteCode = ""
    @State private var createdCode: String?
    @State private var createdRoomID: String?
    @State private var createdRoomTitle: String?
    @State private var joinRequestRoomID: String?
    @State private var joinRequestCode: String?
    @State private var joinRequestStatus: String?
    @State private var joinStatusBusy = false
    @State private var error: String?
    @State private var busy = false
    @State private var isLoadingRooms = false
    @State private var myRooms: [WatchRoomSummary] = []
    @State private var selectedHubTab = "create"
    @Environment(\.dismiss) private var dismiss

    private var seriesEpisodes: [CatalogEpisode] {
        let seasonIDs = Set(seasons.filter { $0.series_id == selectedItemID }.map(\.id))
        return episodes.filter { seasonIDs.contains($0.season_id) && $0.playableURL != nil }
    }

    private var watchAccent: Color { Color(red: 0.94, green: 0.16, blue: 0.27) }
    private var watchGold: Color { Color(red: 0.93, green: 0.73, blue: 0.43) }
    private var watchSurface: Color { Color(red: 0.085, green: 0.09, blue: 0.115) }
    private var watchSelectedItem: CatalogItem? { items.first { $0.id == selectedItemID } }
    private var watchAvailableItems: [CatalogItem] {
        items.filter { item in
            switch selectedType {
            case "series": return seriesIDs.contains(item.id) && seasons.contains { $0.series_id == item.id }
            case "channel": return channelIDs.contains(item.id) && item.playableURL != nil
            default: return !seriesIDs.contains(item.id) && !channelIDs.contains(item.id) && item.playableURL != nil
            }
        }
    }
    private var watchTypeOptions: [(id: String, title: String, subtitle: String, icon: String)] {
        [
            ("movie", "أفلام", "فيلم كامل", "film"),
            ("series", "مسلسلات", "اختر حلقة", "tv"),
            ("episode", "الحلقات", "حلقة مباشرة", "play.rectangle"),
            ("channel", "بث مباشر", "قنوات مباشرة", "dot.radiowaves.left.and.right")
        ]
    }

    var body: some View {
        NavigationView {
            GeometryReader { proxy in
                ZStack {
                    Color(red: 0.035, green: 0.039, blue: 0.052).ignoresSafeArea()
                    ScrollView(showsIndicators: false) {
                        if proxy.size.width >= 900 {
                            let guideWidth = min(340, proxy.size.width * 0.30)
                            let panelWidth = min(740, max(0, proxy.size.width - guideWidth - 68))
                            HStack(alignment: .top, spacing: 20) {
                                VStack(spacing: 16) {
                                    hubHero
                                    partyGuideCard
                                }
                                .frame(width: guideWidth)

                                VStack(alignment: .trailing, spacing: 16) {
                                    hubTabBar
                                    activeHubPanel
                                    hubErrorCard
                                }
                                .frame(width: panelWidth)
                            }
                            .padding(24)
                            .frame(maxWidth: 1200)
                            .frame(maxWidth: .infinity)
                        } else {
                            VStack(spacing: 16) {
                                hubHero
                                hubTabBar
                                activeHubPanel
                                hubErrorCard
                            }
                            .padding(.horizontal, 18)
                            .padding(.vertical, 16)
                            .frame(maxWidth: 700)
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
                .environment(\.layoutDirection, .rightToLeft)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("المشاهدة الجماعية").font(.headline.weight(.bold)).foregroundColor(.white)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 13, weight: .bold))
                            .foregroundColor(.white.opacity(0.8))
                            .frame(width: 34, height: 34)
                            .background(Color.white.opacity(0.08), in: Circle())
                    }
                    .accessibilityLabel("إغلاق")
                }
            }
            .task {
                await loadMyRooms()
                if let code = initialInviteCode {
                    inviteCode = code
                    selectedHubTab = "join"
                    await joinRoom()
                }
            }
            .onChange(of: selectedItemID) { _ in
                selectedEpisodeID = ""
                createdCode = nil
                createdRoomID = nil
                createdRoomTitle = nil
            }
            .onChange(of: selectedType) { _ in
                selectedItemID = ""
                selectedEpisodeID = ""
                createdCode = nil
                createdRoomID = nil
                createdRoomTitle = nil
            }
            .fullScreenCover(item: Binding(get: { roomID.map(RoomSheetID.init) }, set: { roomID = $0?.id })) { value in
                WatchPartyRoomView(session: session, roomID: value.id, inviteCode: activeInviteCode, items: items, episodes: episodes, seasons: seasons, seriesIDs: seriesIDs, channelIDs: channelIDs)
            }
            .onChange(of: roomID) { value in if value == nil { Task { await loadMyRooms() } } }
            .sheet(isPresented: $showShareSheet) { WatchPartyShareSheet(items: [shareText]) }
        }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private var activeHubPanel: some View {
        if selectedHubTab == "create" {
            createRoomCard
        } else if selectedHubTab == "rooms" {
            myRoomsCard
        } else {
            joinRoomCard
        }
    }

    private var partyGuideCard: some View {
        VStack(alignment: .trailing, spacing: 15) {
            Label("كيف تبدأ؟", systemImage: "sparkles")
                .font(.subheadline.weight(.black))
                .foregroundColor(watchGold)
            guideStep(number: "١", title: "اختر المحتوى", detail: "حدّد فيلماً أو حلقة أو بثاً مباشراً.")
            guideStep(number: "٢", title: "أنشئ غرفتك", detail: "تُجهّز لك دعوة خاصة صالحة لمدة ٨ ساعات.")
            guideStep(number: "٣", title: "شارك الدعوة", detail: "أرسل الرابط أو الرمز لأصدقائك.")
        }
        .partyPanel(watchSurface)
    }

    private func guideStep(number: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .trailing, spacing: 3) {
                Text(title).font(.caption.weight(.bold)).foregroundColor(.white)
                Text(detail).font(.caption2).foregroundColor(.white.opacity(0.55))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Text(number).font(.caption.weight(.black))
                .foregroundColor(watchGold)
                .frame(width: 27, height: 27)
                .background(watchGold.opacity(0.12), in: Circle())
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    @ViewBuilder
    private var hubErrorCard: some View {
        if let error {
            Label(error, systemImage: "exclamationmark.triangle.fill")
                .font(.caption.weight(.medium))
                .foregroundColor(Color(red: 1, green: 0.57, blue: 0.53))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(14)
                .background(Color.red.opacity(0.09), in: RoundedRectangle(cornerRadius: 15))
                .overlay(RoundedRectangle(cornerRadius: 15).stroke(Color.red.opacity(0.18), lineWidth: 1))
                .accessibilityIdentifier("watch-party.error")
        }
    }

    private var hubHero: some View {
        VStack(alignment: .trailing, spacing: 14) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(LinearGradient(colors: [watchAccent.opacity(0.24), watchGold.opacity(0.13)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 62, height: 62)
                    Image(systemName: "person.2.wave.2.fill")
                        .font(.system(size: 25, weight: .semibold)).foregroundColor(watchGold)
                }
                Spacer()
                Label("غرف خاصة", systemImage: "lock.fill")
                    .font(.caption2.weight(.bold))
                    .foregroundColor(watchGold)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(watchGold.opacity(0.10), in: Capsule())
            }
            Text("شاهدوا معاً")
                .font(.title2.weight(.black))
                .foregroundColor(.white)
            Text("أنشئ جلسة متزامنة، اختر المحتوى، وشارك الدعوة مع أصدقائك.")
                .font(.subheadline).foregroundColor(.white.opacity(0.62))
                .multilineTextAlignment(.trailing).lineSpacing(4)
            HStack(spacing: 7) {
                heroFeature("مزامنة لحظية", icon: "dot.radiowaves.left.and.right")
                heroFeature("دردشة", icon: "bubble.left.and.bubble.right")
                heroFeature("حتى ١٢ مشاركاً", icon: "person.3")
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .background {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 25, style: .continuous)
                    .fill(LinearGradient(colors: [Color(red: 0.15, green: 0.09, blue: 0.12), Color(red: 0.075, green: 0.08, blue: 0.105)], startPoint: .topTrailing, endPoint: .bottomLeading))
                Circle().fill(watchAccent.opacity(0.12)).frame(width: 150, height: 150).blur(radius: 35).offset(x: -50, y: -65)
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 25, style: .continuous).stroke(Color.white.opacity(0.08), lineWidth: 1))
    }

    private func heroFeature(_ title: String, icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.caption2.weight(.semibold))
            .foregroundColor(.white.opacity(0.72))
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .background(Color.white.opacity(0.06), in: Capsule())
    }

    private var hubTabBar: some View {
        HStack(spacing: 8) {
            hubTab("إنشاء", icon: "plus.circle.fill", value: "create")
            hubTab("جلساتي", icon: "rectangle.stack.fill", value: "rooms")
            hubTab("انضمام", icon: "ticket.fill", value: "join")
        }
        .padding(5)
        .background(watchSurface, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).stroke(Color.white.opacity(0.07), lineWidth: 1))
    }

    private func hubTab(_ title: String, icon: String, value: String) -> some View {
        Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) { selectedHubTab = value }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: icon).font(.system(size: 14, weight: .bold))
                Text(title).font(.caption.weight(.bold)).lineLimit(1)
            }
            .foregroundColor(selectedHubTab == value ? .white : .white.opacity(0.55))
            .frame(maxWidth: .infinity).frame(height: 49)
            .background(
                selectedHubTab == value
                    ? LinearGradient(colors: [watchAccent, Color(red: 0.72, green: 0.06, blue: 0.16)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    : LinearGradient(colors: [.clear, .clear], startPoint: .top, endPoint: .bottom),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
        }
        .buttonStyle(AlezzPressStyle())
        .accessibilityIdentifier("watch-party.tab.\(value)")
    }

    private var createRoomCard: some View {
        VStack(alignment: .trailing, spacing: 18) {
            sectionHeading("إنشاء غرفة جديدة", subtitle: "جهّز جلسة المشاهدة في خطوات بسيطة", icon: "plus.rectangle.on.rectangle")
            VStack(alignment: .trailing, spacing: 9) {
                fieldCaption("اسم الجلسة", icon: "text.alignright")
                HStack(spacing: 10) {
                    Image(systemName: "pencil.line").foregroundColor(watchGold)
                    TextField("مثال: سهرة نهاية الأسبوع", text: $roomTitle)
                        .multilineTextAlignment(.trailing)
                        .foregroundColor(.white)
                        .textInputAutocapitalization(.sentences)
                        .accessibilityLabel("عنوان جلسة المشاهدة")
                        .onChange(of: roomTitle) { value in
                            if value.count > 80 { roomTitle = String(value.prefix(80)) }
                        }
                }
                .padding(.horizontal, 14).frame(height: 52)
                .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 15))
                .overlay(RoundedRectangle(cornerRadius: 15).stroke(Color.white.opacity(0.09), lineWidth: 1))
                Text("\(roomTitle.count)/80")
                    .font(.caption2.monospacedDigit())
                    .foregroundColor(.white.opacity(0.38))
            }

            VStack(alignment: .trailing, spacing: 11) {
                fieldCaption("اختر نوع المحتوى", icon: "square.grid.2x2")
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                    ForEach(watchTypeOptions, id: \.id) { option in
                        Button {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                                selectedType = option.id
                                selectedItemID = ""
                                selectedEpisodeID = ""
                            }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: option.icon)
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundColor(selectedType == option.id ? .white : watchGold)
                                    .frame(width: 36, height: 36)
                                    .background(selectedType == option.id ? Color.white.opacity(0.16) : watchGold.opacity(0.10), in: RoundedRectangle(cornerRadius: 11))
                                VStack(alignment: .trailing, spacing: 3) {
                                    Text(option.title).font(.subheadline.weight(.bold))
                                    Text(option.subtitle).font(.caption2).opacity(0.65)
                                }
                                Spacer(minLength: 0)
                                if selectedType == option.id {
                                    Image(systemName: "checkmark.circle.fill").font(.system(size: 15)).foregroundColor(.white)
                                }
                            }
                            .foregroundColor(selectedType == option.id ? .white : .white.opacity(0.78))
                            .padding(11)
                            .frame(maxWidth: .infinity, minHeight: 64)
                            .background(selectedType == option.id ? watchAccent.opacity(0.82) : Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(selectedType == option.id ? watchAccent : Color.white.opacity(0.075), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            VStack(alignment: .trailing, spacing: 10) {
                fieldCaption(selectedType == "episode" ? "اختر الحلقة" : selectedType == "series" ? "اختر المسلسل" : selectedType == "channel" ? "اختر القناة" : "اختر الفيلم", icon: "rectangle.stack")
                if selectedType == "episode" {
                    Menu {
                        ForEach(episodes.filter { $0.playableURL != nil }) { episode in
                            Button(episode.title) { selectedItemID = episode.id }
                        }
                    } label: {
                        selectionControl(title: episodes.first(where: { $0.id == selectedItemID })?.title ?? "تصفح الحلقات المتاحة", icon: "play.rectangle.fill", selected: !selectedItemID.isEmpty)
                    }
                    if !episodes.contains(where: { $0.playableURL != nil }) {
                        contentUnavailableHint("لا توجد حلقات قابلة للتشغيل حالياً.")
                    }
                } else {
                    Menu {
                        ForEach(watchAvailableItems) { item in
                            Button(item.title) { selectedItemID = item.id }
                        }
                    } label: {
                        selectionControl(title: watchSelectedItem?.title ?? "اختر من المكتبة", icon: selectedType == "channel" ? "dot.radiowaves.left.and.right" : "film", selected: watchSelectedItem != nil)
                    }
                    if watchAvailableItems.isEmpty {
                        contentUnavailableHint("لا يوجد محتوى متاح من هذا النوع حالياً.")
                    }
                }
                if selectedType == "series" && !selectedItemID.isEmpty {
                    fieldCaption("الحلقة", icon: "play.circle")
                    Menu {
                        ForEach(seriesEpisodes) { episode in
                            Button("الحلقة \(episode.number) · \(episode.title)") { selectedEpisodeID = episode.id }
                        }
                    } label: {
                        selectionControl(title: seriesEpisodes.first(where: { $0.id == selectedEpisodeID }).map { "الحلقة \($0.number) · \($0.title)" } ?? "اختر حلقة قابلة للتشغيل", icon: "play.fill", selected: !selectedEpisodeID.isEmpty)
                    }
                    if seriesEpisodes.isEmpty {
                        contentUnavailableHint("لا توجد حلقات قابلة للتشغيل لهذا المسلسل.")
                    }
                }
            }

            if let item = watchSelectedItem, selectedType != "episode" {
                HStack(spacing: 12) {
                    VStack(alignment: .trailing, spacing: 5) {
                        Text("المحتوى المحدد").font(.caption2.weight(.semibold)).foregroundColor(watchGold)
                        Text(item.title).font(.subheadline.weight(.bold)).foregroundColor(.white).lineLimit(2)
                        Text(selectedType == "channel" ? "بث مباشر" : selectedType == "series" ? "مسلسل" : "فيلم")
                            .font(.caption2).foregroundColor(.white.opacity(0.5))
                    }
                    Spacer()
                    AsyncImage(url: item.artwork) { phase in
                        if let image = phase.image { image.resizable().scaledToFill() }
                        else { ZStack { Color.white.opacity(0.06); Image(systemName: "play.rectangle.fill").foregroundColor(watchGold) } }
                    }
                    .frame(width: 76, height: 86).clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .padding(11).background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 16))
            }

            Button { Task { await createRoom() } } label: {
                HStack(spacing: 9) {
                    if busy { ProgressView().tint(.white) }
                    else { Image(systemName: "person.2.fill") }
                    Text(busy ? "جارٍ إنشاء الجلسة…" : "إنشاء الجلسة")
                    Spacer()
                    Image(systemName: "arrow.left").font(.caption.weight(.black))
                }
                .font(.subheadline.weight(.bold)).foregroundColor(.white)
                .padding(.horizontal, 17).frame(height: 54)
                .background(LinearGradient(colors: [watchAccent, Color(red: 0.72, green: 0.06, blue: 0.16)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 16))
                .shadow(color: watchAccent.opacity(0.2), radius: 12, y: 5)
            }
            .buttonStyle(.plain)
            .disabled(selectedItemID.isEmpty || busy || (selectedType == "series" && selectedEpisodeID.isEmpty) || roomTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .opacity(
                selectedItemID.isEmpty
                    || (selectedType == "series" && selectedEpisodeID.isEmpty)
                    || roomTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? 0.48 : 1
            )

            if let code = createdCode {
                VStack(alignment: .trailing, spacing: 10) {
                    Label("غرفتك جاهزة للمشاهدة", systemImage: "checkmark.seal.fill")
                        .font(.subheadline.weight(.bold)).foregroundColor(.green)
                    Text("شارك الرمز مع أصدقائك، أو ادخل إلى الغرفة الآن.")
                        .font(.caption).foregroundColor(.white.opacity(0.62))
                    Text(code).font(.title2.monospaced().weight(.black))
                        .tracking(5).foregroundColor(.white).textSelection(.enabled)
                        .frame(maxWidth: .infinity).padding(.vertical, 13)
                        .background(Color.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 13))
                    Button {
                        if let createdRoomID { roomID = createdRoomID }
                    } label: {
                        Label("الدخول إلى الغرفة", systemImage: "play.fill")
                            .font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity).frame(height: 45)
                    }
                    .buttonStyle(.borderedProminent).tint(watchAccent)
                    .disabled(createdRoomID == nil)
                    HStack(spacing: 9) {
                        Button { UIPasteboard.general.string = code } label: {
                            Label("نسخ الرمز", systemImage: "doc.on.doc")
                                .frame(maxWidth: .infinity).frame(height: 43)
                        }
                        .buttonStyle(.bordered).tint(watchGold)
                        Button {
                            shareText = "انضم إلى جلسة \(createdRoomTitle ?? roomTitle) في العز TV:\nalezz://watch-party/join?code=\(code)\nرمز الدعوة: \(code)"
                            showShareSheet = true
                        } label: {
                            Label("مشاركة", systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity).frame(height: 43)
                        }
                        .buttonStyle(.borderedProminent).tint(watchAccent)
                    }
                }
                .padding(14).background(Color.green.opacity(0.075), in: RoundedRectangle(cornerRadius: 17))
            }
        }
        .partyPanel(watchSurface)
    }

    private var myRoomsCard: some View {
        VStack(alignment: .trailing, spacing: 14) {
            HStack {
                Button { Task { await loadMyRooms() } } label: {
                    Image(systemName: "arrow.clockwise").font(.system(size: 14, weight: .bold))
                        .foregroundColor(watchGold).frame(width: 36, height: 36)
                        .background(watchGold.opacity(0.10), in: Circle())
                }
                .disabled(isLoadingRooms)
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text("جلساتي").font(.headline.weight(.black)).foregroundColor(.white)
                    Text("\(myRooms.count) جلسة نشطة").font(.caption2).foregroundColor(.white.opacity(0.48))
                }
                Image(systemName: "rectangle.stack.fill").foregroundColor(watchGold).font(.title3)
            }
            if isLoadingRooms && myRooms.isEmpty {
                ProgressView("جارٍ تحميل جلساتك…")
                    .font(.caption)
                    .tint(watchGold)
                    .foregroundColor(.white.opacity(0.62))
                    .frame(maxWidth: .infinity).padding(.vertical, 28)
            } else if myRooms.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "play.rectangle.on.rectangle").font(.system(size: 30)).foregroundColor(watchGold.opacity(0.8))
                    Text("لا توجد جلسات نشطة").font(.subheadline.weight(.bold)).foregroundColor(.white)
                    Text("عند إنشاء جلسة أو الانضمام إلى غرفة ستظهر هنا لتتمكن من العودة إليها.")
                        .font(.caption).foregroundColor(.white.opacity(0.52)).multilineTextAlignment(.center)
                    Button {
                        selectedHubTab = "create"
                    } label: {
                        Label("إنشاء جلسة", systemImage: "plus")
                            .font(.caption.weight(.bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 14).padding(.vertical, 9)
                            .background(watchAccent, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 22)
            } else {
                ForEach(myRooms) { saved in
                    HStack(spacing: 12) {
                        VStack(alignment: .trailing, spacing: 7) {
                            HStack(spacing: 6) {
                                Text(saved.title).font(.subheadline.weight(.bold)).foregroundColor(.white).lineLimit(1)
                                Circle().fill(Color.green).frame(width: 7, height: 7)
                            }
                            Text(saved.item_title).font(.caption).foregroundColor(.white.opacity(0.68)).lineLimit(1)
                            HStack(spacing: 10) {
                                Label("\(saved.member_count) مشاهد", systemImage: "person.2")
                                Label("مفتوحة", systemImage: "dot.radiowaves.left.and.right")
                            }
                            .font(.caption2).foregroundColor(.green.opacity(0.9))
                        }
                        Spacer(minLength: 3)
                        if saved.is_host {
                            Button { Task { await shareInvite(for: saved) } } label: {
                                Image(systemName: "square.and.arrow.up").font(.system(size: 14, weight: .bold))
                                    .foregroundColor(watchGold).frame(width: 39, height: 39)
                                    .background(watchGold.opacity(0.10), in: Circle())
                            }
                            .accessibilityLabel("مشاركة رابط الجلسة")
                        }
                        Button { Task { await resume(saved) } } label: {
                            HStack(spacing: 6) {
                                Text("عودة").font(.caption.weight(.bold))
                                Image(systemName: "arrow.uturn.backward").font(.caption.weight(.bold))
                            }
                            .foregroundColor(.white).padding(.horizontal, 14).frame(height: 39)
                            .background(watchAccent, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(13).background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 17))
                    .overlay(RoundedRectangle(cornerRadius: 17).stroke(Color.white.opacity(0.06), lineWidth: 1))
                }
            }
        }
        .partyPanel(watchSurface)
    }

    private var joinRoomCard: some View {
        VStack(alignment: .trailing, spacing: 13) {
            sectionHeading("لديك رمز دعوة؟", subtitle: "أدخل الرمز للانضمام إلى جلسة قائمة", icon: "ticket")
            HStack(spacing: 10) {
                Image(systemName: "number").foregroundColor(watchGold)
                TextField("أدخل رمز الجلسة", text: $inviteCode)
                    .font(.system(.body, design: .rounded).weight(.semibold))
                    .textInputAutocapitalization(.characters).autocorrectionDisabled()
                    .accessibilityLabel("رمز جلسة المشاهدة")
                    .multilineTextAlignment(.trailing).foregroundColor(.white)
                    .onChange(of: inviteCode) { value in
                        inviteCode = String(value.uppercased().filter { $0.isLetter || $0.isNumber }.prefix(12))
                        joinRequestRoomID = nil
                        joinRequestCode = nil
                        joinRequestStatus = nil
                    }
                if !inviteCode.isEmpty {
                    Button { inviteCode = "" } label: { Image(systemName: "xmark.circle.fill").foregroundColor(.white.opacity(0.35)) }
                }
                Button {
                    pasteInviteCode()
                } label: {
                    Text("لصق").font(.caption.weight(.bold)).foregroundColor(watchGold)
                }
                .accessibilityLabel("لصق رمز الدعوة")
            }
            .padding(.horizontal, 14).frame(height: 52)
            .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 15))
            .overlay(RoundedRectangle(cornerRadius: 15).stroke(Color.white.opacity(0.09), lineWidth: 1))
            Button { Task { await joinRoom() } } label: {
                HStack(spacing: 8) {
                    if busy { ProgressView().tint(.white) } else { Image(systemName: "arrow.right.to.line") }
                    Text(busy ? "جارٍ الانضمام…" : "الانضمام إلى الجلسة")
                }
                .font(.subheadline.weight(.bold)).foregroundColor(.white)
                .frame(maxWidth: .infinity).frame(height: 50)
                .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 15))
                .overlay(RoundedRectangle(cornerRadius: 15).stroke(Color.white.opacity(0.08), lineWidth: 1))
            }
            .buttonStyle(.plain).disabled(inviteCode.count < 6 || busy)
            .opacity(inviteCode.count < 6 ? 0.45 : 1)
            if let joinRequestStatus, joinRequestRoomID != nil {
                VStack(alignment: .trailing, spacing: 9) {
                    Label(joinRequestStatus == "pending" ? "طلبك بانتظار موافقة المضيف" : joinRequestStatus == "rejected" ? "لم تتم الموافقة على طلب الانضمام" : "تعذّر العثور على طلب الانضمام", systemImage: joinRequestStatus == "pending" ? "clock" : "info.circle")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(joinRequestStatus == "pending" ? watchGold : .white.opacity(0.7))
                    if joinRequestStatus == "pending" {
                        Button {
                            Task { await checkJoinRequest() }
                        } label: {
                            HStack(spacing: 7) {
                                if joinStatusBusy { ProgressView().tint(.white) }
                                Text(joinStatusBusy ? "جارٍ التحقق…" : "تحقق من حالة الطلب")
                            }
                            .font(.caption.weight(.bold))
                            .frame(maxWidth: .infinity).frame(height: 40)
                        }
                        .buttonStyle(.bordered)
                        .tint(watchGold)
                        .disabled(joinStatusBusy)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(12)
                .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 14))
            }
        }
        .partyPanel(watchSurface)
    }

    private func sectionHeading(_ title: String, subtitle: String, icon: String) -> some View {
        HStack(spacing: 11) {
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                Text(title).font(.headline.weight(.black)).foregroundColor(.white)
                Text(subtitle).font(.caption).foregroundColor(.white.opacity(0.48))
            }
            Image(systemName: icon).font(.system(size: 17, weight: .semibold)).foregroundColor(watchGold)
                .frame(width: 42, height: 42).background(watchGold.opacity(0.10), in: RoundedRectangle(cornerRadius: 13))
        }
    }

    private func fieldCaption(_ title: String, icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.caption.weight(.semibold)).foregroundColor(.white.opacity(0.65))
            .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func contentUnavailableHint(_ message: String) -> some View {
        Label(message, systemImage: "info.circle")
            .font(.caption2)
            .foregroundColor(.white.opacity(0.5))
            .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func selectionControl(title: String, icon: String, selected: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold)).foregroundColor(watchGold)
            Spacer()
            Text(title).font(.subheadline.weight(selected ? .semibold : .regular))
                .foregroundColor(selected ? .white : .white.opacity(0.42)).lineLimit(1)
            Image(systemName: icon).foregroundColor(watchGold).frame(width: 30)
        }
        .padding(.horizontal, 14).frame(height: 52)
        .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 15))
        .overlay(RoundedRectangle(cornerRadius: 15).stroke(selected ? watchGold.opacity(0.32) : Color.white.opacity(0.09), lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 15))
    }

    private func createRoom() async {
        error = nil
        let title = roomTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            error = "أدخل اسماً للجلسة."
            return
        }
        guard !selectedItemID.isEmpty else {
            error = "اختر المحتوى الذي ستشاهدونه."
            return
        }
        busy = true; defer { busy = false }
        do {
            let token = try await session.validAccessToken()
            let episodeID = selectedType == "series" ? selectedEpisodeID : selectedItemID
            let selectedEpisode = (selectedType == "series" || selectedType == "episode") ? episodes.first(where: { $0.id == episodeID }) : nil
            let selectedItem = items.first(where: { $0.id == selectedItemID })
            guard let contentTitle = selectedEpisode?.title ?? selectedItem?.title else {
                error = "تعذّر العثور على المحتوى المحدد. اختره مرة أخرى."
                return
            }
            let contentID = selectedEpisode?.id ?? selectedItemID
            let contentType = selectedEpisode == nil ? selectedType : "episode"
            guard contentType != "series" else {
                error = "اختر حلقة من المسلسل أولاً."
                return
            }
            let created = try await Backend.shared.createWatchRoom(title: title, itemType: contentType, itemID: contentID, itemTitle: contentTitle, accessToken: token)
            createdCode = created.invite_code
            createdRoomID = created.room_id
            createdRoomTitle = title
            activeInviteCode = created.invite_code
            await loadMyRooms()
        } catch { self.error = error.localizedDescription }
    }

    private func pasteInviteCode() {
        guard let pastedValue = UIPasteboard.general.string else { return }
        let code = URLComponents(string: pastedValue)?
            .queryItems?
            .first(where: { $0.name == "code" })?
            .value ?? pastedValue
        inviteCode = code
    }

    private func joinRoom() async {
        error = nil
        let code = inviteCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard code.count >= 6 else {
            error = "أدخل رمز دعوة صالحاً للانضمام."
            return
        }
        busy = true; defer { busy = false }
        do {
            let token = try await session.validAccessToken()
            let result = try await Backend.shared.requestWatchRoomJoin(code: code, accessToken: token)
            activeInviteCode = code
            if result.status == "pending" {
                joinRequestRoomID = result.room_id
                joinRequestCode = code
                joinRequestStatus = "pending"
            } else if result.status == "joined" || result.status == "member" {
                roomID = result.room_id
                await loadMyRooms()
            } else {
                error = "تعذّر إتمام طلب الانضمام."
            }
        }
        catch { self.error = error.localizedDescription }
    }

    private func checkJoinRequest() async {
        guard let requestRoomID = joinRequestRoomID else { return }
        joinStatusBusy = true
        defer { joinStatusBusy = false }
        do {
            let token = try await session.validAccessToken()
            let status = try await Backend.shared.watchRoomJoinRequestStatus(roomID: requestRoomID, accessToken: token)
            joinRequestStatus = status
            if status == "approved" {
                activeInviteCode = joinRequestCode ?? inviteCode
                roomID = requestRoomID
                joinRequestRoomID = nil
                joinRequestCode = nil
                joinRequestStatus = nil
                await loadMyRooms()
            } else if status == "not_found" {
                error = "لم يعد طلب الانضمام متاحاً."
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
    private func roomHasExpired(_ raw: String) -> Bool {
        let precise = ISO8601DateFormatter()
        precise.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = precise.date(from: raw) ?? ISO8601DateFormatter().date(from: raw)
        return date.map { $0 <= Date() } ?? true
    }
    private func loadMyRooms() async {
        error = nil
        isLoadingRooms = true
        defer { isLoadingRooms = false }
        do {
            let token = try await session.validAccessToken()
            myRooms = try await Backend.shared.myWatchRooms(accessToken: token)
                .filter { $0.status == "active" && !roomHasExpired($0.expires_at) }
        } catch { self.error = error.localizedDescription }
    }
    private func resume(_ saved: WatchRoomSummary) async {
        error = nil
        busy = true; defer { busy = false }
        do {
            let token = try await session.validAccessToken()
            try await Backend.shared.resumeWatchRoom(id: saved.id, deviceID: Backend.shared.watchPartyDeviceID(), accessToken: token)
            activeInviteCode = ""
            roomID = saved.id
            await loadMyRooms()
        } catch { self.error = error.localizedDescription }
    }
    private func shareInvite(for saved: WatchRoomSummary) async {
        error = nil
        do {
            let token = try await session.validAccessToken()
            let code = try await Backend.shared.issueWatchRoomInvite(id: saved.id, accessToken: token)
            let link = "alezz://watch-party/join?code=\(code)"
            shareText = "انضم إلى جلسة \(saved.title) في العز TV:\n\(link)\nرمز الدعوة الاحتياطي: \(code)"
            showShareSheet = true
            activeInviteCode = code
        } catch { self.error = error.localizedDescription }
    }
}
