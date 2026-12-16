# Passcode-theme access diagnostics

Passcode themes and PosterBoard wallpaper descriptors are different operations. A successful wallpaper install, a connected VoiceShortcuts control channel, or a consumed sandbox extension alone does **not** prove that a `TelephonyUI-<version>` cache was writable or that passcode PNGs changed.

## Route boundaries

- `hotd0g`: single route. XPC to `com.apple.siri.VoiceShortcuts.xpc` using the real `VCVoiceShortcutManagerXPCInterface`; `resolveBookmarkData:completion:` is called with the three-argument reply `(FPSandboxingURLWrapper *, NSData *, NSError *)`. A carrier bookmark on `/private/var/mobile/Library/Mobile Documents/com~apple~CloudDocs` supplies the integrity blob and a real domain UUID; its `0x2070` FileProvider identifier is rebuilt with `RebuildWithKey`, swapping provider/item while keeping the blob. Containers and Media are reached through `PhotosFileProvider` path traversal; `/private/var/mobile/Library` (including Caches) is reached through `LocalStorage` with `fid=<inode>` from the inode sweep. No MCM/partDomain route, no KFD, DarkSword, libxpf, and no direct vnode manipulation.

Hotd0g research referenced from the GPL-licensed hotd0g project (github.com/lostfnm/hotd0g). NIME retains the upstream license and notices.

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

NIME does not create `TelephonyUI-*` folders in its own container. It uses an existing `TelephonyUI-<version>` cache discovered after the Caches grant, preferring the requested version and otherwise the highest discovered version. If no such folder exists, the operation stops with `noCompatibleCache` instead of creating one.

## Route order

Selectable routes: a single hotd0g route. `accessibleCache` tries these variants in order, releasing each failed grant, and stops at the first granted + writable + directory result:

1. `fid-caches` — parent walk from a brute-forced `/private/var/mobile` root, taking each child inode from `d_ino`, ending in `/private/var/mobile/Library/Caches`.
2. `fid-library` — same parent walk ending in `/private/var/mobile/Library`.
3. `fid-mobile` — same parent walk ending in `/private/var/mobile`.
4. `fid-telephonyui-direct` — same parent walk ending in the `TelephonyUI-<version>` directory.
5. `photos-5dot`, `photos-4dot`, `photos-6dot` — PhotosFileProvider traversal items with 5, 4, and 6 `../` components targeting `Library/Caches/TelephonyUI-<version>`.
6. `symlink-bookmark` — a symlink in the app container to the cache, granted as a normal bookmark.
7. `mobile-documents-library-route` — Mobile Documents grant kept alive, then Library and target.

Each attempt writes `stage=variant-<name> inode=... inodeSource=... resolved=... tokenClass=... writable=... entries=... errno=... granted=...`.

## File names

Theme files use the source name plus `en-{D}-{LETTERS}--white.png`, `en-{D}---white.png`, `other-{D}-{LETTERS}--white.png`, `other-{D}---white.png`, with `ru`/`uk` variants and `--white-bold` copies. Keys 0 and 1 have no letters. Keypad labels: 0 "+", 1 "", 2 "A B C", 3 "D E F", 4 "G H I", 5 "J K L", 6 "M N O", 7 "P Q R S", 8 "T U V", 9 "W X Y Z".

## Post-write hint

After a successful write, NIME shows a hint: reboot the iPhone (volume up + power, exit the menu) or press "Перезапустить рабочий стол".

Even verified file writes do not by themselves prove visual refresh inside TelephonyUI. Reopen the system passcode keypad and check the rendered keys separately. CI builds and simulator tests cannot validate a device-specific sandbox route or TelephonyUI regeneration.
