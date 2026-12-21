#import "AmberLED.h"
#import <dlfcn.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <mach/mach.h>
#import <mach/task.h>
#import <unistd.h>
#import <string.h>

// Minimal CoreMedia base object layout used by the capture stream vtable.
// Matches the layout TrollLEDs relies on for iOS 11+.
typedef struct AmberCMBaseObject *AmberCMBaseObjectRef;
typedef OSStatus (*AmberCopyPropertyFn)(AmberCMBaseObjectRef object, CFStringRef key,
                                        CFAllocatorRef allocator, void *valueOut);
typedef OSStatus (*AmberSetPropertyFn)(AmberCMBaseObjectRef object, CFStringRef key, CFTypeRef value);

typedef struct {
    uint32_t version;
    size_t derivedStorageSize;
    void *equal;
    void *invalidate;
    void *finalize;
    void *copyDebugDescription;
    AmberCopyPropertyFn copyProperty;
    AmberSetPropertyFn setProperty;
    void *notificationBarrier;
    void *protocolTable;
} AmberCMBaseClass;

typedef struct {
    void *reserved;
    const AmberCMBaseClass *baseClass;
} AmberCMBaseVTable;

typedef const AmberCMBaseVTable *(*AmberGetVTableFn)(AmberCMBaseObjectRef object);

static id gVendor = nil;
static Class gVendorClass = nil;
static void *gDeviceRef = NULL;
static void *gStreamRef = NULL;
static int gClientID = 0;
static AmberSetPropertyFn gStreamSetProperty = NULL;
static AmberCopyPropertyFn gStreamCopyProperty = NULL;
static NSString *gActiveAPI = nil;
static NSObject *gAmberLock = nil;

__attribute__((constructor)) static void AmberLEDLockInit(void) {
    gAmberLock = [[NSObject alloc] init];
}

static NSString *AmberErrStr(NSString *step, int code) {
    return [NSString stringWithFormat:@"%@: error %d (%s)", step, code, strerror(code)];
}

static void AmberReleaseStream(NSMutableArray<NSString *> *log) {
    if (gStreamRef) {
        CFRelease((CFTypeRef)gStreamRef);
        gStreamRef = NULL;
        [log addObject:@"stream: released"];
    }
    gStreamSetProperty = NULL;
    gStreamCopyProperty = NULL;
    if (gDeviceRef) {
        CFRelease((CFTypeRef)gDeviceRef);
        gDeviceRef = NULL;
        [log addObject:@"device: released"];
    }
    gClientID = 0;
    gActiveAPI = nil;
}

static NSString *AmberSetStreamProperty(CFStringRef key, CFTypeRef value) {
    NSString *keyName = (__bridge NSString *)key;
    if (!gStreamRef) return [NSString stringWithFormat:@"%@: stream not open", keyName];
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    if (gStreamSetProperty) {
        @try {
            OSStatus st = gStreamSetProperty((AmberCMBaseObjectRef)gStreamRef, key, value);
            if (st == 0) return [NSString stringWithFormat:@"%@: ok (vtable setProperty)", keyName];
            [parts addObject:[NSString stringWithFormat:@"vtable status %d", st]];
        } @catch (NSException *e) {
            [parts addObject:[NSString stringWithFormat:@"vtable exception %@: %@", e.name, e.reason]];
        }
    }
    SEL setSel = NSSelectorFromString(@"setProperty:value:");
    BOOL (*responds)(void *, SEL, SEL) =
        (BOOL (*)(void *, SEL, SEL))(void *)objc_msgSend;
    if (responds(gStreamRef, @selector(respondsToSelector:), setSel)) {
        @try {
            int rc = ((int (*)(void *, SEL, CFStringRef, CFTypeRef))(void *)objc_msgSend)(
                gStreamRef, setSel, key, value);
            if (rc == 0) return [NSString stringWithFormat:@"%@: ok (objc setProperty)", keyName];
            [parts addObject:[NSString stringWithFormat:@"objc rc %d", rc]];
        } @catch (NSException *e) {
            [parts addObject:[NSString stringWithFormat:@"objc exception %@: %@", e.name, e.reason]];
        }
    }
    return [NSString stringWithFormat:@"%@: failed (%@)", keyName,
            parts.count ? [parts componentsJoinedByString:@", "] : @"no setter"];
}

