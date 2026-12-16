import SwiftUI

/// Floating glass app bar; the colored status lozenge stays interactive and readable.
struct GlassNavigation: View {
    let title: String
    let subtitle: String
    let isBusy: Bool
    var isReady = false
    var tint: Color = .accentColor
    var onBack: (() -> Void)? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorScheme) private var colorScheme
    private let shape = Capsule()

    private var readableStatusColor: Color {
        colorScheme == .dark
            ? Color(red: 0.87, green: 0.88, blue: 0.91)
            : Color(red: 0.20, green: 0.21, blue: 0.24)
    }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    brandLockup
                    statusIndicator
                        .padding(.leading, 53)
                }
            } else {
                HStack(spacing: 11) {
                    if let onBack {
                        Button(action: onBack) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(.primary)
                                .frame(width: 34, height: 34)
                                .adaptiveInteractiveGlass(in: Circle())
                        }
                        .buttonStyle(NIMEPressButtonStyle(scale: 0.92))
                        .transition(.scale(scale: 0.86).combined(with: .opacity))
                        .accessibilityLabel(L("Назад", "Back"))
                        .accessibilityIdentifier("navigation-back-button")
                    }
                    brandLockup
                    Spacer(minLength: 4)
                    statusIndicator
                }
                .animation(NIMEAnimation.navigation(reduceMotion: reduceMotion), value: onBack != nil)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background {
            if #available(iOS 26.0, *) {
                shape.fill(.clear).glassEffect(.regular.tint(tint.opacity(0.10)), in: shape)
            } else {
                shape.fill(.ultraThinMaterial)
            }
        }
    }

    private var brandLockup: some View {
        HStack(spacing: 11) {
            Image("Mascot")
                .resizable()
                .scaledToFill()
                .frame(width: 42, height: 42)
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                .accessibilityHidden(true)
                .overlay {
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .strokeBorder(.white.opacity(0.44), lineWidth: 0.8)
                }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .nimeFont(size: 14, weight: .bold, design: .rounded)
                    .foregroundStyle(.primary)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                    .fixedSize(horizontal: false, vertical: true)
                    .minimumScaleFactor(0.8)
                Text(subtitle)
                    .nimeFont(size: 11, weight: .medium, design: .rounded)
                    .foregroundStyle(.secondary)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                    .fixedSize(horizontal: false, vertical: true)
                    .minimumScaleFactor(0.8)
            }
        }
    }

    private var statusIndicator: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(isBusy ? Color.orange : (isReady ? Color.green : Color.red.opacity(0.85)))
                .frame(width: 7, height: 7)
                .accessibilityHidden(true)
            Text(isBusy ? L("В РАБОТЕ", "WORKING") : (isReady ? L("ПОДКЛЮЧЁН", "CONNECTED") : L("НЕ ПОДКЛЮЧЁН", "OFFLINE")))
                .nimeFont(size: 9, weight: .bold, design: .rounded)
                .foregroundStyle(isBusy ? Color.orange : (isReady ? readableStatusColor : Color.red.opacity(0.88)))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isBusy ? "Выполняется операция" : (isReady ? "Hotd0g подключён" : "Hotd0g не подключён"))
        .accessibilityIdentifier("engine-connection-status")
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.8), value: isBusy)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: isReady)
    }
}
