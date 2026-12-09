import Foundation
import SwiftUI
import UIKit
import AVKit


struct ViewerProfileRecord: Decodable, Identifiable {
    let id: String
    let owner_user_id: String
    let display_name: String
    let avatar_key: String
    let is_kids: Bool
}
struct WatchRoomRecord: Decodable, Identifiable {
    let id: String
    let host_user_id: String
    let title: String
    let item_type: String
    let item_id: String
    let item_title: String
    let playback_position_ms: Int64
    let is_playing: Bool
    let playback_rate: Double
    let state_version: Int64
    let status: String
    let expires_at: String
}
struct WatchRoomMessage: Decodable, Identifiable {
    let id: String
    let room_id: String
    let sender_user_id: String
    let body: String
    let created_at: String
}
struct CreatedWatchRoom: Decodable {
    let room_id: String
    let invite_code: String
}

extension Backend {
    func recordPlaybackIssue(userID: String, itemType: String, itemID: String, errorCode: String, errorMessage: String, positionMS: Int64, accessToken: String) async throws {
        let payload: [String: Any] = [
            "user_id": userID, "item_type": itemType, "item_id": itemID,
            "error_code": errorCode, "error_message": errorMessage,
            "player_engine": "AVPlayer", "platform": "ios",
            "device_model": UIDevice.current.model,
            "app_version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown",
            "playback_position_ms": max(0, positionMS)
        ]
        let body = try JSONSerialization.data(withJSONObject: payload)
        _ = try await request(path: "rest/v1/aseel_playback_reports", method: "POST", token: accessToken, body: body, extraHeaders: ["Prefer":"return=minimal"])
    }
    func recordWatchProgress(itemType: String, itemID: String, episodeID: String?, profileID: String?, positionMS: Int64, durationMS: Int64, completed: Bool, accessToken: String) async throws {
        let payload: [String: Any] = [
            "p_item_type": itemType, "p_item_id": itemID,
            "p_episode_id": episodeID as Any? ?? NSNull(),
            "p_profile_id": profileID as Any? ?? NSNull(),
            "p_position_ms": max(0, positionMS), "p_duration_ms": max(0, durationMS),
            "p_completed": completed
        ]
        let body = try JSONSerialization.data(withJSONObject: payload)
        _ = try await request(path: "rest/v1/rpc/aseel_record_watch_progress", method: "POST", token: accessToken, body: body)
    }
    func recordWatchStart(userID: String, profileID: String?, itemType: String, itemID: String, durationMS: Int64, accessToken: String) async throws {
        var payload: [String: Any] = ["user_id": userID, "item_type": itemType, "item_id": itemID,
                                      "position_ms": 0, "duration_ms": max(0, durationMS),
                                      "completed": false, "device_type": "ios"]
        if let profileID, !profileID.isEmpty { payload["profile_id"] = profileID }
        let body = try JSONSerialization.data(withJSONObject: payload)
        _ = try await request(path: "rest/v1/aseel_watch_history", method: "POST", token: accessToken, body: body, extraHeaders: ["Prefer":"return=minimal"])
    }
    func viewerProfiles(accessToken: String) async throws -> [ViewerProfileRecord] {
        let data = try await request(path: "rest/v1/aseel_profiles?select=id,owner_user_id,display_name,avatar_key,is_kids&order=created_at.asc", token: accessToken)
        return try JSONDecoder().decode([ViewerProfileRecord].self, from: data)
    }
    func createViewerProfile(name: String, kids: Bool, ownerUserID: String, accessToken: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["owner_user_id": ownerUserID, "display_name": name, "is_kids": kids])
        _ = try await request(path: "rest/v1/aseel_profiles", method: "POST", token: accessToken, body: body, extraHeaders: ["Prefer":"return=minimal"])
    }
    func deleteViewerProfile(id: String, accessToken: String) async throws {
        _ = try await request(path: "rest/v1/aseel_profiles?id=eq.\(id)", method: "DELETE", token: accessToken)
    }
    func createWatchRoom(title: String, itemType: String, itemID: String, itemTitle: String, accessToken: String) async throws -> CreatedWatchRoom {
        let body = try JSONSerialization.data(withJSONObject: ["p_title":title,"p_item_type":itemType,"p_item_id":itemID,"p_item_title":itemTitle])
        let data = try await request(path: "rest/v1/rpc/aseel_create_watch_room", method: "POST", token: accessToken, body: body)
        guard let created = try JSONDecoder().decode([CreatedWatchRoom].self, from: data).first else { throw BackendError.badResponse }
        return created
    }
    func joinWatchRoom(code: String, accessToken: String) async throws -> String {
        let body = try JSONSerialization.data(withJSONObject: ["p_invite_code":code])
        let data = try await request(path: "rest/v1/rpc/aseel_join_watch_room", method: "POST", token: accessToken, body: body)
        if let value = try? JSONDecoder().decode(String.self, from: data) { return value }
        throw BackendError.badResponse
    }
    func watchRoom(id: String, accessToken: String) async throws -> WatchRoomRecord {
        let data = try await request(path: "rest/v1/aseel_watch_rooms?id=eq.\(id)&select=id,host_user_id,title,item_type,item_id,item_title,playback_position_ms,is_playing,playback_rate,state_version,status,expires_at&limit=1", token: accessToken)
        guard let room = try JSONDecoder().decode([WatchRoomRecord].self, from: data).first else { throw BackendError.server("الغرفة غير متاحة.") }
        return room
    }
    func watchRoomMessages(id: String, accessToken: String) async throws -> [WatchRoomMessage] {
        let data = try await request(path: "rest/v1/aseel_watch_room_messages?room_id=eq.\(id)&select=id,room_id,sender_user_id,body,created_at&order=created_at.asc&limit=100", token: accessToken)
        return try JSONDecoder().decode([WatchRoomMessage].self, from: data)
    }
    func sendWatchRoomMessage(roomID: String, userID: String, body: String, accessToken: String) async throws {
        let payload = try JSONSerialization.data(withJSONObject: ["room_id":roomID,"sender_user_id":userID,"body":body])
        _ = try await request(path: "rest/v1/aseel_watch_room_messages", method: "POST", token: accessToken, body: payload, extraHeaders: ["Prefer":"return=minimal"])
    }
    func updateWatchRoom(roomID: String, positionMS: Int64, playing: Bool, rate: Double, accessToken: String) async throws {
        let payload = try JSONSerialization.data(withJSONObject: ["p_room_id":roomID,"p_position_ms":positionMS,"p_is_playing":playing,"p_playback_rate":rate])
        _ = try await request(path: "rest/v1/rpc/aseel_update_watch_room_state", method: "POST", token: accessToken, body: payload)
    }
}