static NSString *AmberCopyStreamPropertyDescription(CFStringRef key, OSStatus *statusOut) {
    if (!gStreamRef) return @"stream not open";
    SEL copySel = NSSelectorFromString(@"copyProperty:error:");
    BOOL (*responds)(void *, SEL, SEL) = (BOOL (*)(void *, SEL, SEL))(void *)objc_msgSend;
    if (gStreamCopyProperty) {
        CFTypeRef value = NULL;
        OSStatus st = gStreamCopyProperty((AmberCMBaseObjectRef)gStreamRef, key,
                                          kCFAllocatorDefault, &value);
        if (statusOut) *statusOut = st;
        if (value) {
            CFStringRef desc = CFCopyDescription(value);
            NSString *text = desc ? (__bridge_transfer NSString *)desc : @"(no description)";
            CFRelease(value);
            return [NSString stringWithFormat:@"status %d, value %@", st, text];
        }
        return [NSString stringWithFormat:@"status %d, value nil", st];
    }
    if (responds(gStreamRef, @selector(respondsToSelector:), copySel)) {
        const void *(*copyFn)(void *, SEL, CFStringRef, int *) =
            (const void *(*)(void *, SEL, CFStringRef, int *))(void *)objc_msgSend;
        int err = 0;
        const void *value = copyFn(gStreamRef, copySel, key, &err);
        if (statusOut) *statusOut = err;
        if (value) {
            CFStringRef desc = CFCopyDescription((CFTypeRef)value);
            NSString *text = desc ? (__bridge_transfer NSString *)desc : @"(no description)";
            CFRelease((CFTypeRef)value);
            return [NSString stringWithFormat:@"error %d, value %@", err, text];
        }
        return [NSString stringWithFormat:@"error %d, value nil", err];
    }
    if (statusOut) *statusOut = -1;
    return @"no stream property getter";
}

