import SwiftUI

enum TweakCatalog {
    static let respringInfo = TweakInfo(
        title: L("Перезапуск рабочего стола", "Home Screen Restart"),
        description: L("Перезапускает рабочий стол iOS через Hotd0g. Может мигнуть экран.", "Restarts the iOS home screen via Hotd0g. The screen may flash."),
        steps: [L("Нажми кнопку перезапуска.", "Tap the restart button."), L("Подтверди действие.", "Confirm the action.")]
    )
    static let walletInfo = TweakInfo(
        title: L("Обложки Wallet", "Wallet Covers"),
        description: L("Заменяет обложку карты Apple Wallet.", "Replaces the cover of an Apple Wallet card."),
        steps: [L("Найди карты.", "Find cards."), L("Выбери фото.", "Choose a photo."), L("Примени.", "Apply.")]
    )
    static let communityWallpapersInfo = TweakInfo(
        title: L("Обои сообщества", "Community Wallpapers"),
        description: L("Браузер каталога .tendies, предпросмотр, установка и удаление через PosterBoard.", "Community .tendies catalog browser, preview, install and removal via PosterBoard."),
        steps: [L("Открой вкладку.", "Open the tab."), L("Выбери обои.", "Pick a wallpaper."), L("Установи.", "Install.")]
    )
}

struct TweakInfo {
    let title: String
    let description: String
    let steps: [String]
}

struct TweakSectionHeader: View {
    let title: String
    let symbol: String
    let info: TweakInfo
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .nimeFont(size: 11, weight: .bold)
                .foregroundStyle(.accentColor)
            Text(title.uppercased())
                .nimeFont(size: 10, weight: .bold, design: .rounded)
                .foregroundStyle(.secondary)
            Spacer()
            TweakHelpButton(info: info)
        }
        .padding(.bottom, 8)
    }
}

struct TweakItemRow<Trailing: View>: View {
    let title: String
    let subtitle: String
    let symbol: String
    let info: TweakInfo
    @ViewBuilder let trailing: () -> Trailing
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .nimeFont(size: 16, weight: .semibold)
                .foregroundStyle(.accentColor)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .nimeFont(size: 14, weight: .semibold, design: .rounded)
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .nimeFont(size: 11, weight: .medium, design: .rounded)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 6)
            trailing()
        }
        .padding(.vertical, 13)
        .contentShape(Rectangle())
    }
}

struct TweakHelpButton: View {
    let info: TweakInfo
    @State private var showInfo = false
    var body: some View {
        Button {
            showInfo = true
        } label: {
            Image(systemName: "questionmark.circle")
                .nimeFont(size: 14, weight: .semibold)
                .foregroundStyle(.secondary)
        }
        .accessibilityLabel(L("Справка", "Help"))
        .sheet(isPresented: $showInfo) {
            TweakInfoSheet(info: info)
        }
    }
}

struct TweakInfoSheet: View {
    let info: TweakInfo
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(info.title)
                .nimeFont(size: 20, weight: .bold, design: .rounded)
            Text(info.description)
                .nimeFont(size: 14, weight: .medium, design: .rounded)
                .foregroundStyle(.secondary)
            ForEach(Array(info.steps.enumerated()), id: \.offset) { index, step in
                Text("\(index + 1). \(step)")
                    .nimeFont(size: 13, weight: .regular, design: .rounded)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