struct ViewerProfilesView: View {
    @ObservedObject var session: SessionStore
    var requiresSelection: Bool = false
    var onSelected: (() -> Void)? = nil
    @AppStorage("alezz_active_profile_id") private var activeProfileID = ""
    @State private var profiles: [ViewerProfileRecord] = []
    @State private var name = ""
    @State private var kids = false
    @State private var error: String?
    @State private var loading = false
    private let profileLimit = 4

    var body: some View {
        NavigationView {
            VStack(spacing: 16) {
                Text(requiresSelection ? "من سيشاهد اليوم؟ اختر ملفاً أو أنشئ ملفاً جديداً" : "يمكنك إنشاء حتى ٤ ملفات شخصية للحساب")
                    .font(.subheadline).foregroundColor(.secondary).multilineTextAlignment(.center)
                if profiles.count < profileLimit {
                    HStack {
                        TextField("اسم الملف الشخصي", text: $name).textFieldStyle(.roundedBorder)
                        Button("إضافة") { Task { await addProfile() } }
                            .buttonStyle(.borderedProminent)
                            .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || loading)
                    }
                    Toggle("ملف أطفال", isOn: $kids).tint(.red)
                } else {
                    Label("وصلت إلى الحد الأقصى: ٤ ملفات شخصية", systemImage: "person.3.fill")
                        .font(.footnote).foregroundColor(.secondary)
                }
                if let error { Text(error).font(.caption).foregroundColor(.red) }
                List {
                    ForEach(profiles) { profile in
                        HStack {
                            Image(systemName: profile.is_kids ? "figure.and.child.holdinghands" : "person.crop.circle.fill").font(.title2).foregroundColor(.orange)
                            VStack(alignment: .leading) {
                                Text(profile.display_name).fontWeight(.semibold)
                                Text(profile.is_kids ? "ملف أطفال" : "ملف عادي").font(.caption).foregroundColor(.secondary)
                            }
                            Spacer()
                            if activeProfileID == profile.id { Image(systemName: "checkmark.circle.fill").foregroundColor(.green) }
                            Button("اختيار") {
                                activeProfileID = profile.id
                                onSelected?()
                            }.buttonStyle(.bordered)
                            if !requiresSelection {
                                Button(role: .destructive) { Task { await remove(profile) } } label: { Image(systemName: "trash") }
                            }
                        }
                    }
                }
                Text("سجل المشاهدة والمفضلة واستكمال المشاهدة مرتبطة بالملف الشخصي الحالي.")
                    .font(.footnote).foregroundColor(.secondary)
            }
            .padding()
            .navigationTitle("الملفات الشخصية")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("إغلاق") { dismiss() }
                        .opacity(requiresSelection ? 0 : 1)
                        .disabled(requiresSelection)
                }
            }
            .task { await load() }
        }
    }
    @Environment(\.dismiss) private var dismiss
    private func load() async {
        do {
            let token = try await session.validAccessToken()
            profiles = try await Backend.shared.viewerProfiles(accessToken: token)
        } catch { self.error = error.localizedDescription }
    }
    private func addProfile() async {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty, profiles.count < profileLimit else { return }
        loading = true; defer { loading = false }
        do {
            let token = try await session.validAccessToken()
            try await Backend.shared.createViewerProfile(name: cleanName, kids: kids, ownerUserID: session.currentUserID, accessToken: token)
            name = ""
            await load()
            if let created = profiles.last {
                activeProfileID = created.id
                onSelected?()
            }
        } catch { self.error = error.localizedDescription }
    }
    private func remove(_ profile: ViewerProfileRecord) async {
        do {
            let token = try await session.validAccessToken()
            try await Backend.shared.deleteViewerProfile(id: profile.id, accessToken: token)
            if activeProfileID == profile.id { activeProfileID = "" }
            await load()
        } catch { self.error = error.localizedDescription }
    }
}

