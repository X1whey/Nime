import SwiftUI
import Combine

struct TweaksView: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @StateObject private var respring = RespringModel()
    @State private var selectedSection: TweaksSection = .respring
    @State private var showHelp = false
    @State private var showResetAllConfirmation = false
    @State private var showClearAllWallpapersConfirmation = false
    @State private var topInset: CGFloat
    var onOpenWallpapers: (() -> Void)?
    var onOpenPasswords: (() -> Void)?

    private var accentColor: Color { themeManager.accentColor }
    private var readableAccentText: Color { NIMEReadableTextColor.foreground(for: colorScheme) }

    init(topInset: CGFloat = 0, onOpenWallpapers: (() -> Void)? = nil, onOpenPasswords: (() -> Void)? = nil) {
        _topInset = State(initialValue: topInset)
        self.onOpenWallpapers = onOpenWallpapers
        self.onOpenPasswords = onOpenPasswords
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                pageTitle
                sectionPicker
                mainContent
                .animation(NIMEAnimation.ease(reduceMotion: reduceMotion, baseDuration: 0.25), value: selectedSection)
            }
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, 20)
            .padding(.top, topInset + 10)
            .padding(.bottom, 24)
        }
        .accessibilityIdentifier("tweaks-scroll-view")
        .nimeTransparentScrollSurface()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear.frame(height: 20).accessibilityHidden(true)
        }
        .background {
            ThemeBackground(accent: accentColor)
                .ignoresSafeArea(.all)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .accessibilityIdentifier("theme-background-layer")
        }
        .sheet(item: $showHelp) { help in
            TweakHelpSheet(info: help)
                .environmentObject(themeManager)
        }
        .confirmationDialog(L("Перезапустить SpringBoard?", "Refresh SpringBoard?"), isPresented: $respring.showConfirmation, titleVisibility: .visible) {
            Button(L("Перезапустить", "Refresh"), role: .destructive) { respring.confirm() }
            Button(L("Отмена", "Cancel"), role: .cancel) { respring.cancel() }
        } message: {
            Text(L("Экран может мигнуть, NIME закроется. Если экран не мигнул — перезагрузи iPhone вручную.", "The screen may flash and NIME will close. If the screen did not flash, restart the iPhone manually."))
        }
        .onChange(of: selectedSection) { _ in
            // no-op
        }
    }

    private var pageTitle: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(L("ТВИКИ", "TWEAKS"))
                .nimeFont(size: 10, weight: .bold, design: .rounded)
                .foregroundStyle(readableAccentText)
            Text(L("Твики", "Tweaks"))
                .nimeFont(size: 34, weight: .bold)
                .foregroundStyle(.primary)
            Text(L("Рабочий стол, кошелёк и статус-бар", "Home screen, Wallet and status bar"))
                .nimeFont(size: 14, weight: .medium, design: .rounded)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    private var sectionPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(TweaksSection.allCases) { section in
                    GlassChip(
                        title: section.title,
                        isSelected: selectedSection == section,
                        tint: accentColor
                    ) {
                        withAnimation(NIMEAnimation.spring(reduceMotion: reduceMotion)) {
                            selectedSection = section
                        }
                    }
                    .accessibilityIdentifier("tweaks-section-\(section.rawValue)")
                }
            }
            .padding(.vertical, 2)
        }
        .accessibilityIdentifier("tweaks-section-picker")
    }

    @ViewBuilder
    private var mainContent: some View {
        switch selectedSection {
        case .respring:
            respringSection
        case .wallet:
            walletSection
        case .statusBar:
            FacetStatusBarContent()
        }
    }

    // MARK: - Respring section

    private var respringSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            TweakSectionHeader(title: L("Рабочий стол", "Home Screen"), symbol: "house.fill", info: TweakCatalog.respringInfo)
            GlassCard(surface: .featured) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(L("Перезапуск домашнего экрана через Hotd0g, FBSSystemService, Darwin notify и NeoSpring.", "Restarts the home screen via Hotd0g, FBSSystemService, Darwin notify and NeoSpring."))
                        .nimeFont(size: 13, weight: .medium, design: .rounded)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    GlassButton(prominent: true) {
                        respring.requestConfirmation()
                    } label: {
                        HStack(spacing: 9) {
                            Image(systemName: "arrow.clockwise")
                            Text(L("Перезапустить рабочий стол", "Refresh home screen"))
                                .nimeFont(size: 14, weight: .semibold)
                        }
                        .frame(maxWidth: .infinity, minHeight: 50)
                    }
                    .accessibilityIdentifier("respring-button")
                    if let message = respring.message, !message.isEmpty {
                        Text(message)
                            .nimeFont(size: 11, weight: .medium, design: .rounded)
                            .foregroundStyle(respring.messageIsError ? Color(red: 1, green: 0.42, blue: 0.44) : .secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    // MARK: - Wallet section

    private var walletSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            TweakSectionHeader(title: L("Кошелёк", "Wallet"), symbol: "creditcard.fill", info: TweakCatalog.walletInfo)
            WalletTweaksView()
        }
    }
}

enum TweaksSection: String, CaseIterable, Identifiable {
    case respring
    case wallet
    case statusBar

    var id: String { rawValue }

    var title: String {
        switch self {
        case .respring: return L("Рабочий стол", "Home Screen")
        case .wallet: return L("Кошелёк", "Wallet")
        case .statusBar: return L("Статус-бар", "Status Bar")
        }
    }
}

// MARK: - RespringModel

final class RespringModel: ObservableObject {
    @Published var showConfirmation = false
    @Published var message: String?
    @Published var messageIsError = false

    func requestConfirmation() {
        showConfirmation = true
    }

    func confirm() {
        showConfirmation = false
        message = L("Перезапускаю рабочий стол…", "Refreshing home screen…")
        messageIsError = false
        Hotd0g.shared.respring()
    }

    func cancel() {
        showConfirmation = false
    }
}
