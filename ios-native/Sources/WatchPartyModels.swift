import Foundation
import SwiftUI
import UIKit
import AVKit
import AVFAudio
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
    let playback_control_mode: String
    let content_control_mode: String
    let is_locked: Bool
    let requires_approval: Bool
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
    let chat_muted_until: String?
    var id: String { user_id }

    private enum CodingKeys: String, CodingKey {
        case user_id, display_name, city, is_host, is_moderator, is_present, last_seen_at, chat_muted_until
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
        chat_muted_until = try values.decodeIfPresent(String.self, forKey: .chat_muted_until)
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
    let playback_position_ms: Int64?
}
struct CreatedWatchRoom: Decodable {
    let room_id: String
    let invite_code: String
}
struct WatchRoomJoinResult: Decodable {
    let room_id: String
    let status: String
}
struct WatchRoomJoinRequest: Decodable, Identifiable {
    let user_id: String
    let display_name: String
    let requested_at: String
    var id: String { user_id }
}
struct WatchRoomReport: Decodable, Identifiable {
    let id: String
    let reporter_user_id: String
    let reporter_name: String
    let target_user_id: String
    let target_name: String
    let category: String
    let details: String
    let status: String
    let created_at: String
}
struct WatchRoomMoment: Decodable, Identifiable {
    let id: String
    let created_by: String
    let display_name: String
    let position_ms: Int64
    let note: String
    let created_at: String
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
    func requestWatchRoomJoin(code: String, accessToken: String) async throws -> WatchRoomJoinResult {
        let body = try JSONSerialization.data(withJSONObject: ["p_invite_code": code])
        let data = try await request(path: "rest/v1/rpc/aseel_watch_room_request_join", method: "POST", token: accessToken, body: body)
        return try JSONDecoder().decode(WatchRoomJoinResult.self, from: data)
    }
    func watchRoomJoinRequestStatus(roomID: String, accessToken: String) async throws -> String {
        let body = try JSONSerialization.data(withJSONObject: ["p_room_id": roomID])
        let data = try await request(path: "rest/v1/rpc/aseel_watch_room_join_request_status", method: "POST", token: accessToken, body: body)
        return try JSONDecoder().decode(String.self, from: data)
    }
    func watchRoomJoinRequests(roomID: String, accessToken: String) async throws -> [WatchRoomJoinRequest] {
        let body = try JSONSerialization.data(withJSONObject: ["p_room_id": roomID])
        let data = try await request(path: "rest/v1/rpc/aseel_watch_room_join_requests", method: "POST", token: accessToken, body: body)
        return try JSONDecoder().decode([WatchRoomJoinRequest].self, from: data)
    }
    func decideWatchRoomJoin(roomID: String, userID: String, approve: Bool, accessToken: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: [
            "p_room_id": roomID, "p_user_id": userID, "p_approve": approve
        ])
        _ = try await request(path: "rest/v1/rpc/aseel_watch_room_decide_join", method: "POST", token: accessToken, body: body)
    }
    func updateWatchRoomPolicy(
        roomID: String,
        playbackMode: String,
        contentMode: String,
        isLocked: Bool,
        requiresApproval: Bool,
        accessToken: String
    ) async throws {
        let body = try JSONSerialization.data(withJSONObject: [
            "p_room_id": roomID,
            "p_playback_control_mode": playbackMode,
            "p_content_control_mode": contentMode,
            "p_is_locked": isLocked,
            "p_requires_approval": requiresApproval
        ])
        _ = try await request(path: "rest/v1/rpc/aseel_watch_room_update_policy", method: "POST", token: accessToken, body: body)
    }
    func rotateWatchRoomInvites(roomID: String, accessToken: String) async throws -> String {
        let body = try JSONSerialization.data(withJSONObject: ["p_room_id": roomID])
        let data = try await request(path: "rest/v1/rpc/aseel_watch_room_rotate_invites", method: "POST", token: accessToken, body: body)
        return try JSONDecoder().decode(String.self, from: data)
    }
    func muteWatchRoomMember(roomID: String, userID: String, durationSeconds: Int, accessToken: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: [
            "p_room_id": roomID, "p_user_id": userID, "p_duration_seconds": durationSeconds
        ])
        _ = try await request(path: "rest/v1/rpc/aseel_watch_room_mute_member", method: "POST", token: accessToken, body: body)
    }
    func banWatchRoomMember(roomID: String, userID: String, accessToken: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["p_room_id": roomID, "p_user_id": userID])
        _ = try await request(path: "rest/v1/rpc/aseel_watch_room_ban_member", method: "POST", token: accessToken, body: body)
    }
    func reportWatchRoomMember(roomID: String, userID: String, category: String, details: String, accessToken: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: [
            "p_room_id": roomID, "p_target_user_id": userID,
            "p_category": category, "p_details": details
        ])
        _ = try await request(path: "rest/v1/rpc/aseel_watch_room_report_member", method: "POST", token: accessToken, body: body)
    }
    func watchRoomReports(roomID: String, accessToken: String) async throws -> [WatchRoomReport] {
        let body = try JSONSerialization.data(withJSONObject: ["p_room_id": roomID])
        let data = try await request(path: "rest/v1/rpc/aseel_watch_room_reports", method: "POST", token: accessToken, body: body)
        return try JSONDecoder().decode([WatchRoomReport].self, from: data)
    }
    func reviewWatchRoomReport(id: String, status: String, accessToken: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["p_report_id": id, "p_status": status])
        _ = try await request(path: "rest/v1/rpc/aseel_watch_room_review_report", method: "POST", token: accessToken, body: body)
    }
    func addWatchRoomMoment(roomID: String, positionMS: Int64, note: String, accessToken: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: [
            "p_room_id": roomID, "p_position_ms": max(0, positionMS), "p_note": note
        ])
        _ = try await request(path: "rest/v1/rpc/aseel_watch_room_add_moment", method: "POST", token: accessToken, body: body)
    }
    func watchRoomMoments(roomID: String, accessToken: String) async throws -> [WatchRoomMoment] {
        let body = try JSONSerialization.data(withJSONObject: ["p_room_id": roomID])
        let data = try await request(path: "rest/v1/rpc/aseel_watch_room_moments", method: "POST", token: accessToken, body: body)
        return try JSONDecoder().decode([WatchRoomMoment].self, from: data)
    }
    func deleteWatchRoomMoment(id: String, accessToken: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["p_moment_id": id])
        _ = try await request(path: "rest/v1/rpc/aseel_watch_room_delete_moment", method: "POST", token: accessToken, body: body)
    }
    func watchRoom(id: String, accessToken: String) async throws -> WatchRoomRecord {
        let data = try await request(path: "rest/v1/aseel_watch_rooms?id=eq.\(id)&select=id,host_user_id,title,item_type,item_id,item_title,playback_position_ms,is_playing,playback_rate,state_version,status,expires_at,playback_control_mode,content_control_mode,is_locked,requires_approval&limit=1", token: accessToken)
        guard let room = try JSONDecoder().decode([WatchRoomRecord].self, from: data).first else { throw BackendError.server("الغرفة غير متاحة.") }
        return room
    }
    func watchRoomMessages(id: String, accessToken: String) async throws -> [WatchRoomMessage] {
        // Fetch the newest page, then reverse it so the chat remains chronological.
        let data = try await request(path: "rest/v1/aseel_watch_room_messages?room_id=eq.\(id)&select=id,room_id,sender_user_id,body,created_at,playback_position_ms&order=created_at.desc&limit=100", token: accessToken)
        let newestFirst = try JSONDecoder().decode([WatchRoomMessage].self, from: data)
        return Array(newestFirst.reversed())
    }
    func sendWatchRoomMessage(
        roomID: String,
        userID: String,
        body: String,
        playbackPositionMS: Int64? = nil,
        accessToken: String
    ) async throws {
        var message: [String: Any] = ["room_id": roomID, "sender_user_id": userID, "body": body]
        if let playbackPositionMS {
            message["playback_position_ms"] = max(0, playbackPositionMS)
        }
        let payload = try JSONSerialization.data(withJSONObject: message)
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