struct WatchPartyHubView: View {
    @ObservedObject var session: SessionStore
    let items: [CatalogItem]
    let episodes: [CatalogEpisode]
    let seasons: [CatalogSeason]
    let seriesIDs: Set<String>
    let channelIDs: Set<String>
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
    @State private var error: String?
    @State private var busy = false
    @Environment(\.dismiss) private var dismiss

    private var seriesEpisodes: [CatalogEpisode] {
        let seasonIDs = Set(seasons.filter { $0.series_id == selectedItemID }.map(\.id))
        return episodes.filter { seasonIDs.contains($0.season_id) && $0.playableURL != nil }
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 18) {
                Text("تابعوا المشاهدة على أكثر من جهاز باستخدام الحساب المشترك نفسه. سجّل الدخول بنفس الحساب على الجهاز الآخر ثم أدخل رمز الجلسة؛ لا حاجة لإنشاء حساب جديد.")
                    .font(.subheadline).foregroundColor(.secondary).multilineTextAlignment(.leading)
                VStack(alignment: .leading, spacing: 10) {
                    Text("أنشئ غرفة خاصة").font(.headline)
                    TextField("اسم الجلسة", text: $roomTitle).textFieldStyle(.roundedBorder)
                    Picker("نوع المحتوى", selection: $selectedType) {
                        Text("فيلم").tag("movie")
                        Text("مسلسل").tag("series")
                        Text("حلقة من مسلسل").tag("episode")
                        Text("بث مباشر").tag("channel")
                    }.pickerStyle(.segmented)
                    Picker("اختر المحتوى", selection: $selectedItemID) {
                        Text("اختر المحتوى").tag("")
                        if selectedType == "episode" {
                            ForEach(episodes.filter { $0.playableURL != nil }) { episode in Text(episode.title).tag(episode.id) }
                        } else {
                            ForEach(items.filter { item in
                                switch selectedType {
                                case "series": return seriesIDs.contains(item.id) && !seasons.filter { $0.series_id == item.id }.isEmpty
                                case "channel": return channelIDs.contains(item.id) && item.playableURL != nil
                                default: return !seriesIDs.contains(item.id) && !channelIDs.contains(item.id) && item.playableURL != nil
                                }
                            }) { item in Text(item.title).tag(item.id) }
                        }
                    }.pickerStyle(.menu)
                    if selectedType == "series" && !selectedItemID.isEmpty {
                        Picker("اختر الحلقة", selection: $selectedEpisodeID) {
                            Text("اختر حلقة قابلة للتشغيل").tag("")
                            ForEach(seriesEpisodes) { episode in Text(episode.title).tag(episode.id) }
                        }.pickerStyle(.menu)
                    }
                    Button { Task { await createRoom() } } label: { Label("إنشاء جلسة ومشاركة الرمز", systemImage: "person.3.fill").frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent).disabled(selectedItemID.isEmpty || busy || (selectedType == "series" && selectedEpisodeID.isEmpty))
                    if let code = createdCode {
                        Text("رمز الدعوة: \(code)").font(.title2.bold()).textSelection(.enabled)
                        HStack {
                            Button("نسخ الرمز") { UIPasteboard.general.string = code }
                            Button("مشاركة الدعوة") {
                                shareText = "لمتابعة \(roomTitle) على جهاز آخر: افتح العز TV وسجّل الدخول بنفس الحساب المشترك، ثم افتح المتابعة الجماعية وأدخل رمز الجلسة: \(code). لا تحتاج إلى حساب جديد."
                                showShareSheet = true
                            }.buttonStyle(.borderedProminent)
                        }
                    }
                }
                Divider()
                VStack(alignment: .leading, spacing: 10) {
                    Text("افتح الجلسة على جهاز آخر").font(.headline)
                    Text("على الجهاز الآخر افتح العز TV وسجّل الدخول بنفس بيانات الحساب المشترك، ثم أدخل الرمز أدناه. لا يلزم حساب أو اشتراك منفصل.")
                        .font(.footnote).foregroundColor(.secondary)
                    TextField("أدخل رمز الجلسة", text: $inviteCode).textInputAutocapitalization(.characters).autocorrectionDisabled().textFieldStyle(.roundedBorder)
                    Button("انضمام") { Task { await joinRoom() } }.buttonStyle(.bordered).disabled(inviteCode.count < 6 || busy)
                }
                if let error { Text(error).font(.caption).foregroundColor(.red) }
                Spacer()
            }
            .padding()
            .navigationTitle("المتابعة الجماعية")
            .onChange(of: selectedItemID) { _ in selectedEpisodeID = "" }
            .onChange(of: selectedType) { _ in selectedItemID = ""; selectedEpisodeID = "" }
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("إغلاق") { dismiss() } } }
            .sheet(item: Binding(get: { roomID.map(RoomSheetID.init) }, set: { roomID = $0?.id })) { value in WatchPartyRoomView(session: session, roomID: value.id, inviteCode: activeInviteCode, items: items, episodes: episodes) }
            .sheet(isPresented: $showShareSheet) { WatchPartyShareSheet(items: [shareText]) }
        }
    }
    private func createRoom() async {
        busy = true; defer { busy = false }
        guard !selectedItemID.isEmpty else { return }
        do {
            let token = try await session.validAccessToken()
            let episodeID = selectedType == "series" ? selectedEpisodeID : selectedItemID
            let selectedEpisode = (selectedType == "series" || selectedType == "episode") ? episodes.first(where: { $0.id == episodeID }) : nil
            let selectedItem = items.first(where: { $0.id == selectedItemID })
            guard let contentTitle = selectedEpisode?.title ?? selectedItem?.title else { return }
            let contentID = selectedEpisode?.id ?? selectedItemID
            let contentType = selectedEpisode == nil ? selectedType : "episode"
            guard contentType != "series" else { self.error = "اختر حلقة من المسلسل أولاً."; return }
            let created = try await Backend.shared.createWatchRoom(title: roomTitle, itemType: contentType, itemID: contentID, itemTitle: contentTitle, accessToken: token)
            createdCode = created.invite_code; activeInviteCode = created.invite_code; roomID = created.room_id
        } catch { self.error = error.localizedDescription }
    }
    private func joinRoom() async {
        busy = true; defer { busy = false }
        do { let token = try await session.validAccessToken(); let code = inviteCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(); roomID = try await Backend.shared.joinWatchRoom(code: code, accessToken: token); activeInviteCode = code }
        catch { self.error = error.localizedDescription }
    }
}
private struct RoomSheetID: Identifiable { let id: String; init(_ id: String) { self.id = id } }

