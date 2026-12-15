import SwiftUI
import AVKit
import Kingfisher
import UIKit

struct LiveTVView: View {
    let channels: [CatalogItem]
    let programsByChannel: [String: [CatalogProgram]]
    let programsError: String?
    let favorites: Set<String>
    let onToggleFavorite: (String) -> Void
    let onPlay: (CatalogItem) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var searchText = ""
    @State private var selectedCategory = "الكل"
    @State private var unavailableTitle: String?

    private var categories: [String] {
        let tags = Set(channels.flatMap { ($0.genre_tags ?? []) + ($0.auto_tags ?? []) }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty })
        return ["الكل", "المفضلة"] + tags.sorted()
    }

    private var filteredChannels: [CatalogItem] {
        channels.filter { item in
            let matchesSearch = searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || item.title.localizedCaseInsensitiveContains(searchText)
            let tags = (item.genre_tags ?? []) + (item.auto_tags ?? [])
            let matchesCategory = selectedCategory == "الكل"
                || (selectedCategory == "المفضلة" ? favorites.contains(item.id) : tags.contains(selectedCategory))
            return matchesSearch && matchesCategory
        }
    }

    private var featuredChannel: CatalogItem? {
        filteredChannels.first(where: { $0.featured == true }) ?? filteredChannels.first
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .trailing, spacing: 22) {
                header
                if let programsError {
                    Text("تعذر تحميل دليل البرامج: \(programsError)")
                        .font(.caption)
                        .foregroundStyle(Cinema.muted)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.horizontal, 18)
                }
                if let featuredChannel { featuredCard(featuredChannel) }
                searchField
                categoryRail
                channelSection
            }
            .alezzContentWidth(820)
            .padding(.top, 10)
            .padding(.bottom, 30)
        }
        .background(Cinema.bg.ignoresSafeArea())
        .alert("البث غير متاح", isPresented: Binding(
            get: { unavailableTitle != nil },
            set: { if !$0 { unavailableTitle = nil } }
        )) {
            Button("حسناً", role: .cancel) { unavailableTitle = nil }
        } message: {
            Text("لا يوجد رابط تشغيل صالح لقناة \(unavailableTitle ?? "") حالياً.")
        }
    }

    private var header: some View {
        VStack(alignment: .trailing, spacing: 12) {
            HStack(spacing: 8) {
                AlezzBrandMark(size: 38)
                Spacer()
                HStack(spacing: 7) {
                    Circle().fill(Cinema.red).frame(width: 7, height: 7)
                    Text("دليل البث المباشر")
                        .font(.system(size: 11, weight: .heavy))
                        .foregroundStyle(Cinema.red)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(Cinema.red.opacity(0.10), in: Capsule())
            }
            Text("عِش البث لحظة بلحظة")
                .alezzScaledFont(size: 29, weight: .black, design: .rounded, relativeTo: .largeTitle)
                .foregroundStyle(Cinema.primaryText)
                .frame(maxWidth: .infinity, alignment: .trailing)
            HStack(spacing: 7) {
                Text("\(channels.count) قناة في مكتبتك")
                Circle().fill(Cinema.muted.opacity(0.55)).frame(width: 3, height: 3)
                Text("اختر قناتك وابدأ المشاهدة")
            }
            .font(.caption).foregroundStyle(Cinema.muted)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 18)
    }

    private func featuredCard(_ item: CatalogItem) -> some View {
        let schedule = programSchedule(for: item)
        ZStack(alignment: .bottomTrailing) {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(LinearGradient(
                    colors: [Color(red: 0.22, green: 0.035, blue: 0.07), Color(red: 0.055, green: 0.06, blue: 0.085)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                ))
            CinemaCachedImage(url: item.artwork, contentMode: .fill) {
                LinearGradient(colors: [Cinema.red.opacity(0.22), .black], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            .frame(maxWidth: .infinity)
            .opacity(0.42)
            .clipped()
            LinearGradient(colors: [.clear, .black.opacity(0.88)], startPoint: .top, endPoint: .bottom)
            VStack(alignment: .trailing, spacing: 13) {
                HStack(spacing: 7) {
                    Text("على الهواء الآن").font(.system(size: 10, weight: .black))
                    Circle().fill(Cinema.red).frame(width: 6, height: 6)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 11).padding(.vertical, 7)
                .background(.black.opacity(0.35), in: Capsule())
                programLine("الآن", program: schedule.current)
                programLine("التالي", program: schedule.next)
                HStack(alignment: .bottom, spacing: 12) {
                    Button { play(item) } label: {
                        Label("شاهد الآن", systemImage: "play.fill")
                            .font(.subheadline.weight(.black))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 17).frame(height: 46)
                            .background(Cinema.red, in: Capsule())
                    }
                    .buttonStyle(AlezzPressStyle())
                    Spacer(minLength: 0)
                    VStack(alignment: .trailing, spacing: 5) {
                        Text(item.title)
                            .alezzScaledFont(size: 23, weight: .black, design: .rounded, relativeTo: .title2)
                            .foregroundStyle(.white).lineLimit(2)
                        Text(item.quality ?? "بث مباشر")
                            .font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.72))
                    }
                }
            }
            .padding(18)
        }
        .frame(height: 250)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(.white.opacity(0.10), lineWidth: 1))
        .padding(.horizontal, 18)
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Cinema.muted)
            TextField("ابحث عن قناة أو شبكة…", text: $searchText)
                .font(.subheadline).foregroundStyle(Cinema.primaryText)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .multilineTextAlignment(.trailing)
                .accessibilityLabel("ابحث عن قناة أو شبكة")
            if !searchText.isEmpty {
                Button { searchText = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Cinema.muted)
                }
                .accessibilityLabel("مسح البحث")
            }
        }
        .padding(.horizontal, 15).frame(height: 52)
        .background(Cinema.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Cinema.stroke, lineWidth: 1))
        .padding(.horizontal, 18)
    }

    private var categoryRail: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(categories, id: \.self) { category in
                    Button {
                        if reduceMotion {
                            selectedCategory = category
                        } else {
                            withAnimation(.easeInOut(duration: 0.2)) { selectedCategory = category }
                        }
                    } label: {
                        Text(category)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(selectedCategory == category ? .white : Cinema.muted)
                            .padding(.horizontal, 16).frame(minHeight: 44)
                            .background(Capsule().fill(selectedCategory == category ? Cinema.red : Cinema.surface))
                            .overlay(Capsule().stroke(selectedCategory == category ? Cinema.red : Cinema.stroke, lineWidth: 1))
                    }
                    .buttonStyle(AlezzPressStyle())
                    .accessibilityValue(selectedCategory == category ? "محدد" : "")
                }
            }
            .padding(.horizontal, 18)
        }
    }

    private var channelSection: some View {
        VStack(alignment: .trailing, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(filteredChannels.count) قناة")
                    .font(.caption.weight(.bold)).foregroundStyle(Cinema.gold)
                Spacer()
                Text(selectedCategory == "الكل" ? "كل القنوات" : selectedCategory)
                    .font(.headline.weight(.black)).foregroundStyle(Cinema.primaryText)
            }
            .padding(.horizontal, 18)

            if filteredChannels.isEmpty {
                AlezzAsyncStateView(
                    icon: "antenna.radiowaves.left.and.right",
                    title: "لا توجد قنوات هنا",
                    message: "جرّب تصنيفاً آخر أو غيّر عبارة البحث."
                )
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 145, maximum: 220), spacing: 12)], spacing: 12) {
                    ForEach(filteredChannels) { item in channelCard(item) }
                }
                .padding(.horizontal, 18)
            }
        }
    }

    private func channelCard(_ item: CatalogItem) -> some View {
        let schedule = programSchedule(for: item)
        VStack(alignment: .trailing, spacing: 12) {
            HStack(alignment: .top) {
                Button { onToggleFavorite(item.id) } label: {
                    Image(systemName: favorites.contains(item.id) ? "heart.fill" : "heart")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(favorites.contains(item.id) ? Cinema.red : Cinema.muted)
                        .frame(width: 44, height: 44)
                        .background(Cinema.panel, in: Circle())
                }
                .buttonStyle(AlezzPressStyle())
                .accessibilityLabel(favorites.contains(item.id) ? "إزالة من المفضلة" : "إضافة إلى المفضلة")
                Spacer()
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Cinema.panel)
                    CinemaCachedImage(url: item.poster, contentMode: .fit) {
                        Image(systemName: "tv").font(.system(size: 27, weight: .medium)).foregroundStyle(Cinema.red)
                    }
                    .padding(10)
                }
                .frame(width: 72, height: 72)
            }
            VStack(alignment: .trailing, spacing: 5) {
                Text(item.title)
                    .font(.subheadline.weight(.black)).foregroundStyle(Cinema.primaryText)
                    .lineLimit(2).frame(maxWidth: .infinity, alignment: .trailing)
                HStack(spacing: 6) {
                    Text(item.quality ?? "مباشر")
                    Circle().fill(Cinema.muted.opacity(0.55)).frame(width: 3, height: 3)
                    Text(item.link_health_status == "healthy" ? "متاح" : "قناة تلفزيونية")
                }
                .font(.system(size: 10, weight: .medium)).foregroundStyle(Cinema.muted)
                programLine("الآن", program: schedule.current)
                programLine("التالي", program: schedule.next)
            }
            Button { play(item) } label: {
                HStack(spacing: 7) {
                    Image(systemName: "play.fill")
                    Text("تشغيل القناة")
                }
                .font(.caption.weight(.heavy)).foregroundStyle(.white)
                .frame(maxWidth: .infinity).frame(minHeight: 44)
                .background(LinearGradient(colors: [Cinema.red, Color(red: 0.62, green: 0.02, blue: 0.10)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(AlezzPressStyle())
        }
        .padding(12)
        .background(Cinema.surface, in: RoundedRectangle(cornerRadius: 21, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 21, style: .continuous).stroke(Cinema.stroke, lineWidth: 1))
    }

    private func play(_ item: CatalogItem) {
        guard item.playableURL != nil else {
            unavailableTitle = item.title
            return
        }
        onPlay(item)
    }

    private func programSchedule(for item: CatalogItem) -> ChannelProgramSchedule {
        ChannelProgramSchedule(programs: programsByChannel[item.id] ?? [])
    }

    private func programLine(_ label: String, program: CatalogProgram?) -> some View {
        HStack(spacing: 5) {
            if let startsAt = program?.startsAt {
                Text(alezzArabicTime(startsAt))
                    .alezzScaledFont(size: 9, weight: .bold, relativeTo: .caption2)
                    .foregroundStyle(Cinema.gold)
            }
            Text(program?.title ?? "لا يوجد برنامج مدرج")
                .alezzScaledFont(size: 10, weight: .medium, relativeTo: .caption)
                .foregroundStyle(program == nil ? Cinema.muted : Cinema.primaryText)
                .lineLimit(1)
            Text(label)
                .alezzScaledFont(size: 9, weight: .heavy, relativeTo: .caption2)
                .foregroundStyle(Cinema.gold)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .accessibilityElement(children: .combine)
    }
}

#Preview("البث المباشر") {
    LiveTVView(
        channels: [PreviewFixtures.liveChannel],
        programsByChannel: [:],
        programsError: nil,
        favorites: [],
        onToggleFavorite: { _ in },
        onPlay: { _ in }
    )
}
