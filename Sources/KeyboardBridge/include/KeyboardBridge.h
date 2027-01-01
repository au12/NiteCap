#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// The built-in keyboard's backlight. Uses CoreBrightness, a private macOS framework: Apple has no public one for this.
@interface NCKeyboard : NSObject

/// Whether this macOS still has every call NiteCap needs. Empty when it does, otherwise what is missing.
+ (NSArray<NSString *> *)missingCalls;

/// Looks for the built-in keyboard again. NO when there is none right now.
- (BOOL)reconnect;
@property (nonatomic, readonly) BOOL connected;

- (BOOL)setBrightness:(float)value fadeMilliseconds:(int)milliseconds;
/// 0...1, or -1 when unknown.
- (float)brightness;
/// The step the light's driver is on right now, or -1 when this Mac doesn't say.
- (NSInteger)hardwareStep;

@property (nonatomic) BOOL autoBrightness;
@property (nonatomic, readonly) BOOL suppressed;
@property (nonatomic, readonly) BOOL idleDimmed;
@property (nonatomic, readonly) double idleTimeout;
- (void)suspendIdleDimming:(BOOL)suspend;

/// What the I/O Registry says about the backlight, for the report. No serial numbers.
- (NSString *)hardwareSummary;

@end

NS_ASSUME_NONNULL_END
