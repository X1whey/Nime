#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Sets the torch LEDs through the private capture stream API.
/// whiteLevel / amberLevel: 0..100 brightness for each LED colour.
/// whiteBalance / amberBalance: 0..100 split between LED1 and LED2 for each colour
/// (0 = first LED only, 100 = second LED only, 50 = even split).
/// Returns a dictionary: ok (NSNumber), method (NSString, may be missing),
/// totalPack (NSString, may be missing) and log (NSArray<NSString *>).
NSDictionary<NSString *, id> *AmberLEDApply(int whiteLevel, int amberLevel,
                                            int whiteBalance, int amberBalance);

/// Turns both LED colours off and releases the camera stream and device.
/// Returns a log string.
NSString *AmberLEDTurnOff(void);

/// Runs diagnostics for frameworks, class, vendor, device, stream, properties,
/// ISP services and symbols, entitlements and mach lookups.
/// Returns a multi-line report.
NSString *AmberLEDDiagnostics(void);

NS_ASSUME_NONNULL_END
