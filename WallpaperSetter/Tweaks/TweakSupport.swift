import SwiftUI
import UIKit

/// Risk level shown in the Russian help sheet for every tweak.
enum TweakRisk: String {
    case low
    case medium
    case high

    var title: String {
        switch self {
        case .low: return L("Низкий", "Low")
        case .medium: return L("Средний", "Medium")
        case .high: return L("Высокий", "High")
        }
    }

    var color: Color {
        switch self {
        case .low: return Color.green
        case .medium: return Color.orange
        case .high: return Color(red: 1, green: 0.35, blue: 0.40)
        }
    }
}

/// Plain-language description of a tweak or a category for the "?" sheet.
struct TweakInfo: Identifiable {
    let id: String
    let title: String
    let whatItDoes: String
    let whatChanges: String
    let supportedVersions: String
    let risk: TweakRisk
    let howToUndo: String
}

struct TweakHelpSheet: View {
    let info: TweakInfo
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme

    private var readableAccentText: Color {
        NIMEReadableTextColor.foreground(for: colorScheme)
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "questionmark.circle.fill")
                        .nimeFont(size: 24, weight: .semibold)
                        .foregroundStyle(themeManager.accentColor)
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
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .nimeFont(size: 11, weight: .bold)
                            .foregroundStyle(readableAccentText)
                            .frame(width: 30, height: 30)
                            .background(themeManager.accentColor.opacity(0.14), in: Circle())
                    }
                    .accessibilityLabel(L("Закрыть", "Close"))
                    .accessibilityIdentifier("tweak-help-close-\(info.id)")
                }

                block(L("Что делает", "What it does"), info.whatItDoes)
                block(L("Что меняется на телефоне", "What changes on the phone"), info.whatChanges)
                block(L("Поддержка iOS", "iOS support"), info.supportedVersions)
                block(L("Риск", "Risk"), "\(info.risk.title). \(riskNote)")
                block(L("Как вернуть", "How to undo"), info.howToUndo)

                GlassButton(prominent: true) {
                    dismiss()
                } label: {
                    Text(L("Понятно", "Got it"))
                        .nimeFont(size: 14, weight: .semibold, design: .rounded)
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .accessibilityIdentifier("tweak-help-done-\(info.id)")
            }
            .padding(20)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .nimeTransparentScrollSurface()
        .background(ThemeBackground(accent: themeManager.accentColor).ignoresSafeArea())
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

/// Small "?" button placed right next to every tweak name and group header.
struct TweakHelpButton: View {
    let info: TweakInfo
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme
    @State private var showHelp = false

    private var readableAccentText: Color {
        NIMEReadableTextColor.foreground(for: colorScheme)
    }

    var body: some View {
        Button {
            showHelp = true
        } label: {
            Text("?")
                .nimeFont(size: 11, weight: .heavy, design: .rounded)
                .foregroundStyle(readableAccentText)
                .frame(width: 24, height: 24)
                .background(themeManager.accentColor.opacity(0.14), in: Circle())
                .overlay {
                    Circle()
                        .strokeBorder(themeManager.accentColor.opacity(0.28), lineWidth: 0.7)
                }
                .contentShape(Circle())
        }
        .buttonStyle(NIMEPressButtonStyle(scale: 0.9))
        .accessibilityLabel(L("Подробнее: \(info.title)", "Details: \(info.title)"))
        .accessibilityIdentifier("tweak-help-\(info.id)")
        .sheet(isPresented: $showHelp) {
            TweakHelpSheet(info: info)
                .environmentObject(themeManager)
        }
    }
}

struct TweakSectionHeader: View {
    let title: String
    let symbol: String
    let info: TweakInfo
    var badge: String? = nil
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme

    private var readableAccentText: Color {
        NIMEReadableTextColor.foreground(for: colorScheme)
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .nimeFont(size: 11, weight: .bold)
                .foregroundStyle(themeManager.accentColor)
                .accessibilityHidden(true)
            Text(title.uppercased())
                .nimeFont(size: 10, weight: .bold, design: .rounded)
                .foregroundStyle(readableAccentText)
                .fixedSize(horizontal: false, vertical: true)
            TweakHelpButton(info: info)
            Spacer(minLength: 4)
            if let badge {
                Text(badge.uppercased())
                    .nimeFont(size: 8, weight: .bold, design: .rounded)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.secondary.opacity(0.12), in: Capsule())
            }
        }
    }
}

/// Reusable row: icon, title with "?" help button next to it, subtitle and an optional trailing accessory.
struct TweakItemRow<Accessory: View>: View {
    let title: String
    let subtitle: String
    let symbol: String
    let info: TweakInfo
    var dimmed = false
    @ViewBuilder let accessory: () -> Accessory
    @EnvironmentObject private var themeManager: ThemeManager

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: symbol)
                .nimeFont(size: 16, weight: .semibold)
                .foregroundStyle(themeManager.accentColor.opacity(dimmed ? 0.55 : 1))
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(title)
                        .nimeFont(size: 14, weight: .semibold, design: .rounded)
                        .foregroundStyle(.primary.opacity(dimmed ? 0.72 : 1))
                        .fixedSize(horizontal: false, vertical: true)
                    TweakHelpButton(info: info)
                }
                Text(subtitle)
                    .nimeFont(size: 11, weight: .medium, design: .rounded)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            accessory()
        }
        .padding(.vertical, 11)
        .frame(minHeight: 64, alignment: .leading)
    }
}

extension TweakItemRow where Accessory == EmptyView {
    init(title: String, subtitle: String, symbol: String, info: TweakInfo, dimmed: Bool = false) {
        self.init(title: title, subtitle: subtitle, symbol: symbol, info: info, dimmed: dimmed) {
            EmptyView()
        }
    }
}

/// Back button used by subpages inside the "Твики" tab (status bar, Amber).
struct TweakSubpageBackButton: View {
    let title: String
    let identifier: String
    let action: () -> Void
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme

    private var readableAccentText: Color { NIMEReadableTextColor.foreground(for: colorScheme) }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "chevron.left")
                    .nimeFont(size: 11, weight: .bold)
                Text(title)
                    .nimeFont(size: 12, weight: .semibold, design: .rounded)
            }
            .foregroundStyle(readableAccentText)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(themeManager.accentColor.opacity(0.14), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("Назад: \(title)", "Back: \(title)"))
        .accessibilityIdentifier(identifier)
    }
}

/// Shared operation log for the "Твики" tab. Persisted between launches.
final class TweakOperationLog: ObservableObject {
    static let shared = TweakOperationLog()

    @Published private(set) var lines: [String] = []
    private let defaultsKey = "tweaksOperationLog"
    private let maxLines = 120
    private let formatter: DateFormatter

    private init() {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateFormat = "HH:mm:ss"
        self.formatter = formatter
        if let saved = UserDefaults.standard.stringArray(forKey: defaultsKey) {
            lines = saved
        }
    }

    func append(_ message: String) {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let line = "[\(formatter.string(from: Date()))] \(trimmed)"
        lines.append(line)
        if lines.count > maxLines {
            lines = Array(lines.suffix(maxLines))
        }
        UserDefaults.standard.set(lines, forKey: defaultsKey)
    }

    func clear() {
        lines = []
        UserDefaults.standard.removeObject(forKey: defaultsKey)
    }
}
