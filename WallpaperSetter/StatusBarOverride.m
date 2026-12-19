#import "StatusBarOverride.h"
#import <string.h>

// Layout of SpringBoard's StatusBarOverrideData on iOS 16-26, based on the
// publicly documented layout used by Nugget / Cowabunga Lite (GPL-3.0).
// The C compiler handles the bitfield ABI packing on arm64.
struct NIMEStatusBarRawData {
    bool itemIsEnabled[46];
    char timeString[64];
    char shortTimeString[64];
    char dateString[256];
    int GSMSignalStrengthRaw;
    int secondaryGSMSignalStrengthRaw;
    int GSMSignalStrengthBars;
    int secondaryGSMSignalStrengthBars;
    char serviceString[100];
    char secondaryServiceString[100];
    char serviceCrossfadeString[100];
    char secondaryServiceCrossfadeString[100];
    char serviceImages[2][100];
    char operatorDirectory[1024];
    unsigned int serviceContentType;
    unsigned int secondaryServiceContentType;
    unsigned int cellLowDataModeActive : 1;
    unsigned int secondaryCellLowDataModeActive : 1;
    int WiFiSignalStrengthRaw;
    int WiFiSignalStrengthBars;
    unsigned int WiFiLowDataModeActive : 1;
    unsigned int dataNetworkType;
    unsigned int secondaryDataNetworkType;
    int batteryCapacity;
    unsigned int batteryState;
    char batteryDetailString[150];
    int bluetoothBatteryCapacity;
    int thermalColor;
    unsigned int thermalSunlightMode : 1;
    unsigned int slowActivity : 1;
    unsigned int syncActivity : 1;
    char activityDisplayId[256];
    unsigned int bluetoothConnected : 1;
    unsigned int displayRawGSMSignal : 1;
    unsigned int displayRawWiFiSignal : 1;
    unsigned int locationIconType : 1;
    unsigned int voiceControlIconType : 2;
    unsigned int quietModeInactive : 1;
    unsigned int tetheringConnectionCount;
    unsigned int batterySaverModeActive : 1;
    unsigned int deviceIsRTL : 1;
    unsigned int lock : 1;
    char breadcrumbTitle[256];
    char breadcrumbSecondaryTitle[256];
    char personName[100];
    unsigned int electronicTollCollectionAvailable : 1;
    unsigned int radarAvailable : 1;
    unsigned int WiFiLinkWarning : 1;
    unsigned int WiFiSearching : 1;
    double backgroundActivityDisplayStartDate;
    unsigned int shouldShowEmergencyOnlyStatus : 1;
    unsigned int secondaryCellularConfigured : 1;
    char primaryServiceBadgeString[100];
    char secondaryServiceBadgeString[100];
    char quietModeImage[256];
    char quietModeName[256];
    unsigned int extra1 : 1;
};

struct NIMEStatusBarOverrideData {
    bool overrideItemIsEnabled[46];
    unsigned int overrideTimeString : 1;
    unsigned int overrideDateString : 1;
    unsigned int overrideGSMSignalStrengthRaw : 1;
    unsigned int overrideSecondaryGSMSignalStrengthRaw : 1;
    unsigned int overrideGSMSignalStrengthBars : 1;
    unsigned int overrideSecondaryGSMSignalStrengthBars : 1;
    unsigned int overrideServiceString : 1;
    unsigned int overrideSecondaryServiceString : 1;
    unsigned int overrideServiceImages : 2;
    unsigned int overrideOperatorDirectory : 1;
    unsigned int overrideServiceContentType : 1;
    unsigned int overrideSecondaryServiceContentType : 1;
    unsigned int overrideWiFiSignalStrengthRaw : 1;
    unsigned int overrideWiFiSignalStrengthBars : 1;
    unsigned int overrideDataNetworkType : 1;
    unsigned int overrideSecondaryDataNetworkType : 1;
    unsigned int disallowsCellularDataNetworkTypes : 1;
    unsigned int overrideBatteryCapacity : 1;
    unsigned int overrideBatteryState : 1;
    unsigned int overrideBatteryDetailString : 1;
    unsigned int overrideBluetoothBatteryCapacity : 1;
    unsigned int overrideThermalColor : 1;
    unsigned int overrideSlowActivity : 1;
    unsigned int overrideActivityDisplayId : 1;
    unsigned int overrideBluetoothConnected : 1;
    unsigned int overrideBreadcrumb : 1;
    unsigned int overrideLock;
    unsigned int overrideDisplayRawGSMSignal : 1;
    unsigned int overrideDisplayRawWiFiSignal : 1;
    unsigned int overridePersonName : 1;
    unsigned int overrideWiFiLinkWarning : 1;
    unsigned int overrideSecondaryCellularConfigured : 1;
    unsigned int overridePrimaryServiceBadgeString : 1;
    unsigned int overrideSecondaryServiceBadgeString : 1;
    unsigned int overrideQuietModeImage : 1;
    unsigned int overrideQuietModeName : 1;
    unsigned int overrideExtra1 : 1;
    struct NIMEStatusBarRawData values;
};

