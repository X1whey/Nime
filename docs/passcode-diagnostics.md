# Passcode-theme access diagnostics

Passcode themes and PosterBoard wallpaper descriptors are different operations. A successful wallpaper install, a connected VoiceShortcuts control channel, or a consumed sandbox extension alone does **not** prove that a `TelephonyUI-<version>` cache was writable or that passcode PNGs changed.

## Route boundaries

- `bookmark`: resolves a bookmark for the requested TelephonyUI directory. If the process cannot `lstat` the directory, bookmark creation cannot be attempted; this is reported separately from a daemon denial.
- `fidTarget`: obtains the target inode, then resolves `com.apple.FileProvider.LocalStorage` item `fid=<inode>`.
- `fidParent`: grants the parent `Library/Caches` inode, verifies the complete parent listing, and only then constructs the fixed TelephonyUI child path.
- `libraryRoute`: the SwissKnife order. It first grants `/private/var/mobile/Library/Mobile Documents` and keeps that read-write grant alive for the process, then grants `/private/var/mobile/Library`, then verifies the TelephonyUI cache target is readable and writable. Log lines carry `library-route stage=mobile-documents|library|target|result`.
- `automatic`: tries `libraryRoute` first, then bookmark, target fid, then parent fid. It does not treat a resolved but different path as success.
- `photos`: the NIME shim currently accepts only `/private/var/mobile/Media` and `/private/var/mobile/Containers`. A TelephonyUI request ends at `stage=path-rejected` before carrier discovery or a provider call. Do not interpret this route as evidence for or against `Library/Caches` support on another implementation.

WQ Files, ForceDuoApp reports, and AirCard/AirliftFFI are references for different implementations and paths, not proof that a route works in NIME on a given iOS build. Hotd0g and WQ Files code used for comparison is GPL-3.0-or-later; NIME retains the upstream license and notices.

## Read-only stages

Directory inspection uses only `lstat`, `access`, `opendir`, `readdir`, and `closedir`. It creates no files and does not reset caches.

When reporting a failure, include the device model, exact iOS version/build, NIME build, selected route, and the contiguous log from `stage=route-selected` through the final error or release. The useful lines are:

```text
Nime build <build>
passcode operation=access stage=route-selected route=<route> path=<target>
grant <target>
  BEFORE exists=<...> readable=<...> writable=<...> listable=<...> entries=<...> errno=<...>
LocalStorage/fid walk stage=<walk-anchor|walk-grant|walk-opendir|walk-readdir|walk-entry|walk-exception> ...
hotd0g grant route=<route> stage=<stage> path=<target> resolved=<path> provider=<provider> ... detail=<domain/code/error>
hotd0g directory stage=inspect path=<target> exists=<...> isDir=<...> writable=<...> listOK=<...> complete=<...> entries=<count> listErrno=<...> statusErrno=<...>
hotd0g grant stage=release result=<ok|error> status=<status>
```

These stages distinguish inode discovery, provider/XPC resolution, grant consumption, directory verification, and release. Raw bookmark data and sandbox-extension token bytes are intentionally excluded from diagnostics.

## Write and rollback evidence

A successful apply operation emits content comparisons for every target and finishes with:

```text
passcode operation=apply stage=write-verify file=<safe PasscodeKey name> bytes=<count> result=content-match
passcode operation=apply stage=verified path=<TelephonyUI cache> files=<count> result=all-content-match
```

Without the final `stage=verified ... result=all-content-match`, NIME must not report that theme files were installed. On failure it emits `stage=rollback-start` and `stage=rollback-finish`; `result=verified` means each pre-operation file was restored and compared, or each pre-operation absence was verified. `result=failed` is surfaced as an installation failure and does not delete the retained originals.

Even verified file writes do not by themselves prove visual refresh inside TelephonyUI. Reopen the system passcode keypad and check the rendered keys separately. CI builds and simulator tests cannot validate a device-specific sandbox route or TelephonyUI regeneration.
