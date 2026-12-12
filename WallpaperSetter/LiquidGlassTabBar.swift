import SwiftUI
import UIKit

enum MainTab: String, CaseIterable, Identifiable {
    case home = "Обои"
    case engine = "Движок"
    case settings = "Настройки"
    case logs = "Журнал"

    var id: Self { self }

    var icon: String {
        switch self {
        case .home: return "photo.on.rectangle"
        case .engine: return "bolt.horizontal.circle"
        case .settings: return "gearshape"
        case .logs: return "doc.text"
        }
    }

    var accessibilityID: String {
        switch self {
        case .home: return "tab.home"
        case .engine: return "tab.engine"
        case .settings: return "tab.settings"
        case .logs: return "tab.logs"
        }
    }
}

/// Floating native Liquid Glass navigation with tap and horizontal scrub selection.
struct LiquidGlassTabBar: View {
    @Binding var selection: MainTab
    var tint: Color = .accentColor
    var hapticsEnabled = true

    @Namespace private var glassNamespace
    @State private var dragLocation: CGFloat?
    @State private var isHorizontalDrag = false

    private let barHeight: CGFloat = 66
    private var tabs: [MainTab] { MainTab.allCases }

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)

            ZStack {
                glassBackground
                activeIndicator(width: width)

                HStack(spacing: 0) {
                    ForEach(tabs) { tab in
                        tabButton(tab)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
            .frame(width: width, height: barHeight)
            .contentShape(Capsule())
            .simultaneousGesture(scrubGesture(width: width))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("liquidGlassTabBar")
        }
        .frame(height: barHeight)
        .padding(.horizontal, 22)
        .padding(.top, 8)
        .padding(.bottom, 6)
    }

    @ViewBuilder
    private var glassBackground: some View {
        if #available(iOS 26.0, *) {
            Capsule()
                .fill(.clear)
                .glassEffect(.regular, in: Capsule())
                .overlay {
                    Capsule()
                        .strokeBorder(.white.opacity(0.16), lineWidth: 0.75)
                        .allowsHitTesting(false)
                }
        } else {
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay {
                    Capsule()
                        .strokeBorder(.white.opacity(0.18), lineWidth: 0.8)
                        .allowsHitTesting(false)
                }
        }
    }

    @ViewBuilder
    private func activeIndicator(width: CGFloat) -> some View {
        let itemWidth = width / CGFloat(tabs.count)
        let restingCenter = (CGFloat(index(of: selection)) + 0.5) * itemWidth
        let center = min(max(dragLocation ?? restingCenter, itemWidth / 2),
                         width - itemWidth / 2)

        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: 10) {
                Capsule()
                    .fill(.clear)
                    .frame(width: max(itemWidth - 8, 1), height: 54)
                    .glassEffect(
                        .clear.tint(tint.opacity(0.24)).interactive(),
                        in: Capsule()
                    )
                    .glassEffectID("selected-tab", in: glassNamespace)
                    .overlay {
                        Capsule()
                            .strokeBorder(tint.opacity(0.35), lineWidth: 0.8)
                            .allowsHitTesting(false)
                    }
                    .offset(x: center - width / 2)
                    .animation(
                        dragLocation == nil
                            ? .spring(response: 0.34, dampingFraction: 0.82)
                            : nil,
                        value: selection
                    )
            }
            .frame(width: width, height: barHeight)
            .allowsHitTesting(false)
        } else {
            Capsule()
                .fill(tint.opacity(0.15))
                .frame(width: max(itemWidth - 8, 1), height: 54)
                .overlay {
                    Capsule()
                        .strokeBorder(tint.opacity(0.32), lineWidth: 0.8)
                        .allowsHitTesting(false)
                }
                .offset(x: center - width / 2)
                .animation(
                    dragLocation == nil
                        ? .spring(response: 0.34, dampingFraction: 0.82)
                        : nil,
                    value: selection
                )
                .allowsHitTesting(false)
        }
    }

    private func tabButton(_ tab: MainTab) -> some View {
        let isSelected = selection == tab

        return Button {
            select(tab, animated: true)
        } label: {
            VStack(spacing: 4) {
                Image(systemName: tab.icon)
                    .font(.system(size: 18, weight: isSelected ? .semibold : .regular))
                    .frame(height: 22)

                Text(tab.rawValue)
                    .font(.system(size: 10, weight: isSelected ? .semibold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(isSelected ? Color.primary : Color.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(tab.accessibilityID)
        .accessibilityLabel(tab.rawValue)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func scrubGesture(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .local)
            .onChanged { value in
                // Do not steal vertical scrolling gestures from the screen content.
                guard abs(value.translation.width) > abs(value.translation.height) * 1.15 else {
                    return
                }

                isHorizontalDrag = true
                let x = min(max(value.location.x, 0), width)
                dragLocation = x
                select(tab(at: x, width: width), animated: false)
            }
            .onEnded { value in
                defer {
                    isHorizontalDrag = false
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) {
                        dragLocation = nil
                    }
                }

                guard isHorizontalDrag else { return }
                let x = min(max(value.location.x, 0), width)
                select(tab(at: x, width: width), animated: true)
            }
    }

    private func tab(at x: CGFloat, width: CGFloat) -> MainTab {
        let rawIndex = Int((x / max(width, 1)) * CGFloat(tabs.count))
        let safeIndex = min(max(rawIndex, 0), tabs.count - 1)
        return tabs[safeIndex]
    }

    private func index(of tab: MainTab) -> Int {
        tabs.firstIndex(of: tab) ?? 0
    }

    private func select(_ tab: MainTab, animated: Bool) {
        guard selection != tab else { return }

        if animated {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) {
                selection = tab
            }
        } else {
            selection = tab
        }

        if hapticsEnabled {
            UISelectionFeedbackGenerator().selectionChanged()
        }
    }
}
