#import "Hotd0gShim.h"
#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <objc/message.h>

/// Ask LaunchServices to open Apple's PosterBoard application, matching KAMUI's
/// explicit post-import action. This does not claim that wallpaper discovery succeeded.
BOOL hd_open_posterboard(void) {
    dlopen("/System/Library/Frameworks/MobileCoreServices.framework/MobileCoreServices", RTLD_NOW);
    Class workspaceClass = NSClassFromString(@"LSApplicationWorkspace");
    if (!workspaceClass) return NO;

    SEL defaultWorkspace = NSSelectorFromString(@"defaultWorkspace");
    id workspace = ((id (*)(id, SEL))objc_msgSend)(workspaceClass, defaultWorkspace);
    if (!workspace) return NO;

    SEL openApplication = NSSelectorFromString(@"openApplicationWithBundleID:");
    return ((BOOL (*)(id, SEL, id))objc_msgSend)(workspace, openApplication, @"com.apple.PosterBoard");
}
