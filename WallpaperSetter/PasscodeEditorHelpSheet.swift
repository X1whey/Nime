import SwiftUI

struct PasscodeEditorHelpSheet: View {
    let accentColor: Color
    @Environment(\.dismiss) private var dismiss

    private struct HelpItem: Identifiable {
        let id = UUID()
        let symbol: String
        let title: String
        let detail: String
    }

    private var previewItems: [HelpItem] {
        [
            HelpItem(symbol: "hand.tap.fill",
                     title: L("Тап по клавише", "Tap a key"),
                     detail: L("Выбирает клавишу и верхний слой под пальцем. В джойстике сразу появляется выбранное фото.", "Selects the key and the top layer under your finger. The joystick immediately shows the chosen photo.")),
            HelpItem(symbol: "hand.draw.fill",
                     title: L("Долгий тап и перетаскивание клавиши", "Long press and drag a key"),
                     detail: L("Подними клавишу как иконку Liquid Glass и перенеси на другую. Клавиши поменяются картинками местами. Пустая клавиша примет картинку.", "Pick a key up like a Liquid Glass icon and drop it on another. The keys swap their images. An empty key receives the image.")),
            HelpItem(symbol: "photo.on.rectangle.angled",
                     title: L("Перетащи фото из лотка", "Drag a photo from the tray"),
                     detail: L("Брось фото из панели «Фото» прямо на нужный кружок или на фон. Фото добавится новым слоем.", "Drop a photo from the Photos panel onto a circle key or the poster. The photo is added as a new layer.")),
            HelpItem(symbol: "hand.point.up.left.fill",
                     title: L("Перетащи фото в режиме изображения", "Drag a photo in image mode"),
                     detail: L("На постели один палец двигает выбранный слой, щипок меняет размер, два пальца поворачивают. Двойной тап сбрасывает кадрирование.", "On the poster, one finger moves the selected layer, pinch changes size, two fingers rotate. Double tap resets the crop."))
        ]
    }

    private var joystickItems: [HelpItem] {
        [
            HelpItem(symbol: "plus.circle.fill",
                     title: L("Один палец", "One finger"),
                     detail: L("Тяни по чёрной панели, чтобы двигать выбранное фото. Скорость плавная, жёлтые линии помогают поймать центр.", "Drag on the black panel to move the selected photo. Movement is smooth and yellow guides help find the centre.")),
            HelpItem(symbol: "arrow.up.left.and.arrow.down.right",
                     title: L("Щипок двумя пальцами", "Pinch with two fingers"),
                     detail: L("Приближает и отдаляет выбранный слой.", "Zooms the selected layer in and out.")),
            HelpItem(symbol: "rotate.right.fill",
                     title: L("Поворот двумя пальцами", "Rotate with two fingers"),
                     detail: L("Вращает выбранный слой. Сверху видно масштаб и угол.", "Rotates the selected layer. The scale and angle are shown at the top.")),
            HelpItem(symbol: "2.circle.fill",
                     title: L("Двойной тап", "Double tap"),
                     detail: L("Сбрасывает кадрирование выбранного слоя в центр. Кнопка «Сбросить кадрирование» делает то же самое.", "Resets the selected layer crop to the centre. The «Reset crop» button does the same.")),
            HelpItem(symbol: "slider.horizontal.3",
                     title: L("Фильтры", "Filters"),
                     detail: L("Прозрачность, яркость, контраст, насыщенность и размытие находятся в панели «Кадр», раздел «Фильтры и фон».", "Opacity, brightness, contrast, saturation and blur live in the Frame panel, under Filters and background.")),
            HelpItem(symbol: "person.crop.rectangle.badge.minus",
                     title: L("Удалить фон", "Remove background"),
                     detail: L("Убирает фон у выбранного фото через Vision. Работает для фото с человеком или предметом.", "Removes the background from the selected photo with Vision. Works for photos of a person or object."))
        ]
    }

