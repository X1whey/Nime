import SwiftUI

/// All full-screen tweak modules that open as sheets from the Tweaks tab.
enum ActiveTweakSheet: String, Identifiable {
    case icons
    case badges
    case carrierBundle
    case lockScreenColor
    case lockScreenClock
    case springboard
    case sounds
    case carplay
    case fonts
    case videoWallpapers
    case cacheCleaner
    case resolution
    case mobileGestalt
    case wifiSpeed
    case batteryPercent
    case clockSeconds

    var id: String { rawValue }
}

/// Shared Liquid Glass sheet frame for tweak modules: title, help, close and scrollable content.
struct TweakSheetScaffold<Content: View>: View {
    let title: String
    let subtitle: String
    let info: TweakInfo
    let identifier: String
    let onClose: () -> Void
    private let content: Content

    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme

    init(title: String, subtitle: String, info: TweakInfo, identifier: String,
         onClose: @escaping () -> Void, @ViewBuilder content: () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.info = info
        self.identifier = identifier
        self.onClose = onClose
        self.content = content()
    }

    private var readableAccentText: Color { NIMEReadableTextColor.foreground(for: colorScheme) }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title)
                            .nimeFont(size: 24, weight: .bold, design: .rounded)
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(subtitle)
                            .nimeFont(size: 12, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    TweakHelpButton(info: info)
                    Button {
                        onClose()
                    } label: {
                        Image(systemName: "xmark")
                            .nimeFont(size: 11, weight: .bold)
                            .foregroundStyle(readableAccentText)
                            .frame(width: 30, height: 30)
                            .background(themeManager.accentColor.opacity(0.14), in: Circle())
                    }
                    .accessibilityLabel(L("Закрыть", "Close"))
                    .accessibilityIdentifier("\(identifier)-close-button")
                }
                content
            }
            .padding(20)
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .nimeTransparentScrollSurface()
        .background(ThemeBackground(accent: themeManager.accentColor).ignoresSafeArea())
        .accessibilityIdentifier("\(identifier)-scroll-view")
    }
}

/// Small status message used across tweak sheets.
struct TweakStatusText: View {
    let message: String
    let isError: Bool
    let identifier: String

    var body: some View {
        Text(message)
            .nimeFont(size: 11, weight: .medium, design: .rounded)
            .foregroundStyle(isError ? Color(red: 1, green: 0.42, blue: 0.44) : .secondary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier(identifier)
    }
}

/// Compact capsule action button that matches the existing status bar controls.
struct TweakCapsuleButton: View {
    let title: String
    var destructive: Bool = false
    let action: () -> Void
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme

    private var readableAccentText: Color { NIMEReadableTextColor.foreground(for: colorScheme) }
    private var tint: Color { destructive ? Color(red: 1, green: 0.42, blue: 0.44) : themeManager.accentColor }

    var body: some View {
        Button(action: action) {
            Text(title)
                .nimeFont(size: 11, weight: .bold, design: .rounded)
                .foregroundStyle(destructive ? tint : readableAccentText)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(tint.opacity(0.14), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Warning block with an orange icon, used for risky or experimental modules.
struct TweakWarningBlock: View {
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: "exclamationmark.triangle.fill")
                .nimeFont(size: 12, weight: .semibold)
                .foregroundStyle(.orange)
            Text(text)
                .nimeFont(size: 11, weight: .medium, design: .rounded)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// Range-style label used in "local / preview / unavailable" explanations.
struct TweakScopePill: View {
    let text: String
    let active: Bool
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme

    private var readableAccentText: Color { NIMEReadableTextColor.foreground(for: colorScheme) }

    var body: some View {
        Text(text.uppercased())
            .nimeFont(size: 8, weight: .bold, design: .rounded)
            .foregroundStyle(active ? readableAccentText : .secondary)
            .lineLimit(2)
            .multilineTextAlignment(.trailing)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background((active ? themeManager.accentColor : Color.secondary).opacity(0.14),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
