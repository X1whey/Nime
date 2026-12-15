# Platform support notes

NIME's deployment target is iOS 15. SwiftUI state management, haptics, transitions, and material treatments use compatible implementations on older iOS while retaining the native iOS 17+ behavior paths. PosterBoard wallpaper installation is explicitly limited to iOS 16 and later; iOS 15 remains useful for the passcode-theme flow when Hotd0g access is confirmed on-device.

The app exposes only Hotd0g as its engine. Historical persisted values (`automatic`, `class7`, and `legacy`) are mapped to Hotd0g so upgrades do not leave an unusable selection. The old Class-7/KAMUI source is no longer compiled into the app.

Hotd0g relies on private system services and sandbox-extension behavior, not public iOS APIs. Upstream claims support for iOS 15.0–27.3 RC, but each operation checks actual access and write capability on the device. Neither an iOS version label nor CI build success guarantees runtime compatibility.

The `.passthm` importer accepts PNG key assets in `CustomPasscodeTheme/TelephonyUI-8`, `-9`, or `-10`, as present in the supplied sample archive. Static strings in the SwissKnife IPA contain the `PasscodeKey-%s.png` pattern and messages explicitly describing deletion of known-key cache entries so iOS can recreate stock images. NIME limits reset to existing regular `PasscodeKey-*.png` files in the discovered TelephonyUI cache and rolls back a partial deletion. This is evidence for the reset approach, not proof that iOS will regenerate the files on every build/device; runtime validation remains required. Theme application separately snapshots originals for transactional rollback.

The included upstream Hotd0g source is distributed under GPL-3.0-or-later; see [`../Hotd0g/LICENSE.upstream.txt`](../Hotd0g/LICENSE.upstream.txt).

## Respring

The "Перезапустить рабочий стол" button in the Tweaks tab runs only after an explicit confirmation. It tries three methods in this order: send `SIGKILL` to SpringBoard (`kill` by PID or `posix_spawn` of `/usr/bin/killall -9 SpringBoard`), run `/bin/launchctl kickstart -k system/com.apple.SpringBoard`, then post the Darwin notification `com.apple.uikit.respring` via `notify_post`. Each attempt is logged as `[hotd0g] respring method=<kill|launchctl|notify> result=<ok|error> detail=<...>`. A return code of zero proves only that the call was accepted. It does not prove that SpringBoard visibly restarted, and a sandboxed app may be denied every method. There is no automatic respring.

For route boundaries, stage meanings, required device-log lines, and the distinction between verified writes and visual theme refresh, see [`passcode-diagnostics.md`](passcode-diagnostics.md).
