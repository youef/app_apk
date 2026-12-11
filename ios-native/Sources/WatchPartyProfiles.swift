import Foundation
import SwiftUI
import UIKit
import AVKit
import CoreLocation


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

struct WatchRoomSummary: Decodable, Identifiable {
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
    let is_host: Bool
    let member_count: Int
}
struct WatchRoomPerson: Decodable, Identifiable {
    let user_id: String
    let display_name: String
    let city: String?
    let is_host: Bool
    let is_present: Bool
    let last_seen_at: String
    var id: String { user_id }
}

@MainActor
final class WatchPartyCityLocator: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var city: String?
    private let manager = CLLocationManager()
    private let geocoder = CLGeocoder()
    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }
    func requestCity() {
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse: manager.requestLocation()
        default: break
        }
    }
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if manager.authorizationStatus == .authorizedAlways || manager.authorizationStatus == .authorizedWhenInUse {
            manager.requestLocation()
        }
    }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        geocoder.reverseGeocodeLocation(location) { [weak self] places, _ in
            let place = places?.first
            let cityName = place?.locality ?? place?.subAdministrativeArea ?? place?.administrativeArea
            DispatchQueue.main.async { self?.city = cityName }
        }
    }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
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
        // Fetch the newest page, then reverse it so the chat remains chronological.
        let data = try await request(path: "rest/v1/aseel_watch_room_messages?room_id=eq.\(id)&select=id,room_id,sender_user_id,body,created_at&order=created_at.desc&limit=100", token: accessToken)
        let newestFirst = try JSONDecoder().decode([WatchRoomMessage].self, from: data)
        return Array(newestFirst.reversed())
    }
    func sendWatchRoomMessage(roomID: String, userID: String, body: String, accessToken: String) async throws {
        let payload = try JSONSerialization.data(withJSONObject: ["room_id":roomID,"sender_user_id":userID,"body":body])
        _ = try await request(path: "rest/v1/aseel_watch_room_messages", method: "POST", token: accessToken, body: payload, extraHeaders: ["Prefer":"return=minimal"])
    }
    func updateWatchRoom(roomID: String, positionMS: Int64, playing: Bool, rate: Double, deviceID: String, accessToken: String) async throws -> Bool {
        let payload = try JSONSerialization.data(withJSONObject: ["p_room_id":roomID,"p_position_ms":positionMS,"p_is_playing":playing,"p_playback_rate":rate,"p_device_id":deviceID])
        let data = try await request(path: "rest/v1/rpc/aseel_update_watch_room_state", method: "POST", token: accessToken, body: payload)
        let version = try JSONDecoder().decode(Int64.self, from: data)
        return version >= 0
    }

    func myWatchRooms(accessToken: String) async throws -> [WatchRoomSummary] {
        let data = try await request(path: "rest/v1/rpc/aseel_watch_my_rooms", method: "POST", token: accessToken, body: Data("{}".utf8))
        return try JSONDecoder().decode([WatchRoomSummary].self, from: data)
    }
    func watchRoomPeople(id: String, accessToken: String) async throws -> [WatchRoomPerson] {
        let body = try JSONSerialization.data(withJSONObject: ["p_room_id": id])
        let data = try await request(path: "rest/v1/rpc/aseel_watch_room_people", method: "POST", token: accessToken, body: body)
        return try JSONDecoder().decode([WatchRoomPerson].self, from: data)
    }
    func watchRoomHeartbeat(id: String, city: String?, deviceID: String, accessToken: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["p_room_id": id, "p_city": city as Any? ?? NSNull(), "p_device_id": deviceID])
        _ = try await request(path: "rest/v1/rpc/aseel_watch_room_heartbeat", method: "POST", token: accessToken, body: body)
    }
    func leaveWatchRoom(id: String, deviceID: String, accessToken: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["p_room_id": id, "p_device_id": deviceID])
        _ = try await request(path: "rest/v1/rpc/aseel_watch_room_leave", method: "POST", token: accessToken, body: body)
    }
    func resumeWatchRoom(id: String, deviceID: String, accessToken: String) async throws {
        // Resume the current device's presence without marking other devices offline.
        let body = try JSONSerialization.data(withJSONObject: ["p_room_id": id, "p_city": NSNull(), "p_device_id": deviceID])
        _ = try await request(path: "rest/v1/rpc/aseel_watch_room_heartbeat", method: "POST", token: accessToken, body: body)
    }
    func closeWatchRoom(id: String, accessToken: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["p_room_id": id])
        _ = try await request(path: "rest/v1/rpc/aseel_watch_room_close", method: "POST", token: accessToken, body: body)
    }
    func issueWatchRoomInvite(id: String, accessToken: String) async throws -> String {
        let body = try JSONSerialization.data(withJSONObject: ["p_room_id": id])
        let data = try await request(path: "rest/v1/rpc/aseel_watch_room_issue_invite", method: "POST", token: accessToken, body: body)
        return try JSONDecoder().decode(String.self, from: data)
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
    @State private var error: String?
    @State private var busy = false
    @State private var myRooms: [WatchRoomSummary] = []
    @Environment(\.dismiss) private var dismiss

    private var seriesEpisodes: [CatalogEpisode] {
        let seasonIDs = Set(seasons.filter { $0.series_id == selectedItemID }.map(\.id))
        return episodes.filter { seasonIDs.contains($0.season_id) && $0.playableURL != nil }
    }

    var body: some View {
        NavigationView {
            ScrollView {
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
                                                                                                shareText = "انضم إلى جلسة \(roomTitle) في العز TV:\nalezz://watch-party/join?code=\(code)\nرمز الدعوة: \(code)"
                                showShareSheet = true
                            }.buttonStyle(.borderedProminent)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("جلساتي").font(.headline)
                        Spacer()
                        Button { Task { await loadMyRooms() } } label: { Image(systemName: "arrow.clockwise") }
                            .accessibilityLabel("تحديث جلساتي")
                    }
                    if myRooms.isEmpty {
                        Text("لا توجد جلسات مرتبطة بحسابك بعد. ستظهر هنا لتعود إليها حتى بعد إغلاق التطبيق.")
                            .font(.caption).foregroundColor(.secondary)
                    } else {
                        ForEach(myRooms) { saved in
                            HStack(spacing: 10) {
                                Image(systemName: saved.status == "active" ? "play.rectangle.fill" : "checkmark.circle")
                                    .font(.title2).foregroundColor(saved.status == "active" ? .green : .secondary)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(saved.title).font(.subheadline.weight(.bold)).lineLimit(1)
                                    Text("\(saved.item_title) · \(saved.member_count) مشاهد")
                                        .font(.caption).foregroundColor(.secondary).lineLimit(1)
                                    Text(saved.status == "active" ? "جلسة مفتوحة" : "جلسة منتهية")
                                        .font(.caption2).foregroundColor(saved.status == "active" ? .green : .secondary)
                                }
                                Spacer()
                                if saved.status == "active" {
                                    Button("عودة") { Task { await resume(saved) } }
                                        .buttonStyle(.borderedProminent)
                                    if saved.is_host {
                                        Button {
                                            Task { await shareInvite(for: saved) }
                                        } label: { Image(systemName: "square.and.arrow.up") }
                                            .buttonStyle(.bordered)
                                            .accessibilityLabel("مشاركة رابط الجلسة")
                                    }
                                }
                            }
                            .padding(10)
                            .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 13))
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
            }
                .padding()
            }
            .navigationTitle("المتابعة الجماعية")
            .task {
                await loadMyRooms()
                if let code = initialInviteCode {
                    inviteCode = code
                    await joinRoom()
                }
            }
            .onChange(of: selectedItemID) { _ in selectedEpisodeID = "" }
            .onChange(of: selectedType) { _ in selectedItemID = ""; selectedEpisodeID = "" }
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("إغلاق") { dismiss() } } }
            .sheet(item: Binding(get: { roomID.map(RoomSheetID.init) }, set: { roomID = $0?.id })) { value in WatchPartyRoomView(session: session, roomID: value.id, inviteCode: activeInviteCode, items: items, episodes: episodes) }
            .onChange(of: roomID) { value in if value == nil { Task { await loadMyRooms() } } }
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
        do { let token = try await session.validAccessToken(); let code = inviteCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(); roomID = try await Backend.shared.joinWatchRoom(code: code, accessToken: token); activeInviteCode = code; await loadMyRooms() }
        catch { self.error = error.localizedDescription }
    }
    private func loadMyRooms() async {
        do { let token = try await session.validAccessToken(); myRooms = try await Backend.shared.myWatchRooms(accessToken: token) }
        catch { self.error = error.localizedDescription }
    }
    private func resume(_ saved: WatchRoomSummary) async {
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
private struct RoomSheetID: Identifiable { let id: String; init(_ id: String) { self.id = id } }

struct WatchPartyRoomView: View {
    @ObservedObject var session: SessionStore
    let roomID: String
    let inviteCode: String
    let items: [CatalogItem]
    let episodes: [CatalogEpisode]
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var cityLocator = WatchPartyCityLocator()
    @State private var player: AVPlayer?
    @State private var room: WatchRoomRecord?
    @State private var messages: [WatchRoomMessage] = []
    @State private var people: [WatchRoomPerson] = []
    @State private var draft = ""
    @State private var error: String?
    @State private var busy = false
    @State private var lastRoomVersion: Int64 = -1
    @State private var canControlPlayback = false
    @State private var playbackControlChecked = false
    @State private var lastMessagesRefresh = Date.distantPast
    @State private var lastPeopleRefresh = Date.distantPast
    @State private var lastHeartbeatRefresh = Date.distantPast
    @State private var showPeople = false
    @State private var showFullscreen = false
    @State private var confirmEnd = false
    @State private var showShareSheet = false
    @State private var shareText = ""

    private var isHost: Bool { room?.host_user_id == session.currentUserID }
    private var onlineCount: Int { people.filter { $0.is_present }.count }

    private func roomHasExpired(_ raw: String) -> Bool {
        let precise = ISO8601DateFormatter()
        precise.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = precise.date(from: raw) ?? ISO8601DateFormatter().date(from: raw)
        return date.map { $0 <= Date() } ?? false
    }

    var body: some View {
        VStack(spacing: 0) {
            if let room {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(room.title).font(.headline).lineLimit(1)
                            Text(room.item_title).font(.subheadline).foregroundColor(.secondary).lineLimit(1)
                            if isHost && playbackControlChecked && !canControlPlayback {
                                Text("التحكم بالمشاهدة من جهاز آخر لهذا الحساب")
                                    .font(.caption2).foregroundColor(.orange)
                            }
                        }
                        Spacer()
                        Label(room.status == "active" && !roomHasExpired(room.expires_at) ? (room.is_playing ? "يُعرض الآن" : "متوقف") : "انتهت الجلسة",
                              systemImage: room.status == "active" && !roomHasExpired(room.expires_at) ? "dot.radiowaves.left.and.right" : "checkmark.circle")
                            .font(.caption.bold())
                            .foregroundColor(room.status == "active" && !roomHasExpired(room.expires_at) ? .green : .secondary)
                    }
                    ZStack(alignment: .topTrailing) {
                        Group {
                            if let player {
                                VideoPlayer(player: player)
                            } else {
                                ZStack {
                                    Color.black
                                    ProgressView("جارٍ تجهيز المشاهدة…").tint(.white).foregroundColor(.white)
                                }
                            }
                        }
                        .aspectRatio(16 / 9, contentMode: .fit)
                        .frame(maxWidth: .infinity)
                        .allowsHitTesting(!isHost || canControlPlayback)
                        .clipShape(RoundedRectangle(cornerRadius: 15))
                        Button { showFullscreen = true } label: {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundColor(.white)
                                .padding(10)
                                .background(.black.opacity(0.65), in: Circle())
                        }
                        .padding(10)
                        .accessibilityLabel("تكبير الفيديو")
                    }
                    HStack(spacing: 12) {
                        Button { showPeople = true } label: {
                            Label("\(onlineCount) من \(people.count) مشاهد", systemImage: "person.2.fill")
                                .font(.caption.bold())
                        }
                        .buttonStyle(.bordered)
                        Spacer()
                        if isHost && room.status == "active" {
                            Button {
                                Task { await shareRoomInvite() }
                            } label: { Image(systemName: "square.and.arrow.up") }
                                .buttonStyle(.bordered)
                                .accessibilityLabel("مشاركة رابط الجلسة")
                            Button(role: .destructive) { confirmEnd = true } label: {
                                Label("إنهاء", systemImage: "stop.circle")
                            }.buttonStyle(.bordered)
                        }
                        Button { Task { await leaveRoom() } } label: {
                            Image(systemName: "rectangle.portrait.and.arrow.right")
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel("مغادرة مؤقتة")
                    }
                    if room.status == "active" {
                        Text("الموقع اختياري: إذا سمحت بالوصول للموقع، ستظهر مدينتك للمشاركين في هذه الجلسة فقط.")
                            .font(.caption2).foregroundColor(.secondary)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 9)
            } else {
                ProgressView("جارٍ استعادة الجلسة…").frame(maxWidth: .infinity).padding()
            }

            Divider()
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("دردشة المجموعة").font(.headline)
                    Text("\(messages.count) رسالة").font(.caption2).foregroundColor(.secondary)
                }
                Spacer()
                Label("مزامنة مباشرة", systemImage: "arrow.triangle.2.circlepath")
                    .font(.caption2.weight(.semibold)).foregroundColor(.green)
            }
            .padding(.horizontal, 16).padding(.vertical, 9)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        if messages.isEmpty {
                            Text("ابدأوا الحديث أثناء المشاهدة")
                                .font(.subheadline).foregroundColor(.secondary)
                                .frame(maxWidth: .infinity).padding(.top, 28)
                        }
                        ForEach(messages) { message in
                            let mine = message.sender_user_id == session.currentUserID
                            let sender = people.first(where: { $0.user_id == message.sender_user_id })?.display_name ?? (mine ? "أنت" : "مشاهد")
                            HStack {
                                if mine { Spacer(minLength: 42) }
                                VStack(alignment: mine ? .trailing : .leading, spacing: 3) {
                                    Text(mine ? "أنت" : sender).font(.caption2.weight(.semibold)).foregroundColor(.secondary)
                                    Text(message.body).font(.subheadline)
                                        .foregroundColor(mine ? .white : Color.primary)
                                        .padding(.horizontal, 12).padding(.vertical, 9)
                                        .background(mine ? Color.red : Color.secondary.opacity(0.13))
                                        .clipShape(RoundedRectangle(cornerRadius: 15))
                                }
                                if !mine { Spacer(minLength: 42) }
                            }.id(message.id)
                        }
                    }.padding(.horizontal, 14).padding(.vertical, 10)
                }
                .onChange(of: messages.count) { _ in
                    if let last = messages.last { withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(last.id, anchor: .bottom) } }
                }
            }
            if let error { Text(error).font(.caption).foregroundColor(.red).padding(.horizontal, 14) }
            HStack(spacing: 10) {
                TextField("اكتب رسالة للمجموعة…", text: $draft)
                    .textFieldStyle(.roundedBorder).submitLabel(.send)
                    .onSubmit { Task { await send() } }
                Button { Task { await send() } } label: {
                    Image(systemName: "paperplane.fill").foregroundColor(.white)
                        .frame(width: 42, height: 42).background(Color.red, in: Circle())
                }.disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || busy || room?.status != "active")
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(Color(UIColor.secondarySystemBackground))
        }
        .background(Color(UIColor.systemBackground))
        .task {
            cityLocator.requestCity()
            do {
                let token = try await session.validAccessToken()
                try await Backend.shared.resumeWatchRoom(id: roomID, deviceID: Backend.shared.watchPartyDeviceID(), accessToken: token)
            } catch { self.error = error.localizedDescription }
            while !Task.isCancelled {
                await refresh()
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .background { persistPlaybackBeforeBackground() }
        }
        .onDisappear { player?.pause() }
        .sheet(isPresented: $showPeople) {
            NavigationView {
                List(people) { person in
                    HStack(spacing: 12) {
                        Image(systemName: person.is_host ? "crown.fill" : "person.crop.circle.fill")
                            .foregroundColor(person.is_host ? .orange : .secondary).font(.title2)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text(person.display_name).font(.subheadline.bold())
                                if person.is_host { Text("المضيف").font(.caption2).foregroundColor(.orange) }
                            }
                            Text(person.city ?? "المدينة غير متاحة")
                                .font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                        Circle().fill(person.is_present ? Color.green : Color.gray)
                            .frame(width: 8, height: 8)
                        Text(person.is_present ? "متصل" : "غير متصل")
                            .font(.caption2).foregroundColor(.secondary)
                    }.padding(.vertical, 3)
                }
                .navigationTitle("مشاهدو الجلسة")
                .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("إغلاق") { showPeople = false } } }
            }
        }
        .fullScreenCover(isPresented: $showFullscreen) {
            ZStack(alignment: .topTrailing) {
                Color.black.ignoresSafeArea()
                if let player { VideoPlayer(player: player).ignoresSafeArea() }
                Button { showFullscreen = false } label: {
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                        .font(.title3.bold()).foregroundColor(.white)
                        .padding(13).background(.black.opacity(0.65), in: Circle())
                }.padding(.top, 24).padding(.trailing, 18)
                    .accessibilityLabel("إغلاق ملء الشاشة")
            }.preferredColorScheme(.dark)
        }
        .sheet(isPresented: $showShareSheet) { WatchPartyShareSheet(items: [shareText]) }
        .alert("إنهاء جلسة المشاهدة؟", isPresented: $confirmEnd) {
            Button("إلغاء", role: .cancel) {}
            Button("إنهاء نهائيًا", role: .destructive) { Task { await endRoom() } }
        } message: { Text("سيتم إغلاق الجلسة لجميع المشاركين ولن يتمكنوا من العودة إليها.") }
        .preferredColorScheme(.dark)
    }

    private func playableURL(for room: WatchRoomRecord) -> URL? {
        if room.item_type == "episode" { return episodes.first(where: { $0.id == room.item_id })?.playableURL }
        return items.first(where: { $0.id == room.item_id })?.playableURL
    }
    private func persistPlaybackBeforeBackground() {
        guard let player else { return }
        let seconds = player.currentTime().seconds
        guard seconds.isFinite else { player.pause(); return }
        // Never leave local playback running after the app enters the background.
        // The host also publishes a paused state so every participant remains aligned.
        player.pause()
        guard isHost else { return }
        let deviceID = Backend.shared.watchPartyDeviceID()
        let backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "WatchPartyPlaybackSave") {}
        Task {
            defer {
                if backgroundTask != .invalid {
                    UIApplication.shared.endBackgroundTask(backgroundTask)
                }
            }
            do {
                let token = try await session.validAccessToken()
                _ = try await Backend.shared.updateWatchRoom(
                    roomID: roomID,
                    positionMS: Int64(max(0, seconds) * 1000),
                    playing: false,
                    rate: 1.0,
                    deviceID: deviceID,
                    accessToken: token
                )
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func refresh() async {
        do {
            let token = try await session.validAccessToken()
            let now = Date()
            async let fetchedRoom = Backend.shared.watchRoom(id: roomID, accessToken: token)
            let latestRoom = try await fetchedRoom
            room = latestRoom

            if now.timeIntervalSince(lastMessagesRefresh) >= 10 {
                messages = try await Backend.shared.watchRoomMessages(id: roomID, accessToken: token)
                lastMessagesRefresh = now
            }
            if now.timeIntervalSince(lastPeopleRefresh) >= 15 {
                people = try await Backend.shared.watchRoomPeople(id: roomID, accessToken: token)
                lastPeopleRefresh = now
            }
            if latestRoom.status != "active" || roomHasExpired(latestRoom.expires_at) {
                player?.pause()
                error = "انتهت صلاحية جلسة المشاهدة."
                return
            }
            if now.timeIntervalSince(lastHeartbeatRefresh) >= 25 {
                try await Backend.shared.watchRoomHeartbeat(id: roomID, city: cityLocator.city, deviceID: Backend.shared.watchPartyDeviceID(), accessToken: token)
                lastHeartbeatRefresh = now
            }
            if player == nil, let url = playableURL(for: latestRoom) {
                let newPlayer = AVPlayer(url: url)
                player = newPlayer
                // Restore the persisted room position before resuming playback.
                let savedPosition = Double(max(0, latestRoom.playback_position_ms)) / 1000.0
                if savedPosition.isFinite && savedPosition > 0 {
                    await newPlayer.seek(to: CMTime(seconds: savedPosition, preferredTimescale: 600))
                }
                lastRoomVersion = latestRoom.state_version
                if latestRoom.is_playing { newPlayer.play() }
            }
            guard let player else { return }
            if latestRoom.host_user_id == session.currentUserID {
                let position = player.currentTime().seconds
                if position.isFinite {
                    let controls = try await Backend.shared.updateWatchRoom(roomID: roomID,
                        positionMS: Int64(max(0, position) * 1000),
                        playing: player.timeControlStatus == .playing, rate: 1.0, deviceID: Backend.shared.watchPartyDeviceID(), accessToken: token)
                    canControlPlayback = controls
                    playbackControlChecked = true
                    if !controls && latestRoom.state_version != lastRoomVersion {
                        lastRoomVersion = latestRoom.state_version
                        let target = Double(latestRoom.playback_position_ms) / 1000.0
                        let current = player.currentTime().seconds
                        if !current.isFinite || abs(current - target) > 2 {
                            await player.seek(to: CMTime(seconds: target, preferredTimescale: 600))
                        }
                        if latestRoom.is_playing { player.play() } else { player.pause() }
                    }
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
        } catch { self.error = error.localizedDescription }
    }
    private func send() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, room?.status == "active" else { return }
        busy = true; defer { busy = false }
        do {
            let token = try await session.validAccessToken()
            try await Backend.shared.sendWatchRoomMessage(roomID: roomID, userID: session.currentUserID, body: text, accessToken: token)
            draft = ""; await refresh()
        } catch { self.error = error.localizedDescription }
    }
    private func leaveRoom() async {
        do {
            let token = try await session.validAccessToken()
            if isHost, let player {
                let seconds = player.currentTime().seconds
                if seconds.isFinite {
                    _ = try await Backend.shared.updateWatchRoom(roomID: roomID,
                        positionMS: Int64(max(0, seconds) * 1000), playing: false,
                        rate: 1.0, deviceID: Backend.shared.watchPartyDeviceID(), accessToken: token)
                }
            }
            try await Backend.shared.leaveWatchRoom(id: roomID, deviceID: Backend.shared.watchPartyDeviceID(), accessToken: token)
            player?.pause()
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
    private func endRoom() async {
        do {
            let token = try await session.validAccessToken()
            try await Backend.shared.closeWatchRoom(id: roomID, accessToken: token)
            player?.pause()
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
    private func shareRoomInvite() async {
        do {
            let token = try await session.validAccessToken()
            let code = try await Backend.shared.issueWatchRoomInvite(id: roomID, accessToken: token)
            shareText = "انضم إلى جلسة \(room?.title ?? "مشاهدة") في العز TV:\nalezz://watch-party/join?code=\(code)\nرمز الدعوة: \(code)"
            showShareSheet = true
        } catch { self.error = error.localizedDescription }
    }
}

struct ViewerNotificationCategory: Decodable, Identifiable {
    let id: String
    let name_ar: String
}
struct ViewerNotificationPreferences: Decodable {
    var enabled: Bool = true
    var enabled_types: [String] = ["movie", "series", "channel", "episode"]
    var category_ids: [String] = []
    var personalized_only: Bool = false
    var delivery_mode: String = "immediate"
    var push_enabled: Bool = true
    var quiet_hours_start: String? = "23:00:00"
    var quiet_hours_end: String? = "08:00:00"
    var timezone: String = "Asia/Riyadh"

    static var defaults: ViewerNotificationPreferences { ViewerNotificationPreferences() }
}
struct ViewerNotificationRecord: Decodable, Identifiable {
    let id: String
    let title: String
    let body: String?
    let notification_type: String?
    let item_type: String?
    let item_id: String?
    let read_at: String?
    let created_at: String
    let poster_url: String?
    let release_year: Int?
    let deep_link: String?
}
extension Backend {
    func viewerNotificationCategories(accessToken: String) async throws -> [ViewerNotificationCategory] {
        let data = try await request(path: "rest/v1/aseel_categories?select=id,name_ar&published=eq.true&order=sort_order.asc,name_ar.asc", token: accessToken)
        return try JSONDecoder().decode([ViewerNotificationCategory].self, from: data)
    }
    func viewerNotificationPreferences(accessToken: String) async throws -> ViewerNotificationPreferences {
        let data = try await request(path: "rest/v1/aseel_notification_preferences?select=enabled,enabled_types,category_ids,personalized_only,delivery_mode,push_enabled,quiet_hours_start,quiet_hours_end,timezone&limit=1", token: accessToken)
        return (try JSONDecoder().decode([ViewerNotificationPreferences].self, from: data).first) ?? .defaults
    }
    func saveViewerNotificationPreferences(_ preferences: ViewerNotificationPreferences, userID: String, accessToken: String) async throws {
        let payload: [String: Any] = [
            "user_id": userID, "enabled": preferences.enabled,
            "enabled_types": preferences.enabled_types, "category_ids": preferences.category_ids,
            "personalized_only": preferences.personalized_only, "delivery_mode": preferences.delivery_mode,
            "push_enabled": preferences.push_enabled,
            "quiet_hours_start": preferences.quiet_hours_start as Any? ?? NSNull(),
            "quiet_hours_end": preferences.quiet_hours_end as Any? ?? NSNull(),
            "timezone": preferences.timezone, "updated_at": ISO8601DateFormatter().string(from: Date())
        ]
        let body = try JSONSerialization.data(withJSONObject: payload)
        _ = try await request(path: "rest/v1/aseel_notification_preferences?on_conflict=user_id", method: "POST", token: accessToken, body: body, extraHeaders: ["Prefer":"resolution=merge-duplicates,return=minimal"])
    }
    func registerPushDevice(token: String, provider: String, platform: String, deviceID: String, userID: String, appVersion: String?, accessToken: String) async throws {
        let payload: [String: Any] = [
            "user_id": userID, "device_id": deviceID, "provider": provider, "platform": platform,
            "push_token": token, "app_version": appVersion as Any? ?? NSNull(),
            "active": true, "last_seen_at": ISO8601DateFormatter().string(from: Date())
        ]
        let body = try JSONSerialization.data(withJSONObject: payload)
        _ = try await request(path: "rest/v1/aseel_push_devices?on_conflict=user_id,device_id,provider", method: "POST", token: accessToken, body: body, extraHeaders: ["Prefer":"resolution=merge-duplicates,return=minimal"])
    }
    func viewerNotifications(accessToken: String) async throws -> [ViewerNotificationRecord] {
        let data = try await request(path: "rest/v1/aseel_notifications?select=id,title,body,notification_type,item_type,item_id,read_at,created_at,poster_url,release_year,deep_link&order=created_at.desc&limit=200", token: accessToken)
        return try JSONDecoder().decode([ViewerNotificationRecord].self, from: data)
    }
    func markViewerNotificationRead(id: String, accessToken: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["read_at": ISO8601DateFormatter().string(from: Date())])
        _ = try await request(path: "rest/v1/aseel_notifications?id=eq.\(id)", method: "PATCH", token: accessToken, body: body, extraHeaders: ["Prefer":"return=minimal"])
    }
    func markAllViewerNotificationsRead(accessToken: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["read_at": ISO8601DateFormatter().string(from: Date())])
        _ = try await request(path: "rest/v1/aseel_notifications?read_at=is.null", method: "PATCH", token: accessToken, body: body, extraHeaders: ["Prefer":"return=minimal"])
    }
}
struct ViewerNotificationsView: View {
    @ObservedObject var session: SessionStore
    @State private var rows: [ViewerNotificationRecord] = []
    @State private var error: String?
    @State private var filter = "الكل"
    @State private var loading = false
    @State private var searchText = ""
    @State private var showSettings = false
    @Environment(\.dismiss) private var dismiss

    private let filters = ["الكل", "أفلام", "مسلسلات", "قنوات", "حلقات"]
    private var unreadCount: Int { rows.filter { $0.read_at == nil }.count }
    private var filteredRows: [ViewerNotificationRecord] {
        let typed: [ViewerNotificationRecord]
        if filter == "الكل" {
            typed = rows
        } else {
            let type: String
            switch filter {
            case "أفلام": type = "movie"
            case "مسلسلات": type = "series"
            case "قنوات": type = "channel"
            default: type = "episode"
            }
            typed = rows.filter { $0.item_type == type }
        }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return typed }
        return typed.filter { $0.title.localizedCaseInsensitiveContains(query) || ($0.body ?? "").localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        NavigationView {
            ZStack {
                Color(.systemBackground).ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        header
                        filterBar
                        TextField("ابحث في الإشعارات", text: $searchText)
                            .textFieldStyle(.roundedBorder)
                            .padding(.top, 2)
                        if let error {
                            Text(error).font(.footnote).foregroundColor(.red)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if loading && rows.isEmpty {
                            ProgressView("جارٍ تحميل الإشعارات…").frame(maxWidth: .infinity).padding(.top, 42)
                        } else if filteredRows.isEmpty {
                            emptyState
                        } else {
                            LazyVStack(spacing: 12) {
                                ForEach(filteredRows) { row in notificationCard(row) }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 28)
                }
                .refreshable { await load() }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button { showSettings = true } label: { Image(systemName: "slider.horizontal.3").foregroundColor(.red) }
                }
                ToolbarItem(placement: .principal) {
                    Text("مركز الإشعارات").font(.headline)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("إغلاق") { dismiss() }
                }
            }
            .task { await load() }
        }
        .sheet(isPresented: $showSettings) { ViewerNotificationSettingsView(session: session) }
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("لا يفوتك أي جديد").font(.title2.bold())
                    Text("كل الإضافات الجديدة في مكان واحد").font(.subheadline).foregroundColor(.secondary)
                }
                Spacer()
                ZStack {
                    RoundedRectangle(cornerRadius: 17).fill(Color.red.opacity(0.16)).frame(width: 54, height: 54)
                    Image(systemName: "bell.badge.fill").font(.title2).foregroundColor(.red)
                }
            }
            HStack(spacing: 8) {
                Text("\(rows.count) إشعار")
                    .font(.caption.weight(.semibold)).foregroundColor(.secondary)
                Circle().fill(Color.secondary.opacity(0.45)).frame(width: 3, height: 3)
                Text("\(unreadCount) غير مقروء")
                    .font(.caption.weight(.semibold)).foregroundColor(unreadCount > 0 ? .red : .secondary)
                Spacer()
                if unreadCount > 0 {
                    Button("تحديد الكل كمقروء") { Task { await markAllRead() } }
                        .font(.caption.weight(.semibold)).foregroundColor(.red)
                }
            }
        }
        .padding(16)
        .background(
            LinearGradient(colors: [Color.red.opacity(0.13), Color(.secondarySystemBackground)], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 22)
        )
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(filters, id: \.self) { item in
                    Button { filter = item } label: {
                        Text(item).font(.subheadline.weight(.semibold))
                            .foregroundColor(filter == item ? .white : .secondary)
                            .padding(.horizontal, 16).padding(.vertical, 9)
                            .background(filter == item ? Color.red : Color(.secondarySystemBackground), in: Capsule())
                    }.buttonStyle(.plain)
                }
            }
        }
    }

    private func notificationCard(_ row: ViewerNotificationRecord) -> some View {
        Button {
            Task { await markRead(row) }
        } label: {
            HStack(alignment: .top, spacing: 12) {
                if let poster = row.poster_url, let url = URL(string: poster), url.scheme == "https" {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image { image.resizable().scaledToFill() }
                        else { RoundedRectangle(cornerRadius: 10).fill(Color.red.opacity(0.13)).overlay(Image(systemName: icon(for: row.item_type)).foregroundColor(.red)) }
                    }
                    .frame(width: 72, height: 104).clipShape(RoundedRectangle(cornerRadius: 10))
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 13).fill(Color.red.opacity(0.13)).frame(width: 46, height: 46)
                        Image(systemName: icon(for: row.item_type)).font(.system(size: 18, weight: .semibold)).foregroundColor(.red)
                    }
                }
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 7) {
                        Text(row.title).font(.subheadline.weight(.bold)).foregroundColor(.primary).multilineTextAlignment(.leading)
                        if row.read_at == nil {
                            Text("جديد").font(.system(size: 10, weight: .bold)).foregroundColor(.white)
                                .padding(.horizontal, 7).padding(.vertical, 3)
                                .background(Color.red, in: Capsule())
                        }
                        Spacer(minLength: 0)
                    }
                    Text(row.body ?? "تمت إضافة محتوى جديد إلى مكتبة العز TV")
                        .font(.caption).foregroundColor(.secondary).multilineTextAlignment(.leading).lineLimit(3)
                    HStack(spacing: 6) {
                        Text(typeName(row.item_type)).font(.caption2.weight(.semibold)).foregroundColor(.red)
                        if let year = row.release_year { Text("•").foregroundColor(.secondary); Text(String(year)).font(.caption2).foregroundColor(.secondary) }
                        Text("•").foregroundColor(.secondary)
                        Text(dateText(row.created_at)).font(.caption2).foregroundColor(.secondary)
                        Spacer()
                        if row.read_at == nil {
                            Circle().fill(Color.red).frame(width: 7, height: 7)
                        }
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 17))
            .overlay(RoundedRectangle(cornerRadius: 17).stroke(Color.white.opacity(0.045), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "bell.slash").font(.system(size: 34)).foregroundColor(.secondary)
            Text(filter == "الكل" ? "لا توجد إشعارات حالياً" : "لا توجد إشعارات في هذا القسم")
                .font(.headline)
            Text("ستظهر هنا الأفلام والمسلسلات والقنوات والحلقات فور إضافتها.")
                .font(.caption).foregroundColor(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 48)
    }

    private func icon(for type: String?) -> String {
        switch type {
        case "movie": return "film"
        case "series": return "tv"
        case "channel": return "dot.radiowaves.left.and.right"
        case "episode": return "play.rectangle"
        default: return "sparkles"
        }
    }
    private func typeName(_ type: String?) -> String {
        switch type {
        case "movie": return "فيلم جديد"
        case "series": return "مسلسل جديد"
        case "channel": return "قناة جديدة"
        case "episode": return "حلقة جديدة"
        default: return "تحديث جديد"
        }
    }
    private func dateText(_ value: String) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = formatter.date(from: value) ?? ISO8601DateFormatter().date(from: value)
        guard let date else { return value }
        let output = DateFormatter()
        output.locale = Locale(identifier: "ar")
        output.doesRelativeDateFormatting = true
        output.dateStyle = .medium
        output.timeStyle = .short
        return output.string(from: date)
    }
    private func load() async {
        loading = true
        defer { loading = false }
        do {
            let token = try await session.validAccessToken()
            rows = try await Backend.shared.viewerNotifications(accessToken: token)
            error = nil
        } catch { self.error = error.localizedDescription }
    }
    private func markRead(_ row: ViewerNotificationRecord) async {
        guard row.read_at == nil else { return }
        do {
            let token = try await session.validAccessToken()
            try await Backend.shared.markViewerNotificationRead(id: row.id, accessToken: token)
            await load()
        } catch { self.error = error.localizedDescription }
    }
    private func markAllRead() async {
        do {
            let token = try await session.validAccessToken()
            try await Backend.shared.markAllViewerNotificationsRead(accessToken: token)
            await load()
        } catch { self.error = error.localizedDescription }
    }
}