static NSString *AmberEnsureStream(NSMutableArray<NSString *> *log) {
    if (gStreamRef) return nil;

    if (!gVendor || !gVendorClass) {
        void *handle = dlopen("/System/Library/PrivateFrameworks/CMCapture.framework/CMCapture", RTLD_NOW);
        if (handle) {
            [log addObject:@"dlopen CMCapture: ok"];
        } else {
            const char *firstErr = dlerror();
            [log addObject:[NSString stringWithFormat:@"dlopen CMCapture: failed (%s)",
                            firstErr ? firstErr : "unknown"]];
            handle = dlopen("/System/Library/PrivateFrameworks/Celestial.framework/Celestial", RTLD_NOW);
            if (handle) {
                [log addObject:@"dlopen Celestial: ok"];
            } else {
                const char *secondErr = dlerror();
                [log addObject:[NSString stringWithFormat:@"dlopen Celestial: failed (%s)",
                                secondErr ? secondErr : "unknown"]];
            }
        }
        if (!handle) return @"camera framework is not available";

        Class cls = NSClassFromString(@"BWFigCaptureDeviceVendor");
        if (!cls) return @"BWFigCaptureDeviceVendor class not found";
        gVendorClass = cls;
        [log addObject:@"class BWFigCaptureDeviceVendor: found"];

        id vendor = nil;
        if ([cls respondsToSelector:NSSelectorFromString(@"sharedCaptureDeviceVendor")]) {
            vendor = ((id (*)(id, SEL))(void *)objc_msgSend)(
                (id)cls, NSSelectorFromString(@"sharedCaptureDeviceVendor"));
        } else if ([cls respondsToSelector:NSSelectorFromString(@"sharedInstance")]) {
            vendor = ((id (*)(id, SEL))(void *)objc_msgSend)(
                (id)cls, NSSelectorFromString(@"sharedInstance"));
        }
        if (!vendor) return @"vendor instance is nil";
        gVendor = vendor;
        [log addObject:@"vendor: ok"];
    }

    if (!gDeviceRef) {
        SEL defaultSel = NSSelectorFromString(
            @"copyDefaultVideoDeviceWithStealingBehavior:forPID:clientIDOut:"
            @"withDeviceAvailabilityChangedHandler:");
        if ([gVendorClass respondsToSelector:defaultSel]) {
            @try {
                gDeviceRef = ((void *(*)(id, SEL, int, pid_t, int *, id))(void *)objc_msgSend)(
                    (id)gVendorClass, defaultSel, 1, getpid(), &gClientID, nil);
                [log addObject:gDeviceRef ? @"device: copyDefaultVideoDevice ok"
                                          : @"device: copyDefaultVideoDevice returned nil"];
            } @catch (NSException *e) {
                [log addObject:[NSString stringWithFormat:@"device: exception %@: %@", e.name, e.reason]];
            }
        } else {
            [log addObject:@"device: copyDefaultVideoDevice selector unavailable"];
        }
    }

    if (!gDeviceRef && gVendor) {
        SEL regSel = NSSelectorFromString(
            @"registerClientWithPID:clientDescription:clientPriority:"
            @"canStealFromClientsWithSamePriority:deviceSharingWithOtherClientsAllowed:"
            @"clientType:deviceAvailabilityChangedHandler:");
        if ([gVendor respondsToSelector:regSel]) {
            gClientID = ((int (*)(id, SEL, pid_t, id, int, BOOL, BOOL, int, id))(void *)objc_msgSend)(
                gVendor, regSel, getpid(), @"NIME Amber", 1, NO, YES, 1, nil);
            [log addObject:[NSString stringWithFormat:@"client: registerClientWithPID -> %d", gClientID]];
        } else {
            SEL regSel2 = NSSelectorFromString(
                @"registerClientWithPID:clientDescription:clientPriority:"
                @"canStealFromClientsWithSamePriority:deviceSharingWithOtherClientsAllowed:"
                @"deviceAvailabilityChangedHandler:");
            if ([gVendor respondsToSelector:regSel2]) {
                gClientID = ((int (*)(id, SEL, pid_t, id, int, BOOL, BOOL, id))(void *)objc_msgSend)(
                    gVendor, regSel2, getpid(), @"NIME Amber", 1, NO, YES, nil);
                [log addObject:[NSString stringWithFormat:@"client: registerClientWithPID (legacy) -> %d", gClientID]];
            } else {
                [log addObject:@"client: registerClientWithPID selectors unavailable"];
            }
        }
        if (gClientID != 0) {
            SEL devSel = NSSelectorFromString(@"copyDeviceForClient:informClientWhenDeviceAvailableAgain:error:");
            int err = 0;
            if ([gVendor respondsToSelector:devSel]) {
                gDeviceRef = ((void *(*)(id, SEL, int, BOOL, int *))(void *)objc_msgSend)(
                    gVendor, devSel, gClientID, NO, &err);
                [log addObject:gDeviceRef ? @"device: copyDeviceForClient ok"
                                          : AmberErrStr(@"device: copyDeviceForClient failed", err)];
            } else {
                SEL devSel2 = NSSelectorFromString(@"copyDeviceForClient:error:");
                if ([gVendor respondsToSelector:devSel2]) {
                    gDeviceRef = ((void *(*)(id, SEL, int, int *))(void *)objc_msgSend)(
                        gVendor, devSel2, gClientID, &err);
                    [log addObject:gDeviceRef ? @"device: copyDeviceForClient (2) ok"
                                              : AmberErrStr(@"device: copyDeviceForClient (2) failed", err)];
                }
            }
        }
    }

    if (!gDeviceRef) return @"camera device is unavailable (camera may be busy)";

    if (!gStreamRef) {
        SEL flashSel = NSSelectorFromString(@"copyStreamForFlashlightWithPosition:deviceType:forDevice:");
        SEL genericSel = NSSelectorFromString(@"copyStreamWithPosition:deviceType:forDevice:");
        if ([gVendorClass respondsToSelector:flashSel]) {
            @try {
                gStreamRef = ((void *(*)(id, SEL, int, int, void *))(void *)objc_msgSend)(
                    (id)gVendorClass, flashSel, 1, 2, gDeviceRef);
                if (gStreamRef) [log addObject:@"stream: copyStreamForFlashlight position=1 type=2 ok"];
            } @catch (NSException *e) {
                [log addObject:[NSString stringWithFormat:@"stream: exception %@: %@", e.name, e.reason]];
            }
        }
        if (!gStreamRef && [gVendorClass respondsToSelector:genericSel]) {
            @try {
                gStreamRef = ((void *(*)(id, SEL, int, int, void *))(void *)objc_msgSend)(
                    (id)gVendorClass, genericSel, 1, 2, gDeviceRef);
                if (gStreamRef) [log addObject:@"stream: copyStreamWithPosition position=1 type=2 ok"];
            } @catch (NSException *e) {
                [log addObject:[NSString stringWithFormat:@"stream: exception %@: %@", e.name, e.reason]];
            }
        }
        if (!gStreamRef && gVendor) {
            SEL vendorStreamSel = NSSelectorFromString(
                @"copyStreamFromDevice:position:deviceType:deviceClientPriority:"
                @"allowsStreamControlLoss:error:");
            if ([gVendor respondsToSelector:vendorStreamSel]) {
                int err = 0;
                gStreamRef = ((void *(*)(id, SEL, void *, int, int, int, BOOL, int *))(void *)objc_msgSend)(
                    gVendor, vendorStreamSel, gDeviceRef, 1, 2, 0, YES, &err);
                [log addObject:gStreamRef ? @"stream: copyStreamFromDevice ok"
                                          : AmberErrStr(@"stream: copyStreamFromDevice failed", err)];
            }
        }
    }

    if (!gStreamRef) return @"flashlight stream is unavailable";

    if (!gStreamSetProperty) {
        void *cm = dlopen("/System/Library/Frameworks/CoreMedia.framework/CoreMedia", RTLD_NOW);
        AmberGetVTableFn getVTable = cm ? (AmberGetVTableFn)dlsym(cm, "CMBaseObjectGetVTable") : NULL;
        if (!getVTable) {
            getVTable = (AmberGetVTableFn)dlsym(RTLD_DEFAULT, "CMBaseObjectGetVTable");
        }
        if (getVTable) {
            const AmberCMBaseVTable *vtable = getVTable((AmberCMBaseObjectRef)gStreamRef);
            if (vtable && vtable->baseClass) {
                gStreamSetProperty = vtable->baseClass->setProperty;
                gStreamCopyProperty = vtable->baseClass->copyProperty;
                [log addObject:[NSString stringWithFormat:@"stream vtable: setProperty=%s copyProperty=%s",
                                gStreamSetProperty ? "found" : "missing",
                                gStreamCopyProperty ? "found" : "missing"]];
            } else {
                [log addObject:@"stream vtable: baseClass is nil"];
            }
        } else {
            [log addObject:@"stream vtable: CMBaseObjectGetVTable not found"];
        }
    }
    return nil;
}

