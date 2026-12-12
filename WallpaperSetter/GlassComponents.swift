import SwiftUI

/// Adaptive system-material surface with a restrained tint and light-catching edge.
/// On iOS 26 the native material resolves to the platform's Liquid Glass treatment;
/// older OS releases retain a low-cost ultra-thin material fallback.
struct GlassSurface<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    let cornerRadius: CGFloat
    let inset: CGFloat
    let content: Content

    init(cornerRadius: CGFloat = 23, inset: CGFloat = 16, @ViewBuilder content: () -> Content) {
        self.cornerRadius = cornerRadius
        self.inset = inset
        self.content = content()
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }

    var body: some View {
        content
            .padding(inset)
            .background {
                shape.fill(.ultraThinMaterial)
                    .overlay(shape.fill(Color(red: 0.20, green: 0.30, blue: 0.52).opacity(colorScheme == .dark ? 0.10 : 0.035)))
                    .overlay(shape.fill(Color.primary.opacity(colorScheme == .dark ? 0.025 : 0.012)))
            }
            .overlay {
                shape.stroke(
                    LinearGradient(
                        colors: colorScheme == .dark
                            ? [.white.opacity(0.24), .white.opacity(0.045)]
                            : [.white.opacity(0.92), .black.opacity(0.075)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
            }
            .overlay(alignment: .top) {
                Capsule()
                    .fill(LinearGradient(colors: [.white.opacity(colorScheme == .dark ? 0.16 : 0.54), .clear], startPoint: .top, endPoint: .bottom))
                    .frame(height: 1)
                    .padding(.horizontal, cornerRadius * 0.8)
            }
            .shadow(color: .black.opacity(colorScheme == .dark ? 0.16 : 0.055), radius: 18, y: 8)
    }
}

struct GlassNavigationBar<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(.horizontal, 13)
            .padding(.vertical, 9)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().fill(Color(red: 0.20, green: 0.30, blue: 0.52).opacity(colorScheme == .dark ? 0.10 : 0.035)))
            .overlay {
                Capsule().stroke(
                    colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08),
                    lineWidth: 1
                )
            }
            .shadow(color: .black.opacity(colorScheme == .dark ? 0.12 : 0.045), radius: 14, y: 5)
    }
}

struct GlassButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.965 : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.68), value: configuration.isPressed)
    }
}

struct GlassToggleRow: View {
    let title: String
    let subtitle: String
    let icon: String
    @Binding var isOn: Bool
    let tint: Color

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(tint)
                .frame(width: 23)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundColor(.primary)
                Text(subtitle)
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundColor(.secondary)
            }
            Spacer(minLength: 5)
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .tint(tint)
        }
        .frame(minHeight: 59)
        .contentShape(Rectangle())
    }
}

/// Floating tab dock with tap-to-select and horizontal press-and-scrub navigation.
/// Vertical movement is ignored so scroll gestures do not change the selected screen.
struct GlassTabBar: View {
    @Binding var selection: MainTab
    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var selectionAnimation
    let accent: Color
    let onSelection: () -> Void
    let onImport: () -> Void
    let importDisabled: Bool

    private var edgeColor: Color { colorScheme == .dark ? .white : .black }
    private var idleTabColor: Color { colorScheme == .dark ? .white.opacity(0.78) : .black.opacity(0.64) }

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 10) {
                tabDock(width: max(geometry.size.width - 70, 1))
                Button(action: onImport) {
                    Image(systemName: "plus")
                        .font(.system(size: 21, weight: .medium, design: .rounded))
                        .foregroundColor(accent)
                        .frame(width: 58, height: 58)
                        .background(.ultraThinMaterial, in: Circle())
                        .overlay(Circle().stroke(edgeGradient, lineWidth: 1))
                        .shadow(color: accent.opacity(colorScheme == .dark ? 0.12 : 0.08), radius: 18, y: 8)
                }
                .buttonStyle(GlassButtonStyle())
                .accessibilityLabel("Импортировать обои")
                .disabled(importDisabled)
            }
            .padding(.horizontal, 1)
            .padding(.vertical, 2)
        }
        .frame(height: 64)
    }

    private var edgeGradient: LinearGradient {
        LinearGradient(
            colors: [edgeColor.opacity(colorScheme == .dark ? 0.25 : 0.12), edgeColor.opacity(0.05)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private func tabDock(width: CGFloat) -> some View {
        HStack(spacing: 3) {
            ForEach(MainTab.allCases, id: \.self) { tab in
                tabButton(tab)
            }
        }
        .padding(5)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().fill(Color(red: 0.20, green: 0.30, blue: 0.52).opacity(colorScheme == .dark ? 0.10 : 0.035)))
        .overlay(Capsule().stroke(edgeGradient, lineWidth: 1))
        .frame(maxWidth: .infinity)
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.24 : 0.10), radius: 22, y: 10)
        .simultaneousGesture(
            DragGesture(minimumDistance: 8)
                .onChanged { value in
                    guard isHorizontal(value.translation) else { return }
                    updateSelection(at: value.location.x, width: width)
                }
                .onEnded { value in
                    guard isHorizontal(value.translation) else { return }
                    updateSelection(at: value.location.x, width: width)
                }
        )
    }

    private func tabButton(_ tab: MainTab) -> some View {
        Button {
            onSelection()
            withAnimation(.interactiveSpring(response: 0.28, dampingFraction: 0.76)) {
                selection = tab
            }
        } label: {
            VStack(spacing: 5) {
                Image(systemName: tab.icon)
                    .font(.system(size: 17, weight: selection == tab ? .semibold : .medium))
                    .foregroundColor(selection == tab ? Color.primary : idleTabColor)
                    .scaleEffect(selection == tab ? 1.08 : 1)
                Text(tab.rawValue)
                    .font(.system(size: 9, weight: selection == tab ? .bold : .medium, design: .rounded))
                    .foregroundColor(selection == tab ? Color.primary : idleTabColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 55)
            .background { activeSelection(for: tab) }
            .animation(.spring(response: 0.34, dampingFraction: 0.72), value: selection == tab)
        }
        .buttonStyle(GlassButtonStyle())
        .accessibilityAddTraits(selection == tab ? .isSelected : [])
        .contextMenu {
            ForEach(MainTab.allCases, id: \.self) { destination in
                Button {
                    onSelection()
                    withAnimation(.interactiveSpring(response: 0.28, dampingFraction: 0.76)) {
                        selection = destination
                    }
                } label: {
                    Label(destination.rawValue, systemImage: destination.icon)
                }
            }
        }
    }

    @ViewBuilder
    private func activeSelection(for tab: MainTab) -> some View {
        if selection == tab {
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay(Capsule().fill(accent.opacity(colorScheme == .dark ? 0.15 : 0.10)))
                .overlay(Capsule().stroke(edgeColor.opacity(colorScheme == .dark ? 0.18 : 0.10), lineWidth: 1))
                .matchedGeometryEffect(id: "activeGlassTab", in: selectionAnimation)
        }
    }

    private func isHorizontal(_ translation: CGSize) -> Bool {
        abs(translation.width) > max(8, abs(translation.height) * 1.15)
    }

    private func updateSelection(at x: CGFloat, width: CGFloat) {
        let tabs = MainTab.allCases
        let index = min(max(Int(x / (width / CGFloat(tabs.count))), 0), tabs.count - 1)
        let target = tabs[index]
        guard target != selection else { return }
        onSelection()
        withAnimation(.interactiveSpring(response: 0.24, dampingFraction: 0.78)) {
            selection = target
        }
    }
}
