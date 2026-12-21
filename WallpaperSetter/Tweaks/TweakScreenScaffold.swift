import SwiftUI

/// Inline message shown on tweak subpages (success or error).
struct TweakStatusText: View {
    let message: String
    let isError: Bool
    var identifier: String = "tweak-status-message"
    @Environment(\.colorScheme) private var colorScheme

    private var textColor: Color {
        if isError { return Color(red: 1, green: 0.42, blue: 0.44) }
        return colorScheme == .dark ? Color.white.opacity(0.9) : Color.black.opacity(0.75)
    }

    var body: some View {
        Text(message)
            .nimeFont(size: 11, weight: .semibold, design: .rounded)
            .foregroundStyle(textColor)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(textColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityIdentifier(identifier)
    }
}

/// Warning block for private or risky tweaks. Uses the accent colour and never hides the risk.
struct TweakWarningBlock: View {
    let text: String
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme

    private var readableAccentText: Color { NIMEReadableTextColor.foreground(for: colorScheme) }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .nimeFont(size: 11, weight: .bold)
                .foregroundStyle(themeManager.accentColor)
                .padding(.top, 1)
                .accessibilityHidden(true)
            Text(text)
                .nimeFont(size: 11, weight: .medium, design: .rounded)
                .foregroundStyle(readableAccentText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(themeManager.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityIdentifier("tweak-warning-block")
    }
}
