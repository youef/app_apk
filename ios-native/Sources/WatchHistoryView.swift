import Foundation
import SwiftUI
import UIKit
import AVKit
import AVFAudio
import CoreLocation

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
