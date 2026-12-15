import SwiftUI
import AVKit
import Kingfisher
import UIKit

struct DetailView: View {
    @ObservedObject var session: SessionStore
    let historyItemType: String
    let activeProfileID: String
    let item: CatalogItem
    let seasons: [CatalogSeason]
    let episodesFor: (CatalogSeason) -> [CatalogEpisode]
    let recommendations: [CatalogItem]
    @Binding var isFavorite: Bool
    let toggleFavorite: () -> Void
    let onPlaybackStarted: (String) -> Void
    let onOpenRelated: (CatalogItem) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var selectedSeason = 0
    @State private var playback: EpisodePlayback?
    @State private var isDownloading = false
    @State private var downloadMessage: String?
    @State private var downloadingEpisodeIDs: Set<String> = []
    @State private var isDownloadingSeason = false
    @State private var seasonDownloadStatus: String?
    @State private var seasonDownloadTask: Task<Void, Never>?
    @State private var showResumeChoice = false
    @State private var pendingPlayback: EpisodePlayback?
    @State private var pendingResumeSeconds: Double = 0
    @State private var pendingResumeLabel = ""

    var body: some View {
        NavigationView {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    detailHero
                    VStack(alignment: .trailing, spacing: 22) {
                        titleBlock
                        metadataStrip
                        actionPanel
                        if let description = item.description, !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            VStack(alignment: .trailing, spacing: 9) {
                                sectionTitle("عن العمل", subtitle: "نبذة وتفاصيل")
                                Text(description).font(.body).foregroundStyle(Cinema.muted)
                                    .multilineTextAlignment(.trailing).lineSpacing(6)
                                    .frame(maxWidth: .infinity, alignment: .trailing)
                            }

                        }
                        if !seasons.isEmpty { seasonsSection }
                        else if !item.isChannel && item.playableURL == nil {
                            noticeCard(icon: "info.circle", title: "المشاهدة غير متاحة حالياً",
                                       message: "لا يوجد رابط تشغيل لهذا العمل في الوقت الحالي.")
                        }
                        if !recommendations.isEmpty { relatedSection }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 34)
                    .alezzContentWidth(820)
                }
            }
            .background(Cinema.bg.ignoresSafeArea())
            .ignoresSafeArea(edges: .top)
            .overlay(alignment: .topTrailing) {
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .black))
                        .foregroundStyle(Cinema.primaryText)
                        .frame(width: 44, height: 44)
                        .foregroundStyle(.white)
                        .background(.black.opacity(0.58), in: Circle())
                        .overlay(Circle().stroke(.white.opacity(0.18), lineWidth: 1))
                }
                .padding(.top, 12).padding(.trailing, 18)
                .accessibilityLabel("إغلاق التفاصيل")
            }
            .fullScreenCover(item: $playback) { selection in
                NativePlayerView(url: selection.url, title: selection.title, contentID: selection.contentID,
                                 nextURL: selection.nextURL, nextTitle: selection.nextTitle, queue: selection.queue,
                                 introGroupID: item.id, watchHistorySession: session,
                                 watchHistoryItemType: historyItemType, watchHistoryItemID: item.id,
                                 watchHistoryProfileID: activeProfileID.isEmpty ? nil : activeProfileID,
                                 initialPositionSeconds: selection.resumePositionSeconds,
                                 isLiveContent: historyItemType == "channel")
            }
        }
        .navigationViewStyle(.stack)
        .environment(\.layoutDirection, .rightToLeft)
        .confirmationDialog("لديك مشاهدة سابقة", isPresented: $showResumeChoice, titleVisibility: .visible) {
            Button("متابعة من \(timeLabel(pendingResumeSeconds))") {
                if let pendingPlayback { launchPlayback(pendingPlayback, from: pendingResumeSeconds) }
            }
            Button("المشاهدة من البداية") {
                if let pendingPlayback { launchPlayback(pendingPlayback, from: 0) }
            }
            Button("إلغاء", role: .cancel) { pendingPlayback = nil }
        } message: {
            Text("آخر توقف في \(pendingResumeLabel). هل تريد المتابعة أم البدء من البداية؟")
        }
    }

    private var detailHero: some View {
        ZStack(alignment: .bottomTrailing) {
            GeometryReader { proxy in
                CinemaCachedImage(url: item.artwork, contentMode: .fill) {
                    LinearGradient(colors: [Cinema.elevated, Cinema.surface, Cinema.bg], startPoint: .topLeading, endPoint: .bottomTrailing)
                        .overlay(Image(systemName: item.isChannel ? "tv" : "film").font(.system(size: 52)).foregroundStyle(Cinema.muted.opacity(0.28)))
                }
                .frame(width: proxy.size.width, height: proxy.size.height).clipped()
            }
            LinearGradient(stops: [
                .init(color: .black.opacity(0.18), location: 0),
                .init(color: Cinema.bg.opacity(0.32), location: 0.42),
                .init(color: Cinema.bg, location: 1)
            ], startPoint: .top, endPoint: .bottom)
            VStack(alignment: .trailing, spacing: 9) {
                if item.isChannel {
                    Label("بث مباشر", systemImage: "dot.radiowaves.left.and.right")
                        .font(.caption.bold()).foregroundStyle(Cinema.red)
                } else {
                    Text("اختيارات العز الأصلية")
                        .font(.system(size: 8, weight: .black)).tracking(2.4).foregroundStyle(Cinema.gold)
                }
                Text(item.title)
                    .alezzScaledFont(size: 31, weight: .black, design: .rounded, relativeTo: .largeTitle)
                    .foregroundStyle(Cinema.primaryText).multilineTextAlignment(.trailing).lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 22).padding(.bottom, 25)
        }
        .frame(height: horizontalSizeClass == .regular ? 520 : 390)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("تفاصيل \(item.title)")
    }

    private var titleBlock: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .trailing, spacing: 6) {
                Text(item.title)
                    .alezzScaledFont(size: 24, weight: .black, design: .rounded, relativeTo: .title)
                    .foregroundStyle(Cinema.primaryText).multilineTextAlignment(.trailing)
                Text(item.isChannel ? "قناة تلفزيونية" : (seasons.isEmpty ? "فيلم" : "مسلسل"))
                    .font(.caption.weight(.semibold)).foregroundStyle(Cinema.gold)
            }
            Spacer(minLength: 0)
            Button(action: toggleFavorite) {
                Image(systemName: isFavorite ? "bookmark.fill" : "bookmark")
                    .font(.headline).foregroundStyle(isFavorite ? Cinema.gold : Cinema.primaryText)
                    .frame(width: 48, height: 48)
                    .background(Cinema.surface, in: RoundedRectangle(cornerRadius: 15))
                    .overlay(RoundedRectangle(cornerRadius: 15).stroke(Cinema.stroke, lineWidth: 1))
            }
            .accessibilityLabel(isFavorite ? "إزالة من قائمتي" : "إضافة إلى قائمتي")
        }
    }

    private var metadataStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if let year = item.release_year { metadataChip(String(year), icon: "calendar") }
                if let quality = item.quality { metadataChip(quality, icon: "4k.tv") }
                if let duration = item.duration_minutes { metadataChip("\(duration) دقيقة", icon: "clock") }
                if let ageRating = item.ageRatingLabel { metadataChip(ageRating, icon: "checkmark.shield") }
                if item.is_kids == true { metadataChip("مناسب للأطفال", icon: "figure.child") }
                if !seasons.isEmpty { metadataChip("\(seasons.count) مواسم", icon: "rectangle.stack") }
                ForEach(Array(Set((item.genre_tags ?? []) + (item.auto_tags ?? [])).sorted()), id: \.self) { tag in
                    metadataChip(tag, icon: "tag")
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private var relatedSection: some View {
        VStack(alignment: .trailing, spacing: 13) {
            sectionTitle("قد يعجبك", subtitle: "أعمال قريبة من هذا النوع")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(recommendations) { related in
                        Button { onOpenRelated(related) } label: {
                            VStack(alignment: .trailing, spacing: 7) {
                                CinemaCachedImage(
                                    url: related.poster,
                                    contentMode: .fill,
                                    targetSize: CGSize(width: 224, height: 308)
                                ) {
                                    Rectangle().fill(Cinema.elevated)
                                }
                                .frame(width: 112, height: 154)
                                .clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                                Text(related.title)
                                    .alezzScaledFont(size: 12, weight: .bold, relativeTo: .caption)
                                    .foregroundStyle(Cinema.primaryText)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.trailing)
                                    .frame(width: 112, alignment: .trailing)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(AlezzPressStyle())
                        .accessibilityLabel("عمل مشابه: \(related.title)")
                        .accessibilityHint("فتح تفاصيل العمل")
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private var actionPanel: some View {
        VStack(spacing: 10) {
            if let url = item.playableURL {
                Button {
                    requestPlayback(EpisodePlayback(url: AlezzDownloads.localURL(for: url) ?? url, title: item.title, contentID: item.id))
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "play.fill")
                        Text(item.isChannel ? "شاهد البث الآن" : "ابدأ المشاهدة")
                    }
                    .font(.headline.weight(.black)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).frame(height: 56)
                    .background(LinearGradient(colors: [Cinema.red, Color(red: 0.62, green: 0.02, blue: 0.10)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 17))
                }.buttonStyle(AlezzPressStyle())
                if !item.isChannel {
                    Button {
                        guard !isDownloading else { return }
                        isDownloading = true
                        downloadMessage = nil
                        Task {
                            do {
                                _ = try await AlezzDownloads.download(url, title: item.title, kind: seasons.isEmpty ? "فيلم" : "مسلسل", id: item.id, rightsStatus: item.rights_status)
                                downloadMessage = "تم حفظ المحتوى لمدة 30 يوماً. يمكنك إدارته من المزيد ← التنزيلات."
                            } catch { downloadMessage = error.localizedDescription }
                            isDownloading = false
                        }
                    } label: {
                        HStack(spacing: 9) {
                            if isDownloading { ProgressView().tint(Cinema.primaryText) }
                            else { Image(systemName: AlezzDownloads.localURL(for: url) == nil ? "arrow.down.to.line" : "checkmark.circle.fill") }
                            Text(isDownloading ? "جارٍ التنزيل…" : (AlezzDownloads.localURL(for: url) == nil ? "تنزيل للمشاهدة دون إنترنت" : "متاح دون إنترنت"))
                        }
                        .font(.subheadline.weight(.bold)).foregroundStyle(Cinema.primaryText)
                        .frame(maxWidth: .infinity).frame(height: 50)
                        .background(Cinema.surface, in: RoundedRectangle(cornerRadius: 15))
                        .overlay(RoundedRectangle(cornerRadius: 15).stroke(Cinema.stroke, lineWidth: 1))
                    }
                    .disabled(isDownloading || AlezzDownloads.localURL(for: url) != nil)
                    if let downloadMessage {
                        Text(downloadMessage).font(.caption).foregroundStyle(Cinema.muted)
                            .multilineTextAlignment(.trailing).frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }
            } else if !seasons.isEmpty {
                Label("اختر حلقة من قائمة الحلقات", systemImage: "list.bullet")
                    .font(.subheadline.bold()).foregroundStyle(Cinema.primaryText)
                    .frame(maxWidth: .infinity).frame(height: 54)
                    .background(Cinema.surface, in: RoundedRectangle(cornerRadius: 16))
            } else {
                Label("لا يتوفر رابط مشاهدة", systemImage: "play.slash")
                    .font(.subheadline.bold()).foregroundStyle(Cinema.muted)
                    .frame(maxWidth: .infinity).frame(height: 54)
                    .background(Cinema.surface, in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .padding(12).alezzGlass(radius: 20)
    }

    private func requestPlayback(_ selection: EpisodePlayback) {
        Task {
            var saved: WatchHistoryRecord?
            if !activeProfileID.isEmpty {
                do {
                    let token = try await session.validAccessToken()
                    let history = try await Backend.shared.viewerWatchHistory(profileID: activeProfileID, accessToken: token)
                    saved = history.first(where: { row in
                        row.item_type == historyItemType && row.item_id == item.id &&
                        (historyItemType != "series" || row.episode_id == selection.contentID)
                    })
                } catch { /* Playback remains available if history lookup fails. */ }
            }
            if let saved, !saved.completed, saved.position_ms > 15_000 {
                pendingPlayback = selection
                pendingResumeSeconds = Double(saved.position_ms) / 1000
                pendingResumeLabel = selection.title
                showResumeChoice = true
            } else {
                launchPlayback(selection, from: 0)
            }
        }
    }

    private func launchPlayback(_ selection: EpisodePlayback, from seconds: Double) {
        onPlaybackStarted(item.id)
        playback = EpisodePlayback(url: selection.url, title: selection.title, contentID: selection.contentID,
                                   nextURL: selection.nextURL, nextTitle: selection.nextTitle, queue: selection.queue,
                                   resumePositionSeconds: max(0, seconds))
        pendingPlayback = nil
    }

    private func timeLabel(_ seconds: Double) -> String {
        let total = max(0, Int(seconds)), hours = total / 3600, minutes = (total % 3600) / 60, remainder = total % 60
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, remainder) : String(format: "%02d:%02d", minutes, remainder)
    }

    private var seasonsSection: some View {
        VStack(alignment: .trailing, spacing: 15) {
            HStack(spacing: 10) {
                if seasons.indices.contains(selectedSeason) {
                    let seasonEpisodes = episodesFor(seasons[selectedSeason])
                    let pendingEpisodes = seasonEpisodes.filter { episode in
                        guard let url = episode.playableURL else { return false }
                        return AlezzDownloads.localURL(for: url) == nil
                    }
                    Button {
                        guard !isDownloadingSeason, !pendingEpisodes.isEmpty else { return }
                        isDownloadingSeason = true
                        seasonDownloadStatus = nil
                        downloadMessage = nil
                        seasonDownloadTask = Task {
                            var failures: [String] = []
                            for (index, episode) in pendingEpisodes.enumerated() {
                                if Task.isCancelled { break }
                                guard let url = episode.playableURL else { continue }
                                downloadingEpisodeIDs.insert(episode.id)
                                seasonDownloadStatus = "تنزيل الحلقة \(index + 1) من \(pendingEpisodes.count)"
                                do {
                                    _ = try await AlezzDownloads.download(url, title: episode.title,
                                        collectionTitle: item.title, kind: "حلقة", id: episode.id,
                                        rightsStatus: episode.rights_status)
                                } catch {
                                    if !Task.isCancelled {
                                        failures.append("\(episode.title): \(error.localizedDescription)")
                                    }
                                }
                                downloadingEpisodeIDs.remove(episode.id)
                                if Task.isCancelled { break }
                            }
                            let wasCancelled = Task.isCancelled
                            isDownloadingSeason = false
                            seasonDownloadTask = nil
                            if wasCancelled {
                                seasonDownloadStatus = "تم إيقاف قائمة التنزيل. الحلقات المكتملة محفوظة؛ أعد تشغيلها لإكمال الباقي."
                            } else {
                                seasonDownloadStatus = failures.isEmpty
                                    ? "اكتمل تنزيل الموسم."
                                    : "اكتمل مع تعذر تنزيل \(failures.count) حلقة."
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            if isDownloadingSeason { ProgressView().tint(Cinema.primaryText) }
                            else { Image(systemName: "arrow.down.to.line") }
                            Text(isDownloadingSeason ? "قيد التنزيل" : "تنزيل الموسم")
                        }
                        .font(.caption.weight(.bold))
                        .foregroundStyle(pendingEpisodes.isEmpty ? Cinema.muted : Cinema.primaryText)
                        .padding(.horizontal, 12).padding(.vertical, 10)
                        .background(Cinema.bg, in: Capsule())
                    }
                    .buttonStyle(AlezzPressStyle())
                    .disabled(isDownloadingSeason || pendingEpisodes.isEmpty)
                }
                if isDownloadingSeason {
                    Button {
                        seasonDownloadTask?.cancel()
                    } label: {
                        Label("إيقاف", systemImage: "stop.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 10).padding(.vertical, 9)
                            .background(Cinema.bg, in: Capsule())
                    }
                    .buttonStyle(AlezzPressStyle())
                }
                Spacer(minLength: 0)
                sectionTitle("الحلقات", subtitle: "اختر الموسم وابدأ المشاهدة")
            }
            if let seasonDownloadStatus {
                Text(seasonDownloadStatus)
                    .font(.caption.weight(.medium)).foregroundStyle(Cinema.muted)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 9) {
                    ForEach(Array(seasons.enumerated()), id: \.offset) { index, season in
                        Button { selectedSeason = index } label: {
                            Text(season.title)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(selectedSeason == index ? .white : Cinema.muted)
                                .padding(.horizontal, 16).padding(.vertical, 11)
                                .background(selectedSeason == index ? Cinema.red : Cinema.surface, in: Capsule())
                                .overlay(Capsule().stroke(selectedSeason == index ? Cinema.red : Cinema.stroke, lineWidth: 1))
                        }.buttonStyle(AlezzPressStyle())
                    }
                }
            }
            if seasons.indices.contains(selectedSeason) {
                let episodes = episodesFor(seasons[selectedSeason])
                let orderedEpisodes = seasons.flatMap { episodesFor($0) }
                if episodes.isEmpty {
                    noticeCard(icon: "rectangle.stack", title: "لا توجد حلقات",
                               message: "لم تتم إضافة حلقات لهذا الموسم بعد.")
                } else {
                    VStack(spacing: 10) {
                        ForEach(Array(episodes.enumerated()), id: \.offset) { pair in
                            let queue = orderedEpisodes.drop(while: { $0.id != pair.element.id }).dropFirst().compactMap { episode -> EpisodeQueueItem? in
                                guard let url = episode.playableURL else { return nil }
                                return EpisodeQueueItem(id: episode.id, url: url, title: episode.title)
                            }
                            episodeRow(pair.element, queue: queue)
                        }
                    }
                }
            }
        }
        .padding(16)
        .background(Cinema.surface.opacity(0.68), in: RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(Cinema.stroke, lineWidth: 1))
    }

    private func episodeRow(_ episode: CatalogEpisode, queue: [EpisodeQueueItem]) -> some View {
        HStack(spacing: 9) {
            Button {
                if let url = episode.playableURL {
                    requestPlayback(EpisodePlayback(url: AlezzDownloads.localURL(for: url) ?? url, title: episode.title, contentID: episode.id,
                                                    nextURL: queue.first?.url, nextTitle: queue.first?.title, queue: queue))
                }
            } label: {
                HStack(spacing: 12) {
                    CinemaCachedImage(url: episode.artwork ?? item.artwork, contentMode: .fill) { posterPlaceholder }
                        .frame(width: 104, height: 70).clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    VStack(alignment: .trailing, spacing: 6) {
                        Text("الحلقة \(episode.number)").font(.system(size: 9, weight: .heavy)).foregroundStyle(Cinema.gold)
                        Text(episode.title).font(.subheadline.weight(.bold)).foregroundStyle(Cinema.primaryText)
                            .multilineTextAlignment(.trailing).lineLimit(2)
                        HStack(spacing: 7) {
                            if let duration = episode.duration_minutes { Text("\(duration) دقيقة") }
                            if episode.playableURL == nil { Text("الرابط غير متاح").foregroundStyle(.orange) }
                        }
                        .font(.system(size: 10, weight: .medium)).foregroundStyle(Cinema.muted)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: episode.playableURL == nil ? "lock.fill" : "play.circle.fill")
                        .font(.system(size: 25)).foregroundStyle(episode.playableURL == nil ? Cinema.muted : Cinema.red)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(AlezzPressStyle())
            .disabled(episode.playableURL == nil)
            if let url = episode.playableURL {
                Button {
                    guard !downloadingEpisodeIDs.contains(episode.id), AlezzDownloads.localURL(for: url) == nil else { return }
                    downloadingEpisodeIDs.insert(episode.id)
                    Task {
                        do { _ = try await AlezzDownloads.download(url, title: episode.title, collectionTitle: item.title,
                            kind: "حلقة", id: episode.id, rightsStatus: episode.rights_status) }
                        catch { downloadMessage = error.localizedDescription }
                        downloadingEpisodeIDs.remove(episode.id)
                    }
                } label: {
                    Group {
                        if downloadingEpisodeIDs.contains(episode.id) { ProgressView().tint(Cinema.primaryText) }
                        else { Image(systemName: AlezzDownloads.localURL(for: url) == nil ? "arrow.down.to.line" : "checkmark.circle.fill") }
                    }
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(AlezzDownloads.localURL(for: url) == nil ? Cinema.primaryText : .green)
                    .frame(width: 38, height: 42)
                    .background(Cinema.surface, in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(AlezzPressStyle())
                .disabled(isDownloadingSeason || downloadingEpisodeIDs.contains(episode.id) || AlezzDownloads.localURL(for: url) != nil)
                .accessibilityLabel("تنزيل الحلقة للمشاهدة دون إنترنت")
            }
        }
        .padding(9)
        .background(Cinema.bg.opacity(0.72), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Cinema.stroke, lineWidth: 1))
        .accessibilityHint(episode.playableURL == nil ? "رابط تشغيل الحلقة غير متوفر" : "تشغيل الحلقة أو تنزيلها")
    }

    private var posterPlaceholder: some View {
        Rectangle().fill(Cinema.elevated).overlay(Image(systemName: "play.fill").foregroundStyle(Cinema.muted))
    }

    private func metadataChip(_ value: String, icon: String) -> some View {
        Label(value, systemImage: icon)
            .font(.caption.weight(.bold)).foregroundStyle(Cinema.primaryText)
            .padding(.horizontal, 11).padding(.vertical, 8)
            .background(Cinema.surface, in: Capsule())
            .overlay(Capsule().stroke(Cinema.stroke, lineWidth: 1))
    }

    private func sectionTitle(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .trailing, spacing: 4) {
            Text(title).font(.title3.weight(.black)).foregroundStyle(Cinema.primaryText)
            Text(subtitle).font(.caption).foregroundStyle(Cinema.muted)
        }.frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func noticeCard(icon: String, title: String, message: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.title3).foregroundStyle(Cinema.gold)
            VStack(alignment: .trailing, spacing: 4) {
                Text(title).font(.subheadline.bold()).foregroundStyle(Cinema.primaryText)
                Text(message).font(.caption).foregroundStyle(Cinema.muted).multilineTextAlignment(.trailing)
            }
            Spacer(minLength: 0)
        }
        .padding(15).alezzGlass(radius: 16)
    }
}

private struct EpisodePlayback: Identifiable {
    let id = UUID()
    let url: URL
    let title: String
    let contentID: String
    var nextURL: URL? = nil
    var nextTitle: String? = nil
    var queue: [EpisodeQueueItem] = []
    var resumePositionSeconds: Double = 0
}

#Preview("تفاصيل المحتوى") {
    DetailView(
        session: SessionStore(),
        historyItemType: "movie",
        activeProfileID: "preview",
        item: PreviewFixtures.featuredMovie,
        seasons: [],
        episodesFor: { _ in [] },
        recommendations: [],
        isFavorite: .constant(false),
        toggleFavorite: {},
        onPlaybackStarted: { _ in },
        onOpenRelated: { _ in }
    )
}
