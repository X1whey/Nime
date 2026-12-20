#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Plain, bitfield-free config the Swift layer fills in. A flag of 0 leaves that
/// part of the status bar untouched.
typedef struct {
    int overrideCarrier;          char carrier[100];          // primary cellular name
    int overrideSecondaryCarrier; char secondaryCarrier[100]; // secondary SIM name
    int overrideTime;             char timeText[64];          // clock text
    int overrideBattery;          int batteryCapacity;        // 0–100 on the battery
    int overrideGSMBars;          int gsmBars;                // 0–4 primary signal bars
    int overrideSecondaryGSMBars; int secondaryGsmBars;       // 0–4 secondary signal bars
    int overrideWiFiBars;         int wifiBars;               // 0–3 Wi-Fi bars
    int overrideBreadcrumb;       char breadcrumb[256];       // the "← app" crumb title
} FacetStatusBarNativeConfig;

/// Serialized `StatusBarOverrideData` for the given config, ready to write to
/// the statusBarOverrides file.
NSData *FacetStatusBarOverrideData(FacetStatusBarNativeConfig config);

/// Size of the native struct, for sanity checks / diagnostics.
size_t FacetStatusBarOverrideDataSize(void);

/// Debug helper: decode a statusBarOverrides blob into readable fields.
NSDictionary *FacetStatusBarDescribe(NSData *data);

NS_ASSUME_NONNULL_END
