import Foundation
import SwiftUI
import UIKit
import AVKit
import AVFAudio
import CoreLocation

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
                .alezzScaledFont(size: 27, weight: .black, design: .rounded, relativeTo: .title2)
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