struct ViewerNotificationSettingsView: View {
    @ObservedObject var session: SessionStore
    @Environment(\.dismiss) private var dismiss
    @State private var preferences = ViewerNotificationPreferences.defaults
    @State private var categories: [ViewerNotificationCategory] = []
    @State private var loading = true
    @State private var saving = false
    @State private var error: String?
    @State private var saved = false

    var body: some View {
        NavigationView {
            Form {
                Section("الإشعارات") {
                    Toggle("تفعيل إشعارات المحتوى الجديد", isOn: $preferences.enabled)
                    Toggle("إشعارات الهاتف", isOn: $preferences.push_enabled)
                    Toggle("تخصيص الإشعارات حسب اهتماماتي", isOn: $preferences.personalized_only)
                    Text("عند تفعيل التخصيص، ستُرسل التنبيهات فقط للتصنيفات التي تحددها في ملف تفضيلات الحساب.")
                        .font(.caption).foregroundColor(.secondary)
                }
                Section("أنواع المحتوى") {
                    typeToggle("الأفلام", type: "movie")
                    typeToggle("المسلسلات", type: "series")
                    typeToggle("القنوات المباشرة", type: "channel")
                    typeToggle("الحلقات الجديدة", type: "episode")
                }
                Section("التصنيفات التي تهمني") {
                    if categories.isEmpty {
                        Text("لا توجد تصنيفات منشورة حالياً").font(.caption).foregroundColor(.secondary)
                    } else {
                        ForEach(categories) { category in
                            Toggle(category.name_ar, isOn: Binding(
                                get: { preferences.category_ids.contains(category.id) },
                                set: { selected in
                                    if selected && !preferences.category_ids.contains(category.id) { preferences.category_ids.append(category.id) }
                                    if !selected { preferences.category_ids.removeAll { $0 == category.id } }
                                }
                            ))
                        }
                    }
                    Text("عند تفعيل التخصيص، لن تصلك إضافات إلا من التصنيفات المحددة. إذا لم تحدد تصنيفاً فلن تصلك تنبيهات المحتوى المخصص.")
                        .font(.caption).foregroundColor(.secondary)
                }
                Section("طريقة الاستلام") {
                    Picker("تكرار الإشعارات", selection: $preferences.delivery_mode) {
                        Text("فوري").tag("immediate")
                        Text("ملخص يومي").tag("daily")
                        Text("ملخص أسبوعي").tag("weekly")
                        Text("إيقاف مؤقت").tag("off")
                    }
                    .pickerStyle(.navigationLink)
                }
                Section("ساعات الهدوء") {
                    TextField("بداية الهدوء (مثال 23:00)", text: Binding(
                        get: { String((preferences.quiet_hours_start ?? "23:00:00").prefix(5)) },
                        set: { preferences.quiet_hours_start = $0.isEmpty ? nil : ($0.count == 5 ? $0 + ":00" : $0) }
                    ))
                    TextField("نهاية الهدوء (مثال 08:00)", text: Binding(
                        get: { String((preferences.quiet_hours_end ?? "08:00:00").prefix(5)) },
                        set: { preferences.quiet_hours_end = $0.isEmpty ? nil : ($0.count == 5 ? $0 + ":00" : $0) }
                    ))
                    Text("التوقيت المحلي: \(preferences.timezone)")
                        .font(.caption).foregroundColor(.secondary)
                }
                if let error { Section { Text(error).font(.footnote).foregroundColor(.red) } }
                if saved { Section { Label("تم حفظ الإعدادات", systemImage: "checkmark.circle.fill").foregroundColor(.green) } }
            }
            .navigationTitle("إعدادات الإشعارات")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { Button("إغلاق") { dismiss() } }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(saving ? "جارٍ الحفظ…" : "حفظ") { Task { await save() } }.disabled(saving || loading)
                }
            }
            .task { await load() }
        }
        .preferredColorScheme(.dark)
    }

    private func typeToggle(_ title: String, type: String) -> some View {
        Toggle(title, isOn: Binding(
            get: { preferences.enabled_types.contains(type) },
            set: { enabled in
                if enabled && !preferences.enabled_types.contains(type) { preferences.enabled_types.append(type) }
                if !enabled { preferences.enabled_types.removeAll { $0 == type } }
            }
        ))
    }
    private func load() async {
        loading = true
        defer { loading = false }
        do {
            let token = try await session.validAccessToken()
            async let loadedPreferences = Backend.shared.viewerNotificationPreferences(accessToken: token)
            async let loadedCategories = Backend.shared.viewerNotificationCategories(accessToken: token)
            preferences = try await loadedPreferences
            categories = (try? await loadedCategories) ?? []
        } catch { self.error = error.localizedDescription }
    }
    private func save() async {
        saving = true; saved = false; error = nil
        defer { saving = false }
        do {
            let token = try await session.validAccessToken()
            try await Backend.shared.saveViewerNotificationPreferences(preferences, userID: session.currentUserID, accessToken: token)
            saved = true
        } catch { self.error = error.localizedDescription }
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
