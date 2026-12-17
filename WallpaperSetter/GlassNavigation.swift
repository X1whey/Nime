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
}
