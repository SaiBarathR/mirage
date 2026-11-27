#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

NS_ASSUME_NONNULL_BEGIN

/// One mode the virtual display offers. With HiDPI on, macOS also offers each
/// mode at 2x (a "looks like" size backed by twice the pixels), provided the
/// descriptor's maximum pixel size is large enough.
NS_SWIFT_NAME(VirtualDisplayMode)
@interface MRVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(uint32_t)width
                       height:(uint32_t)height
                  refreshRate:(double)refreshRate NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
@property (nonatomic, readonly) uint32_t width;
@property (nonatomic, readonly) uint32_t height;
@property (nonatomic, readonly) double refreshRate;
@end

/// Everything fixed for the lifetime of a virtual display. Changing any of
/// these needs the display to be recreated.
NS_SWIFT_NAME(VirtualDisplayDescriptor)
@interface MRVirtualDisplayDescriptor : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic) uint32_t vendorID;
@property (nonatomic) uint32_t productID;
@property (nonatomic) uint32_t serialNumber;
@property (nonatomic) uint32_t maxPixelsWide;
@property (nonatomic) uint32_t maxPixelsHigh;
@property (nonatomic) CGSize sizeInMillimeters;
@property (nonatomic) CGPoint redPrimary;
@property (nonatomic) CGPoint greenPrimary;
@property (nonatomic) CGPoint bluePrimary;
@property (nonatomic) CGPoint whitePoint;
@end

/// A live virtual display. It exists for as long as this object does (or
/// until `invalidate`), and disappears when the process exits.
NS_SWIFT_NAME(VirtualDisplay)
@interface MRVirtualDisplay : NSObject

/// Whether this macOS still has the private classes and selectors used here.
@property (class, nonatomic, readonly) BOOL isAvailable;

/// Creates the display. `onTerminate` runs on the main queue if the system
/// tears the display down by itself (for example when WindowServer restarts).
/// Returns nil when the system refuses the descriptor.
- (nullable instancetype)initWithDescriptor:(MRVirtualDisplayDescriptor *)descriptor
                                onTerminate:(void (^)(void))onTerminate;
- (instancetype)init NS_UNAVAILABLE;

/// The CGDirectDisplayID, or 0 once invalidated.
@property (nonatomic, readonly) CGDirectDisplayID displayID;

/// Replaces the offered modes. Works on a live display without recreating it.
- (BOOL)applyModes:(NSArray<MRVirtualDisplayMode *> *)modes hiDPI:(BOOL)hiDPI;

/// Removes the display now.
- (void)invalidate;

@end

NS_ASSUME_NONNULL_END
