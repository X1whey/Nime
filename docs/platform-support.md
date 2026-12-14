# Platform support notes

NIME's deployment target is iOS 15. SwiftUI state management, haptics, transitions, and material treatments use compatible implementations on older iOS while retaining the native iOS 17+ behavior paths. PosterBoard wallpaper installation is explicitly limited to iOS 16 and later; iOS 15 remains useful for the passcode-theme flow when Hotd0g access is confirmed on-device.

The app exposes only Hotd0g as its engine. Historical persisted values (`automatic`, `class7`, and `legacy`) are mapped to Hotd0g so upgrades do not leave an unusable selection. The old Class-7/KAMUI source is no longer compiled into the app.

Hotd0g relies on private system services and sandbox-extension behavior, not public iOS APIs. Upstream claims support for iOS 15.0–27.3 RC, but each operation checks actual access and write capability on the device. Neither an iOS version label nor CI build success guarantees runtime compatibility.

The `.passthm` importer accepts PNG key assets in `CustomPasscodeTheme/TelephonyUI-8`, `-9`, or `-10`, as present in the supplied `.passthm` sample archive. Static strings in the SwissKnife IPA also contain the `PasscodeKey-%s.png` naming pattern and `TelephonyUI-8/9/10` cache references; this supports the filename/layout mapping but does not prove runtime compatibility with NIME or Hotd0g. The installer targets only a matching existing cache directory and refuses to create absent system key files. It validates package paths and images, snapshots originals in NIME's app container, verifies writes, rolls back failed operations, and offers scoped restoration. It does not offer arbitrary path selection or claim support for unobserved package layouts.

The included upstream Hotd0g source is distributed under GPL-3.0-or-later; see [`../Hotd0g/LICENSE.upstream.txt`](../Hotd0g/LICENSE.upstream.txt).