static int AmberClampPercent(int value) {
    if (value < 0) return 0;
    if (value > 100) return 100;
    return value;
}

NSDictionary<NSString *, id> *AmberLEDApply(int whiteLevel, int amberLevel,
                                            int whiteBalance, int amberBalance) {
    NSMutableArray<NSString *> *log = [NSMutableArray array];
    int white = AmberClampPercent(whiteLevel);
    int amber = AmberClampPercent(amberLevel);
    int wb = AmberClampPercent(whiteBalance);
    int ab = AmberClampPercent(amberBalance);

    int white1 = (white * (100 - wb) + 50) / 100;
    int white2 = white - white1;
    int amber1 = (amber * (100 - ab) + 50) / 100;
    int amber2 = amber - amber1;

    int w1 = (white1 * 255 + 50) / 100;
    int w2 = (white2 * 255 + 50) / 100;
    int a1 = (amber1 * 255 + 50) / 100;
    int a2 = (amber2 * 255 + 50) / 100;
    uint32_t packed = ((uint32_t)w1 << 24) | ((uint32_t)w2 << 16) | ((uint32_t)a1 << 8) | (uint32_t)a2;

    [log addObject:[NSString stringWithFormat:@"levels: white=%d%% (W1=%d W2=%d), amber=%d%% (A1=%d A2=%d)",
                    white, w1, w2, amber, a1, a2]];
    [log addObject:[NSString stringWithFormat:@"packed White1/White2/Amber1/Amber2 = 0x%08X", packed]];

    @synchronized (gAmberLock) {
        NSString *acquireError = AmberEnsureStream(log);
        if (acquireError) {
            [log addObject:[NSString stringWithFormat:@"setup failed: %@", acquireError]];
            AmberReleaseStream(log);
            return @{ @"ok": @NO, @"log": log, @"method": @"none", @"totalPack": @"-" };
        }

        NSString *succeededMethod = nil;
        if (white == 0 && amber == 0) {
            for (int attempt = 0; attempt < 2 && !succeededMethod; attempt++) {
                NSString *result = nil;
                if (attempt == 0) {
                    NSDictionary *zeros = @{
                        @"CoolLED0Level": @0, @"CoolLED1Level": @0,
                        @"WarmLED0Level": @0, @"WarmLED1Level": @0
                    };
                    result = AmberSetStreamProperty(CFSTR("TorchManualParameters"),
                                                    (__bridge CFTypeRef)zeros);
                } else {
                    result = AmberSetStreamProperty(CFSTR("TorchLevel"), (__bridge CFTypeRef)@0);
                }
                [log addObject:result];
                if ([result containsString:@": ok"]) succeededMethod = result;
            }
            if (!succeededMethod) {
                AmberReleaseStream(log);
                return @{ @"ok": @NO, @"log": log, @"method": @"none", @"totalPack": @"-" };
            }
            AmberReleaseStream(log);
            return @{ @"ok": @YES, @"log": log, @"method": succeededMethod, @"totalPack": @"-" };
        }

        // 1. TorchManualParameters dictionary (TrollLEDs quad-manual API).
        NSDictionary *manual = @{
            @"CoolLED0Level": @(w1),
            @"CoolLED1Level": @(w2),
            @"WarmLED0Level": @(a1),
            @"WarmLED1Level": @(a2)
        };
        NSString *manualResult = AmberSetStreamProperty(CFSTR("TorchManualParameters"),
                                                        (__bridge CFTypeRef)manual);
        [log addObject:manualResult];
        if ([manualResult containsString:@": ok"]) {
            succeededMethod = manualResult;
            gActiveAPI = @"TorchManualParameters (Cool/Warm dictionary)";
        }

        // 2. TorchManualParameters with a packed 32-bit NSNumber.
        if (!succeededMethod) {
            NSString *packedResult = AmberSetStreamProperty(CFSTR("TorchManualParameters"),
                                                            (__bridge CFTypeRef)@(packed));
            [log addObject:packedResult];
            if ([packedResult containsString:@": ok"]) {
                succeededMethod = packedResult;
                gActiveAPI = @"TorchManualParameters (packed 32-bit)";
            }
        }

        // 3. Legacy dual-LED path: TorchLevel + TorchColor.
        if (!succeededMethod) {
            NSNumber *level = @((double)MAX(white, amber) / 100.0);
            NSString *levelResult = AmberSetStreamProperty(CFSTR("TorchLevel"),
                                                           (__bridge CFTypeRef)level);
            [log addObject:levelResult];
            int total = white + amber;
            int warmPercentile = total > 0 ? (amber * 100 + total / 2) / total : 0;
            NSDictionary *color = @{ @"WarmLEDPercentile": @(warmPercentile) };
            NSString *colorResult = AmberSetStreamProperty(CFSTR("TorchColor"),
                                                           (__bridge CFTypeRef)color);
            [log addObject:colorResult];
            if ([levelResult containsString:@": ok"] || [colorResult containsString:@": ok"]) {
                succeededMethod = [NSString stringWithFormat:@"%@; %@", levelResult, colorResult];
                gActiveAPI = @"TorchLevel + TorchColor (legacy dual-LED)";
            }
        }

        if (succeededMethod) {
            [log addObject:[NSString stringWithFormat:@"applied via %@", gActiveAPI ?: @"unknown"]];
            return @{ @"ok": @YES, @"log": log, @"method": succeededMethod,
                      @"totalPack": [NSString stringWithFormat:@"0x%08X", packed] };
        }

        [log addObject:@"all LED write attempts failed"];
        AmberReleaseStream(log);
        return @{ @"ok": @NO, @"log": log, @"method": @"none",
                  @"totalPack": [NSString stringWithFormat:@"0x%08X", packed] };
    }
}