struct WatchPartyRoomView: View {
    @ObservedObject var session: SessionStore
    let roomID: String
    let inviteCode: String
    let items: [CatalogItem]
    let episodes: [CatalogEpisode]
    @State private var player: AVPlayer?
    @State private var room: WatchRoomRecord?
    @State private var messages: [WatchRoomMessage] = []
    @State private var draft = ""
    @State private var error: String?
    @State private var busy = false
    @State private var polling = true
    @State private var lastRoomVersion: Int64 = -1

    private var isHost: Bool { room?.host_user_id == session.currentUserID }

    var body: some View {
        VStack(spacing: 0) {
            if let room {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(room.title).font(.headline).lineLimit(1)
                            Text(room.item_title).font(.subheadline).foregroundColor(.secondary).lineLimit(1)
                        }
                        Spacer()
                        HStack(spacing: 5) {
                            Circle().fill(room.is_playing ? Color.green : Color.orange).frame(width: 7, height: 7)
                            Text(room.is_playing ? "مباشر" : "متوقف").font(.caption.bold())
                        }
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Color.secondary.opacity(0.12))
                        .clipShape(Capsule())
                    }
                    if let player {
                        VideoPlayer(player: player)
                            .aspectRatio(16 / 9, contentMode: .fit)
                            .frame(maxWidth: .infinity)
                            .background(Color.black)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                    } else {
                        ZStack {
                            RoundedRectangle(cornerRadius: 14).fill(Color.black)
                            VStack(spacing: 8) {
                                ProgressView().tint(.white)
                                Text("جارٍ تجهيز المشاهدة…").font(.caption).foregroundColor(.white.opacity(0.8))
                            }
                        }
                        .aspectRatio(16 / 9, contentMode: .fit)
                    }
                    HStack(spacing: 8) {
                        Image(systemName: "person.2.fill").foregroundColor(Color.red)
                        Text(isHost ? "أنت مضيف الجلسة" : "متصل بالجلسة").font(.caption.weight(.semibold))
                        Spacer()
                        if !inviteCode.isEmpty {
                            Text("الرمز: \(inviteCode)").font(.caption.monospaced().weight(.bold))
                            Button {
                                UIPasteboard.general.string = inviteCode
                            } label: {
                                Image(systemName: "doc.on.doc")
                            }
                            .accessibilityLabel("نسخ رمز الجلسة")
                        }
                    }
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 2)
                }
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 10)
            } else {
                ProgressView("جارٍ الاتصال بالغرفة…").frame(maxWidth: .infinity).padding()
            }

            Divider()

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("دردشة المجموعة").font(.headline)
                    Text("\(messages.count) رسالة").font(.caption2).foregroundColor(.secondary)
                }
                Spacer()
                Label("متزامنة", systemImage: "arrow.triangle.2.circlepath")
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(.green)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        if messages.isEmpty {
                            VStack(spacing: 8) {
                                Image(systemName: "bubble.left.and.bubble.right")
                                    .font(.title2).foregroundColor(.secondary)
                                Text("ابدأوا الحديث أثناء المشاهدة")
                                    .font(.subheadline).foregroundColor(.secondary)
                            }
                            .frame(maxWidth: .infinity).padding(.top, 28)
                        }
                        ForEach(messages) { message in
                            let mine = message.sender_user_id == session.currentUserID
                            HStack {
                                if mine { Spacer(minLength: 42) }
                                VStack(alignment: mine ? .trailing : .leading, spacing: 3) {
                                    Text(mine ? "أنت" : "مشارك")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundColor(.secondary)
                                    Text(message.body)
                                        .font(.subheadline)
                                        .foregroundColor(mine ? .white : Color.primary)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 9)
                                        .background(mine ? Cinema.red : Color.secondary.opacity(0.13))
                                        .clipShape(RoundedRectangle(cornerRadius: 15))
                                }
                                if !mine { Spacer(minLength: 42) }
                            }
                            .id(message.id)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
                .onChange(of: messages.count) { _ in
                    if let last = messages.last { withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(last.id, anchor: .bottom) } }
                }
            }

            if let error {
                Text(error).font(.caption).foregroundColor(.red).padding(.horizontal, 14)
            }

            HStack(spacing: 10) {
                TextField("اكتب رسالة للمجموعة…", text: $draft)
                    .textFieldStyle(.roundedBorder)
                    .submitLabel(.send)
                    .onSubmit { Task { await send() } }
                Button { Task { await send() } } label: {
                    Image(systemName: "paperplane.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 42, height: 42)
                        .background(Cinema.red, in: Circle())
                }
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || busy)
                .opacity(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || busy ? 0.5 : 1)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color(UIColor.secondarySystemBackground))
        }
        .background(Color(UIColor.systemBackground))
        .task {
            while !Task.isCancelled && polling {
                await refresh()
                try? await Task.sleep(nanoseconds: 1_500_000_000)
            }
        }
        .onDisappear {
            polling = false
            player?.pause()
        }
        .preferredColorScheme(.dark)
    }

    private func playableURL(for room: WatchRoomRecord) -> URL? {
        if room.item_type == "episode" {
            return episodes.first(where: { $0.id == room.item_id })?.playableURL
        }
        return items.first(where: { $0.id == room.item_id })?.playableURL
    }

    private func refresh() async {
        do {
            let token = try await session.validAccessToken()
            async let fetchedRoom = Backend.shared.watchRoom(id: roomID, accessToken: token)
            async let fetchedMessages = Backend.shared.watchRoomMessages(id: roomID, accessToken: token)
            let latestRoom = try await fetchedRoom
            let latestMessages = try await fetchedMessages
            room = latestRoom
            messages = latestMessages

            if player == nil, let url = playableURL(for: latestRoom) {
                let newPlayer = AVPlayer(url: url)
                player = newPlayer
                lastRoomVersion = latestRoom.state_version
                if latestRoom.is_playing { newPlayer.play() }
            }

            guard let player else { return }
            if latestRoom.host_user_id == session.currentUserID {
                let position = player.currentTime().seconds
                if position.isFinite {
                    try await Backend.shared.updateWatchRoom(
                        roomID: roomID,
                        positionMS: Int64(max(0, position) * 1000),
                        playing: player.timeControlStatus == .playing,
                        rate: 1.0,
                        accessToken: token
                    )
                }
            } else if latestRoom.state_version != lastRoomVersion {
                lastRoomVersion = latestRoom.state_version
                let target = Double(latestRoom.playback_position_ms) / 1000.0
                let current = player.currentTime().seconds
                if !current.isFinite || abs(current - target) > 2 {
                    await player.seek(to: CMTime(seconds: target, preferredTimescale: 600))
                }
                if latestRoom.is_playing { player.play() } else { player.pause() }
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func send() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        busy = true
        defer { busy = false }
        do {
            let token = try await session.validAccessToken()
            try await Backend.shared.sendWatchRoomMessage(
                roomID: roomID,
                userID: session.currentUserID,
                body: text,
                accessToken: token
            )
            draft = ""
            await refresh()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct ViewerNotificationRecord: Decodable, Identifiable {
    let id: String
    let title: String
    let body: String
    let notification_type: String?
    let read_at: String?
    let created_at: String
}
extension Backend {
    func viewerNotifications(accessToken: String) async throws -> [ViewerNotificationRecord] {
        let data = try await request(path: "rest/v1/aseel_notifications?select=id,title,body,notification_type,read_at,created_at&order=created_at.desc&limit=100", token: accessToken)
        return try JSONDecoder().decode([ViewerNotificationRecord].self, from: data)
    }
    func markViewerNotificationRead(id: String, accessToken: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["read_at": ISO8601DateFormatter().string(from: Date())])
        _ = try await request(path: "rest/v1/aseel_notifications?id=eq.\(id)", method: "PATCH", token: accessToken, body: body, extraHeaders: ["Prefer":"return=minimal"])
    }
}
struct ViewerNotificationsView: View {
    @ObservedObject var session: SessionStore
    @State private var rows: [ViewerNotificationRecord] = []
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationView {
            List(rows) { row in
                Button {
                    Task { await markRead(row) }
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(row.title).font(.headline)
                            Spacer()
                            if row.read_at == nil { Circle().fill(Color.red).frame(width: 8, height: 8) }
                        }
                        Text(row.body).font(.subheadline).foregroundColor(.secondary)
                        Text(row.created_at).font(.caption2).foregroundColor(.secondary)
                    }.padding(.vertical, 5)
                }.buttonStyle(.plain)
            }
            .overlay {
                if rows.isEmpty && error == nil { Text("لا توجد إشعارات حالياً").foregroundColor(.secondary) }
            }
            .navigationTitle("الإشعارات")
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("إغلاق") { dismiss() } } }
            .task { await load() }
        }
    }
    private func load() async {
        do { let token = try await session.validAccessToken(); rows = try await Backend.shared.viewerNotifications(accessToken: token) }
        catch { self.error = error.localizedDescription }
    }
    private func markRead(_ row: ViewerNotificationRecord) async {
        guard row.read_at == nil else { return }
        do { let token = try await session.validAccessToken(); try await Backend.shared.markViewerNotificationRead(id: row.id, accessToken: token); await load() }
        catch { self.error = error.localizedDescription }
    }
}


