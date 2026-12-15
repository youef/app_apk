import SwiftUI
import AVKit
import Kingfisher
import UIKit

struct SettingsView: View {
    let onRefresh: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @AppStorage("alezz_dark_mode") private var darkMode = true
    @StateObject private var updater = AutoUpdateService()

    private var notificationsEnabled: Binding<Bool> {
        Binding(
            get: { UserDefaults.standard.bool(forKey: AlezzNotifications.enabledKey) },
            set: { enabled in
                UserDefaults.standard.set(enabled, forKey: AlezzNotifications.enabledKey)
                if enabled { Task { _ = await AlezzNotifications.requestPermission() } }
            }

        )
    }

    var body: some View {
        NavigationView {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .trailing, spacing: 18) {
                    settingsHero

                    settingsSection(title: "التجربة والمظهر", subtitle: "خصص طريقة عرض التطبيق", icon: "paintpalette.fill") {
                        settingsRow(icon: "moon.stars.fill", title: darkMode ? "الوضع الداكن" : "الوضع الفاتح",
                                    subtitle: darkMode ? "مظهر سينمائي مريح للمشاهدة" : "مظهر فاتح وواضح",
                                    tint: Cinema.gold) {
                            Toggle("الوضع الداكن", isOn: $darkMode)
                                .labelsHidden()
                                .tint(Cinema.red)
                                .accessibilityIdentifier("settings.dark-mode")
                        }
                        settingsLine
                        Button(action: onRefresh) {
                            settingsActionRow(icon: "arrow.triangle.2.circlepath", title: "تحديث المكتبة",
                                              subtitle: "مزامنة أحدث الأفلام والمسلسلات والقنوات",
                                              tint: Cinema.red)
                        }
                        .buttonStyle(AlezzPressStyle())
                    }

                    settingsSection(title: "التنبيهات", subtitle: "اختر ما تريد أن يصلك من التطبيق", icon: "bell.badge.fill") {
                        settingsRow(icon: "film.stack.fill", title: "المحتوى الجديد",
                                    subtitle: "تنبيه عند اكتشاف أفلام أو مسلسلات جديدة",
                                    tint: Cinema.gold) {
                            Toggle("إشعارات المحتوى الجديد", isOn: notificationsEnabled)
                                .labelsHidden().tint(Cinema.red)
                        }
                    }

                    settingsSection(title: "الخصوصية", subtitle: "اطّلع على البيانات وطرق التواصل", icon: "hand.raised.fill") {
                        Button { openURL(AppPrivacy.policyURL) } label: {
                            settingsActionRow(icon: "doc.text.fill", title: "سياسة الخصوصية",
                                              subtitle: "البيانات المستخدمة والاحتفاظ والحذف",
                                              tint: Cinema.gold)
                        }
                        .buttonStyle(AlezzPressStyle())
                        settingsLine
                        Button { openURL(AppPrivacy.contactURL) } label: {
                            settingsActionRow(icon: "message.fill", title: "التواصل للخصوصية والدعم",
                                              subtitle: "واتساب — قناة التواصل الحالية",
                                              tint: Cinema.red)
                        }
                        .buttonStyle(AlezzPressStyle())
                    }

                    settingsSection(title: "التحديثات", subtitle: "ابقَ على أحدث نسخة من العز TV", icon: "arrow.down.app.fill") {
                        HStack(spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 14).fill(Cinema.red.opacity(0.14))
                                Image(systemName: "play.rectangle.fill").font(.system(size: 21, weight: .semibold)).foregroundStyle(Cinema.red)
                            }
                            .frame(width: 48, height: 48)
                            VStack(alignment: .trailing, spacing: 5) {
                                Text("العز TV").font(.headline.weight(.black)).foregroundStyle(Cinema.primaryText)
                                Text("الإصدار الحالي  \(updater.currentVersion)")
                                    .font(.caption).foregroundStyle(Cinema.muted)
                            }
                            Spacer()
                            updateStatus
                        }

                        if let message = updater.message {
                            Text(message)
                                .font(.caption).foregroundStyle(updater.hasUpdate ? Cinema.gold : Cinema.muted)
                                .multilineTextAlignment(.trailing).frame(maxWidth: .infinity, alignment: .trailing)
                                .padding(11).background(Cinema.surface, in: RoundedRectangle(cornerRadius: 12))
                        }

                        Button { Task { await updater.check() } } label: {
                            HStack(spacing: 8) {
                                if updater.isChecking { ProgressView().tint(.white) }
                                else { Image(systemName: "arrow.clockwise") }
                                Text(updater.isChecking ? "جارٍ التحقق..." : "التحقق من وجود تحديث")
                            }
                            .font(.subheadline.bold()).foregroundStyle(Cinema.primaryText)
                            .frame(maxWidth: .infinity).frame(height: 48)
                            .background(Cinema.surface, in: RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Cinema.stroke, lineWidth: 1))
                        }
                        .disabled(updater.isChecking)

