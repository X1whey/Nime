import SwiftUI

struct TweakHelpScreen: View {
    let info: TweakInfo
    let topInset: CGFloat

    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme

    private var accentColor: Color { themeManager.accentColor }
    private var readableAccentText: Color { NIMEReadableTextColor.foreground(for: colorScheme) }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "questionmark.circle.fill")
                        .nimeFont(size: 24, weight: .semibold)
                        .foregroundStyle(accentColor)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(info.title)
                            .nimeFont(size: 20, weight: .bold, design: .rounded)
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 6) {
                            Circle()
                                .fill(info.risk.color)
                                .frame(width: 7, height: 7)
                            Text(L("Риск: \(info.risk.title.lowercased())", "Risk: \(info.risk.title.lowercased())"))
                                .nimeFont(size: 11, weight: .semibold, design: .rounded)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                }

                block(L("Что делает", "What it does"), info.whatItDoes)
                block(L("Что меняется на телефоне", "What changes on the phone"), info.whatChanges)
                block(L("Поддержка iOS", "iOS support"), info.supportedVersions)
                block(L("Риск", "Risk"), "\(info.risk.title). \(riskNote)")
                block(L("Как вернуть", "How to undo"), info.howToUndo)

                Spacer(minLength: 8)
            }
            .padding(20)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.top, topInset + 10)
        }
        .accessibilityIdentifier("tweak-help-screen-\(info.id)")
        .nimeTransparentScrollSurface()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear.frame(height: 20).accessibilityHidden(true)
        }
    }

    private var riskNote: String {
        switch info.risk {
        case .low: return L("Изменения легко отменить.", "Changes are easy to undo.")
        case .medium: return L("Перед изменением NIME сохраняет оригиналы.", "NIME saves originals before changing anything.")
        case .high: return L("Может сломать интерфейс; делай только осознанно.", "Can break the interface; use it only if you understand the risk.")
        }
    }

    private func block(_ title: String, _ text: String) -> some View {
        GlassCard(inset: 14, surface: .quiet) {
            VStack(alignment: .leading, spacing: 5) {
                Text(title.uppercased())
                    .nimeFont(size: 9, weight: .bold, design: .rounded)
                    .foregroundStyle(readableAccentText)
                Text(text)
                    .nimeFont(size: 13, weight: .medium, design: .rounded)
                    .foregroundStyle(.primary.opacity(0.88))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}