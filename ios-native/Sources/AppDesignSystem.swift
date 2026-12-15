import SwiftUI
import AVKit
import Kingfisher
import UIKit

func alezzArabicDate(_ date: Date, withTime: Bool = false) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "ar-SA")
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.timeZone = .current
    formatter.dateStyle = .medium
    formatter.timeStyle = withTime ? .short : .none
    return formatter.string(from: date)
}

func alezzArabicNumber(_ value: Int) -> String {
    let formatter = NumberFormatter()
    formatter.locale = Locale(identifier: "ar-SA")
    formatter.numberStyle = .decimal
    formatter.maximumFractionDigits = 0
    return formatter.string(from: NSNumber(value: value)) ?? String(value)
}

func alezzArabicTime(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "ar-SA")
    formatter.timeZone = .current
    formatter.timeStyle = .short
    formatter.dateStyle = .none
    return formatter.string(from: date)
}

enum Cinema {
    private static func adaptive(dark: UIColor, light: UIColor) -> Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? dark : light
        })
    }
    static let bg = adaptive(dark: UIColor(red: 0.025, green: 0.028, blue: 0.038, alpha: 1), light: UIColor(red: 0.965, green: 0.969, blue: 0.978, alpha: 1))
    static let surface = adaptive(dark: UIColor(red: 0.075, green: 0.082, blue: 0.105, alpha: 1), light: .white)
    static let panel = adaptive(dark: UIColor(red: 0.105, green: 0.115, blue: 0.14, alpha: 1), light: UIColor(red: 0.925, green: 0.936, blue: 0.952, alpha: 1))
    static let elevated = adaptive(dark: UIColor(red: 0.15, green: 0.16, blue: 0.19, alpha: 1), light: UIColor(red: 0.88, green: 0.90, blue: 0.93, alpha: 1))
    static let primaryText = adaptive(dark: .white, light: UIColor(red: 0.09, green: 0.105, blue: 0.14, alpha: 1))
    static let red = adaptive(
        dark: UIColor(red: 0.91, green: 0.055, blue: 0.16, alpha: 1),
        light: UIColor(red: 0.69, green: 0.055, blue: 0.13, alpha: 1)
    )
    static let gold = adaptive(
        dark: UIColor(red: 0.91, green: 0.72, blue: 0.42, alpha: 1),
        light: UIColor(red: 0.48, green: 0.31, blue: 0.09, alpha: 1)
    )
    static let muted = adaptive(dark: UIColor(red: 0.62, green: 0.65, blue: 0.71, alpha: 1), light: UIColor(red: 0.36, green: 0.39, blue: 0.45, alpha: 1))
    static let stroke = adaptive(dark: UIColor.white.withAlphaComponent(0.085), light: UIColor(red: 0.12, green: 0.15, blue: 0.20, alpha: 0.12))
}


struct AlezzPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.965 : 1)
            .opacity(!reduceMotion && configuration.isPressed ? 0.88 : 1)
            .animation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.72), value: configuration.isPressed)
    }
}

private struct AlezzGlassModifier: ViewModifier {
    var radius: CGFloat = 22
    func body(content: Content) -> some View {
        content.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(Cinema.stroke, lineWidth: 1))
            .shadow(color: .black.opacity(0.08), radius: 18, y: 7)
    }
}
extension View {
    func alezzGlass(radius: CGFloat = 22) -> some View { modifier(AlezzGlassModifier(radius: radius)) }
    func alezzContentWidth(_ maxWidth: CGFloat = 760) -> some View {
        frame(maxWidth: maxWidth)
            .frame(maxWidth: .infinity)
    }
    func alezzScaledFont(
        size: CGFloat,
        weight: Font.Weight = .regular,
        design: Font.Design = .default,
        relativeTo textStyle: Font.TextStyle = .body
    ) -> some View {
        modifier(AlezzScaledFontModifier(size: size, weight: weight, design: design, textStyle: textStyle))
    }
}

private struct AlezzScaledFontModifier: ViewModifier {
    let weight: Font.Weight
    let design: Font.Design
    @ScaledMetric private var size: CGFloat

    init(size: CGFloat, weight: Font.Weight, design: Font.Design, textStyle: Font.TextStyle) {
        self.weight = weight
        self.design = design
        _size = ScaledMetric(wrappedValue: size, relativeTo: textStyle)
    }

    func body(content: Content) -> some View {
        content.font(.system(size: size, weight: weight, design: design))
    }
}

struct AlezzAsyncStateView: View {
    let icon: String
    let title: String
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?
    var isLoading = false

    var body: some View {
        VStack(spacing: 12) {
            if isLoading {
                ProgressView().tint(Cinema.gold)
                    .accessibilityLabel(title)
            } else {
                Image(systemName: icon)
                    .font(.title2.weight(.medium))
                    .foregroundStyle(Cinema.gold)
                    .accessibilityHidden(true)
            }
            Text(title)
                .alezzScaledFont(size: 16, weight: .bold, relativeTo: .headline)
                .foregroundStyle(Cinema.primaryText)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(Cinema.muted)
                .multilineTextAlignment(.center)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .font(.subheadline.weight(.bold))
                    .buttonStyle(.borderedProminent)
                    .tint(Cinema.red)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(22)
        .background(Cinema.surface, in: RoundedRectangle(cornerRadius: 16))
        .padding(.horizontal, 18)
    }
}
struct AlezzBrandMark: View {
    var size: CGFloat = 48
    var watermark = false

    var body: some View {
        Image("AlEzzLogo")
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .shadow(color: watermark ? .clear : Cinema.red.opacity(0.20), radius: size * 0.14, y: size * 0.06)
            .accessibilityLabel("شعار العز TV")
            .accessibilityAddTraits(.isImage)
    }
}

struct CinemaCachedImage: View {
    let url: URL?
    let contentMode: SwiftUI.ContentMode
    let targetSize: CGSize
    private let placeholder: AnyView

    init<Placeholder: View>(
        url: URL?,
        contentMode: SwiftUI.ContentMode,
        targetSize: CGSize = CGSize(width: 1200, height: 1200),
        @ViewBuilder placeholder: () -> Placeholder
    ) {
        self.url = url
        self.contentMode = contentMode
        self.targetSize = targetSize
        self.placeholder = AnyView(placeholder())
    }

    var body: some View {
        KFImage(url)
            .setProcessor(DownsamplingImageProcessor(size: targetSize))
            .placeholder { ZStack { placeholder; AlezzBrandMark(size: 58, watermark: true).opacity(0.88) } }
            .resizable()
            .aspectRatio(contentMode: contentMode)
    }
}
