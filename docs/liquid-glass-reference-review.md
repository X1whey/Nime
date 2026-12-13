# Liquid Glass source review

Review date: 2026-12-12. This is a source/API review, not a runtime visual test. No third-party source file was copied into NIME.

## Apple references consulted

- [Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass): favor standard platform navigation and controls, avoid replacing them with custom surfaces, and use custom glass sparingly.
- [Applying Liquid Glass to custom views](https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views): `glassEffect`, tint/interactivity, and a `GlassEffectContainer` for related shapes.
- [SwiftUI `Glass`](https://developer.apple.com/documentation/swiftui/glass) and [`glassEffect(_:in:)`](https://developer.apple.com/documentation/swiftui/view/glasseffect%28%3Ain%3A%29): regular/clear variants, tint, interaction, and shape-scoped effects.
- [`GlassEffectContainer`](https://developer.apple.com/documentation/swiftui/glasseffectcontainer): containers merge related glass shapes; do not wrap unrelated content in one large container.
- [`ButtonStyle`](https://developer.apple.com/documentation/swiftui/buttonstyle), [`TabView`](https://developer.apple.com/documentation/swiftui/tabview), and [`safeAreaBar`](https://developer.apple.com/documentation/swiftui/view/safeareabar%28edge%3Aalignment%3Aspacing%3Acontent%3A)): use standard button/tab styles and reserve custom safe-area bars for actual accessory controls. NIME retains its system `TabView`; its scrolling pages use `safeAreaInset` only for scroll-end clearance, not a second navigation bar.
- [Landmarks: Building an app with Liquid Glass](https://developer.apple.com/documentation/swiftui/landmarks-building-an-app-with-liquid-glass): system toolbar glass, content/background extension concepts, and glass identity for purposeful transitions.

## Public repositories inspected

| Repository | Source files inspected | License reported by GitHub | Design/API takeaway |
| --- | --- | --- | --- |
| [pchelnikov/liquid-glass-examples](https://github.com/pchelnikov/liquid-glass-examples) | `AppCompositionExample.swift`, `ContainersExample.swift`, `TabsExample.swift`, `ScrollEdgeDockExample.swift` | MIT | Standard `TabView`; scoped `GlassEffectContainer`; `safeAreaBar` is for a real dock/accessory, not a replacement for tab navigation. |
| [veersr9/Liquid-Glass-Reference](https://github.com/veersr9/Liquid-Glass-Reference) | `GlassCompat.swift`, `RootTabView.swift`, `HomeView.swift` | No license declared in repository metadata | Availability-gated compatibility helper, native tab structure, `glassEffectID`/union only for related transitions. |
| [mizadi/LiquidGlassExamples](https://github.com/mizadi/LiquidGlassExamples) | `GlassView.swift`, `GlassContainersView.swift` | No license declared | Demonstrates regular/tinted/interactive glass and container grouping/union. |
| [GetStream/awesome-liquid-glass](https://github.com/GetStream/awesome-liquid-glass) | `CustomGlassEffect.swift`, `LiquidGlassTabBar.swift` | No license declared | Curated examples; native `TabView` and safe-area accessory patterns are distinct choices. |
| [mertozseven/LiquidGlassSwiftUI](https://github.com/mertozseven/LiquidGlassSwiftUI) | `BackgroundView.swift`, `ActionButtonsView.swift`, `View+Extension.swift` | No license declared | Background composition is independent from foreground controls; IDs are useful when views really morph. |
| [jaikrishnavj/LiquidGlass-Handbook](https://github.com/jaikrishnavj/LiquidGlass-Handbook) | `AnimatedGradientBackground.swift`, `GlassEffectContainerDemo.swift`, `TabBarGlassDemo.swift`, `MaterialCard.swift` | No license declared | Shows the difference between quiet material cards, glass navigation, and a morphing container. |
| [sk1gl4a/LiquidGlass-SwiftUI-Showcase](https://github.com/sk1gl4a/LiquidGlass-SwiftUI-Showcase) | `BackgroundView.swift`, `GlassNavigationView.swift`, `GlassButtonStylesView.swift` | MIT | Useful API showcase for navigation and button styles; use native effects rather than hand-building blur substitutes. |

License status was read from each repository's GitHub metadata. For repositories without a declared license, their source is treated as reference-only; NIME contains no copied implementation from them. The MIT repositories were also studied as examples, not vendored or copied wholesale.

## NIME decisions

- `ThemeBackground` is one root-level, safe-area-ignoring, non-scrolling visual layer shared by all tabs.
- `TransparentWindowBackground` clears the enclosing `WindowGroup` container background on iOS 17+ so the shared root background can render through; iOS 15–16 use a transparent `Color.clear` fallback. `TransparentTabPage` also keeps each tab host transparent. These are transparency fixes, not per-tab theme backgrounds.
- `ThemeManager` publishes four palettes and persists through the existing `accentPalette` key.
- AETHER uses availability-gated SwiftUI `.glassEffect`; primary controls use `.glass`/`.glassProminent`; related theme chips use one small `GlassEffectContainer` and a shared `glassEffectUnion` identity for the active chip.
- Cards intentionally use different system `Material` strengths; large content cards do not use Liquid Glass everywhere.
- The existing system `TabView` remains the sole navigation bar. Scroll pages reserve bottom scroll clearance using `safeAreaInset`; no custom dock is layered over the tab bar.
- UIKit glass APIs and background-extension APIs are not adopted: the app has no UIKit navigation stack requiring them, and SwiftUI already supplies the required glass/navigation/safe-area behavior.
