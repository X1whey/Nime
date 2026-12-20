import SwiftUI

/// All full-screen tweak modules that open as sheets from the Tweaks tab.
enum ActiveTweakSheet: String, Identifiable {
    case icons
    case badges
    case carrierBundle
    case lockScreenColor
    case lockScreenClock
    case springboard
    case sounds
    case carplay
    case fonts
    case videoWallpapers
    case cacheCleaner
    case resolution
    case mobileGestalt
    case wifiSpeed
    case batteryPercent
    case clockSeconds

    var id: String { rawValue }
}
