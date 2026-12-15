import SwiftUI
import AVKit
import Kingfisher
import UIKit

struct ProfileView: View {
    let onSignOut: () -> Void
    @EnvironmentObject private var session: SessionStore
    @Environment(\.dismiss) private var dismiss
    @State private var confirmSignOut = false
    @State private var confirmDeleteAccount = false
    @State private var isDeletingAccount = false
    @State private var deletionError: String?

    private var overview: AccountOverview? { session.accountOverview }
    private var displayName: String {
        if let name = overview?.username, !name.isEmpty { return name }
        return session.username.isEmpty ? "حساب العز" : session.username
    }

    var body: some View {
        NavigationView {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .trailing, spacing: 18) {
                    accountHero
                    VStack(alignment: .trailing, spacing: 12) {
                        sectionHeading("ملخص الاشتراك", subtitle: "حالة حسابك وتواريخ الصلاحية")
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 11) {
                            metricCard(icon: "checkmark.shield.fill", title: "حالة الحساب",
                                       value: statusText, detail: statusDetail,
                                       tint: (overview?.isActive == true) ? .green : Cinema.red)
                            metricCard(icon: "calendar.badge.clock", title: "ينتهي في",
                                       value: expiryText, detail: expiryDetail,
                                       tint: Cinema.gold)
                            metricCard(icon: "calendar", title: "تاريخ البداية",
                                       value: dateText(overview?.startedAt, withTime: false),
                                       detail: "تاريخ إنشاء الحساب", tint: Cinema.gold)
                            metricCard(icon: "desktopcomputer", title: "الأجهزة",
                                       value: "\(overview?.deviceCount ?? 0) جهاز",
                                       detail: "الأجهزة المسجلة على الحساب", tint: Cinema.gold)
                        }
                    }

                    VStack(alignment: .trailing, spacing: 13) {
                        HStack {
                            VStack(alignment: .trailing, spacing: 4) {
                                Text("الأجهزة المرتبطة").font(.headline.weight(.black)).foregroundStyle(Cinema.primaryText)
                                Text("الأجهزة التي استخدمت هذا الحساب").font(.caption).foregroundStyle(Cinema.muted)
                            }
                            Spacer()
                            Button {
                                Task { await session.refreshAccountOverview() }
                            } label: {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 13, weight: .bold)).foregroundStyle(Cinema.gold)
                                    .frame(width: 36, height: 36).background(Cinema.gold.opacity(0.10), in: Circle())
                            }
                            .disabled(session.isLoadingAccount)
                            .accessibilityLabel("تحديث بيانات الحساب والأجهزة")
                        }
                        if session.isLoadingAccount && overview == nil {
                            HStack { Spacer(); ProgressView().tint(Cinema.gold); Spacer() }
                                .padding(.vertical, 24)
                        } else if let devices = overview?.devices, !devices.isEmpty {
                            ForEach(devices) { device in
                                deviceRow(device)
                            }
                        } else {
                            emptyDevices
                        }
                    }
                    .padding(16)
                    .background(Cinema.surface, in: RoundedRectangle(cornerRadius: 22))
                    .overlay(RoundedRectangle(cornerRadius: 22).stroke(Cinema.stroke, lineWidth: 1))

                    if let lastLogin = overview?.lastLoginAt {
                        HStack(spacing: 8) {
                            Image(systemName: "clock.arrow.circlepath").foregroundStyle(Cinema.gold)
                            Text("آخر تسجيل دخول: \(dateText(lastLogin, withTime: true))")
                                .font(.caption).foregroundStyle(Cinema.muted)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 4)
                    }

                    Button { confirmSignOut = true } label: {
                        Label("تسجيل الخروج من الحساب", systemImage: "rectangle.portrait.and.arrow.right")
                            .font(.headline.bold()).foregroundStyle(.white)
                            .frame(maxWidth: .infinity).frame(height: 54)
                            .background(Cinema.red, in: RoundedRectangle(cornerRadius: 16))
                    }
                    .buttonStyle(AlezzPressStyle())
                    .alert("تسجيل الخروج؟", isPresented: $confirmSignOut) {
                        Button("إلغاء", role: .cancel) {}
                        Button("تسجيل الخروج", role: .destructive) { onSignOut(); dismiss() }
                    } message: { Text("ستحتاج إلى تسجيل الدخول مرة أخرى لاستخدام التطبيق.") }

                    Button { confirmDeleteAccount = true } label: {
                        HStack {
                            Spacer()
                            if isDeletingAccount { ProgressView().tint(Cinema.red) }
                            else { Label("حذف الحساب نهائياً", systemImage: "person.crop.circle.badge.xmark") }
                            Spacer()
                        }
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Cinema.red)
                        .frame(height: 50)
                    }
                    .disabled(isDeletingAccount)
                    .confirmationDialog("حذف الحساب نهائياً؟", isPresented: $confirmDeleteAccount, titleVisibility: .visible) {
                        Button("حذف الحساب وبياناته", role: .destructive) {
                            isDeletingAccount = true
                            Task {
                                do {
                                    try await session.deleteAccount()
                                    dismiss()
                                } catch {
                                    deletionError = error.localizedDescription
                                }
                                isDeletingAccount = false
                            }
                        }
                        Button("إلغاء", role: .cancel) {}
                    } message: {
                        Text("سيُحذف حسابك وسجل المشاهدة والملفات الشخصية والجلسات المرتبطة به نهائياً. لا يمكن التراجع عن هذا الإجراء.")
                    }
                }
                .padding(18)
                .padding(.bottom, 24)
                .alezzContentWidth(760)
            }
            .background(Cinema.bg.ignoresSafeArea())
            .navigationTitle("حسابي")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.caption.bold()).foregroundStyle(Cinema.primaryText)
                            .frame(width: 32, height: 32).background(Cinema.surface, in: Circle())
                    }
                    .accessibilityLabel("إغلاق الملف الشخصي")
                    .accessibilityIdentifier("profile.close")
                }
            }
        }
        .navigationViewStyle(.stack)
        .environment(\.layoutDirection, .rightToLeft)
        .task { await session.refreshAccountOverview() }
        .alert("تعذر حذف الحساب", isPresented: Binding(
            get: { deletionError != nil },
            set: { if !$0 { deletionError = nil } }
        )) {
            Button("حسنًا", role: .cancel) { deletionError = nil }
        } message: {
            Text(deletionError ?? "تعذر إكمال الطلب. أعد المحاولة لاحقًا.")
        }
    }

    private var accountHero: some View {
        ZStack(alignment: .trailing) {
            RoundedRectangle(cornerRadius: 25)
                .fill(LinearGradient(colors: [Color(red: 0.30, green: 0.035, blue: 0.075), Cinema.surface, Color(red: 0.09, green: 0.10, blue: 0.13)],
                                     startPoint: .topTrailing, endPoint: .bottomLeading))
            Circle().fill(Cinema.red.opacity(0.12)).frame(width: 180, height: 180).offset(x: -125, y: 38)
                .blur(radius: 3)
            VStack(alignment: .trailing, spacing: 13) {
                HStack {
                    Spacer()
                    Label(statusText, systemImage: overview == nil ? "hourglass" : (overview?.isActive == true ? "checkmark.seal.fill" : "exclamationmark.triangle.fill"))
                        .font(.caption.weight(.black))
                        .foregroundStyle(overview == nil ? Cinema.gold : (overview?.isActive == true ? .green : .orange))
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background((overview?.isActive == true ? Color.green : Cinema.gold).opacity(0.10), in: Capsule())
                }
                HStack(spacing: 13) {
                    VStack(alignment: .trailing, spacing: 5) {
                        Text(displayName)
                            .alezzScaledFont(size: 25, weight: .black, design: .rounded, relativeTo: .title2)
                            .foregroundStyle(Cinema.primaryText)
                        Text("عضوية العز TV").font(.subheadline.weight(.medium)).foregroundStyle(Cinema.gold)
                    }
                    Spacer()
                    ZStack {
                        Circle().fill(.white.opacity(0.07)).frame(width: 64, height: 64)
                        Circle().stroke(Cinema.gold.opacity(0.28), lineWidth: 1).frame(width: 58, height: 58)
                        Image(systemName: "person.fill").font(.system(size: 25)).foregroundStyle(Cinema.gold)
                    }
                }
                Text("إدارة اشتراكك والأجهزة المرتبطة بحسابك")
                    .font(.caption).foregroundStyle(Cinema.muted)
            }
            .padding(20)
        }
        .frame(minHeight: 160)
        .overlay(RoundedRectangle(cornerRadius: 25).stroke(Cinema.gold.opacity(0.13), lineWidth: 1))
    }

    private var statusText: String {
        guard let overview else { return "جار التحقق" }
        guard overview.hasAccountRecord, let active = overview.isActive else { return "بيانات غير متاحة" }
        return active ? "الحساب نشط" : "الحساب غير نشط"
    }

    private var statusDetail: String {
        guard let overview else { return session.isLoadingAccount ? "يتم جلب الحالة" : "تعذر قراءة الحالة" }
        guard overview.hasAccountRecord else { return "لم يتم العثور على سجل الاشتراك" }
        return overview.isActive == true ? "يمكنك استخدام الخدمة" : "راجع إدارة الاشتراكات"
    }

    private var expiryText: String {
        guard let overview, overview.hasAccountRecord else { return "غير متوفر" }
        guard let expiry = overview.expiresAt else { return "مفتوح" }
        return dateText(expiry, withTime: false)
    }

    private var expiryDetail: String {
        guard let overview, overview.hasAccountRecord else { return "بيانات الاشتراك غير متاحة" }
        guard let expiry = overview.expiresAt else { return "لا يوجد تاريخ انتهاء مسجل" }
        let days = Calendar.current.dateComponents([.day], from: Date(), to: expiry).day ?? 0
        if days < 0 { return "انتهت الصلاحية" }
        if days == 0 { return "ينتهي اليوم" }
        return "متبقي \(alezzArabicNumber(days)) يوم"
    }

    private func sectionHeading(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .trailing, spacing: 4) {
            Text(title).font(.headline.weight(.black)).foregroundStyle(Cinema.primaryText)
            Text(subtitle).font(.caption).foregroundStyle(Cinema.muted)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func metricCard(icon: String, title: String, value: String, detail: String, tint: Color) -> some View {
        VStack(alignment: .trailing, spacing: 10) {
            HStack {
                Spacer()
                Image(systemName: icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(tint)
                    .frame(width: 34, height: 34).background(tint.opacity(0.11), in: RoundedRectangle(cornerRadius: 11))
            }
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(Cinema.muted)
            Text(value)
                .alezzScaledFont(size: 15, weight: .black, design: .rounded, relativeTo: .headline)
                .foregroundStyle(Cinema.primaryText)
                .lineLimit(1).minimumScaleFactor(0.75)
            Text(detail).font(.system(size: 10, weight: .medium)).foregroundStyle(Cinema.muted)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, minHeight: 125, alignment: .trailing)
        .padding(13)
        .background(Cinema.panel, in: RoundedRectangle(cornerRadius: 17))
        .overlay(RoundedRectangle(cornerRadius: 17).stroke(Cinema.stroke, lineWidth: 1))
    }

    private func deviceRow(_ device: AccountDevice) -> some View {
        HStack(spacing: 12) {
            Image(systemName: device.platform == "IOS" ? "iphone" : "tv")
                .font(.system(size: 18, weight: .semibold)).foregroundStyle(Cinema.gold)
                .frame(width: 43, height: 43).background(Cinema.gold.opacity(0.10), in: RoundedRectangle(cornerRadius: 13))
            VStack(alignment: .trailing, spacing: 5) {
                HStack(spacing: 7) {
                    if device.isCurrent {
                        Text("هذا الجهاز").font(.system(size: 9, weight: .black)).foregroundStyle(.green)
                            .padding(.horizontal, 7).padding(.vertical, 4).background(Color.green.opacity(0.10), in: Capsule())
                    }
                    Text(device.model).font(.subheadline.weight(.bold)).foregroundStyle(Cinema.primaryText)
                }
                Text("آخر نشاط: \(dateText(device.lastSeenAt, withTime: true))")
                    .font(.caption2).foregroundStyle(Cinema.muted)
            }
            Spacer(minLength: 0)
            Image(systemName: "checkmark.circle.fill").foregroundStyle(device.isCurrent ? .green : Cinema.muted.opacity(0.55))
        }
        .padding(11)
        .background(Cinema.bg.opacity(0.75), in: RoundedRectangle(cornerRadius: 15))
        .overlay(RoundedRectangle(cornerRadius: 15).stroke(Cinema.stroke, lineWidth: 1))
    }

    private var emptyDevices: some View {
        HStack(spacing: 12) {
            Image(systemName: "laptopcomputer.and.iphone").font(.title2).foregroundStyle(Cinema.gold)
            VStack(alignment: .trailing, spacing: 4) {
                Text(session.isLoadingAccount ? "جار تحميل الأجهزة" : "لم تسجل أجهزة بعد")
                    .font(.subheadline.bold()).foregroundStyle(Cinema.primaryText)
                Text("سيظهر هذا الجهاز بعد تسجيل الدخول وتحديث البيانات")
                    .font(.caption).foregroundStyle(Cinema.muted).multilineTextAlignment(.trailing)
            }
            Spacer(minLength: 0)
        }
        .padding(14).background(Cinema.bg.opacity(0.7), in: RoundedRectangle(cornerRadius: 15))
    }

    private func dateText(_ date: Date?, withTime: Bool) -> String {
        guard let date else { return "غير متوفر" }
        return alezzArabicDate(date, withTime: withTime)
    }
}

#Preview("الملف الشخصي") {
    ProfileView(onSignOut: {})
        .environmentObject(SessionStore())
}
