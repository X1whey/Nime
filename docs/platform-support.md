# PosterBoard backend support and provenance

The project again includes the historical engine choices: `automatic`, `class7`, and `legacy`. The automatic route selects Class-7 for the previously targeted iOS 27.2–27.2.1 range and Legacy otherwise; the explicit choice persists in `installEngine`. The active implementation is in `Installer.swift`, `Engine.swift`, and the compiled `Hotd0g/` sources.

These routes are **not public iOS APIs**. Hotd0g uses private frameworks, sandbox-extension symbols, container-manager internals, and inode traversal; the KAMUI adaptation manipulates an App Group cache symlink to request container access. App Group presence does not itself grant access. Results depend on the exact OS build, signing entitlements, and private implementation details. Do not interpret CI success as proof of device-level support.

Provenance from included notices: Hotd0g is GPL-3.0-or-later; the KAMUI adaptation is MIT. Re-enabling the backend restores the prior source-linking and distribution obligations; get a full licensing review before redistributing binaries.

This is a record of what the restored code does, not a claim that these techniques are supported by Apple or will work on a given device. Keep explicit access failure, version checks, cleanup/release paths, and diagnostic reporting enabled.