    private var otherItems: [HelpItem] {
        [
            HelpItem(symbol: "square.3.layers.3d",
                     title: L("Слои", "Layers"),
                     detail: L("Тап по строке выбирает слой. Ручка справа меняет порядок слоёв. Корзина удаляет слой.", "Tap a row to select a layer. The handle on the right changes layer order. The bin deletes a layer.")),
            HelpItem(symbol: "photo.stack.fill",
                     title: L("Лоток фото", "Photos tray"),
                     detail: L("Кнопка «Добавить» в панели «Фото» открывает только галерею. Можно выбрать сразу несколько фото. Тап по миниатюре ставит фото на выбранный кружок или фон. Долгий тап убирает фото из лотка.", "The Add button in the Photos panel opens the gallery only. You can pick several photos at once. Tap a thumbnail to place it on the selected key or poster. Long press removes it from the tray.")),
            HelpItem(symbol: "square.grid.3x3.fill",
                     title: L("Режим кружков и изображения", "Circle and image mode"),
                     detail: L("В режиме «Фон» можно двигать постер и его слои. В режиме «Кружки» каждая клавиша редактируется отдельно. Переключатель «Фон / Кружки» находится сверху.", "In Poster mode you can move the poster and its layers. In Keys mode each key is edited separately. The Poster / Keys switch is at the top.")),
            HelpItem(symbol: "arrow.uturn.backward",
                     title: L("Отменить и повторить", "Undo and redo"),
                     detail: L("Кнопки над фильтрами возвращают прошлые шаги: перестановку, движение, фильтры, замену фото и удаление.", "The buttons above the filters step back through moves, swaps, filters, photo replacement and deletion.")),
            HelpItem(symbol: "square.and.arrow.up",
                     title: L("Применить и экспорт", "Apply and export"),
                     detail: L("Панель «Настройки» применяет тему, экспортирует .passthm и отдельные обои PNG. Сброс калибровки возвращает все трансформации слоя.", "The Settings panel applies the theme, exports .passthm and separate PNG wallpapers. Reset calibration restores every transform of the layer."))
        ]
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 12) {
                        ZStack {
                            Circle().fill(accentColor.opacity(0.18))
                            Image(systemName: "questionmark")
                                .font(.system(size: 20, weight: .bold))
                                .foregroundStyle(accentColor)
                        }
                        .frame(width: 46, height: 46)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(L("Все команды редактора", "All editor commands"))
                                .nimeFont(size: 18, weight: .bold, design: .rounded)
                            Text(L("Короткая шпаргалка по жестам", "A short gesture cheat sheet"))
                                .nimeFont(size: 12, weight: .medium)
                                .foregroundStyle(.secondary)
                        }
                    }

                    helpSection(title: L("ПРЕДПРОСМОТР И КЛАВИШИ", "PREVIEW AND KEYS"), items: previewItems)
                    helpSection(title: L("ЧЁРНАЯ ПАНЕЛЬ-ДЖОЙСТИК", "BLACK JOYSTICK PANEL"), items: joystickItems)
                    helpSection(title: L("СЛОИ, ФОТО И ЭКСПОРТ", "LAYERS, PHOTOS AND EXPORT"), items: otherItems)
                }
                .padding(18)
            }
            .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Готово", "Done")) { dismiss() }
                        .nimeFont(size: 15, weight: .bold)
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func helpSection(title: String, items: [HelpItem]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .nimeFont(size: 11, weight: .heavy, design: .rounded)
                .foregroundStyle(.secondary)
                .padding(.leading, 4)
            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    HStack(alignment: .top, spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(accentColor.opacity(0.16))
                            Image(systemName: item.symbol)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(accentColor)
                        }
                        .frame(width: 34, height: 34)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.title)
                                .nimeFont(size: 13, weight: .bold, design: .rounded)
                                .foregroundStyle(.primary)
                            Text(item.detail)
                                .nimeFont(size: 12, weight: .regular)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(12)
                    if index < items.count - 1 {
                        Divider().padding(.leading, 58)
                    }
                }
            }
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }
}
