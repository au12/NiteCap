#import "KeyboardBridge.h"
#import <IOKit/IOKitLib.h>
#import <dlfcn.h>

// Declared by CoreBrightness. Every call is checked with respondsToSelector: first.
@protocol NCBrightnessClient <NSObject>
- (NSArray *)copyKeyboardBacklightIDs;
- (BOOL)isKeyboardBuiltIn:(unsigned long long)keyboard;
- (float)brightnessForKeyboard:(unsigned long long)keyboard;
- (BOOL)setBrightness:(float)value fadeSpeed:(int)speed commit:(BOOL)commit forKeyboard:(unsigned long long)keyboard;
- (BOOL)isAutoBrightnessEnabledForKeyboard:(unsigned long long)keyboard;
- (BOOL)enableAutoBrightness:(BOOL)on forKeyboard:(unsigned long long)keyboard;
- (BOOL)suspendIdleDimming:(BOOL)on forKeyboard:(unsigned long long)keyboard;
- (double)idleDimTimeForKeyboard:(unsigned long long)keyboard;
- (BOOL)isBacklightSuppressedOnKeyboard:(unsigned long long)keyboard;
- (BOOL)isBacklightDimmedOnKeyboard:(unsigned long long)keyboard;
@end

static Class ClientClass(void) {
    static Class cls;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY);
        cls = NSClassFromString(@"KeyboardBrightnessClient");
    });
    return cls;
}

@implementation NCKeyboard {
    id<NCBrightnessClient> _client;
    unsigned long long _keyboard;
    io_service_t _light;
}

+ (NSArray<NSString *> *)missingCalls {
    Class cls = ClientClass();
    if (!cls) return @[ @"KeyboardBrightnessClient" ];
    NSMutableArray *missing = [NSMutableArray array];
    for (NSString *name in @[ @"copyKeyboardBacklightIDs", @"brightnessForKeyboard:",
                              @"setBrightness:fadeSpeed:commit:forKeyboard:", @"isAutoBrightnessEnabledForKeyboard:",
                              @"enableAutoBrightness:forKeyboard:", @"suspendIdleDimming:forKeyboard:",
                              @"idleDimTimeForKeyboard:", @"isBacklightSuppressedOnKeyboard:", @"isBacklightDimmedOnKeyboard:" ]) {
        if (![cls instancesRespondToSelector:NSSelectorFromString(name)]) [missing addObject:name];
    }
    return missing;
}

- (instancetype)init {
    if ((self = [super init])) [self reconnect];
    return self;
}

- (void)dealloc {
    if (_light) IOObjectRelease(_light);
}

- (BOOL)reconnect {
    _connected = NO;
    _keyboard = 0;
    @try {
        _client = [[ClientClass() alloc] init];
        if ([_client respondsToSelector:@selector(copyKeyboardBacklightIDs)]) {
            NSArray *ids = [_client copyKeyboardBacklightIDs];
            for (id item in ids) {
                if (![item isKindOfClass:NSNumber.class]) continue;
                unsigned long long candidate = [item unsignedLongLongValue];
                BOOL builtIn = ![_client respondsToSelector:@selector(isKeyboardBuiltIn:)] || [_client isKeyboardBuiltIn:candidate];
                if (builtIn) { _keyboard = candidate; _connected = YES; break; }
            }
        }
    } @catch (NSException *e) {
        _connected = NO;
    }
    [self findLight];
    return _connected;
}

- (void)findLight {
    if (_light) { IOObjectRelease(_light); _light = 0; }
    _light = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceNameMatching("kbd-backlight"));
}

- (BOOL)setBrightness:(float)value fadeMilliseconds:(int)milliseconds {
    if (!_connected || ![_client respondsToSelector:@selector(setBrightness:fadeSpeed:commit:forKeyboard:)]) return NO;
    @try { return [_client setBrightness:value fadeSpeed:milliseconds commit:YES forKeyboard:_keyboard]; }
    @catch (NSException *e) { return NO; }
}

