import SwiftUI
import AVKit
import Kingfisher
import UIKit

struct LoginView: View {
    let onShowDownloads: () -> Void
    @EnvironmentObject private var session: SessionStore
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.openURL) private var openURL
    @FocusState private var focusedField: LoginField?
    @State private var username = ""
    @State private var password = ""
    @State private var savedDownloadsCount = 0

    var body: some View {
        ZStack {
            Cinema.bg.ignoresSafeArea()
            RadialGradient(colors: [Cinema.red.opacity(0.20), .clear], center: .top, startRadius: 20, endRadius: 420)
                .ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    Spacer(minLength: 65)
                    ZStack {
                        Circle().fill(Cinema.red.opacity(0.10)).frame(width: 132, height: 132)
                        Circle().stroke(Cinema.gold.opacity(0.22), lineWidth: 1).frame(width: 116, height: 116)
                        AlezzBrandMark(size: 92)
                    }
                    .padding(.bottom, 22)
                    Text("عالمك الترفيهي يبدأ هنا")
                        .alezzScaledFont(size: 25, weight: .black, design: .rounded, relativeTo: .title2)
                        .foregroundStyle(Cinema.primaryText)
                    Text("سجّل دخولك واستمتع بمكتبة العز")
                        .font(.subheadline).foregroundStyle(Cinema.muted).padding(.top, 8)
                    VStack(spacing: 14) {
                        HStack(spacing: 12) {
                            Image(systemName: "person.fill").foregroundStyle(Cinema.gold).frame(width: 22)
                            TextField("اسم المستخدم", text: $username)
                                .textInputAutocapitalization(.never).autocorrectionDisabled().textContentType(.username)
                                .foregroundStyle(Cinema.primaryText)
                                .accessibilityLabel("اسم المستخدم")
                                .accessibilityIdentifier("login.username")
                                .submitLabel(.next)
                                .focused($focusedField, equals: .username)
                                .onSubmit { focusedField = .password }
                        }
                        .padding(17).background(Cinema.bg.opacity(0.55), in: RoundedRectangle(cornerRadius: 15))
                        .overlay(RoundedRectangle(cornerRadius: 15).stroke(Cinema.stroke, lineWidth: 1))
                        HStack(spacing: 12) {
                            Image(systemName: "lock.fill").foregroundStyle(Cinema.gold).frame(width: 22)
                            SecureField("كلمة المرور", text: $password)
                                .textContentType(.password)
                                .foregroundStyle(Cinema.primaryText)
                                .accessibilityLabel("كلمة المرور")
                                .accessibilityIdentifier("login.password")
                                .submitLabel(.go)
                                .focused($focusedField, equals: .password)
                                .onSubmit(signIn)
                        }
                        .padding(17).background(Cinema.bg.opacity(0.55), in: RoundedRectangle(cornerRadius: 15))
                        .overlay(RoundedRectangle(cornerRadius: 15).stroke(Cinema.stroke, lineWidth: 1))
                        Button {
                            signIn()
                        } label: {
                            HStack {
                                if session.isBusy { ProgressView().tint(.white) }
                                Text("دخول إلى العز").font(.headline.weight(.black))
                                Spacer()
                                Image(systemName: "arrow.left").font(.headline.bold())
                            }
                            .foregroundStyle(.white).padding(.horizontal, 20).frame(height: 56)
                            .background(LinearGradient(colors: [Cinema.red, Color(red: 0.62, green: 0.02, blue: 0.10)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 16))
                        }
                        .accessibilityLabel("دخول إلى العز")
                        .accessibilityIdentifier("login.submit")
                        .disabled(session.isBusy || username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || password.isEmpty)
                        .opacity(session.isBusy || username.isEmpty || password.isEmpty ? 0.65 : 1)
                    }
                    .padding(20).alezzGlass(radius: 24)
                    .padding(.top, 30)
                    if let message = session.message {
                        Text(message).font(.footnote.weight(.medium)).foregroundStyle(.orange)
                            .multilineTextAlignment(.center).padding(.top, 14)
                    }
                    Button(action: onShowDownloads) {
                        HStack(spacing: 12) {
                            Image(systemName: "arrow.down.circle.fill")
                                .font(.system(size: 23, weight: .semibold))
                                .foregroundStyle(Cinema.gold)
                            VStack(alignment: .trailing, spacing: 4) {
                                Text("التنزيلات المحفوظة")
                                    .font(.subheadline.weight(.bold)).foregroundStyle(Cinema.primaryText)
                                Text(savedDownloadsCount > 0
                                     ? "\(savedDownloadsCount) ملف متاح على هذا الجهاز دون إنترنت"
                                     : "افتح مكتبتك المحفوظة حتى عند انقطاع الإنترنت")
                                    .font(.caption).foregroundStyle(Cinema.muted)
                            }
                            .accessibilityIdentifier("login.downloads")
                            Spacer()
                            Image(systemName: "chevron.left").font(.caption.bold()).foregroundStyle(Cinema.muted)
                        }
                        .padding(15).background(Cinema.surface, in: RoundedRectangle(cornerRadius: 16))
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Cinema.stroke, lineWidth: 1))
                    }
                    .buttonStyle(AlezzPressStyle())
                    .padding(.top, 22)

                    HStack(spacing: 7) {
                        Image(systemName: "lock.shield.fill").foregroundStyle(Cinema.gold)
                        Text("دخول آمن • حسابات العز المعتمدة").foregroundStyle(Cinema.muted)
                    }
                    .font(.caption2).padding(.top, 20)
                    Button {
                        openURL(AppPrivacy.policyURL)
                    } label: {
                        Label("سياسة الخصوصية", systemImage: "hand.raised")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Cinema.gold)
                    }
                    .accessibilityIdentifier("login.privacy-policy")
                    .padding(.top, 12)
                    Spacer(minLength: 60)
                }
                .padding(.horizontal, 24)
                .frame(maxWidth: horizontalSizeClass == .regular ? 520 : 480)
                .frame(maxWidth: .infinity)
            }
        }

        .environment(\.layoutDirection, .rightToLeft)
        .onAppear { savedDownloadsCount = AlezzDownloads.records().count }
    }

    private func signIn() {
        guard !session.isBusy,
              !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !password.isEmpty else { return }
        Task {
            await session.signIn(username: username, password: password)
            password = ""
        }
    }
}

private enum LoginField: Hashable {
    case username
    case password
}

#Preview("تسجيل الدخول") {
    LoginView(onShowDownloads: {})
        .environmentObject(SessionStore())
}
