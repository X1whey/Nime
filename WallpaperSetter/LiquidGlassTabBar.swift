
import SwiftUI
import UIKit

enum MainTab: String, CaseIterable, Identifiable {
    case home = "Обои"
    case engine = "Движок"
    case settings = "Настройки"
    case logs = "Журнал"

    var id: Self { self }

    var accessibilityID: String {
        switch self {
        case .home: return "tab.home"
        case .engine: return "tab.engine"
        case .settings: return "tab.settings"
        case .logs: return "tab.logs"
        }
    }

    var icon: String {
        switch self {
        case .home: return "photo.on.rectangle"
        case .engine: return "bolt.horizontal.circle"
        case .settings: return "gearshape"
        case .logs: return "doc.text"
        }
    }
}

struct LiquidGlassTabBar: View {
    @Binding var selection: MainTab
    var tint: Color = .accentColor
    var hapticsEnabled = true

    @State private var dragLocation: CGFloat?
    @State private var isHorizontalDrag = false
    @State private var lastHapticIndex: Int?

    private var tabs: [MainTab] { MainTab.allCases }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width

            barLayers(width: width)
                .frame(width: width, height: 64)
                .contentShape(Capsule())
                .simultaneousGesture(dragGesture(width: width))
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("liquidGlassTabBar")
        }
        .frame(height: 64)
        .padding(.horizontal, 22)
        .padding(.top, 8)
        .padding(.bottom, 6)
    }

    private func barLayers(width: CGFloat) -> some View {
        let itemWidth = width / CGFloat(tabs.count)

        return ZStack {
            Capsule()
                .fill(.clear)
                .adaptiveGlass(in: Capsule())
                .overlay {
                    Capsule()
                        .strokeBorder(.white.opacity(0.13), lineWidth: 0.7)
                }

            activeIndicator(
                itemWidth: itemWidth,
                totalWidth: width
            )

            HStack(spacing: 0) {
                ForEach(tabs) { tab in
                    tabButton(tab)
                        .frame(width: itemWidth, height: 64)
                }
            }
        }
        .frame(width: width, height: 64)
        .clipped()
    }

    private func activeIndicator(
        itemWidth: CGFloat,
        totalWidth: CGFloat
    ) -> some View {
        let restingCenter =
            (CGFloat(index(of: selection)) + 0.5) * itemWidth

        let proposedCenter = dragLocation ?? restingCenter

        let center = min(
            max(proposedCenter, itemWidth / 2),
            totalWidth - itemWidth / 2
        )

        return Capsule()
            .fill(tint.opacity(0.12))
            .frame(width: max(0, itemWidth - 8), height: 52)
            .overlay {
                Capsule()
                    .strokeBorder(tint.opacity(0.28), lineWidth: 0.8)
            }
            .adaptiveInteractiveGlass(in: Capsule())
            .offset(x: center - totalWidth / 2)
            .animation(
                dragLocation == nil
                    ? .spring(response: 0.32, dampingFraction: 0.82)
                    : nil,
                value: selection
            )
            .allowsHitTesting(false)
    }

    private func tabButton(_ tab: MainTab) -> some View {
        let selected = selection == tab

        return Button {
            setSelection(tab)
        } label: {
            VStack(spacing: 4) {
                Image(systemName: tab.icon)
                    .font(
                        .system(
                            size: 18,
                            weight: selected ? .semibold : .regular
                        )
                    )
                    .symbolVariant(selected ? .fill : .none)
                    .frame(height: 22)

                Text(tab.rawValue)
                    .font(
                        .system(
                            size: 10,
                            weight: selected ? .semibold : .medium
                        )
                    )
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .foregroundStyle(
                selected ? tint : Color.secondary
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(tab.accessibilityID)
        .accessibilityLabel(tab.rawValue)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func dragGesture(width: CGFloat) -> some Gesture {
        DragGesture(
            minimumDistance: 8,
            coordinateSpace: .local
        )
        .onChanged { value in
            guard abs(value.translation.width) >
                    abs(value.translation.height) * 1.15 else {
                return
            }

            isHorizontalDrag = true

            let x = min(max(value.location.x, 0), width)
            dragLocation = x

            let item = min(
                max(
                    Int(x / max(width, 1) * CGFloat(tabs.count)),
                    0
                ),
                tabs.count - 1
            )

            setSelection(tabs[item])
        }
        .onEnded { value in
            defer {
                isHorizontalDrag = false
                lastHapticIndex = nil

                withAnimation(
                    .spring(response: 0.32, dampingFraction: 0.82)
                ) {
                    dragLocation = nil
                }
            }

            guard isHorizontalDrag else { return }

            let x = min(max(value.location.x, 0), width)

            let item = min(
                max(
                    Int(x / max(width, 1) * CGFloat(tabs.count)),
                    0
                ),
                tabs.count - 1
            )

            setSelection(tabs[item])
        }
    }

    private func index(of tab: MainTab) -> Int {
        tabs.firstIndex(of: tab) ?? 0
    }

    private func setSelection(_ tab: MainTab) {
        guard selection != tab else { return }

        selection = tab

        let newIndex = index(of: tab)

        if hapticsEnabled && lastHapticIndex != newIndex {
            UISelectionFeedbackGenerator().selectionChanged()
        }

        lastHapticIndex = newIndex
    }
}
