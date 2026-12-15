import SwiftUI
import AVKit
import Kingfisher
import UIKit

private struct DownloadedPlayback: Identifiable {
    let id: String
    let url: URL
    let title: String
}

struct DownloadsLibraryView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("alezz_active_profile_id") private var activeProfileID = ""
    @State private var downloads: [AlezzDownloadRecord] = []
    @State private var selectedDownload: DownloadedPlayback?
    @State private var storageUsageBytes: Int64 = 0
    @State private var availableDeviceBytes: Int64?

    private var groupedDownloads: [(String, [AlezzDownloadRecord])] {
        let grouped = Dictionary(grouping: downloads, by: { $0.collectionTitle ?? $0.title })
        return grouped.keys.sorted().compactMap { key in
            guard let values = grouped[key] else { return nil }
            return (key, values.sorted { $0.downloadedAt > $1.downloadedAt })
        }
    }

    var body: some View {
        NavigationView {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .trailing, spacing: 18) {
                    VStack(alignment: .trailing, spacing: 5) {
                        Text("تنزيلاتك").font(.system(size: 27, weight: .black)).foregroundStyle(Cinema.primaryText)
                        Text("تبقى الملفات على جهازك لمدة 30 يوماً من تاريخ التنزيل، ثم تُحذف تلقائياً").font(.caption).foregroundStyle(Cinema.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.horizontal, 18)

                    HStack(spacing: 12) {
                        Label("المساحة المستخدمة", systemImage: "externaldrive.fill")
                        Spacer()
                        Text(ByteCountFormatter.string(fromByteCount: storageUsageBytes, countStyle: .file))
                            .font(.subheadline.weight(.bold)).monospacedDigit()
                    }
                    .font(.caption).foregroundStyle(Cinema.primaryText)
                    .padding(14).background(Cinema.surface, in: RoundedRectangle(cornerRadius: 15))
                    .padding(.horizontal, 14)
                    if let availableDeviceBytes {
                        HStack {
                            Text("المساحة المتاحة على الجهاز")
                            Spacer()
                            Text(ByteCountFormatter.string(fromByteCount: availableDeviceBytes, countStyle: .file))
                                .fontWeight(.bold).monospacedDigit()
                        }
                        .font(.caption).foregroundStyle(Cinema.muted)
                        .padding(.horizontal, 18)
                    }
                    if availableDeviceBytes.map({ $0 < 1_000_000_000 }) == true {
                        Label("مساحة الجهاز منخفضة؛ احذف بعض التنزيلات لتوفير مساحة.", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption.weight(.bold)).foregroundStyle(.orange)
                            .padding(12).frame(maxWidth: .infinity, alignment: .trailing)
                            .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 13))
                            .padding(.horizontal, 14)
                    }

                    if downloads.contains(where: { WatchProgress.isCompleted($0.id) }) {
                        HStack {
                            Text("حذف المحتوى الذي اكتملت مشاهدته")
                                .font(.caption.weight(.bold))
                            Spacer()
                            Button(role: .destructive) {
                                let watched = downloads.filter { WatchProgress.isCompleted($0.id) }
                                watched.forEach { AlezzDownloads.delete($0) }
                                reload()
                            } label: {
                                Label("حذف المشاهَد", systemImage: "trash")
                                    .font(.caption.weight(.bold))
                            }
                        }
                        .padding(13).background(Cinema.surface, in: RoundedRectangle(cornerRadius: 14))
                        .padding(.horizontal, 14)
                    }

                    if downloads.isEmpty {
                        AlezzAsyncStateView(
                            icon: "arrow.down.to.line.compact",
                            title: "لا توجد تنزيلات حالياً",
                            message: "يمكنك تنزيل الأفلام والحلقات من صفحة تفاصيل العمل."
                        )
                        .padding(.vertical, 24)
                        .accessibilityIdentifier("downloads.empty")
                    } else {
                        ForEach(Array(groupedDownloads.enumerated()), id: \.offset) { pair in
                            let group = pair.element.0
                            let entries = pair.element.1
                            VStack(alignment: .trailing, spacing: 11) {
                                HStack {
                                    Button(role: .destructive) {
                                        entries.forEach { AlezzDownloads.delete($0) }
                                        reload()
                                    } label: {
                                        Label("حذف المجموعة", systemImage: "trash")
                                            .font(.caption.weight(.bold))
                                    }
                                    Spacer()
                                    VStack(alignment: .trailing, spacing: 3) {
                                        Text(group).font(.headline.weight(.black)).foregroundStyle(Cinema.primaryText)
                                        Text(entries.count == 1 ? entries[0].kind : "\(entries.count) حلقات محفوظة")
                                            .font(.caption).foregroundStyle(Cinema.muted)
                                    }
                                }
                                ForEach(entries) { entry in
                                    HStack(spacing: 12) {
                                        Button {
                                            if let url = AlezzDownloads.localURL(for: entry) {
                                                selectedDownload = DownloadedPlayback(id: entry.id, url: url, title: entry.title)
                                            }
                                        } label: {
                                            Image(systemName: "play.fill")
                                                .font(.system(size: 13, weight: .bold))
                                                .foregroundStyle(.white)
                                                .frame(width: 38, height: 38)
                                                .background(Cinema.red, in: Circle())
                                        }
                                        Button(role: .destructive) {
                                            AlezzDownloads.delete(entry)
                                            reload()
                                        } label: {
                                            Image(systemName: "trash")
                                                .font(.system(size: 14, weight: .bold))
                                                .foregroundStyle(Cinema.red)
                                                .frame(width: 38, height: 38)
                                                .background(Cinema.red.opacity(0.10), in: Circle())
                                        }
                                        VStack(alignment: .trailing, spacing: 4) {
                                            Text(entry.title).font(.subheadline.weight(.bold)).foregroundStyle(Cinema.primaryText)
                                            if let fileBytes = AlezzDownloads.fileSizeBytes(for: entry) {
                                                Text("الحجم: \(ByteCountFormatter.string(fromByteCount: fileBytes, countStyle: .file))")
                                                    .font(.caption2).foregroundStyle(Cinema.muted)
                                            }
                                            Text("ينتهي في \(alezzArabicDate(entry.expiresAt))")
                                                .font(.caption2).foregroundStyle(Cinema.muted)
                                            Text("متبقي \(alezzArabicNumber(max(0, Calendar.current.dateComponents([.day], from: Date(), to: entry.expiresAt).day ?? 0))) يوم")
                                                .font(.caption2.weight(.bold)).foregroundStyle(Cinema.gold)
                                        }
                                        Spacer(minLength: 0)
                                        Image(systemName: "arrow.down.circle.fill").font(.title2).foregroundStyle(.green)
                                    }
                                    .padding(11)
                                    .background(Cinema.bg.opacity(0.72), in: RoundedRectangle(cornerRadius: 15))
                                }
                            }
                            .padding(14)
                            .alezzGlass(radius: 21)
                            .padding(.horizontal, 14)
                        }
                    }
                }
                .padding(.top, 20)
                .padding(.bottom, 30)
                .alezzContentWidth(760)
            }
            .background(Cinema.bg.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("إغلاق") { dismiss() }.foregroundStyle(Cinema.primaryText)
                }
            }
        }
        .navigationViewStyle(.stack)
        .environment(\.layoutDirection, .rightToLeft)
        .fullScreenCover(item: $selectedDownload) { selection in
            NativePlayerView(url: selection.url, title: selection.title, contentID: selection.id,
                             nextURL: nil, nextTitle: nil,
                             watchHistoryProfileID: activeProfileID.isEmpty ? nil : activeProfileID)
        }
        .onAppear(perform: reload)
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 60_000_000_000)
                if !Task.isCancelled { reload() }
            }
        }
    }

    private func reload() {
        AlezzDownloads.cleanupExpired()
        downloads = AlezzDownloads.records()
        storageUsageBytes = AlezzDownloads.storageUsageBytes()
        availableDeviceBytes = AlezzDownloads.availableDeviceBytes()
    }
}