                        if updater.hasUpdate, let release = updater.release {
                            Button { openURL(release.html_url) } label: {
                                Label("عرض الإصدار الجديد", systemImage: "arrow.up.right.square")
                                    .font(.subheadline.weight(.black)).foregroundStyle(.white)
                                    .frame(maxWidth: .infinity).frame(height: 50)
                                    .background(Cinema.red, in: RoundedRectangle(cornerRadius: 14))
                            }
                            Text("سياسة iOS تتطلب إكمال التثبيت عبر قناة توزيع معتمدة؛ لا يمكن للتطبيق تثبيت نفسه بصمت.")
                                .font(.caption2).foregroundStyle(Cinema.muted).multilineTextAlignment(.trailing)
                        }
                    }

                    settingsFooter
                }
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, 28)
                .alezzContentWidth(760)
            }
            .background(Cinema.bg.ignoresSafeArea())
            .navigationTitle("الإعدادات")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.caption.bold()).foregroundStyle(Cinema.primaryText)
                            .frame(width: 34, height: 34)
                            .background(Cinema.surface, in: Circle())
                            .overlay(Circle().stroke(Cinema.stroke, lineWidth: 1))
                    }
                    .accessibilityLabel("إغلاق الإعدادات")
                    .accessibilityIdentifier("settings.close")
                }
            }
        }
        .navigationViewStyle(.stack)
        .environment(\.layoutDirection, .rightToLeft)
        .task {
#if DEBUG
            if UITestSupport.isRunning { return }
#endif
            await updater.check()
        }
    }

    private var settingsHero: some View {
        VStack(alignment: .trailing, spacing: 13) {
            HStack {
                Spacer()
                Image("AlEzzLogo").resizable().scaledToFit().frame(width: 76, height: 58)
            }
            Text("كل شيء على ذوقك")
                .alezzScaledFont(size: 27, weight: .black, design: .rounded, relativeTo: .title2)
                .foregroundStyle(.white)
            Text("تحكم بتجربة العز TV، خصص تفضيلاتك وتابع آخر التحديثات من مكان واحد.")
                .font(.subheadline).foregroundStyle(.white.opacity(0.76))
                .multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 7) {
                Image(systemName: "sparkles")
                Text("تجربة مشاهدة أكثر خصوصية وراحة")
            }
            .font(.caption.weight(.bold)).foregroundStyle(Cinema.gold)
            .padding(.horizontal, 11).padding(.vertical, 8)
            .background(.white.opacity(0.09), in: Capsule())
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(19)
        .background {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 23).fill(
                    LinearGradient(colors: [Color(red: 0.30, green: 0.035, blue: 0.055), Cinema.bg],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                )
                Circle().fill(Cinema.red.opacity(0.24)).frame(width: 150, height: 150).blur(radius: 30).offset(x: -35, y: -55)
                RoundedRectangle(cornerRadius: 23).stroke(.white.opacity(0.10), lineWidth: 1)
            }
            .clipShape(RoundedRectangle(cornerRadius: 23))
        }
    }

    private var updateStatus: some View {
        Group {
            if updater.isChecking {
                ProgressView().tint(Cinema.gold)
                    .frame(width: 38, height: 38)
                    .background(Cinema.gold.opacity(0.10), in: Circle())
            } else {
                Image(systemName: updater.hasUpdate ? "arrow.down.circle.fill" : "checkmark.seal.fill")
                    .font(.title2).foregroundStyle(updater.hasUpdate ? Cinema.gold : .green)
                    .frame(width: 38, height: 38)
                    .background((updater.hasUpdate ? Cinema.gold : Color.green).opacity(0.10), in: Circle())
            }
        }
    }

    private var settingsFooter: some View {
        VStack(spacing: 8) {
            Image("AlEzzLogo").resizable().scaledToFit().frame(width: 66, height: 48)
            Text("العز • عالم الترفيه")
                .font(.system(size: 8, weight: .heavy)).tracking(2.2).foregroundStyle(Cinema.gold)
            Text("صُمم لعشاق الترفيه").font(.caption2).foregroundStyle(Cinema.muted)
            Text("العز TV  •  \(updater.currentVersion)")
                .font(.caption2.monospacedDigit()).foregroundStyle(Cinema.muted.opacity(0.8)).padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
    }

    private var settingsLine: some View {
        Rectangle().fill(Cinema.stroke).frame(height: 1).padding(.leading, 58)
    }

    private func settingsSection<Content: View>(title: String, subtitle: String, icon: String,
                                                 @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .trailing, spacing: 13) {
            HStack(spacing: 9) {
                Image(systemName: icon).foregroundStyle(Cinema.red).font(.system(size: 15, weight: .bold))
                VStack(alignment: .trailing, spacing: 3) {
                    Text(title).font(.subheadline.weight(.black)).foregroundStyle(Cinema.primaryText)
                    Text(subtitle).font(.caption2).foregroundStyle(Cinema.muted)
                }
                Spacer()
            }
            content()
        }
        .padding(16)
        .background(Cinema.surface.opacity(0.72), in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Cinema.stroke, lineWidth: 1))
    }

    private func settingsRow<Control: View>(icon: String, title: String, subtitle: String,
                                             tint: Color, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 12) {
            settingsSymbol(icon, tint: tint)
            VStack(alignment: .trailing, spacing: 4) {
                Text(title).font(.subheadline.bold()).foregroundStyle(Cinema.primaryText)
                Text(subtitle).font(.caption2).foregroundStyle(Cinema.muted)
                    .multilineTextAlignment(.trailing)
            }
            Spacer(minLength: 8)
            control()
        }
        .frame(minHeight: 54)
    }

    private func settingsActionRow(icon: String, title: String, subtitle: String, tint: Color) -> some View {
        HStack(spacing: 12) {
            settingsSymbol(icon, tint: tint)
            VStack(alignment: .trailing, spacing: 4) {
                Text(title).font(.subheadline.bold()).foregroundStyle(Cinema.primaryText)
                Text(subtitle).font(.caption2).foregroundStyle(Cinema.muted)
            }
            Spacer()
            Image(systemName: "chevron.left").font(.caption.bold()).foregroundStyle(Cinema.muted)
        }
        .frame(minHeight: 54)
        .contentShape(Rectangle())
    }

    private func settingsSymbol(_ symbol: String, tint: Color) -> some View {
        Image(systemName: symbol).font(.system(size: 16, weight: .semibold)).foregroundStyle(tint)
            .frame(width: 42, height: 42)
            .background(tint.opacity(0.11), in: RoundedRectangle(cornerRadius: 13))
    }
}

#Preview("الإعدادات") {
    SettingsView(onRefresh: {})
}
