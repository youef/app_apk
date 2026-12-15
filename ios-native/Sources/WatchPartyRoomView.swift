import Foundation
import SwiftUI
import UIKit
import AVKit
import AVFAudio
import CoreLocation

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
    @State private var joinRequests: [WatchRoomJoinRequest] = []
    @State private var reports: [WatchRoomReport] = []
    @State private var moments: [WatchRoomMoment] = []
    @State private var draft = ""
    @State private var error: String?
    @State private var busy = false
    @State private var lastRoomVersion: Int64 = -1
    @State private var playbackControlChecked = false
    @State private var lastMessagesRefresh = Date.distantPast
    @State private var lastPeopleRefresh = Date.distantPast
    @State private var lastHeartbeatRefresh = Date.distantPast
    @State private var lastRequestsRefresh = Date.distantPast
    @State private var lastReportsRefresh = Date.distantPast
    @State private var lastMomentsRefresh = Date.distantPast
    @State private var showPeople = false
    @State private var showFullscreen = false
    @State private var fullscreenControlsVisible = true
    @State private var confirmEnd = false
    @State private var showShareSheet = false
    @State private var shareText = ""
    @State private var livePulse = false
    @State private var moderatorActionUserID: String?
    @State private var moderationTargetUserID: String?
    @State private var reportingUserID: String?
    @State private var confirmRotateInvites = false
    @State private var inviteRotationBusy = false
    @State private var policyUpdateBusy = false
    @State private var momentNote = ""
    @State private var momentBusy = false
    @State private var showMomentSheet = false
    @State private var connectionStatusText = "جارٍ الاتصال"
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
    private var isRoomStaff: Bool { isHost || isModerator }
    private var onlineCount: Int { people.filter { $0.is_present }.count }
    private var currentUserChatMuted: Bool {
        guard let person = people.first(where: { $0.user_id == session.currentUserID }) else { return false }
        return personIsMuted(person)
    }
    private var canControlPlayback: Bool {
        guard let room else { return false }
        return WatchPartyControlPolicy.allows(
            mode: room.playback_control_mode,
            isHost: isHost,
            isModerator: isModerator,
            isMember: people.contains { $0.user_id == session.currentUserID }
        )
    }
    private var canChangeContent: Bool {
        guard let room else { return false }
        return WatchPartyControlPolicy.allows(
            mode: room.content_control_mode,
            isHost: isHost,
            isModerator: isModerator,
            isMember: people.contains { $0.user_id == session.currentUserID }
        )
    }
    private var sessionIsLive: Bool {
        guard let room else { return false }
        return room.status == "active" && !roomHasExpired(room.expires_at)
    }
    private var sessionStatusText: String {
        guard room != nil else { return "جارٍ الاتصال" }
        return sessionIsLive ? "مباشرة · \(onlineCount) متصل" : "انتهت الجلسة"
    }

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
        GeometryReader { proxy in
            ZStack {
                roomBackground.ignoresSafeArea()
                VStack(spacing: 0) {
                    roomTopBar
                    if proxy.size.width >= 900 {
                        HStack(alignment: .top, spacing: 16) {
                            roomPlaybackSection
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                            VStack(spacing: 12) {
                                roomSidebarTabBar
                                roomSidebarContent
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                            .frame(width: min(max(proxy.size.width * 0.34, 320), 430))
                            .frame(maxHeight: .infinity)
                        }
                        .padding(.horizontal, 22)
                        .padding(.bottom, 16)
                        .frame(maxWidth: 1500)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        roomTabBar.padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 8)
                        roomSelectedContent
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
            .environment(\.layoutDirection, .rightToLeft)
            .onAppear {
                if proxy.size.width >= 900 && selectedRoomTab == "watch" {
                    selectedRoomTab = "chat"
                }
            }
            .onChange(of: proxy.size.width) { width in
                if width >= 900 && selectedRoomTab == "watch" {
                    selectedRoomTab = "chat"
                }
            }
            .task {
                cityLocator.requestCity()
                do {
                    let token = try await session.validAccessToken()
                    try await Backend.shared.resumeWatchRoom(id: roomID, deviceID: Backend.shared.watchPartyDeviceID(), accessToken: token)
                } catch { self.error = error.localizedDescription }
                var consecutiveRefreshFailures = 0
                while !Task.isCancelled {
                    if await refresh() {
                        consecutiveRefreshFailures = 0
                    } else {
                        consecutiveRefreshFailures = min(consecutiveRefreshFailures + 1, 4)
                    }
                    let delay = WatchPartySyncRetry.delaySeconds(
                        consecutiveFailures: consecutiveRefreshFailures
                    )
                    try? await Task.sleep(nanoseconds: delay * 1_000_000_000)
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
            .confirmationDialog("تجديد رمز الدعوة؟", isPresented: $confirmRotateInvites, titleVisibility: .visible) {
                Button("تجديد وإلغاء الروابط القديمة", role: .destructive) {
                    Task { await rotateRoomInvites() }
                }
                Button("إلغاء", role: .cancel) {}
            } message: {
                Text("ستصبح كل الروابط السابقة غير صالحة، وسيُنشأ رمز جديد للمشاركة.")
            }
        }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private var roomSelectedContent: some View {
        if selectedRoomTab == "watch" {
            roomPlaybackSection
        } else if selectedRoomTab == "chat" {
            roomChatPanel
        } else if selectedRoomTab == "manage" && (canManagePlayback || canChangeContent) {
            roomManagementSection
        } else {
            peopleTabSection
        }
    }

    @ViewBuilder
    private var roomSidebarContent: some View {
        if selectedRoomTab == "people" {
            peopleTabSection
        } else if selectedRoomTab == "manage" && (canManagePlayback || canChangeContent) {
            roomManagementSection
        } else {
            roomChatPanel
        }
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
                    Circle().fill(sessionIsLive ? Color.green : Color.gray)
                        .frame(width: 7, height: 7)
                        .scaleEffect(livePulse && sessionIsLive ? 1.3 : 0.85)
                        .onAppear {
                            withAnimation(.easeInOut(duration: 1.15).repeatForever(autoreverses: true)) {
                                livePulse = true
                            }
                        }
                    Text(sessionStatusText)
                    Text(isHost ? "المضيف" : isModerator ? "مشرف" : "عضو")
                        .font(.caption2.weight(.black))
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
            if canManagePlayback || canChangeContent {
                roomTab(canManagePlayback ? "الإدارة" : "المحتوى", icon: "slider.horizontal.3", value: "manage")
            }
        }
        .padding(5).background(roomPanel, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.07), lineWidth: 1))
    }

    private var roomSidebarTabBar: some View {
        HStack(spacing: 6) {
            roomTab("الدردشة", icon: "bubble.left.and.bubble.right.fill", value: "chat", count: messages.count)
            roomTab("الأعضاء", icon: "person.2.fill", value: "people", count: onlineCount)
            if canManagePlayback || canChangeContent {
                roomTab(canManagePlayback ? "الإدارة" : "المحتوى", icon: "slider.horizontal.3", value: "manage")
            }
        }
        .padding(5).background(roomPanel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.07), lineWidth: 1))
    }

    private func roomTab(_ title: String, icon: String, value: String, count: Int? = nil) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) { selectedRoomTab = value }
        } label: {
            VStack(spacing: 5) {
                HStack(spacing: 4) {
                    Image(systemName: icon).font(.system(size: 13, weight: .bold))
                    if let count { Text("\(count)").font(.caption2.monospacedDigit().weight(.black)) }
                }
                Text(title).font(.caption2.weight(.bold)).lineLimit(1)
            }
            .foregroundColor(selectedRoomTab == value ? .white : .white.opacity(0.55))
            .frame(maxWidth: .infinity).frame(height: 47)
            .background(selectedRoomTab == value ? roomAccent : Color.clear, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("watch-party.room-tab.\(value)")
        .accessibilityValue(selectedRoomTab == value ? "محدد" : "")
    }

    @ViewBuilder
    private func memberActionsButton(_ person: WatchRoomPerson) -> some View {
        if person.user_id != session.currentUserID {
            Button { moderationTargetUserID = person.user_id } label: {
                Image(systemName: "ellipsis")
                    .foregroundColor(roomGold)
                    .frame(width: 36, height: 36)
                    .background(roomGold.opacity(0.1), in: Circle())
            }
            .accessibilityLabel("خيارات العضو \(person.display_name)")
            .confirmationDialog("إدارة عضو الغرفة", isPresented: Binding(
                get: { moderationTargetUserID == person.user_id },
                set: { if !$0 && moderationTargetUserID == person.user_id { moderationTargetUserID = nil } }
            ), titleVisibility: .visible) {
                Button("إبلاغ عن مضايقة") { Task { await reportMember(person, category: "harassment") } }
                Button("إبلاغ عن رسائل مزعجة") { Task { await reportMember(person, category: "spam") } }
                Button("إبلاغ عن محتوى غير مناسب") { Task { await reportMember(person, category: "inappropriate") } }
                Button("إبلاغ عن سبب آخر") { Task { await reportMember(person, category: "other") } }
                if canManagePlayback && !person.is_host && (isHost || !person.is_moderator) {
                    Button(personIsMuted(person) ? "إلغاء كتم الدردشة" : "كتم الدردشة ١٠ دقائق") {
                        Task { await setMemberMuted(person, muted: !personIsMuted(person)) }
                    }
                }
                if isHost && !person.is_host {
                    Button(person.is_moderator ? "إزالة صلاحية المشرف" : "تعيين مشرف") {
                        Task { await setModerator(person, enabled: !person.is_moderator) }
                    }
                    Button("حظر العضو وإزالته من الغرفة", role: .destructive) {
                        Task { await banMember(person) }
                    }
                }
                Button("إلغاء", role: .cancel) { moderationTargetUserID = nil }
            } message: {
                Text("تُسجّل البلاغات للمضيف والمشرفين، ويمنع الحظر العضو من الانضمام مجدداً.")
            }
        }
    }

    private var roomManagementSection: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 15) {
                if isHost {
                    roomPolicyPanel
                    joinRequestsPanel
                }
                if isRoomStaff {
                    roomReportsPanel
                }
                roomContentPicker
                if isRoomStaff {
                    roomActionButtons
                }
                roomStatusHints
            }
            .padding(15)
        }
    }

    @ViewBuilder
    private var roomPolicyPanel: some View {
        if let room {
            VStack(alignment: .trailing, spacing: 13) {
                Label("الخصوصية والصلاحيات", systemImage: "lock.shield")
                    .font(.subheadline.weight(.black))
                    .foregroundColor(roomGold)
                    .frame(maxWidth: .infinity, alignment: .trailing)

                roomControlModeMenu(
                    title: "التحكم بالتشغيل",
                    mode: room.playback_control_mode
                ) { mode in
                    Task { await updateRoomPolicy(playbackMode: mode) }
                }
                roomControlModeMenu(
                    title: "تغيير المحتوى",
                    mode: room.content_control_mode
                ) { mode in
                    Task { await updateRoomPolicy(contentMode: mode) }
                }

                Toggle(isOn: Binding(
                    get: { self.room?.is_locked ?? false },
                    set: { value in Task { await updateRoomPolicy(isLocked: value) } }
                )) {
                    Label("قفل استقبال أعضاء جدد", systemImage: "lock.fill")
                        .font(.caption.weight(.semibold))
                }
                .tint(roomAccent)
                .disabled(policyUpdateBusy)

                Toggle(isOn: Binding(
                    get: { self.room?.requires_approval ?? false },
                    set: { value in Task { await updateRoomPolicy(requiresApproval: value) } }
                )) {
                    Label("الموافقة على طلبات الانضمام", systemImage: "person.badge.key.fill")
                        .font(.caption.weight(.semibold))
                }
                .tint(roomAccent)
                .disabled(policyUpdateBusy)

                Button {
                    confirmRotateInvites = true
                } label: {
                    HStack(spacing: 8) {
                        if inviteRotationBusy { ProgressView().tint(.white) }
                        Image(systemName: "arrow.triangle.2.circlepath")
                        Text(inviteRotationBusy ? "جارٍ تجديد الدعوة…" : "تجديد رمز الدعوة وإلغاء القديم")
                    }
                    .font(.caption.weight(.bold))
                    .frame(maxWidth: .infinity).frame(minHeight: 44)
                }
                .buttonStyle(.bordered)
                .tint(roomGold)
                .disabled(inviteRotationBusy || policyUpdateBusy)
            }
            .padding(15)
            .partyPanel(roomPanel)
        }
    }

    private func roomControlModeMenu(
        title: String,
        mode: String,
        onChange: @escaping (String) -> Void
    ) -> some View {
        Menu {
            Button("المضيف فقط") { onChange("host_only") }
            Button("المضيف والمشرفون") { onChange("host_and_moderators") }
            Button("جميع الأعضاء") { onChange("all_members") }
        } label: {
            HStack(spacing: 9) {
                Image(systemName: "chevron.down").font(.caption2.weight(.bold)).foregroundColor(roomGold)
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    Text(title).font(.caption2).foregroundColor(.white.opacity(0.5))
                    Text(controlModeTitle(mode)).font(.caption.weight(.bold)).foregroundColor(.white)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 13))
        }
        .disabled(policyUpdateBusy)
        .accessibilityLabel("\(title): \(controlModeTitle(mode))")
    }

    private func controlModeTitle(_ mode: String) -> String {
        switch mode {
        case "host_only": return "المضيف فقط"
        case "all_members": return "جميع الأعضاء"
        default: return "المضيف والمشرفون"
        }
    }

    @ViewBuilder
    private var joinRequestsPanel: some View {
        if room?.requires_approval == true || !joinRequests.isEmpty {
            VStack(alignment: .trailing, spacing: 11) {
                HStack {
                    Text("\(joinRequests.count) طلبات انضمام").font(.subheadline.weight(.bold)).foregroundColor(.white)
                    Spacer()
                    Image(systemName: "person.badge.key.fill").foregroundColor(roomGold)
                }
                if joinRequests.isEmpty {
                    Text("لا توجد طلبات بانتظار الموافقة.")
                        .font(.caption).foregroundColor(.white.opacity(0.5))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                } else {
                    ForEach(joinRequests) { request in
                        HStack(spacing: 8) {
                            Button(role: .destructive) {
                                Task { await decideJoinRequest(request, approve: false) }
                            } label: {
                                Image(systemName: "xmark")
                                    .frame(width: 34, height: 34)
                            }
                            .buttonStyle(.bordered)
                            .accessibilityLabel("رفض طلب \(request.display_name)")

                            Button {
                                Task { await decideJoinRequest(request, approve: true) }
                            } label: {
                                Image(systemName: "checkmark")
                                    .frame(width: 34, height: 34)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(roomAccent)
                            .disabled(room?.is_locked == true)
                            .accessibilityLabel("قبول طلب \(request.display_name)")

                            Spacer(minLength: 4)
                            VStack(alignment: .trailing, spacing: 3) {
                                Text(request.display_name).font(.caption.weight(.bold)).foregroundColor(.white)
                                Text("طلب الانضمام إلى الغرفة").font(.caption2).foregroundColor(.white.opacity(0.48))
                            }
                            Image(systemName: "person.crop.circle").foregroundColor(roomGold)
                        }
                        .padding(10)
                        .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 13))
                    }
                }
            }
            .padding(15)
            .partyPanel(roomPanel)
        }
    }

    @ViewBuilder
    private var roomReportsPanel: some View {
        VStack(alignment: .trailing, spacing: 11) {
            HStack {
                Text("بلاغات الأعضاء").font(.subheadline.weight(.bold)).foregroundColor(.white)
                Spacer()
                Image(systemName: "exclamationmark.bubble.fill").foregroundColor(roomGold)
            }
            if reports.isEmpty {
                Text("لا توجد بلاغات مسجلة في هذه الجلسة.")
                    .font(.caption).foregroundColor(.white.opacity(0.5))
                    .frame(maxWidth: .infinity, alignment: .trailing)
            } else {
                ForEach(reports) { report in
                    VStack(alignment: .trailing, spacing: 7) {
                        HStack {
                            if report.status == "open" {
                                Button {
                                    Task { await reviewReport(report) }
                                } label: {
                                    Text("تمت المراجعة").font(.caption2.weight(.bold))
                                }
                                .buttonStyle(.bordered)
                                .tint(roomGold)
                            } else {
                                Text(report.status == "actioned" ? "تم اتخاذ إجراء" : report.status == "dismissed" ? "مغلق" : "تمت المراجعة")
                                    .font(.caption2).foregroundColor(.white.opacity(0.5))
                            }
                            Spacer()
                            Text(reportCategoryTitle(report.category))
                                .font(.caption.weight(.bold)).foregroundColor(roomGold)
                        }
                        Text("من \(report.reporter_name) عن \(report.target_name)")
                            .font(.caption).foregroundColor(.white)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                        if !report.details.isEmpty {
                            Text(report.details).font(.caption2).foregroundColor(.white.opacity(0.65))
                                .frame(maxWidth: .infinity, alignment: .trailing)
                        }
                    }
                    .padding(11)
                    .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 13))
                }
            }
        }
        .padding(15)
        .partyPanel(roomPanel)
    }

    @ViewBuilder
    private var roomMomentsPanel: some View {
        if room != nil {
            VStack(alignment: .trailing, spacing: 11) {
                HStack {
                    Button {
                        momentNote = ""
                        showMomentSheet = true
                    } label: {
                        Label("حفظ اللحظة", systemImage: "bookmark.fill")
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 12).padding(.vertical, 9)
                            .background(roomAccent, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(momentBusy || !sessionIsLive)
                    .accessibilityHint("يحفظ موضع التشغيل الحالي مع ملاحظة اختيارية.")
                    Spacer()
                    Label("لحظات الجلسة", systemImage: "bookmark")
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(roomGold)
                }

                if moments.isEmpty {
                    Text("احفظوا موضعاً مهماً للعودة إليه لاحقاً.")
                        .font(.caption).foregroundColor(.white.opacity(0.52))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                } else {
                    ForEach(moments) { moment in
                        HStack(spacing: 9) {
                            if moment.created_by == session.currentUserID || isHost {
                                Button(role: .destructive) {
                                    Task { await deleteMoment(moment) }
                                } label: {
                                    Image(systemName: "trash")
                                        .frame(width: 32, height: 32)
                                }
                                .buttonStyle(.bordered)
                                .accessibilityLabel("حذف اللحظة المحفوظة")
                            }
                            Button {
                                Task { await seekToMoment(moment) }
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "play.fill").font(.caption)
                                    VStack(alignment: .trailing, spacing: 3) {
                                        Text(moment.note.isEmpty ? "لحظة محفوظة" : moment.note)
                                            .font(.caption.weight(.semibold)).lineLimit(2)
                                        Text("\(formatPlaybackPosition(moment.position_ms)) · \(moment.display_name)")
                                            .font(.caption2).foregroundColor(.white.opacity(0.52))
                                    }
                                    Spacer(minLength: 0)
                                }
                                .foregroundColor(.white)
                                .padding(10)
                                .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
                            }
                            .buttonStyle(.plain)
                            .disabled(!canControlPlayback)
                            .accessibilityLabel("الانتقال إلى \(formatPlaybackPosition(moment.position_ms)): \(moment.note.isEmpty ? "لحظة محفوظة" : moment.note)")
                        }
                    }
                }
                if !canControlPlayback {
                    Text("يستطيع المضيف أو من لديه صلاحية التشغيل الانتقال إلى اللحظات المحفوظة.")
                        .font(.caption2).foregroundColor(.white.opacity(0.48))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .padding(14)
            .partyPanel(roomPanel)
            .sheet(isPresented: $showMomentSheet) { momentSheet }
        }
    }

    private var momentSheet: some View {
        NavigationView {
            Form {
                Section("اللحظة الحالية") {
                    Text("سيُحفظ موضع التشغيل الحالي ويظهر لجميع أعضاء الغرفة.")
                    TextField("ملاحظة اختيارية", text: $momentNote)
                        .accessibilityLabel("ملاحظة اللحظة المحفوظة")
                        .onChange(of: momentNote) { value in
                            if value.count > 280 { momentNote = String(value.prefix(280)) }
                        }
                    Text("\(momentNote.count)/280")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("حفظ لحظة")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("إلغاء") { showMomentSheet = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(momentBusy ? "جارٍ الحفظ…" : "حفظ") {
                        Task { await saveMoment() }
                    }
                    .disabled(momentBusy || momentNote.count > 280)
                }
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .preferredColorScheme(.dark)
    }

    private func reportCategoryTitle(_ category: String) -> String {
        switch category {
        case "harassment": return "مضايقة"
        case "spam": return "رسائل مزعجة"
        case "inappropriate": return "محتوى غير مناسب"
        default: return "سبب آخر"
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
                                Text(person.is_host ? "المضيف" : person.is_moderator ? "مشرف" : personIsMuted(person) ? "مكتوم بالدردشة" : person.is_present ? "متصل الآن" : "غير متصل")
                                    .font(.caption).foregroundColor(person.is_host ? roomGold : personIsMuted(person) ? .orange : .white.opacity(0.62))
                            }
                            Spacer()
                            Text(participantInitials(person.display_name)).font(.system(size: 14, weight: .black)).foregroundColor(.white)
                                .frame(width: 42, height: 42).background(roomGold.opacity(0.13), in: Circle())
                            memberActionsButton(person)
                        }
                        .padding(12).background(roomPanel, in: RoundedRectangle(cornerRadius: 15))
                    }
                }
                Text("تتحدث حالة الاتصال تلقائيًا أثناء وجودك في الجلسة.")
                    .font(.caption2).foregroundColor(.white.opacity(0.4))
            }
            .padding(15)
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
                    roomMomentsPanel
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
        if canChangeContent {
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
            HStack(spacing: 18) {
                Button { Task { await skipPlayback(by: 10) } } label: {
                    Image(systemName: "goforward.10")
                        .font(.system(size: 19, weight: .bold))
                        .foregroundColor(.white).frame(width: 42, height: 42)
                        .background(Color.white.opacity(0.09), in: Circle())
                }
                .accessibilityLabel("تقديم ١٠ ثوانٍ")

                Button { Task { await togglePlayback() } } label: {
                    Image(systemName: player?.timeControlStatus == .playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 19, weight: .bold)).foregroundColor(.white)
                        .frame(width: 50, height: 50).background(roomAccent, in: Circle())
                }
                .accessibilityLabel(player?.timeControlStatus == .playing ? "إيقاف مؤقت" : "تشغيل")

                Button { Task { await skipPlayback(by: -10) } } label: {
                    Image(systemName: "gobackward.10")
                        .font(.system(size: 19, weight: .bold))
                        .foregroundColor(.white).frame(width: 42, height: 42)
                        .background(Color.white.opacity(0.09), in: Circle())
                }
                .accessibilityLabel("رجوع ١٠ ثوانٍ")

                Spacer()
                Label(
                    isHost ? "صلاحية المضيف" : isModerator ? "صلاحية المشرف" : "صلاحية العضو",
                    systemImage: isHost ? "crown.fill" : isModerator ? "shield.lefthalf.filled" : "person.fill"
                )
                .font(.caption.weight(.bold)).foregroundColor(roomGold)
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(roomPanel, in: RoundedRectangle(cornerRadius: 16))
            .disabled(!sessionIsLive)
        } else {
            Label("صلاحية التحكم: \(controlModeTitle(room?.playback_control_mode ?? "host_only"))", systemImage: "lock.fill")
                .font(.caption.weight(.medium)).foregroundColor(.white.opacity(0.58))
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
                        if isHost && sessionIsLive {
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
                Label("التحكم بالتشغيل مضبوط على: \(controlModeTitle(room.playback_control_mode))", systemImage: "info.circle")
                    .font(.caption2).foregroundColor(.white.opacity(0.58))
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            if !canChangeContent {
                Label("تغيير المحتوى مضبوط على: \(controlModeTitle(room.content_control_mode))", systemImage: "film")
                    .font(.caption2).foregroundColor(.white.opacity(0.58))
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            if room.is_locked {
                Label("الغرفة مقفلة أمام الأعضاء الجدد", systemImage: "lock.fill")
                    .font(.caption2).foregroundColor(roomGold)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            if sessionIsLive {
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
                                        Text(messageTime(message.created_at)).font(.caption2.monospacedDigit())
                                            .foregroundColor(.white.opacity(0.38))
                                    }
                                    .foregroundColor(mine ? roomGold : .white.opacity(0.58))
                                    messageBubble(message, mine: mine)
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
                Text("تفاعل سريع").font(.caption2.weight(.bold)).foregroundColor(.white.opacity(0.42))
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
                    .disabled(busy || !sessionIsLive || currentUserChatMuted)
                    .accessibilityLabel("إرسال تفاعل \(reaction)")
                }
            }
            .padding(.horizontal, 15).padding(.top, 7)

            if let error {
                Text(error).font(.caption).foregroundColor(Color(red: 1, green: 0.48, blue: 0.48))
                    .frame(maxWidth: .infinity, alignment: .trailing).padding(.horizontal, 15).padding(.top, 5)
            }
            if currentUserChatMuted {
                Label("الدردشة مكتومة مؤقتاً في هذه الغرفة.", systemImage: "bell.slash.fill")
                    .font(.caption).foregroundColor(.orange)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.horizontal, 15).padding(.top, 6)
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
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || busy || !sessionIsLive || currentUserChatMuted)
                .opacity(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.45 : 1)
                VStack(alignment: .trailing, spacing: 3) {
                    TextField("اكتب رسالتك للمجموعة…", text: $draft)
                        .textFieldStyle(.plain).submitLabel(.send)
                        .accessibilityLabel("رسالة الدردشة")
                        .disabled(currentUserChatMuted)
                        .onSubmit { Task { await send() } }
                        .onChange(of: draft) { value in
                            if value.count > 500 { draft = String(value.prefix(500)) }
                        }
                        .multilineTextAlignment(.trailing).foregroundColor(.white)
                    Text("\(draft.count)/500")
                        .font(.caption2.monospacedDigit())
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

    @ViewBuilder
    private func messageBubble(_ message: WatchRoomMessage, mine: Bool) -> some View {
        if let positionMS = message.playback_position_ms {
            Button {
                Task { await seekToPlaybackPosition(positionMS) }
            } label: {
                messageBubbleContent(message, mine: mine)
            }
            .buttonStyle(.plain)
            .disabled(!canControlPlayback)
            .accessibilityLabel("الانتقال إلى \(formatPlaybackPosition(positionMS)) عند التفاعل \(message.body)")
        } else {
            messageBubbleContent(message, mine: mine)
        }
    }

    private func messageBubbleContent(_ message: WatchRoomMessage, mine: Bool) -> some View {
        VStack(alignment: mine ? .trailing : .leading, spacing: 5) {
            Text(message.body)
                .font(.subheadline)
                .multilineTextAlignment(mine ? .trailing : .leading)
            if let positionMS = message.playback_position_ms {
                Label(formatPlaybackPosition(positionMS), systemImage: "clock")
                    .font(.caption2.weight(.medium))
                    .foregroundColor(.white.opacity(0.65))
            }
        }
        .foregroundColor(.white)
        .padding(.horizontal, 13)
        .padding(.vertical, 10)
        .background(mine ? roomAccent : Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 16))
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
                                    .font(.title2.monospacedDigit().weight(.black))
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
                                                .font(.caption2.weight(.bold)).foregroundColor(roomGold)
                                                .padding(.horizontal, 8).padding(.vertical, 4)
                                                .background(roomGold.opacity(0.12), in: Capsule())
                                        } else if person.is_moderator {
                                            Label("مشرف", systemImage: "shield.lefthalf.filled")
                                                .font(.caption2.weight(.bold)).foregroundColor(.cyan)
                                                .padding(.horizontal, 8).padding(.vertical, 4)
                                                .background(Color.cyan.opacity(0.10), in: Capsule())
                                        }
                                    }
                                    HStack(spacing: 5) {
                                        Image(systemName: person.is_present ? "checkmark.circle.fill" : "moon.zzz.fill")
                                        Text(personIsMuted(person) ? "مكتوم بالدردشة" : person.is_present ? "متصل الآن" : "غير متصل")
                                        if let city = person.city, !city.isEmpty {
                                            Text("·")
                                            Text(city).lineLimit(1)
                                        }
                                    }
                                    .font(.caption).foregroundColor(personIsMuted(person) ? .orange : person.is_present ? .green : .white.opacity(0.55))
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
                                memberActionsButton(person)
                            }
                            .padding(14).background(roomPanel, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(person.is_host ? roomGold.opacity(0.28) : Color.white.opacity(0.055), lineWidth: 1))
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
                                    .accessibilityLabel("تقديم ١٠ ثوانٍ")
                                    Button { Task { await togglePlayback() } } label: {
                                        Image(systemName: player?.timeControlStatus == .playing ? "pause.fill" : "play.fill")
                                            .font(.title.bold()).foregroundColor(.white)
                                            .frame(width: 66, height: 66).background(roomAccent, in: Circle())
                                    }
                                    .accessibilityLabel(player?.timeControlStatus == .playing ? "إيقاف مؤقت" : "تشغيل")
                                    Button { Task { await skipPlayback(by: -10) } } label: {
                                        Image(systemName: "gobackward.10").font(.title2.bold())
                                            .foregroundColor(.white).frame(width: 52, height: 52)
                                            .background(.black.opacity(0.58), in: Circle())
                                    }
                                    .accessibilityLabel("رجوع ١٠ ثوانٍ")
                                }
                            } else {
                                Label("صلاحية التحكم: \(controlModeTitle(room?.playback_control_mode ?? "host_only"))", systemImage: "lock.fill")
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
                .disabled(busy || !sessionIsLive || currentUserChatMuted)
                .accessibilityLabel(title)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(roomPanel, in: RoundedRectangle(cornerRadius: 15))
    }

    private var syncStatusPanel: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: connectionStatusText == "متصل" ? "wifi" : "wifi.slash")
                    .foregroundColor(connectionStatusText == "متصل" ? .green : .orange)
                Text("الاتصال").foregroundColor(.white.opacity(0.62))
                Spacer()
                Text(connectionStatusText).fontWeight(.bold)
                    .foregroundColor(connectionStatusText == "متصل" ? .green : .orange)
            }
            HStack(spacing: 8) {
                Image(systemName: syncStatusText == "متزامن" ? "checkmark.icloud.fill" : "arrow.triangle.2.circlepath.icloud")
                    .foregroundColor(syncStatusText == "متزامن" ? .green : roomGold)
                Text("المزامنة").foregroundColor(.white.opacity(0.62))
                Spacer()
                Text(syncStatusText).fontWeight(.bold)
                    .foregroundColor(syncStatusText == "متزامن" ? .green : roomGold)
            }
        }
        .font(.caption2)
        .padding(.horizontal, 13).padding(.vertical, 12)
        .background(roomPanel.opacity(0.9), in: RoundedRectangle(cornerRadius: 13))
        .accessibilityElement(children: .combine)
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
        guard canControlPlayback, let player else { return }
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

    @discardableResult
    private func refresh() async -> Bool {
        do {
            let token = try await session.validAccessToken()
            let now = Date()
            async let fetchedRoom = Backend.shared.watchRoom(id: roomID, accessToken: token)
            let latestRoom = try await fetchedRoom
            let previousRoom = room
            let isFirstRoomLoad = previousRoom == nil
            room = latestRoom
            connectionStatusText = "متصل"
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
            if isHost && (latestRoom.requires_approval || !joinRequests.isEmpty)
                && now.timeIntervalSince(lastRequestsRefresh) >= 5 {
                joinRequests = try await Backend.shared.watchRoomJoinRequests(roomID: roomID, accessToken: token)
                lastRequestsRefresh = now
            } else if !isHost {
                joinRequests = []
            }
            if isRoomStaff && now.timeIntervalSince(lastReportsRefresh) >= 10 {
                reports = try await Backend.shared.watchRoomReports(roomID: roomID, accessToken: token)
                lastReportsRefresh = now
            } else if !isRoomStaff {
                reports = []
            }
            if now.timeIntervalSince(lastMomentsRefresh) >= 15 {
                moments = try await Backend.shared.watchRoomMoments(roomID: roomID, accessToken: token)
                lastMomentsRefresh = now
            }
            error = nil
            if latestRoom.status != "active" || roomHasExpired(latestRoom.expires_at) {
                player?.pause()
                error = "انتهت صلاحية جلسة المشاهدة."
                return true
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
            guard let player else { return true }
            playbackControlChecked = true

            // Only a member allowed by the room policy may publish playback
            // state; every participant applies the authoritative room version.
            if latestRoom.state_version != lastRoomVersion {
                lastRoomVersion = latestRoom.state_version
                let target = Double(max(0, latestRoom.playback_position_ms)) / 1000.0
                let current = player.currentTime().seconds
                let decision = WatchPartySyncDecision.evaluate(
                    currentSeconds: current,
                    targetSeconds: target
                )
                syncStatusText = decision.shouldSeek ? "جارٍ تصحيح فرق التوقيت" : "متزامن"
                if decision.shouldSeek {
                    await player.seek(to: CMTime(seconds: decision.targetSeconds, preferredTimescale: 600))
                }
                syncStatusText = "متزامن"
                if latestRoom.is_playing { player.play() } else { player.pause() }
            }
            return true
        } catch {
            connectionStatusText = "غير متصل — إعادة المحاولة"
            syncStatusText = "بانتظار الاتصال"
            self.error = error.localizedDescription
            return false
        }
    }
    private func changeRoomContent() async {
        guard canChangeContent, !contentChangeBusy else { return }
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
        guard canControlPlayback, sessionIsLive else { return }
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

    private func updateRoomPolicy(
        playbackMode: String? = nil,
        contentMode: String? = nil,
        isLocked: Bool? = nil,
        requiresApproval: Bool? = nil
    ) async {
        guard isHost, !policyUpdateBusy, let room else { return }
        policyUpdateBusy = true
        defer { policyUpdateBusy = false }
        do {
            let token = try await session.validAccessToken()
            try await Backend.shared.updateWatchRoomPolicy(
                roomID: roomID,
                playbackMode: playbackMode ?? room.playback_control_mode,
                contentMode: contentMode ?? room.content_control_mode,
                isLocked: isLocked ?? room.is_locked,
                requiresApproval: requiresApproval ?? room.requires_approval,
                accessToken: token
            )
            self.room = try await Backend.shared.watchRoom(id: roomID, accessToken: token)
            lastRequestsRefresh = .distantPast
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func decideJoinRequest(_ request: WatchRoomJoinRequest, approve: Bool) async {
        guard isHost else { return }
        do {
            let token = try await session.validAccessToken()
            try await Backend.shared.decideWatchRoomJoin(
                roomID: roomID, userID: request.user_id,
                approve: approve, accessToken: token
            )
            joinRequests.removeAll { $0.user_id == request.user_id }
            lastRequestsRefresh = Date()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func reviewReport(_ report: WatchRoomReport) async {
        guard isRoomStaff, report.status == "open" else { return }
        do {
            let token = try await session.validAccessToken()
            try await Backend.shared.reviewWatchRoomReport(
                id: report.id, status: "reviewed", accessToken: token
            )
            lastReportsRefresh = .distantPast
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func rotateRoomInvites() async {
        guard isHost, !inviteRotationBusy else { return }
        inviteRotationBusy = true
        defer { inviteRotationBusy = false }
        do {
            let token = try await session.validAccessToken()
            let code = try await Backend.shared.rotateWatchRoomInvites(roomID: roomID, accessToken: token)
            shareText = "انضم إلى جلسة \(room?.title ?? "مشاهدة") في العز TV:\nalezz://watch-party/join?code=\(code)\nرمز الدعوة: \(code)"
            showShareSheet = true
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func saveMoment() async {
        guard !momentBusy, sessionIsLive else { return }
        momentBusy = true
        defer { momentBusy = false }
        do {
            let token = try await session.validAccessToken()
            let currentSeconds = player?.currentTime().seconds
            let fallbackSeconds = Double(max(0, room?.playback_position_ms ?? 0)) / 1000
            let seconds: Double
            if let currentSeconds, currentSeconds.isFinite {
                seconds = max(0, currentSeconds)
            } else {
                seconds = fallbackSeconds
            }
            try await Backend.shared.addWatchRoomMoment(
                roomID: roomID,
                positionMS: Int64(seconds * 1000),
                note: String(momentNote.trimmingCharacters(in: .whitespacesAndNewlines).prefix(280)),
                accessToken: token
            )
            moments = try await Backend.shared.watchRoomMoments(roomID: roomID, accessToken: token)
            lastMomentsRefresh = Date()
            momentNote = ""
            showMomentSheet = false
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func deleteMoment(_ moment: WatchRoomMoment) async {
        guard moment.created_by == session.currentUserID || isHost else { return }
        do {
            let token = try await session.validAccessToken()
            try await Backend.shared.deleteWatchRoomMoment(id: moment.id, accessToken: token)
            moments.removeAll { $0.id == moment.id }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func seekToMoment(_ moment: WatchRoomMoment) async {
        await seekToPlaybackPosition(moment.position_ms)
    }

    private func seekToPlaybackPosition(_ positionMS: Int64) async {
        guard canControlPlayback else { return }
        await publishPlaybackCommand(
            position: Double(max(0, positionMS)) / 1000,
            playing: true
        )
    }

    private func formatPlaybackPosition(_ positionMS: Int64) -> String {
        let totalSeconds = Int(max(0, positionMS) / 1000)
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }

    private func personIsMuted(_ person: WatchRoomPerson) -> Bool {
        guard let raw = person.chat_muted_until else { return false }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let mutedUntil = formatter.date(from: raw) ?? ISO8601DateFormatter().date(from: raw)
        return mutedUntil.map { $0 > Date() } ?? false
    }

    private func setMemberMuted(_ person: WatchRoomPerson, muted: Bool) async {
        guard canManagePlayback, !person.is_host else { return }
        do {
            let token = try await session.validAccessToken()
            try await Backend.shared.muteWatchRoomMember(
                roomID: roomID,
                userID: person.user_id,
                durationSeconds: muted ? 600 : 0,
                accessToken: token
            )
            people = try await Backend.shared.watchRoomPeople(id: roomID, accessToken: token)
            lastPeopleRefresh = Date()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func banMember(_ person: WatchRoomPerson) async {
        guard isHost, !person.is_host else { return }
        do {
            let token = try await session.validAccessToken()
            try await Backend.shared.banWatchRoomMember(
                roomID: roomID, userID: person.user_id, accessToken: token
            )
            people = try await Backend.shared.watchRoomPeople(id: roomID, accessToken: token)
            lastPeopleRefresh = Date()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func reportMember(_ person: WatchRoomPerson, category: String) async {
        guard person.user_id != session.currentUserID, reportingUserID == nil else { return }
        reportingUserID = person.user_id
        defer { reportingUserID = nil }
        do {
            let token = try await session.validAccessToken()
            try await Backend.shared.reportWatchRoomMember(
                roomID: roomID,
                userID: person.user_id,
                category: category,
                details: "",
                accessToken: token
            )
            lastReportsRefresh = .distantPast
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func sendQuickReaction(_ reaction: String) async {
        guard !busy, sessionIsLive, !currentUserChatMuted else { return }
        busy = true
        error = nil
        defer { busy = false }
        do {
            let token = try await session.validAccessToken()
            let playerPosition = player?.currentTime().seconds
            let fallbackPosition = Double(max(0, room?.playback_position_ms ?? 0)) / 1000
            let position: Double
            if let playerPosition, playerPosition.isFinite {
                position = max(0, playerPosition)
            } else {
                position = fallbackPosition
            }
            try await Backend.shared.sendWatchRoomMessage(
                roomID: roomID,
                userID: session.currentUserID,
                body: reaction,
                playbackPositionMS: Int64(position * 1000),
                accessToken: token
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
        guard !text.isEmpty, text.count <= 500, sessionIsLive, !currentUserChatMuted else { return }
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

private struct WatchPartyShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
