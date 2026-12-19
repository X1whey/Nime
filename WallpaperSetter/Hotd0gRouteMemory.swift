import Foundation

/// Remembers the Hotd0g route that actually worked so it is tried first next time.
enum Hotd0gRouteMemory {
    private static let passcodeKey = "nime.hotd0g.passcodeRoute"
    private static let wallpaperKey = "nime.hotd0g.wallpaperRoute"

    static var passcodeRoute: String? {
        get { UserDefaults.standard.string(forKey: passcodeKey) }
        set {
            if let newValue, !newValue.isEmpty {
                UserDefaults.standard.set(newValue, forKey: passcodeKey)
            } else {
                UserDefaults.standard.removeObject(forKey: passcodeKey)
            }
        }
    }

    static var wallpaperRoute: String? {
        get { UserDefaults.standard.string(forKey: wallpaperKey) }
        set {
            if let newValue, !newValue.isEmpty {
                UserDefaults.standard.set(newValue, forKey: wallpaperKey)
            } else {
                UserDefaults.standard.removeObject(forKey: wallpaperKey)
            }
        }
    }

    static func rememberPasscode(_ route: String) {
        guard !route.isEmpty else { return }
        if passcodeRoute != route {
            passcodeRoute = route
            Engine.diagnostic("hotd0g route memory: passcode preferred route=\(route)")
        }
    }

    static func rememberWallpaper(_ route: String) {
        guard !route.isEmpty else { return }
        if wallpaperRoute != route {
            wallpaperRoute = route
            Engine.diagnostic("hotd0g route memory: wallpaper preferred route=\(route)")
        }
    }

    /// Puts the remembered route first, leaving all other routes in their original order.
    static func ordered(_ routes: [String], preferred: String?) -> [String] {
        guard let preferred, routes.contains(preferred) else { return routes }
        return [preferred] + routes.filter { $0 != preferred }
    }
}