struct WatchHistoryRecord: Decodable, Identifiable {
    let id: String
    let item_type: String
    let item_id: String
    let episode_id: String?
    let position_ms: Int64
    let duration_ms: Int64
    let completed: Bool
    let watched_at: String
}
extension Backend {
    func viewerWatchHistory(profileID: String, accessToken: String) async throws -> [WatchHistoryRecord] {
        let data = try await request(path: "rest/v1/aseel_watch_history?profile_id=eq.\(profileID)&select=id,item_type,item_id,episode_id,position_ms,duration_ms,completed,watched_at&order=watched_at.desc&limit=100", token: accessToken)
        return try JSONDecoder().decode([WatchHistoryRecord].self, from: data)
    }
}
struct ViewerWatchHistoryView: View {
    @ObservedObject var session: SessionStore
    let profileID: String
    let items: [CatalogItem]
    let episodes: [CatalogEpisode]
    @State private var rows: [WatchHistoryRecord] = []
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            List(rows) { row in
                HStack(spacing: 12) {
                    Image(systemName: row.completed ? "checkmark.circle.fill" : "play.circle.fill")
                        .foregroundColor(row.completed ? .green : .orange).font(.title2)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title(for: row)).font(.headline)
                        Text(dateText(row.watched_at)).font(.caption).foregroundColor(.secondary)
                        if row.duration_ms > 0 {
                            Text(row.completed ? "مكتمل" : "توقف عند \(Int(Double(row.position_ms) / Double(row.duration_ms) * 100))٪")
                                .font(.caption2).foregroundColor(.secondary)
                        }
                    }
                    Spacer()
                }.padding(.vertical, 4)
            }
            .overlay {
                if rows.isEmpty && error == nil { Text("لا يوجد سجل مشاهدة لهذا الملف بعد").foregroundColor(.secondary) }
            }
            .navigationTitle("سجل المشاهدة")
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("إغلاق") { dismiss() } } }
            .task { await load() }
        }
    }
    private func title(for row: WatchHistoryRecord) -> String {
        if row.item_type == "episode" || row.episode_id != nil {
            if let episode = episodes.first(where: { $0.id == (row.episode_id ?? row.item_id) }) { return episode.title }
        }
        return items.first(where: { $0.id == row.item_id })?.title ?? "محتوى سابق"
    }
    private func dateText(_ value: String) -> String {
        let formatter = ISO8601DateFormatter()
        guard let date = formatter.date(from: value) else { return value }
        return DateFormatter.localizedString(from: date, dateStyle: .medium, timeStyle: .short)
    }
    private func load() async {
        guard !profileID.isEmpty else { error = "اختر ملفًا شخصيًا أولاً."; return }
        do { let token = try await session.validAccessToken(); rows = try await Backend.shared.viewerWatchHistory(profileID: profileID, accessToken: token) }
        catch { self.error = error.localizedDescription }
    }
}


private struct WatchPartyShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
