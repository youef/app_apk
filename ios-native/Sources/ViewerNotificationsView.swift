import Foundation
import SwiftUI
import UIKit
import AVKit
import AVFAudio
import CoreLocation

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