- (float)brightness {
    if (!_connected || ![_client respondsToSelector:@selector(brightnessForKeyboard:)]) return -1;
    @try { return [_client brightnessForKeyboard:_keyboard]; }
    @catch (NSException *e) { return -1; }
}

- (NSInteger)hardwareStep {
    if (!_light) return -1;
    CFTypeRef value = IORegistryEntryCreateCFProperty(_light, CFSTR("high-period"), kCFAllocatorDefault, 0);
    if (!value) return -1;
    long long step = -1;
    if (CFGetTypeID(value) == CFNumberGetTypeID()) {
        CFNumberGetValue(value, kCFNumberLongLongType, &step);
    } else if (CFGetTypeID(value) == CFDataGetTypeID() && CFDataGetLength(value) >= 4) {
        uint32_t raw = 0;
        CFDataGetBytes(value, CFRangeMake(0, 4), (UInt8 *)&raw);
        step = raw;
    }
    CFRelease(value);
    return (NSInteger)step;
}

- (BOOL)autoBrightness {
    if (!_connected || ![_client respondsToSelector:@selector(isAutoBrightnessEnabledForKeyboard:)]) return NO;
    @try { return [_client isAutoBrightnessEnabledForKeyboard:_keyboard]; } @catch (NSException *e) { return NO; }
}

- (void)setAutoBrightness:(BOOL)on {
    if (!_connected || ![_client respondsToSelector:@selector(enableAutoBrightness:forKeyboard:)]) return;
    @try { [_client enableAutoBrightness:on forKeyboard:_keyboard]; } @catch (NSException *e) {}
}

- (BOOL)suppressed {
    if (!_connected || ![_client respondsToSelector:@selector(isBacklightSuppressedOnKeyboard:)]) return NO;
    @try { return [_client isBacklightSuppressedOnKeyboard:_keyboard]; } @catch (NSException *e) { return NO; }
}

- (BOOL)idleDimmed {
    if (!_connected || ![_client respondsToSelector:@selector(isBacklightDimmedOnKeyboard:)]) return NO;
    @try { return [_client isBacklightDimmedOnKeyboard:_keyboard]; } @catch (NSException *e) { return NO; }
}

- (double)idleTimeout {
    if (!_connected || ![_client respondsToSelector:@selector(idleDimTimeForKeyboard:)]) return 0;
    @try { return [_client idleDimTimeForKeyboard:_keyboard]; } @catch (NSException *e) { return 0; }
}

- (void)suspendIdleDimming:(BOOL)suspend {
    if (!_connected || ![_client respondsToSelector:@selector(suspendIdleDimming:forKeyboard:)]) return;
    @try { [_client suspendIdleDimming:suspend forKeyboard:_keyboard]; } @catch (NSException *e) {}
}

- (NSString *)hardwareSummary {
    NSMutableString *out = [NSMutableString string];
    NSArray *missing = [NCKeyboard missingCalls];
    [out appendFormat:@"CoreBrightness calls: %@\n", missing.count ? [@"missing " stringByAppendingString:[missing componentsJoinedByString:@", "]] : @"all there"];
    [out appendFormat:@"built-in keyboard: %@\n", _connected ? @"found" : @"not found"];
    if (!_light) { [out appendString:@"kbd-backlight: not in the I/O Registry\n"]; return out; }
    io_name_t cls = "";
    IOObjectGetClass(_light, cls);
    [out appendFormat:@"kbd-backlight: %s\n", cls];
    CFMutableDictionaryRef properties = NULL;
    if (IORegistryEntryCreateCFProperties(_light, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS && properties) {
        NSDictionary *all = CFBridgingRelease(properties);
        for (NSString *key in [all.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
            // Numbers only: that is where levels and timings are, and nothing that names this Mac.
            if ([all[key] isKindOfClass:NSNumber.class]) [out appendFormat:@"  %@ = %@\n", key, all[key]];
        }
    }
    return out;
}

@end
