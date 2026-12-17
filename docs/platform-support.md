# Platform support notes

NIME's deployment target is iOS 15. SwiftUI state management, haptics, transitions, and material treatments use compatible implementations on older iOS while retaining the native iOS 17+ behavior paths. PosterBoard wallpaper installation is explicitly limited to iOS 16 and later; iOS 15 remains useful for the passcode-theme flow when Hotd0g access is confirmed on-device.

The app exposes only Hotd0g as its engine. Historical persisted values (`automatic`, `class7`, and `legacy`) are mapped to Hotd0g so upgrades do not leave an unusable selection. The old Class-7/KAMUI source is no longer compiled into the app.

Hotd0g relies on private system services and sandbox-extension behavior, not public iOS APIs. Upstream claims support for iOS 15.0–27.3 RC, but each operation checks actual access and write capability on the device. Neither an iOS version label nor CI build success guarantees runtime compatibility.

The `.passthm` importer accepts PNG key assets in `CustomPasscodeTheme/TelephonyUI-8`, `-9`, or `-10`, as present in the supplied sample archive. Static strings in the SwissKnife IPA contain the `PasscodeKey-%s.png` pattern and messages explicitly describing deletion of known-key cache entries so iOS can recreate stock images. NIME limits reset to existing regular `PasscodeKey-*.png` files in the discovered TelephonyUI cache and rolls back a partial deletion. This is evidence for the reset approach, not proof that iOS will regenerate the files on every build/device; runtime validation remains required. Theme application separately snapshots originals for transactional rollback.

The included upstream Hotd0g source is distributed under GPL-3.0-or-later; see [`../Hotd0g/LICENSE.upstream.txt`](../Hotd0g/LICENSE.upstream.txt).

## Respring

The "Перезапустить рабочий стол" section in the Tweaks tab lets the user choose one method and runs it only after an explicit confirmation. Method 1 is NeoSpring through WebKit: a non-persistent `WKWebView` shows a black overlay with a spinner, starts the payload after the view is really shown (double `requestAnimationFrame`), creates 500 layers with `blur(100px)` and `rotateY(90deg)`, and runs `setInterval` with `navigator.share` plus `crypto.getRandomValues` on only 65536 bytes of a 10 MB array, with a 20 second timeout and `stopNeoSpring` guard. Method 2 uses `FBSSystemService` / `SBSRelaunchAction` through private frameworks and reports failure if they are unavailable. Method 3 posts known Darwin notify names for a soft SpringBoard restart. Each result and log entry is shown in the UI. A successful call means only that the call was accepted; it does not prove that SpringBoard visibly restarted. A sandboxed app may be denied every method. There is no automatic respring.

For route boundaries, stage meanings, required device-log lines, and the distinction between verified writes and visual theme refresh, see [`passcode-diagnostics.md`](passcode-diagnostics.md).

## Route memory and automatic fallback (engine-fallback branch)

All Hotd0g access paths are tried through an ordered cascade, and the app remembers which route granted access last (stored in UserDefaults, one domain per operation class: `passcode`, `wallpaper`, `wallpaper-discovery`). The remembered route is tried first on the next operation; if it stops working it is cleared and the full cascade runs again, so a saved preference can never brick access. Grant handles that fail are released immediately, and successful routes are recorded with the stage diagnostics. The exploit core (`Hotd0gShim.m`) is untouched; ordering, memory and cleanup live in the Swift layer.

## Editor improvements (engine-fallback branch)

The editor update that CI previously downloaded from Dropbox and applied at build time is now committed to the repository itself, and the CI apply step is removed. On top of it the editor gained: background-queue rendering with stale-frame rejection (the main thread no longer blocks on 10-key slicing; `flushRendering()` gives export/apply a fresh synchronous frame), draft autosave to Documents (debounced 2.5 s and on scene-phase change, one restore offer per launch, 40 MB cap), color/gradient layers that flow through the normal pipeline, reset-filters action that keeps the transform. Axis snapping is two-stage: a guide
is shown within 70 grid units and the position is locked within 20 (haptic on
entering the hard zone); in poster mode the layer can lock to any of the ten
circle centers per axis, in key mode to the tile center/quarters; snap is also
re-evaluated when a scale or rotation gesture ends. Unit tests cover all of it.
