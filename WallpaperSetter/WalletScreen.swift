import SwiftUI
import UIKit

struct WalletScreen: View {
    let topInset: CGFloat
    @ObservedObject var model: WalletTweaksModel

    @EnvironmentObject private var themeManager: ThemeManager
    @EnvironmentObject private var helpNavigator: HelpNavigator
    @Environment(\.colorScheme) private var colorScheme
    @State private var editingCard: WalletCard?
    @State private var subTab: Int = 0

    private var accentColor: Color { themeManager.accentColor }
    private var readableAccentText: Color { NIMEReadableTextColor.foreground(for: colorScheme) }

    var body: some View {
        if let card = editingCard {
            WalletEditorView(card: card, model: model, onClose: {
                editingCard = nil
            })
                .environmentObject(themeManager)
                .environmentObject(helpNavigator)
        } else {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    pageTitle
                    Picker("", selection: $subTab) {
                        Text(L("Карточки", "Cards")).tag(0)
                        Text(L("Настройка", "Settings")).tag(1)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("wallet-subtab-picker")

                    if subTab == 0 {
                        cardsContent
                    } else {
                        settingsContent
                    }
                    Spacer(minLength: 8)
                }
                .frame(maxWidth: 720, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.horizontal, 20)
                .padding(.top, topInset + 10)
            }
            .accessibilityIdentifier("wallet-scroll-view")
            .nimeTransparentScrollSurface()
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Color.clear.frame(height: 20).accessibilityHidden(true)
            }
            .onAppear {
                if !model.hasLoaded && !model.busy {
                    model.loadCards()
                }
            }
        }
    }

    private var pageTitle: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(L("КАСТОМИЗАЦИЯ", "CUSTOMIZATION"))
                .nimeFont(size: 10, weight: .bold, design: .rounded)
                .foregroundStyle(readableAccentText)
            Text(L("Кошелёк", "Wallet"))
                .nimeFont(size: 34, weight: .bold)
                .foregroundStyle(.primary)
            Text(L("Свои обложки для карт Apple Wallet", "Custom covers for Apple Wallet cards"))
                .nimeFont(size: 14, weight: .medium, design: .rounded)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
        }
        .padding(.top, 8)
        .padding(.bottom, 2)
    }

    private var cardsContent: some View {
        GlassCard(surface: .featured) {
            VStack(alignment: .leading, spacing: 0) {
                TweakSectionHeader(title: L("Карточки Apple Wallet", "Apple Wallet cards"), symbol: "creditcard.fill", info: TweakCatalog.walletInfo)
                settingsDivider
                Text(L("NIME находит карты в /var/mobile/Library/Passes/Cards. У Apple Card и Apple Cash нет статичной обложки — их изменить нельзя.", "NIME finds cards in /var/mobile/Library/Passes/Cards. Apple Card and Apple Cash have no static artwork, so they cannot be changed."))
                    .nimeFont(size: 11, weight: .medium, design: .rounded)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 10)
                GlassButton(prominent: true) {
                    model.loadCards()
                } label: {
                    HStack(spacing: 8) {
                        if model.busy { ProgressView().tint(.white) }
                        else { Image(systemName: "magnifyingglass") }
                        Text(model.busy ? (model.busyTitle.isEmpty ? L("Работаю…", "Working…") : model.busyTitle) : (model.cards.isEmpty ? L("Найти карты Wallet", "Find Wallet cards") : L("Обновить список", "Refresh list")))
                            .nimeFont(size: 12, weight: .semibold, design: .rounded)
                    }
                    .frame(maxWidth: .infinity, minHeight: 46)
                }
                .disabled(model.busy)
                .accessibilityIdentifier("wallet-scan-button")

                if let message = model.message, !message.isEmpty {
                    Text(message)
                        .nimeFont(size: 11, weight: .medium, design: .rounded)
                        .foregroundStyle(model.messageIsError ? Color(red: 1, green: 0.42, blue: 0.44) : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 10)
                        .accessibilityIdentifier("wallet-status-message")
                }

                if !model.cards.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(Array(model.cards.enumerated()), id: \.element.id) { index, card in
                            if index > 0 { settingsDivider }
                            walletCardRow(card)
                        }
                    }
                    .padding(.top, 6)
                } else if model.hasLoaded && !model.busy {
                    Text(L("Карты не найдены. Проверь, что в Wallet есть хотя бы одна карта, и что Hotd0g подключён.", "No cards found. Make sure Wallet has at least one card and Hotd0g is connected."))
                        .nimeFont(size: 11, weight: .medium, design: .rounded)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 10)
                }
            }
        }
        .accessibilityIdentifier("tweak-section-wallet")
    }

    private var settingsContent: some View {
        GlassCard(surface: .featured) {
            VStack(alignment: .leading, spacing: 0) {
                TweakSectionHeader(title: L("Настройка", "Settings"), symbol: "gearshape.fill", info: TweakCatalog.walletInfo)
                settingsDivider
                Text(L("Возврат всех оригиналов и информация о рисках.", "Restore all originals and risk information."))
                    .nimeFont(size: 11, weight: .medium, design: .rounded)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 10)
                GlassButton(prominent: true) {
                    model.restoreAll()
                } label: {
                    HStack(spacing: 8) {
                        if model.busy { ProgressView().tint(.white) }
                        else { Image(systemName: "arrow.uturn.backward") }
                        Text(model.busy ? L("Возвращаю…", "Restoring…") : L("Вернуть все оригиналы", "Restore all originals"))
                            .nimeFont(size: 12, weight: .semibold, design: .rounded)
                    }
                    .frame(maxWidth: .infinity, minHeight: 46)
                }
                .disabled(model.busy)
                .accessibilityIdentifier("wallet-restore-all-button")

                if let message = model.message, !message.isEmpty {
                    Text(message)
                        .nimeFont(size: 11, weight: .medium, design: .rounded)
                        .foregroundStyle(model.messageIsError ? Color(red: 1, green: 0.42, blue: 0.44) : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 10)
                        .accessibilityIdentifier("wallet-status-message")
                }

                TweakHelpButton(info: TweakCatalog.walletInfo)
                    .padding(.top, 10)
                    .accessibilityIdentifier("wallet-help-button")
            }
        }
        .accessibilityIdentifier("wallet-settings-card")
    }

    private func walletCardRow(_ card: WalletCard) -> some View {
        let customized = model.isCustomized(card)
        return HStack(spacing: 10) {
            Button {
                editingCard = card
            } label: {
                HStack(spacing: 12) {
                    thumbnailView(card)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(card.displayName)
                            .nimeFont(size: 13, weight: .semibold, design: .rounded)
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Text(card.subtitle)
                            .nimeFont(size: 10, weight: .medium, design: .rounded)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        if customized {
                            Text(L("Обложка изменена", "Artwork customized"))
                                .nimeFont(size: 9, weight: .bold, design: .rounded)
                                .foregroundStyle(accentColor)
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .nimeFont(size: 10, weight: .bold)
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("wallet-card-\(card.id)")

            if customized {
                Button {
                    model.restore(card: card)
                } label: {
                    Text(L("Вернуть", "Restore"))
                        .nimeFont(size: 10, weight: .bold, design: .rounded)
                        .foregroundStyle(readableAccentText)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(accentColor.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(model.busy)
                .accessibilityIdentifier("wallet-revert-\(card.id)")
            }
        }
        .padding(.vertical, 9)
    }

    @ViewBuilder
    private func thumbnailView(_ card: WalletCard) -> some View {
        if let data = card.thumbnailPNG, let image = UIImage(data: data) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 58, height: 37)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(.white.opacity(0.18), lineWidth: 0.6)
                }
        } else {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(accentColor.opacity(0.14))
                .frame(width: 58, height: 37)
                .overlay {
                    Image(systemName: "creditcard.fill")
                        .nimeFont(size: 14, weight: .semibold)
                        .foregroundStyle(accentColor.opacity(0.8))
                }
        }
    }

    private var settingsDivider: some View {
        Rectangle()
            .fill(Color.secondary.opacity(0.16))
            .frame(height: 1)
            .padding(.leading, 36)
    }
}