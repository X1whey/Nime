import SwiftUI
import UIKit

struct NIMENavigationLocation: Equatable {
    var tab: MainTab
    var tool: ToolPage?
}

/// Captures taps on the system tab bar's first item ("Инструменты") while keeping the native tab bar.
struct NIMETabTapCatcher: UIViewRepresentable {
    let onToolsTabTap: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onToolsTabTap: onToolsTabTap)
    }

    func makeUIView(context: Context) -> HostView {
        let view = HostView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        let coordinator = context.coordinator
        view.onMoveToWindow = { [weak coordinator] window in
            coordinator?.attach(to: window)
        }
        coordinator.attach(to: view.window)
        return view
    }

    func updateUIView(_ uiView: HostView, context: Context) {
        context.coordinator.onToolsTabTap = onToolsTabTap
        context.coordinator.attach(to: uiView.window)
    }

    static func dismantleUIView(_ uiView: HostView, coordinator: Coordinator) {
        uiView.onMoveToWindow = nil
        coordinator.detach()
    }

    final class HostView: UIView {
        var onMoveToWindow: ((UIWindow?) -> Void)?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            onMoveToWindow?(window)
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onToolsTabTap: () -> Void
        private weak var attachedWindow: UIWindow?
        private var recognizer: UITapGestureRecognizer?

        init(onToolsTabTap: @escaping () -> Void) {
            self.onToolsTabTap = onToolsTabTap
        }

        func attach(to window: UIWindow?) {
            guard let window else { detach(); return }
            if attachedWindow === window, recognizer != nil { return }
            detach()
            let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
            tap.numberOfTapsRequired = 1
            tap.numberOfTouchesRequired = 1
            tap.cancelsTouchesInView = false
            tap.delaysTouchesBegan = false
            tap.delaysTouchesEnded = false
            tap.delegate = self
            window.addGestureRecognizer(tap)
            attachedWindow = window
            recognizer = tap
        }

        func detach() {
            if let recognizer, let attachedWindow {
                attachedWindow.removeGestureRecognizer(recognizer)
            }
            recognizer = nil
            attachedWindow = nil
        }

        @objc private func handleTap() {
            onToolsTabTap()
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard gestureRecognizer === recognizer, let window = touch.window else { return false }
            let pointInWindow = touch.location(in: window)
            for tabBar in Self.tabBars(in: window) where !tabBar.isHidden && tabBar.alpha > 0.01 {
                let point = tabBar.convert(pointInWindow, from: window)
                guard tabBar.bounds.contains(point) else { continue }
                let count = max(tabBar.items?.count ?? 0, 2)
                let itemWidth = tabBar.bounds.width / CGFloat(count)
                guard itemWidth > 0 else { continue }
                return point.x < tabBar.bounds.minX + itemWidth
            }
            return false
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            true
        }

        private static func tabBars(in root: UIView) -> [UITabBar] {
            var result: [UITabBar] = []
            if let tabBar = root as? UITabBar { result.append(tabBar) }
            for subview in root.subviews {
                result.append(contentsOf: tabBars(in: subview))
            }
            return result
        }
    }
}