NSString *AmberLEDTurnOff(void) {
    NSMutableArray<NSString *> *log = [NSMutableArray array];
    @synchronized (gAmberLock) {
        if (gStreamRef) {
            NSDictionary *zeros = @{
                @"CoolLED0Level": @0, @"CoolLED1Level": @0,
                @"WarmLED0Level": @0, @"WarmLED1Level": @0
            };
            [log addObject:AmberSetStreamProperty(CFSTR("TorchManualParameters"),
                                                  (__bridge CFTypeRef)zeros)];
            [log addObject:AmberSetStreamProperty(CFSTR("TorchLevel"), (__bridge CFTypeRef)@0)];
            [log addObject:AmberSetStreamProperty(CFSTR("TorchColor"),
                                                  (__bridge CFTypeRef)@{ @"WarmLEDPercentile": @0 })];
        } else {
            [log addObject:@"torch off: stream was not open"];
        }
        AmberReleaseStream(log);
    }
    return [log componentsJoinedByString:@"\n"];
}

static NSString *AmberEntitlementCheck(NSString *key) {
    void *sec = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_NOW);
    if (!sec) return [NSString stringWithFormat:@"Security framework unavailable (%s)", dlerror() ?: "unknown"];
    void *(*createTask)(void) = (void *(*)(void))dlsym(sec, "SecTaskCreateFromSelf");
    CFTypeRef (*copyEnt)(void *, CFStringRef, void **) =
        (CFTypeRef (*)(void *, CFStringRef, void **))dlsym(sec, "SecTaskCopyValueForEntitlement");
    if (!createTask || !copyEnt) return @"SecTask API symbols not found";
    void *task = createTask();
    if (!task) return @"SecTaskCreateFromSelf returned nil";
    void *error = NULL;
    CFTypeRef value = copyEnt(task, (__bridge CFStringRef)key, &error);
    if (value) {
        CFStringRef desc = CFCopyDescription(value);
        NSString *text = desc ? (__bridge_transfer NSString *)desc : @"(no description)";
        CFRelease(value);
        return text;
    }
    if (error) {
        CFStringRef desc = CFCopyDescription((CFTypeRef)error);
        NSString *text = desc ? (__bridge_transfer NSString *)desc : @"no value";
        CFRelease((CFTypeRef)error);
        return [NSString stringWithFormat:@"missing (%@)", text];
    }
    return @"missing (nil)";
}

