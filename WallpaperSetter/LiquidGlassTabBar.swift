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

/// Floating, touch-draggable top-level navigation. The gesture is attached only to the bar,
/// so vertical scrolling inside each screen cannot accidentally change sections.
struct LiquidGlassTabBar: View {
    @Binding var selection: MainTab
    var tint: Color = .accentColor
    var hapticsEnabled = true

    @State private var dragLocation: CGFloat?
    @State private var lastHapticIndex: Int?

    private var tabs: [MainTab] { MainTab.allCases }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            Group {
                barLayers(width: width)
            }
            .frame(height: 62)
            .contentShape(Capsule())
            .simultaneousGesture(dragGesture(width: width), including: .gesture)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("liquidGlassTabBar")
        }
        .frame(height: 62)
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
                .overlay(Capsule().strokeBorder(.white.opacity(0.16), lineWidth: 0.7))
            activeIndicator(itemWidth: itemWidth)
            HStack(spacing: 0) {
                ForEach(tabs) { tab in
                    tabButton(tab, width: itemWidth)
                }
            }
        }
        .frame(height: 62)
    }

    private func activeIndicator(itemWidth: CGFloat) -> some View {
        let center = dragLocation ?? (CGFloat(index(of: selection)) + 0.5) * itemWidth
        return Capsule()
            .fill(tint.opacity(0.18))
            .frame(width: max(0, itemWidth - 8), height: 50)
            .overlay(Capsule().strokeBorder(tint.opacity(0.36), lineWidth: 0.8))
            .offset(x: center - itemWidth * CGFloat(tabs.count) / 2)
            .animation(dragLocation == nil ? .spring(response: 0.34, dampingFraction: 0.78) : nil, value: selection)
            .allowsHitTesting(false)
    }

    private func tabButton(_ tab: MainTab, width: CGFloat) -> some View {
        let selected = selection == tab
        return Button {
            setSelection(tab)
        } label: {
            VStack(spacing: 4) {
                Image(systemName: tab.icon)
                    .font(.system(size: 17, weight: selected ? .semibold : .regular))
                    .symbolVariant(selected ? .fill : .none)
                Text(tab.rawValue)
                    .font(.system(size: 10, weight: selected ? .semibold : .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(selected ? tint : Color.secondary)
            .frame(width: width, height: 62)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(tab.accessibilityID)
        .accessibilityLabel(tab.rawValue)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func dragGesture(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                let x = min(max(value.location.x, 0), width)
                dragLocation = x
                let nextIndex = min(max(Int(x / max(width, 1) * CGFloat(tabs.count)), 0), tabs.count - 1)
                let tab = tabs[nextIndex]
                if tab != selection { setSelection(tab) }
            }
            .onEnded { value in
                let x = min(max(value.location.x, 0), width)
                let index = min(max(Int(x / max(width, 1) * CGFloat(tabs.count)), 0), tabs.count - 1)
                setSelection(tabs[index])
                withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
                    dragLocation = nil
                }
                lastHapticIndex = nil
            }
    }

    private func index(of tab: MainTab) -> Int {
        tabs.firstIndex(of: tab) ?? 0
    }

    private func setSelection(_ tab: MainTab) {
        guard selection != tab else { return }
        selection = tab
        let index = index(of: tab)
        if hapticsEnabled && lastHapticIndex != index {
            UISelectionFeedbackGenerator().selectionChanged()
        }
        lastHapticIndex = index
    }
}
