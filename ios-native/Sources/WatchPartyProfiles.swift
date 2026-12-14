import Foundation
import SwiftUI
import UIKit
import AVKit
import AVFAudio
import CoreLocation

private extension View {
    func partyPanel(_ color: Color) -> some View {
        self.padding(18)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .background(color, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.white.opacity(0.075), lineWidth: 1))
            .shadow(color: .black.opacity(0.16), radius: 16, y: 7)
    }
}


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
    let is_moderator: Bool
    let is_present: Bool
    let last_seen_at: String
    var id: String { user_id }

    private enum CodingKeys: String, CodingKey {
        case user_id, display_name, city, is_host, is_moderator, is_present, last_seen_at
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        user_id = try values.decode(String.self, forKey: .user_id)
        display_name = try values.decode(String.self, forKey: .display_name)
        city = try values.decodeIfPresent(String.self, forKey: .city)
        is_host = try values.decode(Bool.self, forKey: .is_host)
        is_moderator = try values.decodeIfPresent(Bool.self, forKey: .is_moderator) ?? false
        is_present = try values.decode(Bool.self, forKey: .is_present)
        last_seen_at = try values.decode(String.self, forKey: .last_seen_at)
    }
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
        let deviceModel = await MainActor.run { UIDevice.current.model }
        let payload: [String: Any] = [
            "user_id": userID, "item_type": itemType, "item_id": itemID,
            "error_code": errorCode, "error_message": errorMessage,
            "player_engine": "AVPlayer", "platform": "ios",
            "device_model": deviceModel,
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

    func setWatchRoomContent(roomID: String, itemType: String, itemID: String, itemTitle: String, accessToken: String) async throws -> Int64 {
        let payload = try JSONSerialization.data(withJSONObject: [
            "p_room_id": roomID, "p_item_type": itemType,
            "p_item_id": itemID, "p_item_title": itemTitle
        ])
        let data = try await request(path: "rest/v1/rpc/aseel_watch_room_set_content", method: "POST", token: accessToken, body: payload)
        return try JSONDecoder().decode(Int64.self, from: data)
    }

    func setWatchRoomModerator(roomID: String, userID: String, isModerator: Bool, accessToken: String) async throws {
        let payload = try JSONSerialization.data(withJSONObject: [
            "p_room_id": roomID, "p_user_id": userID, "p_is_moderator": isModerator
        ])
        _ = try await request(path: "rest/v1/rpc/aseel_watch_room_set_moderator", method: "POST", token: accessToken, body: payload)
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
    @State private var creating = false
    @State private var deletingProfile: ViewerProfileRecord?
    @State private var showDeleteConfirmation = false
    @Environment(\.dismiss) private var dismiss

    private let profileLimit = 4
    private let accent = Color(red: 0.91, green: 0.08, blue: 0.12)
    private let palette: [Color] = [
        Color(red: 0.20, green: 0.43, blue: 0.82),
        Color(red: 0.48, green: 0.27, blue: 0.70),
        Color(red: 0.08, green: 0.52, blue: 0.44),
        Color(red: 0.76, green: 0.37, blue: 0.18)
    ]

    var body: some View {
        NavigationView {
            ZStack {
                Cinema.bg.ignoresSafeArea()
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 22) {
                        hero
                        if loading && profiles.isEmpty {
                            loadingState
                        } else {
                            profileGrid
                        }
                        if !requiresSelection || profiles.isEmpty { creatorCard }
                        if let error {
                            Label(error, systemImage: "exclamationmark.triangle.fill")
                                .font(.footnote.weight(.medium))
                                .foregroundColor(Color(red: 1, green: 0.48, blue: 0.42))
                                .multilineTextAlignment(.trailing)
                                .frame(maxWidth: .infinity, alignment: .trailing)
                                .padding(14)
                                .background(Color.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 15))
                        }
                        footer
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 20)
                    .padding(.bottom, 36)
                    .frame(maxWidth: 680)
                    .frame(maxWidth: .infinity)
                }
            }
            .environment(\.layoutDirection, .rightToLeft)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 7) {
                        AlezzBrandMark(size: 25)
                        Text("العز TV")
                            .font(.system(size: 16, weight: .black, design: .rounded))
                            .foregroundColor(Cinema.primaryText)
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(Cinema.primaryText)
                            .frame(width: 34, height: 34)
                            .background(Cinema.surface, in: Circle())
                            .overlay(Circle().stroke(Cinema.stroke, lineWidth: 1))
                    }
                    .accessibilityLabel("إغلاق")
                    .opacity(requiresSelection ? 0 : 1)
                    .disabled(requiresSelection)
                    .accessibilityHidden(requiresSelection)
                }
            }
            .task { await load() }
            .confirmationDialog("حذف الملف الشخصي؟", isPresented: $showDeleteConfirmation, titleVisibility: .visible) {
                Button("حذف الملف", role: .destructive) {
                    if let deletingProfile { Task { await remove(deletingProfile) } }
                }
                Button("إلغاء", role: .cancel) { deletingProfile = nil }
            } message: {
                Text("سيتم حذف الملف من الحساب. لا يمكن التراجع عن هذا الإجراء.")
            }
            .preferredColorScheme(.dark)
        }
        .navigationViewStyle(.stack)
        .interactiveDismissDisabled(requiresSelection)
    }

    private var hero: some View {
        VStack(spacing: 13) {
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(colors: [accent.opacity(0.25), accent.opacity(0.02), .clear],
                                       center: .center, startRadius: 12, endRadius: 78)
                    )
                    .frame(width: 150, height: 150)
                AlezzBrandMark(size: 76)
                    .shadow(color: accent.opacity(0.22), radius: 22, y: 8)
            }
            .frame(height: 112)

            Text(requiresSelection ? "من يشاهد الآن؟" : "ملفاتك الشخصية")
                .font(.system(size: 27, weight: .black, design: .rounded))
                .foregroundColor(Cinema.primaryText)

            Text(requiresSelection
                 ? "اختر ملفك للانتقال إلى عالمك ومتابعة المشاهدة من حيث توقفت."
                 : "مساحة مستقلة لكل فرد، بتفضيلاته وسجل مشاهدته الخاص.")
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(Cinema.muted)
                .multilineTextAlignment(.center)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 7) {
                Image(systemName: "person.2.fill")
                    .foregroundColor(Cinema.gold)
                Text("\(alezzArabicNumber(profiles.count)) من \(alezzArabicNumber(profileLimit)) ملفات")
                    .foregroundColor(Cinema.muted)
            }
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 13)
            .padding(.vertical, 8)
            .background(Cinema.surface, in: Capsule())
            .overlay(Capsule().stroke(Cinema.stroke, lineWidth: 1))
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 3)
    }

    private var loadingState: some View {
        VStack(spacing: 13) {
            ProgressView().tint(Cinema.gold).scaleEffect(1.15)
            Text("نجهّز ملفاتك الشخصية…")
                .font(.footnote.weight(.medium))
                .foregroundColor(Cinema.muted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
        .background(Cinema.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var profileGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 13), GridItem(.flexible(), spacing: 13)],
                  spacing: 14) {
            ForEach(Array(profiles.enumerated()), id: \.element.id) { index, profile in
                profileCard(profile, index: index)
            }
            if profiles.isEmpty && !loading {
                VStack(spacing: 10) {
                    Image(systemName: "person.crop.square")
                        .font(.system(size: 35, weight: .light))
                        .foregroundColor(Cinema.muted)
                    Text("لا توجد ملفات شخصية")
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(Cinema.primaryText)
                    Text(requiresSelection ? "أنشئ ملفًا جديدًا للبدء." : "أضف أول ملف لعائلتك من الأسفل.")
                        .font(.caption)
                        .foregroundColor(Cinema.muted)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 25)
            }
        }
    }

    private func profileCard(_ profile: ViewerProfileRecord, index: Int) -> some View {
        let selected = activeProfileID == profile.id
        let color = palette[index % palette.count]
        return Button {
            guard !loading else { return }
            withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
                activeProfileID = profile.id
            }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onSelected?()
        } label: {
            VStack(spacing: 12) {
                ZStack(alignment: .bottomTrailing) {
                    RoundedRectangle(cornerRadius: 23, style: .continuous)
                        .fill(LinearGradient(colors: [color, color.opacity(0.58)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 88, height: 88)
                        .overlay {
                            Image(systemName: profile.is_kids ? "face.smiling.inverse" : "person.fill")
                                .font(.system(size: 36, weight: .medium))
                                .foregroundColor(.white)
                        }
                        .overlay {
                            RoundedRectangle(cornerRadius: 23, style: .continuous)
                                .stroke(selected ? Cinema.gold : Color.white.opacity(0.10),
                                        lineWidth: selected ? 2.5 : 1)
                        }
                        .shadow(color: color.opacity(0.22), radius: 12, y: 6)

                    if selected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 10, weight: .black))
                            .foregroundColor(.black)
                            .frame(width: 25, height: 25)
                            .background(Cinema.gold, in: Circle())
                            .overlay(Circle().stroke(Cinema.bg, lineWidth: 3))
                            .offset(x: 7, y: 7)
                    }
                }

                VStack(spacing: 4) {
                    Text(profile.display_name)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(Cinema.primaryText)
                        .lineLimit(1)
                    Text(profile.is_kids ? "ملف أطفال" : "ملف شخصي")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(Cinema.muted)
                }

                Text(selected ? "الملف الحالي" : "اختيار الملف")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(selected ? Cinema.gold : Cinema.primaryText.opacity(0.72))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(selected ? Cinema.gold.opacity(0.12) : Cinema.panel,
                                in: Capsule())
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 17)
            .background(
                LinearGradient(colors: [Cinema.surface, Cinema.surface.opacity(0.72)],
                               startPoint: .topLeading, endPoint: .bottomTrailing),
                in: RoundedRectangle(cornerRadius: 22, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(selected ? Cinema.gold.opacity(0.55) : Cinema.stroke,
                            lineWidth: selected ? 1.5 : 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(AlezzPressStyle())
        .contextMenu {
            if !requiresSelection {
                Button(role: .destructive) {
                    deletingProfile = profile
                    showDeleteConfirmation = true
                } label: {
                    Label("حذف الملف", systemImage: "trash")
                }
            }
        }
        .accessibilityLabel("اختيار ملف \(profile.display_name)")
    }

    private var creatorCard: some View {
        VStack(alignment: .trailing, spacing: 15) {
            HStack(spacing: 9) {
                Image(systemName: "person.badge.plus")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundColor(Cinema.gold)
                Text("أضف ملفًا جديدًا")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(Cinema.primaryText)
                Spacer()
                Text("\(alezzArabicNumber(max(0, profileLimit - profiles.count))) متاح")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(Cinema.muted)
            }

            if profiles.count < profileLimit {
                HStack(spacing: 9) {
                    Button { Task { await addProfile() } } label: {
                        Group {
                            if creating {
                                ProgressView().tint(.white)
                            } else {
                                Image(systemName: "plus")
                                    .font(.system(size: 17, weight: .bold))
                            }
                        }
                        .foregroundColor(.white)
                        .frame(width: 49, height: 49)
                        .background(accent, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || creating || loading)
                    .buttonStyle(AlezzPressStyle())

                    TextField("اسم الملف الشخصي", text: $name)
                        .font(.system(size: 14, weight: .medium))
                        .multilineTextAlignment(.trailing)
                        .foregroundColor(Cinema.primaryText)
                        .padding(.horizontal, 15)
                        .frame(height: 49)
                        .background(Cinema.bg, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 15).stroke(Cinema.stroke, lineWidth: 1))
                        .submitLabel(.done)
                        .onSubmit { Task { await addProfile() } }
                }

                Toggle(isOn: $kids) {
                    HStack(spacing: 9) {
                        Image(systemName: "figure.and.child.holdinghands")
                            .foregroundColor(Cinema.gold)
                        VStack(alignment: .trailing, spacing: 3) {
                            Text("تجربة أطفال")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(Cinema.primaryText)
                            Text("تمييز الملف كمخصص للأطفال")
                                .font(.system(size: 10))
                                .foregroundColor(Cinema.muted)
                        }
                    }
                }
                .tint(accent)
            } else {
                Label("اكتمل الحد الأقصى لأربعة ملفات", systemImage: "checkmark.seal.fill")
                    .font(.footnote.weight(.medium))
                    .foregroundColor(Cinema.muted)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(18)
        .background(Cinema.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Cinema.stroke, lineWidth: 1))
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.shield.fill")
                .foregroundColor(Cinema.gold)
            Text("المفضلة وسجل المشاهدة والتوصيات محفوظة لكل ملف بشكل مستقل")
                .foregroundColor(Cinema.muted)
        }
        .font(.system(size: 10, weight: .medium))
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.top, 3)
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            let token = try await session.validAccessToken()
            profiles = try await Backend.shared.viewerProfiles(accessToken: token)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func addProfile() async {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty, profiles.count < profileLimit, !creating else { return }
        creating = true
        defer { creating = false }
        do {
            let token = try await session.validAccessToken()
            try await Backend.shared.createViewerProfile(name: cleanName, kids: kids,
                                                          ownerUserID: session.currentUserID,
                                                          accessToken: token)
            name = ""
            kids = false
            let refreshed = try await Backend.shared.viewerProfiles(accessToken: token)
            profiles = refreshed
            if let created = refreshed.last(where: { $0.display_name == cleanName }) {
                activeProfileID = created.id
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                onSelected?()
            }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func remove(_ profile: ViewerProfileRecord) async {
        do {
            let token = try await session.validAccessToken()
            try await Backend.shared.deleteViewerProfile(id: profile.id, accessToken: token)
            if activeProfileID == profile.id { activeProfileID = "" }
            deletingProfile = nil
            await load()
        } catch {
            self.error = error.localizedDescription
        }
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
            ZStack {
                Color(red: 0.035, green: 0.039, blue: 0.052).ignoresSafeArea()
                VStack(spacing: 0) {
                    hubHero.padding(.horizontal, 18).padding(.top, 12)
                    hubTabBar.padding(.horizontal, 18).padding(.top, 16).padding(.bottom, 8)
                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .trailing, spacing: 18) {
                            Group {
                                if selectedHubTab == "create" { createRoomCard }
                                else if selectedHubTab == "rooms" { myRoomsCard }
                                else { joinRoomCard }
                            }
                            if let error {
                                Label(error, systemImage: "exclamationmark.triangle.fill")
                                    .font(.caption.weight(.medium)).foregroundColor(.red)
                                    .frame(maxWidth: .infinity, alignment: .trailing)
                                    .padding(14)
                                    .background(Color.red.opacity(0.09), in: RoundedRectangle(cornerRadius: 15))
                            }
                        }
                        .padding(.horizontal, 18).padding(.top, 10).padding(.bottom, 34)
                    }
                }
            }
            .environment(\.layoutDirection, .rightToLeft)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("المتابعة الجماعية").font(.headline.weight(.bold)).foregroundColor(.white)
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
            .onChange(of: selectedItemID) { _ in selectedEpisodeID = "" }
            .onChange(of: selectedType) { _ in selectedItemID = ""; selectedEpisodeID = "" }
            .fullScreenCover(item: Binding(get: { roomID.map(RoomSheetID.init) }, set: { roomID = $0?.id })) { value in
                WatchPartyRoomView(session: session, roomID: value.id, inviteCode: activeInviteCode, items: items, episodes: episodes, seasons: seasons, seriesIDs: seriesIDs, channelIDs: channelIDs)
            }
            .onChange(of: roomID) { value in if value == nil { Task { await loadMyRooms() } } }
            .sheet(isPresented: $showShareSheet) { WatchPartyShareSheet(items: [shareText]) }
        }
        .preferredColorScheme(.dark)
    }

    private var hubHero: some View {
        VStack(alignment: .trailing, spacing: 14) {
            HStack {
                Spacer()
                ZStack {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(LinearGradient(colors: [watchAccent.opacity(0.24), watchGold.opacity(0.13)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 62, height: 62)
                    Image(systemName: "person.2.wave.2.fill")
                        .font(.system(size: 25, weight: .semibold)).foregroundColor(watchGold)
                }
            }
            Text("ليلة مشاهدة تجمعكم")
                .font(.system(size: 27, weight: .black, design: .rounded))
                .foregroundColor(.white)
            Text("أنشئ غرفة خاصة، اختر ما تريد مشاهدته، وشارك اللحظة مع أجهزتك الأخرى.")
                .font(.subheadline).foregroundColor(.white.opacity(0.62))
                .multilineTextAlignment(.trailing).lineSpacing(4)
            HStack(spacing: 8) {
                Label("مزامنة مباشرة", systemImage: "dot.radiowaves.left.and.right")
                Circle().fill(Color.white.opacity(0.3)).frame(width: 3, height: 3)
                Label("دردشة جماعية", systemImage: "bubble.left.and.bubble.right")
            }
            .font(.caption2.weight(.semibold)).foregroundColor(watchGold)
        }
        .padding(20)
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

    private var hubTabBar: some View {
        HStack(spacing: 8) {
            hubTab("إنشاء", icon: "plus.circle.fill", value: "create")
            hubTab("جلساتي", icon: "rectangle.stack.fill", value: "rooms")
            hubTab("انضمام", icon: "ticket.fill", value: "join")
        }
        .padding(6)
        .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 17))
        .overlay(RoundedRectangle(cornerRadius: 17).stroke(Color.white.opacity(0.07), lineWidth: 1))
    }

    private func hubTab(_ title: String, icon: String, value: String) -> some View {
        Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) { selectedHubTab = value }
        } label: {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 16, weight: .bold))
                Text(title).font(.system(size: 11, weight: .bold))
            }
            .foregroundColor(selectedHubTab == value ? .white : .white.opacity(0.55))
            .frame(maxWidth: .infinity).frame(height: 55)
            .background(selectedHubTab == value ? watchAccent : Color.clear, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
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
                }
                .padding(.horizontal, 14).frame(height: 52)
                .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 15))
                .overlay(RoundedRectangle(cornerRadius: 15).stroke(Color.white.opacity(0.09), lineWidth: 1))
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
                } else {
                    Menu {
                        ForEach(watchAvailableItems) { item in
                            Button(item.title) { selectedItemID = item.id }
                        }
                    } label: {
                        selectionControl(title: watchSelectedItem?.title ?? "اختر من المكتبة", icon: selectedType == "channel" ? "dot.radiowaves.left.and.right" : "film", selected: watchSelectedItem != nil)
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
                    Text(busy ? "جارٍ إنشاء الجلسة…" : "إنشاء الجلسة ومشاركة الدعوة")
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
            .opacity(selectedItemID.isEmpty || (selectedType == "series" && selectedEpisodeID.isEmpty) ? 0.48 : 1)

            if let code = createdCode {
                VStack(alignment: .trailing, spacing: 10) {
                    Label("غرفتك جاهزة للمشاهدة", systemImage: "checkmark.seal.fill")
                        .font(.subheadline.weight(.bold)).foregroundColor(.green)
                    Text(code).font(.system(size: 26, weight: .black, design: .rounded))
                        .tracking(5).foregroundColor(.white).textSelection(.enabled)
                        .frame(maxWidth: .infinity).padding(.vertical, 13)
                        .background(Color.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 13))
                    HStack(spacing: 9) {
                        Button { UIPasteboard.general.string = code } label: {
                            Label("نسخ الرمز", systemImage: "doc.on.doc")
                                .frame(maxWidth: .infinity).frame(height: 43)
                        }
                        .buttonStyle(.bordered).tint(watchGold)
                        Button {
                            shareText = "انضم إلى جلسة \(roomTitle) في العز TV:\nalezz://watch-party/join?code=\(code)\nرمز الدعوة: \(code)"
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
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text("جلساتي").font(.headline.weight(.black)).foregroundColor(.white)
                    Text("\(myRooms.count) جلسة نشطة").font(.caption2).foregroundColor(.white.opacity(0.48))
                }
                Image(systemName: "rectangle.stack.fill").foregroundColor(watchGold).font(.title3)
            }
            if myRooms.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "play.rectangle.on.rectangle").font(.system(size: 30)).foregroundColor(watchGold.opacity(0.8))
                    Text("لا توجد جلسات نشطة").font(.subheadline.weight(.bold)).foregroundColor(.white)
                    Text("عند إنشاء جلسة أو الانضمام إلى غرفة ستظهر هنا لتتمكن من العودة إليها.")
                        .font(.caption).foregroundColor(.white.opacity(0.52)).multilineTextAlignment(.center)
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
                            .font(.system(size: 10, weight: .medium)).foregroundColor(.green.opacity(0.9))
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
                    .multilineTextAlignment(.trailing).foregroundColor(.white)
                    .onChange(of: inviteCode) { value in inviteCode = String(value.uppercased().filter { $0.isLetter || $0.isNumber }.prefix(12)) }
                if !inviteCode.isEmpty {
                    Button { inviteCode = "" } label: { Image(systemName: "xmark.circle.fill").foregroundColor(.white.opacity(0.35)) }
                }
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
    private func roomHasExpired(_ raw: String) -> Bool {
        let precise = ISO8601DateFormatter()
        precise.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = precise.date(from: raw) ?? ISO8601DateFormatter().date(from: raw)
        return date.map { $0 <= Date() } ?? true
    }
    private func loadMyRooms() async {
        do {
            let token = try await session.validAccessToken()
            myRooms = try await Backend.shared.myWatchRooms(accessToken: token)
                .filter { $0.status == "active" && !roomHasExpired($0.expires_at) }
        } catch { self.error = error.localizedDescription }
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
    let seasons: [CatalogSeason]
    let seriesIDs: Set<String>
    let channelIDs: Set<String>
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
    @State private var fullscreenControlsVisible = true
    @State private var confirmEnd = false
    @State private var showShareSheet = false
    @State private var shareText = ""
    @State private var livePulse = false
    @State private var moderatorActionUserID: String?
    @State private var highlightedReaction: String?
    @State private var visibleReaction: String?
    @State private var syncStatusText = "بانتظار المزامنة"
    @State private var fullscreenHideTask: Task<Void, Never>?
    @State private var selectedRoomTab = "watch"
    @State private var selectedContentType = "movie"
    @State private var selectedContentID = ""
    @State private var selectedEpisodeID = ""
    @State private var contentChangeBusy = false

    private var selectedSeriesEpisodes: [CatalogEpisode] {
        let seasonIDs = Set(seasons.filter { $0.series_id == selectedContentID }.map(\.id))
        return episodes.filter { seasonIDs.contains($0.season_id) && $0.playableURL != nil }
            .sorted { $0.number < $1.number }
    }

    private var isHost: Bool { room?.host_user_id == session.currentUserID }
    private var isModerator: Bool { people.contains { $0.user_id == session.currentUserID && $0.is_moderator } }
    private var canManagePlayback: Bool { isHost || isModerator }
    private var onlineCount: Int { people.filter { $0.is_present }.count }

    private func participantInitials(_ name: String) -> String {
        let parts = name.split(whereSeparator: { $0.isWhitespace })
        let initials = parts.prefix(2).compactMap { $0.first }
        return initials.isEmpty ? "?" : String(initials)
    }

    private func roomHasExpired(_ raw: String) -> Bool {
        let precise = ISO8601DateFormatter()
        precise.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = precise.date(from: raw) ?? ISO8601DateFormatter().date(from: raw)
        return date.map { $0 <= Date() } ?? false
    }

    private let roomBackground = Color(red: 0.025, green: 0.028, blue: 0.04)
    private let roomPanel = Color(red: 0.075, green: 0.083, blue: 0.105)
    private let roomAccent = Color(red: 0.91, green: 0.055, blue: 0.16)
    private let roomGold = Color(red: 0.91, green: 0.72, blue: 0.42)

    var body: some View {
        ZStack {
            roomBackground.ignoresSafeArea()
            VStack(spacing: 0) {
                roomTopBar
                roomTabBar.padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 8)
                Group {
                    if selectedRoomTab == "watch" {
                        roomPlaybackSection
                    } else if selectedRoomTab == "chat" {
                        roomChatPanel.frame(maxHeight: .infinity)
                    } else if selectedRoomTab == "manage" {
                        roomManagementSection
                    } else {
                        peopleTabSection
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .task {
            cityLocator.requestCity()
            do {
                let token = try await session.validAccessToken()
                try await Backend.shared.resumeWatchRoom(id: roomID, deviceID: Backend.shared.watchPartyDeviceID(), accessToken: token)
            } catch { self.error = error.localizedDescription }
            while !Task.isCancelled {
                await refresh()
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .background { persistPlaybackBeforeBackground() }
            else if phase == .active { Task { await refresh() } }
        }
        .onDisappear { player?.pause() }
        .sheet(isPresented: $showPeople) { peopleSheet }
        .fullScreenCover(isPresented: $showFullscreen) { fullscreenContent }
        .sheet(isPresented: $showShareSheet) { WatchPartyShareSheet(items: [shareText]) }
        .alert("إنهاء جلسة المشاهدة؟", isPresented: $confirmEnd) {
            Button("إلغاء", role: .cancel) {}
            Button("إنهاء نهائيًا", role: .destructive) { Task { await endRoom() } }
        } message: { Text("سيتم إغلاق الجلسة لجميع المشاركين ولن يتمكنوا من العودة إليها.") }
        .preferredColorScheme(.dark)
    }

    private var roomTopBar: some View {
        HStack(spacing: 12) {
            Button { Task { await leaveRoom() } } label: {
                Image(systemName: "xmark").font(.system(size: 12, weight: .black))
                    .foregroundColor(.white.opacity(0.85))
                    .frame(width: 36, height: 36).background(Color.white.opacity(0.08), in: Circle())
            }
            .accessibilityLabel("إغلاق الجلسة والعودة")
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text(room?.title ?? "جلسة مشاهدة").font(.subheadline.weight(.black)).foregroundColor(.white).lineLimit(1)
                HStack(spacing: 6) {
                    Text(room?.status == "active" ? "جلسة مباشرة · \(onlineCount) متصل" : "جارٍ الاتصال بالجلسة")
                    Text(isHost ? "المضيف" : isModerator ? "مشرف" : "عضو")
                        .font(.system(size: 9, weight: .black))
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background((isHost ? roomGold : isModerator ? Color.cyan : Color.white).opacity(0.13), in: Capsule())
                        .foregroundColor(isHost ? roomGold : isModerator ? .cyan : .white.opacity(0.7))
                }
                .font(.caption2.weight(.medium)).foregroundColor(roomGold)
            }
            Image(systemName: "person.2.wave.2.fill").foregroundColor(roomGold)
                .frame(width: 38, height: 38).background(roomGold.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
        }
        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 5)
    }

    private var roomTabBar: some View {
        HStack(spacing: 6) {
            roomTab("المشاهدة", icon: "play.rectangle.fill", value: "watch")
            roomTab("الدردشة", icon: "bubble.left.and.bubble.right.fill", value: "chat", count: messages.count)
            roomTab("الأعضاء", icon: "person.2.fill", value: "people", count: onlineCount)
            if canManagePlayback { roomTab("الإدارة", icon: "slider.horizontal.3", value: "manage") }
        }
        .padding(5).background(roomPanel, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.07), lineWidth: 1))
    }

    private func roomTab(_ title: String, icon: String, value: String, count: Int? = nil) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) { selectedRoomTab = value }
        } label: {
            VStack(spacing: 5) {
                HStack(spacing: 4) {
                    Image(systemName: icon).font(.system(size: 13, weight: .bold))
                    if let count { Text("\(count)").font(.system(size: 9, weight: .black, design: .rounded)) }
                }
                Text(title).font(.system(size: 10, weight: .bold)).lineLimit(1)
            }
            .foregroundColor(selectedRoomTab == value ? .white : .white.opacity(0.55))
            .frame(maxWidth: .infinity).frame(height: 47)
            .background(selectedRoomTab == value ? roomAccent : Color.clear, in: RoundedRectangle(cornerRadius: 11))
        }
        .buttonStyle(.plain)
    }

    private var roomManagementSection: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 15) {
                roomContentPicker
                roomActionButtons
                roomStatusHints
            }
            .padding(15)
        }
    }

    private var peopleTabSection: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .trailing, spacing: 14) {
                HStack {
                    VStack(alignment: .trailing, spacing: 3) {
                        Text("\(onlineCount) متصل الآن").font(.title2.weight(.black)).foregroundColor(.white)
                        Text("\(people.count) مشارك في الجلسة").font(.caption).foregroundColor(.white.opacity(0.55))
                    }
                    Spacer()
                    Image(systemName: "person.3.fill").font(.title2).foregroundColor(roomGold)
                }
                if people.isEmpty {
                    ProgressView().tint(roomGold).frame(maxWidth: .infinity).padding(.vertical, 35)
                } else {
                    ForEach(people) { person in
                        HStack(spacing: 12) {
                            Circle().fill(person.is_present ? Color.green : Color.gray).frame(width: 9, height: 9)
                            VStack(alignment: .trailing, spacing: 4) {
                                Text(person.display_name).font(.subheadline.weight(.bold)).foregroundColor(.white)
                                Text(person.is_host ? "المضيف" : person.is_moderator ? "مشرف" : person.is_present ? "متصل الآن" : "غير متصل")
                                    .font(.caption2).foregroundColor(person.is_host ? roomGold : .white.opacity(0.5))
                            }
                            Spacer()
                            Text(participantInitials(person.display_name)).font(.system(size: 14, weight: .black)).foregroundColor(.white)
                                .frame(width: 42, height: 42).background(roomGold.opacity(0.13), in: Circle())
                            if isHost && !person.is_host {
                                Button { moderatorActionUserID = person.user_id } label: {
                                    Image(systemName: person.is_moderator ? "shield.slash" : "shield.lefthalf.filled")
                                        .foregroundColor(roomGold).frame(width: 36, height: 36)
                                        .background(roomGold.opacity(0.1), in: Circle())
                                }
                                .accessibilityLabel(person.is_moderator ? "إزالة صلاحية المشرف" : "تعيين مشرف")
                            }
                        }
                        .padding(12).background(roomPanel, in: RoundedRectangle(cornerRadius: 15))
                    }
                }
                Text("تتحدث حالة الاتصال تلقائيًا أثناء وجودك في الجلسة.")
                    .font(.caption2).foregroundColor(.white.opacity(0.4))
            }
            .padding(15)
        }
        .confirmationDialog("إدارة صلاحية المشرف", isPresented: Binding(
            get: { moderatorActionUserID != nil },
            set: { if !$0 { moderatorActionUserID = nil } }
        ), titleVisibility: .visible) {
            if let userID = moderatorActionUserID {
                if let person = people.first(where: { $0.user_id == userID }) {
                    Button(person.is_moderator ? "إزالة المشرف" : "تعيين مشرف") {
                        Task { await setModerator(person, enabled: !person.is_moderator) }
                        moderatorActionUserID = nil
                    }
                }
            }
            Button("إلغاء", role: .cancel) { moderatorActionUserID = nil }
        } message: {
            Text("يمكن للمشرف التحكم بتشغيل وإيقاف المحتوى ومزامنة المشاهدة.")
        }
    }

    @ViewBuilder
    private var roomPlaybackSection: some View {
        if let room {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 15) {
                    roomInfoChips
                    roomVideoSection
                    quickReactionsBar
                    syncStatusPanel
                    roomPlaybackControls
                    if let error {
                        Text(error).font(.caption).foregroundColor(.red)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }
                .padding(15)
            }
            .frame(maxHeight: .infinity)
        } else {
            VStack(spacing: 12) {
                ProgressView().tint(roomGold)
                Text("جارٍ استعادة جلسة المشاهدة…").font(.subheadline).foregroundColor(.white.opacity(0.65))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private var roomHeader: some View {
        if let room {
                    HStack(spacing: 12) {
                        Button { Task { await leaveRoom() } } label: {
                            Image(systemName: "rectangle.portrait.and.arrow.right")
                                .font(.system(size: 15, weight: .bold)).foregroundColor(.white.opacity(0.8))
                                .frame(width: 40, height: 40).background(Color.white.opacity(0.07), in: Circle())
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 4) {
                            Text(room.title).font(.headline.weight(.black)).foregroundColor(.white).lineLimit(1)
                            HStack(spacing: 6) {
                                Circle().fill(room.status == "active" && !roomHasExpired(room.expires_at) ? Color.green : Color.gray)
                                    .frame(width: 7, height: 7)
                                    .scaleEffect(livePulse && room.status == "active" ? 1.35 : 0.82)
                                    .shadow(color: Color.green.opacity(livePulse && room.status == "active" ? 0.8 : 0.2), radius: 6)
                                    .onAppear { withAnimation(.easeInOut(duration: 1.15).repeatForever(autoreverses: true)) { livePulse = true } }
                                Text(room.status == "active" && !roomHasExpired(room.expires_at) ? (room.is_playing ? "المشاهدة متزامنة الآن" : "الجلسة متوقفة مؤقتاً") : "انتهت الجلسة")
                                    .font(.caption2.weight(.semibold)).foregroundColor(room.is_playing ? .green : .white.opacity(0.55))
                            }
                        }
                        Image(systemName: "dot.radiowaves.left.and.right")
                            .font(.system(size: 18, weight: .bold)).foregroundColor(roomGold)
                            .frame(width: 44, height: 44).background(roomGold.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                    }
        }
    }

    @ViewBuilder
    private var roomInfoChips: some View {
        if let room {
                    HStack(spacing: 8) {
                        roomInfoChip(icon: "film", title: room.item_title)
                        roomInfoChip(icon: "person.2.fill", title: "\(onlineCount) متصل")
                    }
        }
    }

    private var roomSelectableItems: [CatalogItem] {
        items.filter { item in
            switch selectedContentType {
            case "series": return seriesIDs.contains(item.id) && seasons.contains { $0.series_id == item.id }
            case "channel": return channelIDs.contains(item.id) && item.playableURL != nil
            default: return !seriesIDs.contains(item.id) && !channelIDs.contains(item.id) && item.playableURL != nil
            }
        }
    }
    private var roomSelectedItem: CatalogItem? { items.first { $0.id == selectedContentID } }

    @ViewBuilder
    private var roomContentPicker: some View {
        if canManagePlayback {
            VStack(alignment: .trailing, spacing: 14) {
                HStack {
                    VStack(alignment: .trailing, spacing: 3) {
                        Text("اختيار المحتوى").font(.subheadline.weight(.black)).foregroundColor(.white)
                        Text("التغيير سيظهر لجميع الموجودين في الغرفة").font(.caption2).foregroundColor(.white.opacity(0.48))
                    }
                    Spacer()
                    Image(systemName: "rectangle.stack.fill").foregroundColor(roomGold)
                        .frame(width: 38, height: 38).background(roomGold.opacity(0.11), in: RoundedRectangle(cornerRadius: 12))
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(["movie", "series", "channel"], id: \.self) { type in
                        let title = type == "movie" ? "فيلم" : (type == "series" ? "مسلسل" : "مباشر")
                        let icon = type == "movie" ? "film" : (type == "series" ? "tv" : "dot.radiowaves.left.and.right")
                        Button {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                selectedContentType = type
                                selectedContentID = ""
                                selectedEpisodeID = ""
                            }
                        } label: {
                            VStack(spacing: 7) {
                                Image(systemName: icon).font(.system(size: 16, weight: .semibold))
                                Text(title).font(.caption.weight(.bold))
                            }
                            .foregroundColor(selectedContentType == type ? .white : .white.opacity(0.58))
                            .frame(maxWidth: .infinity).frame(height: 61)
                            .background(selectedContentType == type ? roomAccent.opacity(0.82) : Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 13))
                            .overlay(RoundedRectangle(cornerRadius: 13).stroke(selectedContentType == type ? roomAccent : Color.white.opacity(0.07), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
                Menu {
                    ForEach(roomSelectableItems) { item in
                        Button(item.title) { selectedContentID = item.id; selectedEpisodeID = "" }
                    }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "chevron.down").font(.caption.weight(.bold)).foregroundColor(roomGold)
                        Spacer()
                        Text(roomSelectedItem?.title ?? "اختر من مكتبة المحتوى")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(roomSelectedItem == nil ? .white.opacity(0.48) : .white)
                            .lineLimit(1)
                        Image(systemName: "film").foregroundColor(roomGold)
                    }
                    .padding(.horizontal, 13).frame(height: 49)
                    .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 13))
                    .overlay(RoundedRectangle(cornerRadius: 13).stroke(Color.white.opacity(0.08), lineWidth: 1))
                }
                if selectedContentType == "series" && !selectedContentID.isEmpty {
                    Menu {
                        ForEach(selectedSeriesEpisodes) { episode in
                            Button("الحلقة \(episode.number) · \(episode.title)") { selectedEpisodeID = episode.id }
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "chevron.down").font(.caption.weight(.bold)).foregroundColor(roomGold)
                            Spacer()
                            Text(selectedSeriesEpisodes.first(where: { $0.id == selectedEpisodeID }).map { "الحلقة \($0.number) · \($0.title)" } ?? "اختر حلقة قابلة للتشغيل")
                                .font(.subheadline.weight(.medium)).foregroundColor(.white.opacity(selectedEpisodeID.isEmpty ? 0.48 : 0.95)).lineLimit(1)
                            Image(systemName: "play.circle").foregroundColor(roomGold)
                        }
                        .padding(.horizontal, 13).frame(height: 49)
                        .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 13))
                    }
                }
                if let item = roomSelectedItem {
                    HStack(spacing: 10) {
                        VStack(alignment: .trailing, spacing: 4) {
                            Text("المحتوى المختار").font(.caption2.weight(.bold)).foregroundColor(roomGold)
                            Text(item.title).font(.caption.weight(.semibold)).foregroundColor(.white).lineLimit(2)
                        }
                        Spacer()
                        AsyncImage(url: item.artwork) { phase in
                            if let image = phase.image { image.resizable().scaledToFill() }
                            else { ZStack { Color.white.opacity(0.06); Image(systemName: "play.rectangle").foregroundColor(roomGold) } }
                        }
                        .frame(width: 54, height: 58).clipShape(RoundedRectangle(cornerRadius: 9))
                    }
                    .padding(9).background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 13))
                }
                Button { Task { await changeRoomContent() } } label: {
                    HStack(spacing: 8) {
                        if contentChangeBusy { ProgressView().tint(.white) }
                        else { Image(systemName: "arrow.triangle.2.circlepath") }
                        Text(contentChangeBusy ? "جارٍ تحديث الغرفة…" : "تحديث المحتوى لجميع المشاهدين")
                    }
                    .font(.subheadline.weight(.bold)).foregroundColor(.white)
                    .frame(maxWidth: .infinity).frame(height: 49)
                    .background(roomAccent, in: RoundedRectangle(cornerRadius: 13))
                }
                .buttonStyle(.plain)
                .disabled(contentChangeBusy || selectedContentID.isEmpty ||
                          (selectedContentType == "series" && !selectedSeriesEpisodes.contains(where: { $0.id == selectedEpisodeID })))
                .opacity(contentChangeBusy || selectedContentID.isEmpty ||
                          (selectedContentType == "series" && !selectedSeriesEpisodes.contains(where: { $0.id == selectedEpisodeID })) ? 0.45 : 1)
            }
            .padding(15)
            .partyPanel(roomPanel)
        }
    }

    private var roomVideoSection: some View {
        ZStack(alignment: .topTrailing) {
            Group {
                if let player {
                    VideoPlayer(player: player)
                } else if let room, playableURL(for: room) == nil {
                    ZStack {
                        LinearGradient(colors: [.black, Color(red: 0.12, green: 0.035, blue: 0.055)], startPoint: .topLeading, endPoint: .bottomTrailing)
                        VStack(spacing: 10) {
                            Image(systemName: "film.slash").font(.system(size: 27)).foregroundColor(roomGold)
                            Text("المحتوى غير متاح للتشغيل حاليًا").font(.subheadline.weight(.semibold)).foregroundColor(.white)
                            Text("اختر محتوى آخر من القائمة أعلاه.").font(.caption).foregroundColor(.white.opacity(0.58))
                        }
                    }
                } else {
                    ZStack {
                        Color.black
                        VStack(spacing: 10) {
                            ProgressView().tint(roomGold)
                            Text("نجهّز شاشة المشاهدة الجماعية").font(.caption).foregroundColor(.white.opacity(0.65))
                        }
                    }
                }
            }
            .aspectRatio(16 / 9, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.white.opacity(0.09), lineWidth: 1))
            .allowsHitTesting(false)
            if let visibleReaction {
                Text(visibleReaction)
                    .font(.system(size: 54))
                    .shadow(color: .black.opacity(0.55), radius: 12, y: 5)
                    .padding(18)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .transition(.asymmetric(insertion: .scale(scale: 0.35).combined(with: .opacity), removal: .move(edge: .top).combined(with: .opacity)))
                    .allowsHitTesting(false)
            }
            Button { showFullscreen = true; fullscreenControlsVisible = true } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 13, weight: .bold)).foregroundColor(.white)
                    .padding(11).background(.black.opacity(0.7), in: Circle())
            }.padding(11).accessibilityLabel("تكبير الفيديو")
        }
    }

    @ViewBuilder
    private var roomPlaybackControls: some View {
if canControlPlayback {
    HStack(spacing: 22) {
        Button { Task { await skipPlayback(by: 10) } } label: {
            Image(systemName: "goforward.10").font(.system(size: 19, weight: .bold))
                .foregroundColor(.white).frame(width: 42, height: 42)
                .background(Color.white.opacity(0.09), in: Circle())
        }
        Button { Task { await togglePlayback() } } label: {
            Image(systemName: player?.timeControlStatus == .playing ? "pause.fill" : "play.fill")
                .font(.system(size: 19, weight: .bold)).foregroundColor(.white)
                .frame(width: 50, height: 50).background(roomAccent, in: Circle())
        }
        Button { Task { await skipPlayback(by: -10) } } label: {
            Image(systemName: "gobackward.10").font(.system(size: 19, weight: .bold))
                .foregroundColor(.white).frame(width: 42, height: 42)
                .background(Color.white.opacity(0.09), in: Circle())
        }
        Spacer()
        Label(isHost ? "تحكم المضيف" : "تحكم المشرف", systemImage: isHost ? "crown.fill" : "shield.lefthalf.filled")
            .font(.caption2.weight(.bold)).foregroundColor(roomGold)
    }
    .padding(.horizontal, 14).padding(.vertical, 9)
    .background(roomPanel, in: RoundedRectangle(cornerRadius: 16))
    .disabled(room?.status != "active")
} else {
    Label("يتحكم المضيف أو المشرف في تشغيل المشاهدة", systemImage: "lock.fill")
        .font(.caption2.weight(.medium)).foregroundColor(.white.opacity(0.48))
        .frame(maxWidth: .infinity, alignment: .trailing)
}
    }

    @ViewBuilder
    private var roomActionButtons: some View {
        if let room {
                    HStack(spacing: 9) {
                        Button { showPeople = true } label: {
                            HStack(spacing: 7) {
                                Image(systemName: "person.2.fill")
                                Text("\(onlineCount) متصل الآن")
                            }
                            .font(.caption.bold()).foregroundColor(.white)
                            .padding(.horizontal, 13).padding(.vertical, 11)
                            .background(Color.white.opacity(0.08), in: Capsule())
                        }
                        Spacer()
                        if isHost && room.status == "active" {
                            Button { Task { await shareRoomInvite() } } label: {
                                Image(systemName: "square.and.arrow.up").foregroundColor(roomGold)
                                    .frame(width: 39, height: 39).background(roomGold.opacity(0.12), in: Circle())
                            }.accessibilityLabel("مشاركة رابط الجلسة")
                            Button(role: .destructive) { confirmEnd = true } label: {
                                Image(systemName: "stop.fill").foregroundColor(.white)
                                    .frame(width: 39, height: 39).background(roomAccent, in: Circle())
                            }.accessibilityLabel("إنهاء الجلسة")
                        }
                    }
        }
    }

    @ViewBuilder
    private var roomStatusHints: some View {
        if let room {
                if playbackControlChecked && !canControlPlayback {
                    Label("المشاهدة في وضع المتابعة فقط؛ صلاحية التحكم للمضيف والمشرفين", systemImage: "info.circle")
                        .font(.caption2).foregroundColor(.white.opacity(0.5)).frame(maxWidth: .infinity, alignment: .trailing)
                }
                if room.status == "active" {
                    HStack(spacing: 8) {
                        Image(systemName: "location.circle")
                        Text("مشاركة المدينة اختيارية وتظهر لمشاركي هذه الجلسة فقط.")
                    }
                    .font(.caption2).foregroundColor(.white.opacity(0.45))
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }

    private var roomChatPanel: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
            HStack(spacing: 8) {
                VStack(alignment: .trailing, spacing: 3) {
                    Text("دردشة المجموعة").font(.headline.weight(.black)).foregroundColor(.white)
                    Text("\(messages.count) رسالة · تحديث تلقائي").font(.caption2).foregroundColor(.white.opacity(0.48))
                }
                Spacer()
                Button { showPeople = true } label: {
                    Image(systemName: "person.2").foregroundColor(roomGold)
                        .frame(width: 38, height: 38).background(roomGold.opacity(0.10), in: Circle())
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 11)

            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 11) {
                        if messages.isEmpty {
                            VStack(spacing: 9) {
                                Image(systemName: "bubble.left.and.bubble.right").font(.system(size: 28)).foregroundColor(roomGold.opacity(0.8))
                                Text("ابدأوا السهرة برسالة").font(.subheadline.bold()).foregroundColor(.white)
                                Text("شاركوا تعليقاتكم وانطباعاتكم أثناء المشاهدة").font(.caption).foregroundColor(.white.opacity(0.5))
                            }
                            .frame(maxWidth: .infinity).padding(.vertical, 22)
                        }
                        ForEach(messages) { message in
                            let mine = message.sender_user_id == session.currentUserID
                            let sender = people.first(where: { $0.user_id == message.sender_user_id })?.display_name ?? (mine ? "أنت" : "مشاهد")
                            HStack(alignment: .bottom, spacing: 8) {
                                if mine { Spacer(minLength: 48) }
                                if !mine {
                                    Circle().fill(Color.white.opacity(0.09))
                                        .frame(width: 29, height: 29)
                                        .overlay(Text(String(sender.prefix(1))).font(.caption.bold()).foregroundColor(roomGold))
                                }
                                VStack(alignment: mine ? .trailing : .leading, spacing: 5) {
                                    HStack(spacing: 7) {
                                        Text(mine ? "أنت" : sender).font(.caption2.weight(.bold))
                                        Text(messageTime(message.created_at)).font(.system(size: 9, weight: .medium, design: .rounded))
                                            .foregroundColor(.white.opacity(0.38))
                                    }
                                    .foregroundColor(mine ? roomGold : .white.opacity(0.58))
                                    Text(message.body).font(.subheadline).foregroundColor(.white)
                                        .multilineTextAlignment(mine ? .trailing : .leading)
                                        .padding(.horizontal, 13).padding(.vertical, 10)
                                        .background(mine ? roomAccent : Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 16))
                                }
                                if !mine { Spacer(minLength: 48) }
                            }
                            .frame(maxWidth: .infinity)
                            .id(message.id)
                            .transition(.asymmetric(insertion: .move(edge: mine ? .trailing : .leading).combined(with: .opacity), removal: .opacity))
                        }
                    }
                    .padding(.horizontal, 15).padding(.bottom, 12)
                }
                .onChange(of: messages.count) { _ in
                    if let last = messages.last { withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(last.id, anchor: .bottom) } }
                }
            }
            .frame(minHeight: 115, maxHeight: .infinity)

            HStack(spacing: 7) {
                Text("تفاعل سريع").font(.system(size: 10, weight: .bold)).foregroundColor(.white.opacity(0.42))
                Spacer(minLength: 4)
                ForEach(["❤️", "😂", "🔥", "👏", "😮"], id: \.self) { reaction in
                    Button {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.52)) { highlightedReaction = reaction }
                        Task {
                            await sendQuickReaction(reaction)
                            withAnimation(.easeOut(duration: 0.2)) { highlightedReaction = nil }
                        }
                    } label: {
                        Text(reaction).font(.system(size: 18))
                            .frame(width: 37, height: 34)
                            .background(highlightedReaction == reaction ? roomGold.opacity(0.20) : Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 11))
                            .scaleEffect(highlightedReaction == reaction ? 1.14 : 1)
                            .overlay(RoundedRectangle(cornerRadius: 11).stroke(Color.white.opacity(0.055), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .disabled(busy || room?.status != "active")
                    .accessibilityLabel("إرسال تفاعل \(reaction)")
                }
            }
            .padding(.horizontal, 15).padding(.top, 7)

            if let error {
                Text(error).font(.caption).foregroundColor(Color(red: 1, green: 0.48, blue: 0.48))
                    .frame(maxWidth: .infinity, alignment: .trailing).padding(.horizontal, 15).padding(.top, 5)
            }
            HStack(spacing: 10) {
                Button { Task { await send() } } label: {
                    Group {
                        if busy {
                            ProgressView().tint(.white)
                        } else {
                            Image(systemName: "paperplane.fill").font(.system(size: 15, weight: .bold))
                        }
                    }
                    .foregroundColor(.white).frame(width: 44, height: 44)
                    .background(roomAccent, in: Circle())
                }
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || busy || room?.status != "active")
                .opacity(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.45 : 1)
                VStack(alignment: .trailing, spacing: 3) {
                    TextField("اكتب رسالتك للمجموعة…", text: $draft)
                        .textFieldStyle(.plain).submitLabel(.send)
                        .onSubmit { Task { await send() } }
                        .onChange(of: draft) { value in
                            if value.count > 500 { draft = String(value.prefix(500)) }
                        }
                        .multilineTextAlignment(.trailing).foregroundColor(.white)
                    Text("\(draft.count)/500")
                        .font(.system(size: 9, weight: .medium, design: .rounded))
                        .foregroundColor(.white.opacity(0.35))
                }
                .padding(.horizontal, 15).padding(.vertical, 9)
                .background(Color.white.opacity(0.07), in: Capsule())
            }
            .padding(.horizontal, 14).padding(.top, 9).padding(.bottom, 12)
            .background(roomPanel)
        }
        .frame(maxHeight: .infinity)
    }

    private var peopleSheet: some View {
    NavigationView {
        ZStack {
            roomBackground.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .trailing, spacing: 18) {
                    VStack(alignment: .trailing, spacing: 12) {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(onlineCount) / \(people.count)")
                                    .font(.system(size: 27, weight: .black, design: .rounded))
                                    .foregroundColor(.white)
                                Text("متصلون الآن").font(.caption).foregroundColor(.white.opacity(0.55))
                            }
                            Spacer()
                            ZStack {
                                Circle().fill(roomGold.opacity(0.13)).frame(width: 54, height: 54)
                                Image(systemName: "person.2.fill").font(.system(size: 21, weight: .bold)).foregroundColor(roomGold)
                            }
                        }
                        GeometryReader { proxy in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.08))
                                Capsule().fill(LinearGradient(colors: [roomGold, roomAccent], startPoint: .leading, endPoint: .trailing))
                                    .frame(width: proxy.size.width * (people.isEmpty ? 0 : CGFloat(onlineCount) / CGFloat(people.count)))
                            }
                        }.frame(height: 6)
                        HStack(spacing: 14) {
                            Label("متصل \(onlineCount)", systemImage: "circle.fill").foregroundColor(.green)
                            Label("غير متصل \(people.count - onlineCount)", systemImage: "circle.fill").foregroundColor(.white.opacity(0.45))
                            Spacer()
                        }.font(.caption2.weight(.semibold))
                    }
                    .partyPanel(roomPanel)

                    if people.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "person.3.sequence.fill").font(.system(size: 34)).foregroundColor(roomGold)
                            Text("بانتظار المشاركين").font(.headline).foregroundColor(.white)
                            Text("سيظهر الأصدقاء هنا عند انضمامهم إلى الجلسة.")
                                .font(.caption).foregroundColor(.white.opacity(0.55)).multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 34).partyPanel(roomPanel)
                    } else {
                        HStack {
                            Text("قائمة المشاركين").font(.headline.weight(.bold)).foregroundColor(.white)
                            Spacer()
                            Text("\(people.count) أعضاء").font(.caption).foregroundColor(.white.opacity(0.48))
                        }
                        ForEach(people) { person in
                            HStack(spacing: 12) {
                                VStack(alignment: .trailing, spacing: 5) {
                                    HStack(spacing: 7) {
                                        Text(person.display_name).font(.subheadline.weight(.bold)).foregroundColor(.white)
                                        if person.is_host {
                                            Label("المضيف", systemImage: "crown.fill")
                                                .font(.system(size: 10, weight: .bold)).foregroundColor(roomGold)
                                                .padding(.horizontal, 8).padding(.vertical, 4)
                                                .background(roomGold.opacity(0.12), in: Capsule())
                                        } else if person.is_moderator {
                                            Label("مشرف", systemImage: "shield.lefthalf.filled")
                                                .font(.system(size: 10, weight: .bold)).foregroundColor(.cyan)
                                                .padding(.horizontal, 8).padding(.vertical, 4)
                                                .background(Color.cyan.opacity(0.10), in: Capsule())
                                        }
                                    }
                                    HStack(spacing: 5) {
                                        Image(systemName: person.is_present ? "checkmark.circle.fill" : "moon.zzz.fill")
                                        Text(person.is_present ? "متصل الآن" : "غير متصل")
                                        if let city = person.city, !city.isEmpty {
                                            Text("·")
                                            Text(city).lineLimit(1)
                                        }
                                    }
                                    .font(.caption2).foregroundColor(person.is_present ? .green : .white.opacity(0.45))
                                    if isHost && !person.is_host {
                                        Button {
                                            Task { await setModerator(person, enabled: !person.is_moderator) }
                                        } label: {
                                            HStack(spacing: 5) {
                                                if moderatorActionUserID == person.user_id {
                                                    ProgressView().tint(.white)
                                                } else {
                                                    Image(systemName: person.is_moderator ? "person.badge.minus" : "shield.lefthalf.filled")
                                                }
                                                Text(person.is_moderator ? "إزالة الإشراف" : "تعيين مشرف")
                                            }
                                            .font(.caption2.weight(.bold)).foregroundColor(person.is_moderator ? .orange : .cyan)
                                            .padding(.horizontal, 10).padding(.vertical, 7)
                                            .background((person.is_moderator ? Color.orange : Color.cyan).opacity(0.10), in: Capsule())
                                        }
                                        .disabled(moderatorActionUserID != nil)
                                    }
                                }
                                Spacer(minLength: 8)
                                ZStack(alignment: .bottomTrailing) {
                                    Circle().fill(person.is_host ? roomGold.opacity(0.16) : Color.white.opacity(0.08))
                                        .frame(width: 48, height: 48)
                                    Text(participantInitials(person.display_name))
                                        .font(.system(size: 15, weight: .black, design: .rounded))
                                        .foregroundColor(person.is_host ? roomGold : .white.opacity(0.85))
                                        .frame(width: 48, height: 48)
                                    Circle().fill(person.is_present ? Color.green : Color.gray)
                                        .frame(width: 11, height: 11)
                                        .overlay(Circle().stroke(roomPanel, lineWidth: 2))
                                }
                                .accessibilityLabel("\(person.display_name)، \(person.is_present ? "متصل" : "غير متصل")")
                            }
                            .padding(14).background(roomPanel, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(person.is_host ? roomGold.opacity(0.28) : Color.white.opacity(0.055), lineWidth: 1))
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel("\(person.display_name)، \(person.is_host ? "المضيف، " : (person.is_moderator ? "مشرف، " : ""))\(person.is_present ? "متصل" : "غير متصل")")
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                        }
                    }
                    Text("تعكس الحالة مؤشر الحضور المرسل من الجهاز، وقد تتأخر لحظات قبل تحديثها.")
                        .font(.caption2).foregroundColor(.white.opacity(0.38))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .padding(16)
            }
        }
        .navigationTitle("مشاهدو الجلسة")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("إغلاق") { showPeople = false }.foregroundColor(roomGold) } }
    }
    .preferredColorScheme(.dark)
    }

    private var fullscreenContent: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black.ignoresSafeArea()
                if let player {
                    VideoPlayer(player: player)
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                }
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        fullscreenControlsVisible = true
                    }
                    scheduleFullscreenControlsHide()
                } label: {
                    Color.clear.contentShape(Rectangle())
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(fullscreenControlsVisible ? "إخفاء أدوات الفيديو" : "إظهار أدوات الفيديو")
                // علامة العز TV ثابتة في أعلى الواجهة العربية.
                // It stays visible even when playback controls are hidden.
                VStack {
                    HStack(spacing: 8) {
                        Image(systemName: "play.rectangle.fill")
                            .font(.system(size: 16, weight: .black))
                            .foregroundColor(.white)
                            .frame(width: 31, height: 31)
                            .background(roomAccent, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        Text("العز")
                            .font(.system(size: 20, weight: .black, design: .rounded))
                            .foregroundColor(.white)
                            .shadow(color: .black.opacity(0.55), radius: 8, y: 2)
                    }
                    .padding(.leading, 22)
                    .padding(.top, max(geometry.safeAreaInsets.top, 18) + 10)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .allowsHitTesting(false)

                if fullscreenControlsVisible {
                    VStack(spacing: 0) {
                        HStack {
                            Spacer()
                            Button { showFullscreen = false } label: {
                                Image(systemName: "arrow.down.right.and.arrow.up.left")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundColor(.white)
                                    .frame(width: 44, height: 44)
                                    .background(.black.opacity(0.55), in: Circle())
                            }
                            .accessibilityLabel("إغلاق ملء الشاشة")
                        }
                        .padding(.horizontal, 22).padding(.top, max(geometry.safeAreaInsets.top, 18) + 8)
                        Spacer()
                        VStack(spacing: 15) {
                            if canControlPlayback {
                                HStack(spacing: 30) {
                                    Button { Task { await skipPlayback(by: 10) } } label: {
                                        Image(systemName: "goforward.10").font(.title2.bold())
                                            .foregroundColor(.white).frame(width: 52, height: 52)
                                            .background(.black.opacity(0.58), in: Circle())
                                    }
                                    Button { Task { await togglePlayback() } } label: {
                                        Image(systemName: player?.timeControlStatus == .playing ? "pause.fill" : "play.fill")
                                            .font(.title.bold()).foregroundColor(.white)
                                            .frame(width: 66, height: 66).background(roomAccent, in: Circle())
                                    }
                                    Button { Task { await skipPlayback(by: -10) } } label: {
                                        Image(systemName: "gobackward.10").font(.title2.bold())
                                            .foregroundColor(.white).frame(width: 52, height: 52)
                                            .background(.black.opacity(0.58), in: Circle())
                                    }
                                }
                            } else {
                                Label("المضيف يتحكم في التشغيل", systemImage: "lock.fill")
                                    .font(.caption.weight(.semibold)).foregroundColor(.white)
                                    .padding(.horizontal, 15).padding(.vertical, 11)
                                    .background(.black.opacity(0.58), in: Capsule())
                            }
                            HStack(spacing: 7) {
                                Image(systemName: "person.2.fill")
                                Text("\(onlineCount) متصلون")
                                Circle().fill(Color.white.opacity(0.5)).frame(width: 3, height: 3)
                                Text("اضغط على الفيديو لإخفاء الأدوات")
                            }
                            .font(.caption2.weight(.medium)).foregroundColor(.white.opacity(0.75))
                        }
                        .padding(.bottom, max(geometry.safeAreaInsets.bottom, 18) + 12)
                    }
                    .background {
                        LinearGradient(stops: [
                            .init(color: .black.opacity(0.68), location: 0),
                            .init(color: .clear, location: 0.34),
                            .init(color: .clear, location: 0.58),
                            .init(color: .black.opacity(0.7), location: 1)
                        ], startPoint: .top, endPoint: .bottom)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                    }
                    .transition(.opacity)
                }
            }
            .ignoresSafeArea()
            .statusBarHidden(true)
        }
        .onAppear { scheduleFullscreenControlsHide() }
        .onChange(of: fullscreenControlsVisible) { visible in
            if visible { scheduleFullscreenControlsHide() }
            else { fullscreenHideTask?.cancel(); fullscreenHideTask = nil }
        }
        .onDisappear { fullscreenHideTask?.cancel(); fullscreenHideTask = nil }
        .preferredColorScheme(.dark)
    }

    private func scheduleFullscreenControlsHide() {
        fullscreenHideTask?.cancel()
        fullscreenHideTask = Task {
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.25)) { fullscreenControlsVisible = false }
        }
    }

    private var quickReactionsBar: some View {
        HStack(spacing: 9) {
            Text("تفاعل مباشر").font(.caption2.weight(.bold)).foregroundColor(.white.opacity(0.48))
            Spacer(minLength: 2)
            ForEach([("👏", "تصفيق"), ("😂", "ضحك"), ("😮", "دهشة"), ("❤️", "إعجاب")], id: \.0) { reaction, title in
                Button {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.52)) { highlightedReaction = reaction }
                    Task {
                        await sendQuickReaction(reaction)
                        withAnimation(.easeOut(duration: 0.2)) { highlightedReaction = nil }
                    }
                } label: {
                    Text(reaction).font(.system(size: 21))
                        .frame(width: 43, height: 40)
                        .background(highlightedReaction == reaction ? roomGold.opacity(0.22) : Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.06), lineWidth: 1))
                        .scaleEffect(highlightedReaction == reaction ? 1.12 : 1)
                }
                .buttonStyle(.plain)
                .disabled(busy || room?.status != "active")
                .accessibilityLabel(title)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(roomPanel, in: RoundedRectangle(cornerRadius: 15))
    }

    private var syncStatusPanel: some View {
        HStack(spacing: 8) {
            Image(systemName: syncStatusText == "متزامن" ? "checkmark.icloud.fill" : "arrow.triangle.2.circlepath.icloud")
                .foregroundColor(syncStatusText == "متزامن" ? .green : roomGold)
            Text("حالة المزامنة").foregroundColor(.white.opacity(0.55))
            Spacer()
            Text(syncStatusText).fontWeight(.bold).foregroundColor(syncStatusText == "متزامن" ? .green : roomGold)
        }
        .font(.caption2)
        .padding(.horizontal, 13).padding(.vertical, 10)
        .background(roomPanel.opacity(0.9), in: RoundedRectangle(cornerRadius: 13))
    }

    private func configurePlaybackAudioSession() {
        do {
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(.playback, mode: .moviePlayback, options: [.allowAirPlay])
            try audioSession.setActive(true)
        } catch {
            self.error = "تعذر تهيئة صوت المشغل: \\(error.localizedDescription)"
        }
    }

    private func roomInfoChip(icon: String, title: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
            Text(title).lineLimit(1)
        }
        .font(.caption2.weight(.semibold)).foregroundColor(.white.opacity(0.75))
        .padding(.horizontal, 11).padding(.vertical, 8)
        .background(Color.white.opacity(0.07), in: Capsule())
    }

    private func playableURL(for room: WatchRoomRecord) -> URL? {
        if room.item_type == "episode" { return episodes.first(where: { $0.id == room.item_id })?.playableURL }
        return items.first(where: { $0.id == room.item_id })?.playableURL
    }
    private func persistPlaybackBeforeBackground() {
        guard canManagePlayback, let player else { return }
        let seconds = player.currentTime().seconds
        guard seconds.isFinite else { return }
        let wasPlaying = player.timeControlStatus == .playing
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
                    playing: wasPlaying,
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
            let previousRoom = room
            let isFirstRoomLoad = previousRoom == nil
            room = latestRoom
            if let previousRoom,
               previousRoom.item_type != latestRoom.item_type || previousRoom.item_id != latestRoom.item_id {
                player?.pause()
                player = nil
                lastRoomVersion = -1
            }
            if isFirstRoomLoad {
                if latestRoom.item_type == "episode",
                   let episode = episodes.first(where: { $0.id == latestRoom.item_id }),
                   let season = seasons.first(where: { $0.id == episode.season_id }) {
                    selectedContentType = "series"
                    selectedContentID = season.series_id
                    selectedEpisodeID = episode.id
                } else {
                    selectedContentType = latestRoom.item_type
                    selectedContentID = latestRoom.item_id
                }
            }

            if now.timeIntervalSince(lastMessagesRefresh) >= 10 {
                let latestMessages = try await Backend.shared.watchRoomMessages(id: roomID, accessToken: token)
                if !messages.isEmpty {
                    let knownIDs = Set(messages.map(\.id))
                    if let incomingReaction = latestMessages.last(where: { !knownIDs.contains($0.id) && ["👏", "😂", "😮", "❤️", "🔥"].contains($0.body) }) {
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.62)) { visibleReaction = incomingReaction.body }
                        Task {
                            try? await Task.sleep(nanoseconds: 2_000_000_000)
                            if visibleReaction == incomingReaction.body {
                                withAnimation(.easeOut(duration: 0.25)) { visibleReaction = nil }
                            }
                        }
                    }
                }
                withAnimation(.easeOut(duration: 0.22)) { messages = latestMessages }
                lastMessagesRefresh = now
            }
            if now.timeIntervalSince(lastPeopleRefresh) >= 5 {
                let latestPeople = try await Backend.shared.watchRoomPeople(id: roomID, accessToken: token)
                withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) { people = latestPeople }
                lastPeopleRefresh = now
            }
            error = nil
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
                configurePlaybackAudioSession()
                let newPlayer = AVPlayer(url: url)
                player = newPlayer
                // Restore the persisted room position before resuming playback.
                let savedPosition = Double(max(0, latestRoom.playback_position_ms)) / 1000.0
                if savedPosition.isFinite && savedPosition > 0 {
                    await newPlayer.seek(to: CMTime(seconds: savedPosition, preferredTimescale: 600))
                }
                lastRoomVersion = latestRoom.state_version
                syncStatusText = "متزامن"
                if latestRoom.is_playing { newPlayer.play() }
            }
            guard let player else { return }
            let mayControl = latestRoom.host_user_id == session.currentUserID ||
                people.contains { $0.user_id == session.currentUserID && $0.is_moderator }
            canControlPlayback = mayControl
            playbackControlChecked = true

            // Playback changes are published only by an explicit host/moderator
            // command. Every participant polls the authoritative room version
            // and applies that command to their local player.
            if latestRoom.state_version != lastRoomVersion {
                lastRoomVersion = latestRoom.state_version
                let target = Double(max(0, latestRoom.playback_position_ms)) / 1000.0
                let current = player.currentTime().seconds
                let drift = current.isFinite ? abs(current - target) : .infinity
                syncStatusText = drift > 1.0 ? "جارٍ تصحيح فرق التوقيت" : "متزامن"
                if !current.isFinite || drift > 1.0 {
                    await player.seek(to: CMTime(seconds: target, preferredTimescale: 600))
                }
                syncStatusText = "متزامن"
                if latestRoom.is_playing { player.play() } else { player.pause() }
            }
        } catch { self.error = error.localizedDescription }
    }
    private func changeRoomContent() async {
        guard canManagePlayback, !contentChangeBusy else { return }
        let itemType: String
        let itemID: String
        let itemTitle: String
        if selectedContentType == "series" {
            guard let episode = selectedSeriesEpisodes.first(where: { $0.id == selectedEpisodeID }),
                  episode.playableURL != nil else {
                error = "اختر حلقة متاحة للتشغيل."
                return
            }
            itemType = "episode"
            itemID = episode.id
            itemTitle = episode.title
        } else {
            guard let item = items.first(where: { $0.id == selectedContentID }),
                  item.playableURL != nil else {
                error = "المحتوى المحدد لا يحتوي على رابط تشغيل صالح."
                return
            }
            itemType = selectedContentType
            itemID = item.id
            itemTitle = item.title
        }

        contentChangeBusy = true
        defer { contentChangeBusy = false }
        do {
            let token = try await session.validAccessToken()
            _ = try await Backend.shared.setWatchRoomContent(
                roomID: roomID, itemType: itemType, itemID: itemID,
                itemTitle: itemTitle, accessToken: token
            )
            let updatedRoom = try await Backend.shared.watchRoom(id: roomID, accessToken: token)
            player?.pause()
            player = nil
            room = updatedRoom
            lastRoomVersion = updatedRoom.state_version
            if let url = playableURL(for: updatedRoom) {
                configurePlaybackAudioSession()
                let newPlayer = AVPlayer(url: url)
                player = newPlayer
                newPlayer.play()
                _ = try await Backend.shared.updateWatchRoom(
                    roomID: roomID, positionMS: 0, playing: true, rate: 1.0,
                    deviceID: Backend.shared.watchPartyDeviceID(), accessToken: token
                )
            }
            lastMessagesRefresh = .distantPast
            error = nil
            await refresh()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func togglePlayback() async {
        guard canControlPlayback, let player else { return }
        let position = player.currentTime().seconds
        guard position.isFinite else { return }
        await publishPlaybackCommand(position: max(0, position), playing: player.timeControlStatus != .playing)
    }

    private func skipPlayback(by seconds: Double) async {
        guard canControlPlayback, let player else { return }
        let current = player.currentTime().seconds
        guard current.isFinite else { return }
        await publishPlaybackCommand(position: max(0, current + seconds), playing: player.timeControlStatus == .playing)
    }

    private func publishPlaybackCommand(position: Double, playing: Bool) async {
        guard canControlPlayback, room?.status == "active" else { return }
        guard let player else { return }
        let target = max(0, position)
        do {
            let token = try await session.validAccessToken()
            let accepted = try await Backend.shared.updateWatchRoom(
                roomID: roomID,
                positionMS: Int64(target * 1000),
                playing: playing,
                rate: 1.0,
                deviceID: Backend.shared.watchPartyDeviceID(),
                accessToken: token
            )
            guard accepted else { throw BackendError.server("تعذر اعتماد أمر المزامنة.") }
            await player.seek(to: CMTime(seconds: target, preferredTimescale: 600))
            if playing { player.play() } else { player.pause() }
            await refresh()
        } catch {
            let message = error.localizedDescription
            await refresh()
            self.error = message
        }
    }

    private func setModerator(_ person: WatchRoomPerson, enabled: Bool) async {
        guard isHost, !person.is_host, moderatorActionUserID == nil else { return }
        moderatorActionUserID = person.user_id
        defer { moderatorActionUserID = nil }
        do {
            let token = try await session.validAccessToken()
            try await Backend.shared.setWatchRoomModerator(
                roomID: roomID, userID: person.user_id, isModerator: enabled, accessToken: token
            )
            let updated = try await Backend.shared.watchRoomPeople(id: roomID, accessToken: token)
            withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) { people = updated }
            lastPeopleRefresh = Date()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func sendQuickReaction(_ reaction: String) async {
        guard !busy, room?.status == "active" else { return }
        busy = true
        error = nil
        defer { busy = false }
        do {
            let token = try await session.validAccessToken()
            try await Backend.shared.sendWatchRoomMessage(
                roomID: roomID, userID: session.currentUserID, body: reaction, accessToken: token
            )
            lastMessagesRefresh = .distantPast
            await refresh()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func send() async {
        guard !busy else { return }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 500, room?.status == "active" else { return }
        busy = true
        error = nil
        defer { busy = false }
        do {
            let token = try await session.validAccessToken()
            try await Backend.shared.sendWatchRoomMessage(roomID: roomID, userID: session.currentUserID, body: text, accessToken: token)
            draft = ""
            await refresh()
        } catch { self.error = error.localizedDescription }
    }

    private func messageTime(_ raw: String) -> String {
        let precise = ISO8601DateFormatter()
        precise.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = precise.date(from: raw) ?? ISO8601DateFormatter().date(from: raw)
        guard let date else { return "" }
        return alezzArabicDate(date, withTime: true)
    }
    private func leaveRoom() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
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
        } catch {
            // The local back action must remain usable even if presence cleanup is temporarily unavailable.
            player?.pause()
            dismiss()
        }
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

struct ViewerNotificationRecord: Decodable, Identifiable {
    let id: String
    let title: String
    let body: String?
    let notification_type: String?
    let item_type: String?
    let item_id: String?
    let read_at: String?
    let created_at: String
}
extension Backend {
    func viewerNotifications(accessToken: String) async throws -> [ViewerNotificationRecord] {
        let data = try await request(path: "rest/v1/aseel_notifications?select=id,title,body,notification_type,item_type,item_id,read_at,created_at&order=created_at.desc&limit=100", token: accessToken)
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
    let items: [CatalogItem]
    let episodes: [CatalogEpisode]
    let seasons: [CatalogSeason]
    let onOpenContent: (CatalogItem) -> Void
    @State private var rows: [ViewerNotificationRecord] = []
    @State private var error: String?
    @State private var loading = false
    @State private var markingAll = false
    @State private var filter = "all"
    @Environment(\.dismiss) private var dismiss

    private let accent = Cinema.red
    private var unreadCount: Int { rows.filter { $0.read_at == nil }.count }
    private var visibleRows: [ViewerNotificationRecord] {
        switch filter {
        case "unread": return rows.filter { $0.read_at == nil }
        case "read": return rows.filter { $0.read_at != nil }
        default: return rows
        }
    }

    var body: some View {
        NavigationView {
            ZStack {
                Cinema.bg.ignoresSafeArea()
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .trailing, spacing: 18) {
                        header
                        filterBar
                        if loading && rows.isEmpty {
                            ProgressView().tint(Cinema.red).padding(.top, 55)
                        } else if let error, rows.isEmpty {
                            emptyState(icon: "wifi.exclamationmark", title: "تعذر تحميل الإشعارات", message: error, action: { Task { await load() } })
                        } else if visibleRows.isEmpty {
                            emptyState(icon: "bell.slash", title: filter == "unread" ? "لا توجد إشعارات غير مقروءة" : "لا توجد إشعارات حالياً", message: "ستظهر هنا تنبيهات حسابك ونشاطك في العز TV.")
                        } else {
                            HStack {
                                Text("\(visibleRows.count) إشعار")
                                    .font(.caption.weight(.semibold)).foregroundColor(Cinema.muted)
                                Spacer()
                                Text(filter == "unread" ? "تحتاج إلى مراجعتك" : "الأحدث أولاً")
                                    .font(.caption.weight(.medium)).foregroundColor(Cinema.muted)
                            }
                            LazyVStack(spacing: 11) {
                                ForEach(visibleRows) { row in notificationCard(row) }
                            }
                        }
                        if let error, !rows.isEmpty {
                            Text(error).font(.caption).foregroundColor(Cinema.red).frame(maxWidth: .infinity, alignment: .trailing)
                        }
                    }
                    .padding(.horizontal, 17)
                    .padding(.top, 18)
                    .padding(.bottom, 35)
                    .frame(maxWidth: 680)
                    .frame(maxWidth: .infinity)
                }
                .refreshable { await load() }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("الإشعارات").font(.headline.weight(.bold)).foregroundColor(Cinema.primaryText)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("إغلاق") { dismiss() }.foregroundColor(Cinema.primaryText)
                }
            }
            .environment(\.layoutDirection, .rightToLeft)
            .tint(Cinema.red)
            .task { await load() }
        }
        .navigationViewStyle(.stack)
    }

    private var header: some View {
        VStack(alignment: .trailing, spacing: 13) {
            HStack(spacing: 10) {
                Spacer()
                if unreadCount > 0 {
                    Button {
                        Task { await markAllRead() }
                    } label: {
                        HStack(spacing: 6) {
                            if markingAll { ProgressView().tint(.white).scaleEffect(0.8) }
                            Text("قراءة الكل")
                        }
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 13).frame(height: 36)
                        .background(Cinema.panel, in: Capsule())
                    }
                    .disabled(markingAll)
                }
                VStack(alignment: .trailing, spacing: 4) {
                    Text("مركز التنبيهات")
                        .font(.system(size: 25, weight: .black)).foregroundColor(Cinema.primaryText)
                    Text(unreadCount == 0 ? "أنت على اطلاع بكل جديد" : "لديك \(unreadCount) إشعار غير مقروء")
                        .font(.system(size: 13, weight: .medium)).foregroundColor(Cinema.muted)
                }
                Image(systemName: "bell.badge.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundColor(accent)
                    .frame(width: 48, height: 48)
                    .background(accent.opacity(0.13), in: RoundedRectangle(cornerRadius: 15))
            }
            .padding(16)
            .background(Cinema.surface, in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(Cinema.stroke, lineWidth: 1))
        }
    }

    private var filterBar: some View {
        HStack(spacing: 8) {
            filterButton("الكل", value: "all", count: rows.count)
            filterButton("غير مقروء", value: "unread", count: unreadCount)
            filterButton("مقروء", value: "read", count: rows.count - unreadCount)
        }
        .frame(maxWidth: .infinity)
    }

    private func filterButton(_ title: String, value: String, count: Int) -> some View {
        Button { withAnimation(.easeInOut(duration: 0.18)) { filter = value } } label: {
            HStack(spacing: 5) {
                Text(title)
                Text("\(count)").foregroundColor(filter == value ? .white.opacity(0.75) : .white.opacity(0.38))
            }
            .font(.system(size: 12, weight: .bold))
            .foregroundColor(filter == value ? .white : Cinema.muted)
            .padding(.horizontal, 13).frame(height: 37)
            .background(filter == value ? accent : Cinema.panel, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func linkedContent(for row: ViewerNotificationRecord) -> CatalogItem? {
        guard let id = row.item_id, !id.isEmpty else { return nil }
        let type = (row.item_type ?? "").lowercased()
        if type == "episode" {
            guard let episode = episodes.first(where: { $0.id == id }),
                  let season = seasons.first(where: { $0.id == episode.season_id }) else { return nil }
            return items.first(where: { $0.id == season.series_id })
        }
        return items.first(where: { $0.id == id })
    }

    private func contentKindLabel(_ row: ViewerNotificationRecord, item: CatalogItem?) -> String {
        switch (row.item_type ?? "").lowercased() {
        case "movie": return "فيلم جديد"
        case "series": return "مسلسل جديد"
        case "channel": return "قناة مباشرة"
        case "episode": return "حلقة جديدة"
        default:
            if let item, item.isChannel { return "بث مباشر" }
            return "تحديث من العز TV"
        }
    }

    private func notificationCard(_ row: ViewerNotificationRecord) -> some View {
        let unread = row.read_at == nil
        let item = linkedContent(for: row)
        return VStack(alignment: .trailing, spacing: 12) {
            Button { Task { await markRead(row) } } label: {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .trailing, spacing: 7) {
                        HStack(spacing: 7) {
                            if unread {
                                Text("جديد")
                                    .font(.system(size: 9, weight: .heavy))
                                    .foregroundColor(Cinema.red)
                                    .padding(.horizontal, 8).padding(.vertical, 4)
                                    .background(Cinema.red.opacity(0.12), in: Capsule())
                            }
                            Spacer(minLength: 0)
                            Text(contentKindLabel(row, item: item))
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(Cinema.gold)
                        }
                        Text(row.title)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(Cinema.primaryText)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                        Text(row.body ?? "")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(Cinema.muted)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                        Text(dateText(row.created_at))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(Cinema.muted.opacity(0.8))
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    if let item, let artwork = item.artwork {
                        AsyncImage(url: artwork) { phase in
                            if let image = phase.image {
                                image.resizable().scaledToFill()
                            } else {
                                notificationArtworkPlaceholder(item: item)
                            }
                        }
                        .frame(width: 76, height: 104)
                        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    } else {
                        Image(systemName: notificationIcon(row.notification_type))
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundColor(Cinema.red)
                            .frame(width: 54, height: 54)
                            .background(Cinema.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if let item {
                Button {
                    Task { await markRead(row) }
                    onOpenContent(item)
                    dismiss()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: item.isChannel ? "dot.radiowaves.left.and.right" : "play.fill")
                        Text(item.isChannel ? "شاهد البث الآن" : "شاهد الآن")
                        Spacer()
                        Text(item.title).lineLimit(1)
                    }
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 14)
                    .frame(height: 42)
                    .background(Cinema.red, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .background(Cinema.surface, in: RoundedRectangle(cornerRadius: 19, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 19, style: .continuous).stroke(unread ? Cinema.red.opacity(0.24) : Cinema.stroke, lineWidth: 1))
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func notificationArtworkPlaceholder(item: CatalogItem) -> some View {
        ZStack {
            Cinema.panel
            Image(systemName: item.isChannel ? "dot.radiowaves.left.and.right" : "film")
                .font(.title2)
                .foregroundColor(Cinema.gold)
        }
    }

    private func notificationIcon(_ type: String?) -> String {
        switch (type ?? "").lowercased() {
        case "security", "login": return "lock.shield.fill"
        case "subscription", "payment": return "creditcard.fill"
        case "watch_party", "party": return "person.2.wave.2.fill"
        case "system", "update": return "sparkles"
        default: return "bell.fill"
        }
    }

    private func dateText(_ value: String) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = formatter.date(from: value) ?? ISO8601DateFormatter().date(from: value)
        guard let date else { return value }
        return alezzArabicDate(date, withTime: true)
    }

    private func emptyState(icon: String, title: String, message: String, action: (() -> Void)? = nil) -> some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 35)).foregroundColor(Cinema.muted)
            Text(title).font(.headline).foregroundColor(Cinema.primaryText)
            Text(message).font(.subheadline).foregroundColor(Cinema.muted).multilineTextAlignment(.center)
            if let action {
                Button(action: action) {
                    Label("إعادة المحاولة", systemImage: "arrow.clockwise")
                        .font(.subheadline.weight(.bold)).foregroundColor(.white)
                        .padding(.horizontal, 18).frame(height: 42).background(accent, in: Capsule())
                }
            }
        }
        .frame(maxWidth: .infinity).padding(.vertical, 55)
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
            if let index = rows.firstIndex(where: { $0.id == row.id }) {
                // Update locally first so the unread state responds immediately.
                rows[index] = ViewerNotificationRecord(id: row.id, title: row.title, body: row.body ?? "",
                    notification_type: row.notification_type, item_type: row.item_type, item_id: row.item_id,
                    read_at: ISO8601DateFormatter().string(from: Date()), created_at: row.created_at)
            }
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    private func markAllRead() async {
        guard unreadCount > 0 else { return }
        markingAll = true
        defer { markingAll = false }
        do {
            let token = try await session.validAccessToken()
            try await Backend.shared.markAllViewerNotificationsRead(accessToken: token)
            let timestamp = ISO8601DateFormatter().string(from: Date())
            rows = rows.map { row in
                guard row.read_at == nil else { return row }
                return ViewerNotificationRecord(id: row.id, title: row.title, body: row.body,
                    notification_type: row.notification_type, item_type: row.item_type, item_id: row.item_id,
                    read_at: timestamp, created_at: row.created_at)
            }
            error = nil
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

    func deleteWatchHistoryRecord(id: String, userID: String, accessToken: String) async throws {
        _ = try await request(path: "rest/v1/aseel_watch_history?id=eq.\(id)&user_id=eq.\(userID)", method: "DELETE", token: accessToken,
                              extraHeaders: ["Prefer": "return=minimal"])
    }

    func deleteAllWatchHistory(userID: String, accessToken: String) async throws {
        _ = try await request(path: "rest/v1/aseel_watch_history?user_id=eq.\(userID)", method: "DELETE", token: accessToken,
                              extraHeaders: ["Prefer": "return=minimal"])
    }
}
struct ViewerWatchHistoryView: View {
    @ObservedObject var session: SessionStore
    let userID: String
    let profileID: String
    let items: [CatalogItem]
    let episodes: [CatalogEpisode]
    @State private var rows: [WatchHistoryRecord] = []
    @State private var error: String?
    @State private var searchText = ""
    @State private var filter = "all"
    @State private var loading = false
    @State private var pendingDeleteID: String?
    @State private var showDeleteConfirmation = false
    @State private var showClearConfirmation = false
    @State private var isDeleting = false
    @Environment(\.dismiss) private var dismiss

    private let accent = Cinema.red

    private var visibleRows: [WatchHistoryRecord] {
        rows.filter { row in
            let matchesFilter = filter == "all" || (filter == "continue" && !row.completed) || (filter == "completed" && row.completed)
            let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            let matchesSearch = query.isEmpty || title(for: row).localizedCaseInsensitiveContains(query)
            return matchesFilter && matchesSearch
        }
    }

    var body: some View {
        NavigationView {
            ZStack {
                Cinema.bg.ignoresSafeArea()
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .trailing, spacing: 20) {
                        header
                        Button { showClearConfirmation = true } label: {
                            Label(isDeleting ? "جارٍ مسح السجل…" : "مسح سجل المشاهدة بالكامل", systemImage: "trash")
                                .font(.caption.weight(.bold)).foregroundColor(.red)
                                .frame(maxWidth: .infinity, alignment: .trailing)
                        }
                        .disabled(isDeleting)
                        searchField
                        filterBar
                        if loading && rows.isEmpty {
                            ProgressView().tint(.white).padding(.top, 55)
                        } else if let error, rows.isEmpty {
                            emptyState(icon: "wifi.exclamationmark", title: "تعذر تحميل سجل المشاهدة", message: error) {
                                Task { await load() }
                            }
                        } else if visibleRows.isEmpty {
                            emptyState(icon: "film.stack", title: searchText.isEmpty ? "لا يوجد ما يظهر هنا بعد" : "لم نعثر على نتائج", message: searchText.isEmpty ? "ابدأ مشاهدة فيلم أو مسلسل، وسنحتفظ بتقدمك هنا تلقائياً." : "جرّب البحث باسم آخر أو غيّر عامل التصفية.")
                        } else {
                            HStack {
                                Text("\(visibleRows.count) عمل")
                                    .font(.caption.weight(.semibold)).foregroundColor(.white.opacity(0.48))
                                Spacer()
                                Text(filter == "continue" ? "تابع من حيث توقفت" : filter == "completed" ? "شاهدته بالكامل" : "الأحدث أولاً")
                                    .font(.caption.weight(.medium)).foregroundColor(.white.opacity(0.48))
                            }
                            LazyVStack(spacing: 13) {
                                ForEach(visibleRows) { row in
                                    historyCard(row)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 18)
                    .padding(.bottom, 34)
                    .frame(maxWidth: 680)
                    .frame(maxWidth: .infinity)
                }
                .refreshable { await load() }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("سجل المشاهدة").font(.headline.weight(.bold)).foregroundColor(.white)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("إغلاق") { dismiss() }.foregroundColor(.white)
                }
            }
            .task { await load() }
            .confirmationDialog("حذف سجل المشاهدة بالكامل؟", isPresented: $showClearConfirmation, titleVisibility: .visible) {
                Button("حذف سجل المستخدم بالكامل", role: .destructive) { Task { await clearAllHistory() } }
                Button("إلغاء", role: .cancel) {}
            } message: {
                Text("سيتم حذف سجل المشاهدة لكل الملفات الشخصية المرتبطة بحسابك، ولا يمكن التراجع عن ذلك.")
            }
            .confirmationDialog("حذف هذا العنصر من السجل؟", isPresented: $showDeleteConfirmation, titleVisibility: .visible) {
                Button("حذف", role: .destructive) { Task { await deletePendingHistory() } }
                Button("إلغاء", role: .cancel) { pendingDeleteID = nil }
            }
            .preferredColorScheme(.dark)
        }
        .navigationViewStyle(.stack)
    }

    private var header: some View {
        VStack(alignment: .trailing, spacing: 7) {
            Text("رحلتك في العز")
                .font(.system(size: 27, weight: .black))
                .foregroundColor(.white)
            Text("كل ما شاهدته محفوظ في ملفك الشخصي، ويمكنك الرجوع إليه في أي وقت.")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.white.opacity(0.55))
                .multilineTextAlignment(.trailing)
            HStack(spacing: 7) {
                Image(systemName: "checkmark.icloud.fill").foregroundColor(.green)
                Text("مزامنة سجل المشاهدة مع حسابك")
                    .foregroundColor(.white.opacity(0.65))
            }
            .font(.caption.weight(.medium))
            .padding(.top, 3)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundColor(.white.opacity(0.45))
            TextField("ابحث عن فيلم أو مسلسل…", text: $searchText)
                .multilineTextAlignment(.trailing)
                .foregroundColor(.white)
                .textInputAutocapitalization(.never)
            if !searchText.isEmpty {
                Button { searchText = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundColor(.white.opacity(0.45))
                }
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 49)
        .background(Color.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.08), lineWidth: 1))
    }

    private var filterBar: some View {
        HStack(spacing: 8) {
            filterButton("الكل", value: "all")
            filterButton("أكمل المشاهدة", value: "continue")
            filterButton("مكتمل", value: "completed")
        }
        .frame(maxWidth: .infinity)
    }

    private func filterButton(_ title: String, value: String) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.18)) { filter = value }
        } label: {
            Text(title)
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(filter == value ? .white : .white.opacity(0.62))
                .padding(.horizontal, 13)
                .frame(height: 36)
                .background(filter == value ? accent : Color.white.opacity(0.07), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func historyCard(_ row: WatchHistoryRecord) -> some View {
        let progress = row.duration_ms > 0
            ? min(1, max(0, Double(row.position_ms) / Double(row.duration_ms))) : 0
        let item = item(for: row)
        return HStack(spacing: 13) {
            VStack(alignment: .trailing, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: row.completed ? "checkmark.seal.fill" : "play.circle.fill")
                        .foregroundColor(row.completed ? .green : accent)
                    Text(row.completed ? "اكتمل" : row.position_ms > 0 ? "متابعة المشاهدة" : "بدأت مشاهدته")
                        .foregroundColor(row.completed ? .green : .white.opacity(0.72))
                    Spacer(minLength: 0)
                    Text(dateText(row.watched_at))
                        .foregroundColor(.white.opacity(0.42))
                }
                .font(.system(size: 10, weight: .semibold))
                Text(title(for: row))
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                if row.duration_ms > 0 {
                    HStack {
                        Text(row.completed ? "شاهدته بالكامل" : "متبقي \(timeText(max(0, row.duration_ms - row.position_ms)))")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(.white.opacity(0.48))
                        Spacer()
                        Text("\(Int(progress * 100))٪")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .foregroundColor(.white.opacity(0.72))
                    }
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.12))
                            Capsule().fill(row.completed ? Color.green : accent)
                                .frame(width: geometry.size.width * (row.completed ? 1 : progress))
                        }
                    }
                    .frame(height: 4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)

            ZStack(alignment: .bottom) {
                AsyncImage(url: item?.artwork) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        ZStack {
                            LinearGradient(colors: [Color.white.opacity(0.12), Color.white.opacity(0.035)], startPoint: .topLeading, endPoint: .bottomTrailing)
                            Image(systemName: row.item_type == "channel" ? "tv" : "film")
                                .font(.system(size: 25, weight: .light)).foregroundColor(.white.opacity(0.45))
                        }
                    }
                }
                .frame(width: 104, height: 112)
                .clipped()
                LinearGradient(colors: [.clear, .black.opacity(0.62)], startPoint: .center, endPoint: .bottom)
                if row.completed {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 20)).foregroundColor(.green)
                        .padding(7)
                } else {
                    Image(systemName: "play.fill")
                        .font(.system(size: 12)).foregroundColor(.white)
                        .padding(8).background(accent, in: Circle()).padding(7)
                }
            }
            .frame(width: 104, height: 112)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            Button {
                pendingDeleteID = row.id
                showDeleteConfirmation = true
            } label: {
                Image(systemName: "trash").font(.system(size: 12, weight: .bold))
                    .foregroundColor(.red).frame(width: 32, height: 38)
                    .background(Color.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
            }
            .accessibilityLabel("حذف من سجل المشاهدة")
        }
        .padding(12)
        .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 17, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).stroke(Color.white.opacity(0.07), lineWidth: 1))
    }

    private func item(for row: WatchHistoryRecord) -> CatalogItem? {
        items.first(where: { $0.id == row.item_id })
    }

    private func title(for row: WatchHistoryRecord) -> String {
        if row.item_type == "episode" || row.episode_id != nil {
            if let episode = episodes.first(where: { $0.id == (row.episode_id ?? row.item_id) }) { return episode.title }
        }
        return item(for: row)?.title ?? "محتوى سابق"
    }

    private func dateText(_ value: String) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = formatter.date(from: value) ?? ISO8601DateFormatter().date(from: value)
        guard let date else { return value }
        return alezzArabicDate(date, withTime: true)
    }

    private func timeText(_ milliseconds: Int64) -> String {
        let total = max(0, Int(milliseconds / 1000))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        return hours > 0 ? "\(hours) س \(minutes) د" : "\(minutes) د"
    }

    private func emptyState(icon: String, title: String, message: String, action: (() -> Void)? = nil) -> some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 34)).foregroundColor(.white.opacity(0.35))
            Text(title).font(.headline).foregroundColor(.white)
            Text(message).font(.subheadline).foregroundColor(.white.opacity(0.55))
                .multilineTextAlignment(.center)
            if let action {
                Button(action: action) {
                    Label("إعادة المحاولة", systemImage: "arrow.clockwise")
                        .font(.subheadline.weight(.bold)).foregroundColor(.white)
                        .padding(.horizontal, 18).frame(height: 42)
                        .background(accent, in: Capsule())
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 55)
    }

    private func deletePendingHistory() async {
        guard let id = pendingDeleteID else { return }
        isDeleting = true
        defer { isDeleting = false; pendingDeleteID = nil }
        do {
            let token = try await session.validAccessToken()
            try await Backend.shared.deleteWatchHistoryRecord(id: id, userID: userID, accessToken: token)
            rows.removeAll { $0.id == id }
            error = nil
        } catch let caughtError { self.error = caughtError.localizedDescription }
    }

    private func clearAllHistory() async {
        guard !userID.isEmpty else { error = "تعذر تحديد الحساب الحالي."; return }
        isDeleting = true
        defer { isDeleting = false }
        do {
            let token = try await session.validAccessToken()
            try await Backend.shared.deleteAllWatchHistory(userID: userID, accessToken: token)
            rows.removeAll()
            error = nil
        } catch let caughtError { self.error = caughtError.localizedDescription }
    }

    private func load() async {
        guard !profileID.isEmpty else { error = "اختر ملفًا شخصيًا أولاً."; return }
        loading = true
        defer { loading = false }
        do {
            let token = try await session.validAccessToken()
            rows = try await Backend.shared.viewerWatchHistory(profileID: profileID, accessToken: token)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}


private struct WatchPartyShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