static void AmberCheckMachLookup(NSString *service, NSMutableArray<NSString *> *lines) {
    int (*lookup)(mach_port_t, const char *, mach_port_t *) =
        (int (*)(mach_port_t, const char *, mach_port_t *))dlsym(RTLD_DEFAULT, "bootstrap_look_up");
    if (!lookup) {
        [lines addObject:[NSString stringWithFormat:@"mach lookup %@: bootstrap_look_up symbol not found", service]];
        return;
    }
    mach_port_t bootstrap = MACH_PORT_NULL;
    kern_return_t bootStatus = task_get_bootstrap_port(mach_task_self(), &bootstrap);
    if (bootStatus != KERN_SUCCESS) {
        [lines addObject:[NSString stringWithFormat:@"mach lookup %@: task_get_bootstrap_port failed (%d)", service, bootStatus]];
        return;
    }
    mach_port_t port = MACH_PORT_NULL;
    int rc = lookup(bootstrap, service.UTF8String, &port);
    if (rc == 0 && port != MACH_PORT_NULL) {
        mach_port_deallocate(mach_task_self(), port);
        [lines addObject:[NSString stringWithFormat:@"mach lookup %@: ok", service]];
    } else {
        [lines addObject:[NSString stringWithFormat:@"mach lookup %@: failed (code %d)", service, rc]];
    }
}

