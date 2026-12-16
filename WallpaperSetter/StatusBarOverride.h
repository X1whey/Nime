#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Configuration applied on top of a baseline `statusBarOverrides` blob.
/// Set a flag to 0 to leave the matching baseline field untouched.
typedef struct {
    int overrideCarrier;
    int overrideNetworkType;
    unsigned int networkType;
    int displayNumericSignal;
    int hideWiFi;
    int hideBattery;
    int hideBluetooth;
    int hideSignal;
    int hideFocus;
} NIMEStatusBarConfig;

/// Builds a serialized `StatusBarOverrideData` blob for SpringBoard.
/// `baseline` is the original file captured before NIME's first change, if any.
NSData *NIMEStatusBarOverridesData(NSData * _Nullable baseline,
                                   NIMEStatusBarConfig config,
                                   NSString * _Nullable carrier);

/// Size of the native `StatusBarOverrideData` struct expected by SpringBoard.
size_t NIMEStatusBarOverridesSize(void);

/// Read-only decoder used for verification and tests.
NSDictionary *NIMEStatusBarDescribe(NSData *data);

NS_ASSUME_NONNULL_END
