# Passcode-theme access diagnostics

Passcode themes and PosterBoard wallpaper descriptors are different operations. A successful wallpaper install, a connected VoiceShortcuts control channel, or a consumed sandbox extension alone does **not** prove that a `TelephonyUI-<version>` cache was writable or that passcode PNGs changed.

## Route

There is now a single passcode access route: **MCM partDomain** (motif of the open-source 3105 project).

Steps, each logged:

1. `dlopen` `/System/Library/PrivateFrameworks/MobileContainerManager.framework/MobileContainerManager`.
2. Resolve `MCMContainerManager` class and `defaultManager`.
3. Call `containerWithContentClass:identifier:error:` with class `2` and identifier `com.apple.mobilephone`.
4. Attempt to obtain a sandbox extension token / container path for `Library/Caches`.

On iOS 27.3 RC this route does not grant access to `/private/var/mobile/Library/Caches` for a third-party app: containermanagerd will not issue a sandbox extension to a caller that is not signed as `com.apple.mobile.MobileHouseArrest` and lacks the matching entitlement. NIME reports this honestly as `метод не дал доступа` (`ThemeError.accessDenied`) and never reports success.

No kernel exploits (KFD, DarkSword, libxpf), no direct vnode manipulation, and no creation of `TelephonyUI-*` folders inside NIME's own container are used. TelephonyUI folders are only ever written after a verified grant on an existing `Library/Caches/TelephonyUI-<version>` directory.

## Read-only stages

Directory inspection uses only `lstat`, `access`, `opendir`, `readdir`, and `closedir`. It creates no files and does not reset caches.

## Reporting a failure

Include device model, exact iOS version/build, NIME build, selected route, and the contiguous log from `stage=route-selected` through the final error or release.