NSString *AmberLEDDiagnostics(void) {
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    [lines addObject:[NSString stringWithFormat:@"system: iOS %@",
                      [[NSProcessInfo processInfo] operatingSystemVersionString]]];

    void *cm = dlopen("/System/Library/PrivateFrameworks/CMCapture.framework/CMCapture", RTLD_NOW);
    if (cm) {
        [lines addObject:@"dlopen CMCapture: ok"];
    } else {
        const char *err = dlerror();
        [lines addObject:[NSString stringWithFormat:@"dlopen CMCapture: failed (%s)", err ? err : "unknown"]];
    }
    void *cel = dlopen("/System/Library/PrivateFrameworks/Celestial.framework/Celestial", RTLD_NOW);
    if (cel) {
        [lines addObject:@"dlopen Celestial: ok"];
    } else {
        const char *err = dlerror();
        [lines addObject:[NSString stringWithFormat:@"dlopen Celestial: failed (%s)", err ? err : "unknown"]];
    }

    Class cls = NSClassFromString(@"BWFigCaptureDeviceVendor");
    [lines addObject:[NSString stringWithFormat:@"class BWFigCaptureDeviceVendor: %@", cls ? @"found" : @"not found"]];
    if (cls) {
        NSArray<NSString *> *selectors = @[
            @"sharedCaptureDeviceVendor",
            @"sharedInstance",
            @"copyDefaultVideoDeviceWithStealingBehavior:forPID:clientIDOut:withDeviceAvailabilityChangedHandler:",
            @"copyStreamForFlashlightWithPosition:deviceType:forDevice:",
            @"copyStreamWithPosition:deviceType:forDevice:",
            @"registerClientWithPID:clientDescription:clientPriority:canStealFromClientsWithSamePriority:deviceSharingWithOtherClientsAllowed:clientType:deviceAvailabilityChangedHandler:",
            @"copyDeviceForClient:informClientWhenDeviceAvailableAgain:error:",
            @"copyStreamFromDevice:position:deviceType:deviceClientPriority:allowsStreamControlLoss:error:"
        ];
        for (NSString *name in selectors) {
            BOOL found = [cls respondsToSelector:NSSelectorFromString(name)] ||
                ([gVendor respondsToSelector:NSSelectorFromString(name)] && gVendor != nil);
            [lines addObject:[NSString stringWithFormat:@"selector %@: %@", name, found ? @"found" : @"missing"]];
        }
    }

    @synchronized (gAmberLock) {
        NSMutableArray<NSString *> *setupLog = [NSMutableArray array];
        NSString *acquireError = AmberEnsureStream(setupLog);
        [lines addObjectsFromArray:setupLog];
        [lines addObject:[NSString stringWithFormat:@"stream setup: %@", acquireError ?: @"ok"]];
        if (!acquireError && gStreamRef) {
            OSStatus getStatus = 0;
            NSString *manual = AmberCopyStreamPropertyDescription(CFSTR("TorchManualParameters"), &getStatus);
            [lines addObject:[NSString stringWithFormat:@"get TorchManualParameters: %@", manual]];
            NSString *level = AmberCopyStreamPropertyDescription(CFSTR("TorchLevel"), &getStatus);
            [lines addObject:[NSString stringWithFormat:@"get TorchLevel: %@", level]];
            NSString *segment = AmberCopyStreamPropertyDescription(CFSTR("TorchSegmentParameters"), &getStatus);
            [lines addObject:[NSString stringWithFormat:@"get TorchSegmentParameters: %@", segment]];
        }
        AmberReleaseStream(lines);
    }

    void *iokit = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW);
    if (!iokit) {
        const char *err = dlerror();
        [lines addObject:[NSString stringWithFormat:@"dlopen IOKit: failed (%s)", err ? err : "unknown"]];
    } else {
        [lines addObject:@"dlopen IOKit: ok"];
        mach_port_t *masterPort = (mach_port_t *)dlsym(iokit, "kIOMasterPortDefault");
        if (!masterPort) masterPort = (mach_port_t *)dlsym(iokit, "kIOMainPortDefault");
        CFMutableDictionaryRef (*matching)(const char *) =
            (CFMutableDictionaryRef (*)(const char *))dlsym(iokit, "IOServiceMatching");
        mach_port_t (*getService)(mach_port_t, CFDictionaryRef) =
            (mach_port_t (*)(mach_port_t, CFDictionaryRef))dlsym(iokit, "IOServiceGetMatchingService");
        kern_return_t (*release)(mach_port_t) =
            (kern_return_t (*)(mach_port_t))dlsym(iokit, "IOObjectRelease");
        if (!masterPort || !matching || !getService || !release) {
            [lines addObject:@"IOKit symbols: missing"];
        } else {
            int versions[] = {6, 9, 10, 13, 16};
            int detected = 0;
            for (size_t i = 0; i < sizeof(versions) / sizeof(versions[0]); i++) {
                char name[24];
                snprintf(name, sizeof(name), "AppleH%dCamIn", versions[i]);
                mach_port_t port = getService(*masterPort, matching(name));
                if (port) {
                    [lines addObject:[NSString stringWithFormat:@"IOKit %s: found", name]];
                    release(port);
                    if (!detected) detected = versions[i];
                } else {
                    [lines addObject:[NSString stringWithFormat:@"IOKit %s: not found", name]];
                }
            }
            [lines addObject:[NSString stringWithFormat:@"ISP detected: %@",
                              detected ? [NSString stringWithFormat:@"AppleH%dCamIn", detected] : @"none"]];
            if (detected) {
                char path[80];
                snprintf(path, sizeof(path), "/System/Library/MediaCapture/H%dISP.mediacapture", detected);
                void *isp = dlopen(path, RTLD_NOW);
                if (isp) {
                    [lines addObject:[NSString stringWithFormat:@"dlopen H%dISP: ok", detected]];
                    char symbol1[96];
                    snprintf(symbol1, sizeof(symbol1),
                             "__ZN6H%dISP12H%dISPDevice27SetIndividualTorchLEDLevelsEjj",
                             detected, detected);
                    void *sym1 = dlsym(isp, symbol1);
                    [lines addObject:[NSString stringWithFormat:@"symbol SetIndividualTorchLEDLevels: %@",
                                      sym1 ? @"found" : @"missing"]];
                    char symbol2[110];
                    snprintf(symbol2, sizeof(symbol2),
                             "__ZN6H%dISP12H%dISPDevice24SetSegmentTorchLEDLevelsEjhhhPKtPKy",
                             detected, detected);
                    void *sym2 = dlsym(isp, symbol2);
                    [lines addObject:[NSString stringWithFormat:@"symbol SetSegmentTorchLEDLevels: %@",
                                      sym2 ? @"found" : @"missing"]];
                } else {
                    const char *err = dlerror();
                    [lines addObject:[NSString stringWithFormat:@"dlopen H%dISP: failed (%s)",
                                      detected, err ? err : "unknown"]];
                }
            }
        }
        dlclose(iokit);
    }

    NSArray<NSString *> *entitlements = @[
        @"com.apple.camera.iokit-user-access",
        @"com.apple.security.exception.iokit-user-client-class",
        @"com.apple.security.exception.mach-lookup.global-name",
        @"platform-application",
        @"no-sandbox"
    ];
    for (NSString *key in entitlements) {
        [lines addObject:[NSString stringWithFormat:@"entitlement %@: %@", key, AmberEntitlementCheck(key)]];
    }

    NSArray<NSString *> *services = @[
        @"com.apple.applecamerad",
        @"com.apple.appleh6camerad",
        @"com.apple.appleh9camerad",
        @"com.apple.appleh10camerad",
        @"com.apple.appleh13camerad",
        @"com.apple.appleh16camerad"
    ];
    for (NSString *service in services) {
        AmberCheckMachLookup(service, lines);
    }

    return [lines componentsJoinedByString:@"\n"];
}
