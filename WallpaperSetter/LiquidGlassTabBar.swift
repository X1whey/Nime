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
    @Environment(\.colorScheme) private var colorScheme
    @Binding var selection: MainTab
    var tint: Color = .accentColor
    var hapticsEnabled = true

    @Namespace private var glassNamespace
    @State private var dragLocation: CGFloat?
    @State private var isHorizontalDrag = false
    @State private var dragVelocity: CGFloat = 0
    @State private var previousDragX: CGFloat?
    @State private var previousDragTime = Date.distantPast

    private let barHeight: CGFloat = 66
    private var tabs: [MainTab] { MainTab.allCases }

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)

            Group {
                if #available(iOS 26.0, *) {
                    liquidGlassBody(width: width)
                } else {
                    legacyFrostedBody(width: width)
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
        .padding(.top, 6)
        .padding(.bottom, 6)
    }

    @available(iOS 26.0, *)
    private func liquidGlassBody(width: CGFloat) -> some View {
        let itemWidth = width / CGFloat(tabs.count)
        let restingCenter = (CGFloat(index(of: selection)) + 0.5) * itemWidth
        let center = min(max(dragLocation ?? restingCenter, itemWidth / 2), width - itemWidth / 2)

        return GlassEffectContainer(spacing: 8) {
            ZStack {
                Capsule()
                    .fill(.clear)
                    .glassEffect(.regular, in: Capsule())
                    .glassEffectID("tabbar-base", in: glassNamespace)

                Capsule()
                    .fill(.clear)
                    .frame(width: max(itemWidth - 10, 1), height: 54)
                    .glassEffect(
                        .regular.tint(tint.opacity(0.26)).interactive(),
                        in: Capsule()
                    )
                    .glassEffectID("tabbar-lens", in: glassNamespace)
                    .modifier(
                        LiquidLensShader(
                            size: CGSize(width: max(itemWidth - 10, 1), height: 54),
                            velocity: dragVelocity,
                            colorScheme: colorScheme
                        )
                    )
                    .offset(x: center - width / 2)
                    .animation(
                        dragLocation == nil
                            ? .spring(response: 0.32, dampingFraction: 0.8)
                            : nil,
                        value: selection
                    )
                    .allowsHitTesting(false)

                HStack(spacing: 0) {
                    ForEach(tabs) { tab in
                        tabButton(tab)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
    }

    private func legacyFrostedBody(width: CGFloat) -> some View {
        let itemWidth = width / CGFloat(tabs.count)
        let restingCenter = (CGFloat(index(of: selection)) + 0.5) * itemWidth
        let center = min(max(dragLocation ?? restingCenter, itemWidth / 2), width - itemWidth / 2)

        return ZStack {
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay {
                    Capsule()
                        .strokeBorder(.white.opacity(0.18), lineWidth: 0.8)
                        .allowsHitTesting(false)
                }

            Capsule()
                .fill(tint.opacity(0.18))
                .frame(width: max(itemWidth - 10, 1), height: 54)
                .overlay {
                    Capsule()
                        .strokeBorder(tint.opacity(0.35), lineWidth: 0.8)
                        .allowsHitTesting(false)
                }
                .offset(x: center - width / 2)
                .animation(
                    dragLocation == nil
                        ? .spring(response: 0.32, dampingFraction: 0.8)
                        : nil,
                    value: selection
                )
                .allowsHitTesting(false)

            HStack(spacing: 0) {
                ForEach(tabs) { tab in
                    tabButton(tab)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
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
                    .scaleEffect(isSelected ? 1.05 : 1.0)
                    .frame(height: 22)

                Text(tab.rawValue)
                    .font(.system(size: 10, weight: isSelected ? .semibold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(isSelected ? tint : Color.secondary)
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
                guard abs(value.translation.width) > abs(value.translation.height) * 1.15 else {
                    return
                }

                isHorizontalDrag = true
                let x = min(max(value.location.x, 0), width)
                let now = Date()
                if let previousDragX, previousDragTime != .distantPast {
                    let deltaTime = max(now.timeIntervalSince(previousDragTime), 0.001)
                    let pointsPerSecond = (x - previousDragX) / deltaTime
                    dragVelocity = min(max(pointsPerSecond / 1_200, -1), 1)
                }
                previousDragX = x
                previousDragTime = now
                dragLocation = x
                select(tab(at: x, width: width), animated: false)
            }
            .onEnded { value in
                if isHorizontalDrag {
                    let x = min(max(value.location.x, 0), width)
                    select(tab(at: x, width: width), animated: true)
                }

                isHorizontalDrag = false
                previousDragX = nil
                previousDragTime = .distantPast
                withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) {
                    dragLocation = nil
                    dragVelocity = 0
                }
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
            withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) {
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
