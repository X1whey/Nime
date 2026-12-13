# Public iOS capability boundary

The application can use the system document picker, security-scoped URLs, app-owned storage, ZIP validation, and user-initiated sharing through public APIs.

There is no public iOS API for a third-party app to write arbitrary wallpaper descriptors into PosterBoard's private container, clear that container, or launch PosterBoard via private LaunchServices selectors. The former `Hotd0g`/KAMUI route used private frameworks, sandbox-extension symbols, container-manager internals, and inode traversal. Its sources are no longer included in the Xcode target. The engine selector retains `automatic`, `Class-7`, and `Legacy` identities for compatibility and diagnostics, but all are explicitly marked unavailable and installation/reset fail closed. The app must not represent entitlement presence as proof of access.

The existing upstream notices identify Hotd0g code as GPL-3.0-or-later and KAMUI-adapted code as MIT. This note records that source-level audit; it is not a substitute for a full distribution/licensing review. Those source files remain in the repository as historical material only and are not built or invoked.

Supported user path: import and fully validate a `.tendies` archive in the app. This app cannot apply that archive to PosterBoard; a compatible, Apple-supported conversion/import workflow would be needed. Direct automatic installation is intentionally unavailable unless Apple provides a public API for it.