// StatusBarItem indexes used by SpringBoard's itemIsEnabled array.
static const int NIMEItemQuietMode = 2;
static const int NIMEItemCellularSignal = 4;
static const int NIMEItemWiFi = 8;
static const int NIMEItemCellularDataNetwork = 9;
static const int NIMEItemBattery = 12;
static const int NIMEItemBluetooth = 16;

static void NIMESetHidden(struct NIMEStatusBarOverrideData *data, int index, int hidden) {
    if (index < 0 || index >= 46 || !hidden) { return; }
    data->overrideItemIsEnabled[index] = 1;
    data->values.itemIsEnabled[index] = 0;
}

NSData *NIMEStatusBarOverridesData(NSData * _Nullable baseline,
                                   NIMEStatusBarConfig config,
                                   NSString * _Nullable carrier) {
    struct NIMEStatusBarOverrideData data;
    memset(&data, 0, sizeof(data));
    if (baseline.length == sizeof(data)) {
        memcpy(&data, baseline.bytes, sizeof(data));
    }

    if (config.overrideCarrier) {
        const char *text = carrier.UTF8String ?: "";
        data.overrideServiceString = 1;
        strlcpy(data.values.serviceString, text, sizeof(data.values.serviceString));
        strlcpy(data.values.serviceCrossfadeString, text, sizeof(data.values.serviceCrossfadeString));
    }
    if (config.overrideNetworkType) {
        data.overrideDataNetworkType = 1;
        data.values.dataNetworkType = config.networkType;
    }
    if (config.displayNumericSignal) {
        data.overrideDisplayRawGSMSignal = 1;
        data.values.displayRawGSMSignal = 1;
    }
    if (config.hideWiFi) { NIMESetHidden(&data, NIMEItemWiFi, 1); }
    if (config.hideBattery) { NIMESetHidden(&data, NIMEItemBattery, 1); }
    if (config.hideBluetooth) { NIMESetHidden(&data, NIMEItemBluetooth, 1); }
    if (config.hideSignal) { NIMESetHidden(&data, NIMEItemCellularSignal, 1); }
    if (config.hideFocus) { NIMESetHidden(&data, NIMEItemQuietMode, 1); }

    return [NSData dataWithBytes:&data length:sizeof(data)];
}

size_t NIMEStatusBarOverridesSize(void) {
    return sizeof(struct NIMEStatusBarOverrideData);
}

NSDictionary *NIMEStatusBarDescribe(NSData *data) {
    if (data.length != sizeof(struct NIMEStatusBarOverrideData)) {
        return @{ @"valid": @NO, @"size": @(data.length), @"expected": @(sizeof(struct NIMEStatusBarOverrideData)) };
    }
    const struct NIMEStatusBarOverrideData *d = (const struct NIMEStatusBarOverrideData *)data.bytes;
    NSMutableArray *hidden = [NSMutableArray array];
    for (int i = 0; i < 46; i++) {
        if (d->overrideItemIsEnabled[i] && !d->values.itemIsEnabled[i]) {
            [hidden addObject:@(i)];
        }
    }
    return @{
        @"valid": @YES,
        @"size": @(data.length),
        @"overrideCarrier": @(d->overrideServiceString),
        @"carrier": @(d->values.serviceString),
        @"carrierCrossfade": @(d->values.serviceCrossfadeString),
        @"overrideNetworkType": @(d->overrideDataNetworkType),
        @"networkType": @(d->values.dataNetworkType),
        @"overrideNumericSignal": @(d->overrideDisplayRawGSMSignal),
        @"numericSignal": @(d->values.displayRawGSMSignal),
        @"hiddenItems": hidden,
    };
}
