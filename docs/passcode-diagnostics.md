# Passcode-theme access diagnostics

Passcode themes and PosterBoard wallpaper descriptors are different operations. A successful wallpaper install, a connected VoiceShortcuts control channel, or a consumed sandbox extension alone does **not** prove that a `TelephonyUI-<version>` cache was writable or that passcode PNGs changed.

## Route boundaries

- `bookmark`: resolves a bookmark for the requested TelephonyUI directory. If the process cannot `lstat` the directory, bookmark creation cannot be attempted; this is reported separately from a daemon denial.
- `fidTarget`: obtains the target inode, then resolves `com.apple.FileProvider.LocalStorage` item `fid=<inode>`.
- `fidParent`: grants the parent `Library/Caches` inode, verifies the complete parent listing, and only then constructs the fixed TelephonyUI child path.
- `libraryRoute`: the SwissKnife order. It first grants `/private/var/mobile/Library/Mobile Documents` and keeps that read-write grant alive for the process, then grants `/private/var/mobile/Library`, then verifies the TelephonyUI cache target is readable and writable. Log lines carry `library-route stage=mobile-documents|library|target|result`.
- `icloudDriveCarrier`: same Mobile Documents carrier order, exposed as a separate selectable route for A/B comparison.
- `mobilePhoneContainer`: uses an inode sweep to find a `com.apple.mobilephone` container, grants it through LocalStorage/fid, then checks its `Library/Caches/TelephonyUI-<version>` path.
- `appGroupContainer`: uses an inode sweep to find an App Group container, grants it through LocalStorage/fid, then checks its `Library/Caches/TelephonyUI-<version>` path.
- `mediaTraversal`: tries the PhotosFileProvider traversal on the requested cache path; on iOS 27 this ends at `stage=path-rejected` because TelephonyUI is not under Media or Containers.
- `mobilePhonePhotos`: runs an inode sweep, finds a `com.apple.mobilephone` container, then tries the PhotosFileProvider traversal on its `Library/Caches/TelephonyUI-<version>` path.
- `mobilePhoneContainerCreate`: grants the MobilePhone container, creates `Library/Caches` and `TelephonyUI-<version>` if needed, releases that grant, then re-grants the new directory.
- `appGroupPhotos`: runs an inode sweep, finds an App Group container, then tries the PhotosFileProvider traversal on its `Library/Caches/TelephonyUI-<version>` path.
- `appGroupContainerCreate`: grants an App Group container, creates `Library/Caches` and `TelephonyUI-<version>` if needed, releases that grant, then re-grants the new directory.
- `swissKnifeGrantChain`: grants the MobilePhone container through LocalStorage/fid, creates `Library/Caches` and `TelephonyUI-<version>`, releases the grant, then re-grants the new directory. This is the A route.
- `mobileDocumentsCarrier`: uses the Mobile Documents carrier route and then checks the TelephonyUI cache target. This is the B route.
- `hotd0gInodeSweep`: runs an inode sweep, selects an existing `TelephonyUI-*` folder when present, grants it through LocalStorage/fid without a bookmark, then checks it. This is the C route.
- `automatic`: tries the parent bookmark, PhotosFileProvider, target fid, parent fid, direct bookmark, then the Mobile Documents/Library route. It does not treat a resolved but different path as success.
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

## TelephonyUI folder discovery

NIME does not hardcode `TelephonyUI-8`. After a grant on `Library/Caches`, it lists the directory, collects names matching `TelephonyUI-<number>`, prefers the requested version, and otherwise uses the highest discovered version. If none exists, it creates `TelephonyUI-<version>` after a successful grant. Log lines include the discovered folders and the mkdir result.

## Route order

Selectable routes: bookmark on `Library/Caches` parent; Hotd0g blobswap traversal via `PhotosFileProvider`; LocalStorage/fid by inode (target and parent); direct bookmark on the target and on `Library`; SwissKnife Mobile Documents → Library → Caches. Automatic tries them in that order. Each route writes its own stage lines.

## File names

Theme files use the source name plus `en-{D}-{LETTERS}--white.png`, `en-{D}---white.png`, `other-{D}-{LETTERS}--white.png`, `other-{D}---white.png`, with `ru`/`uk` variants and `--white-bold` copies. Keys 0 and 1 have no letters. Keypad labels: 0 "+", 1 "", 2 "A B C", 3 "D E F", 4 "G H I", 5 "J K L", 6 "M N O", 7 "P Q R S", 8 "T U V", 9 "W X Y Z".

## Post-write hint

After a successful write, NIME shows a hint: reboot the iPhone (volume up + power, exit the menu) or press "Перезапустить рабочий стол".

Even verified file writes do not by themselves prove visual refresh inside TelephonyUI. Reopen the system passcode keypad and check the rendered keys separately. CI builds and simulator tests cannot validate a device-specific sandbox route or TelephonyUI regeneration.
