#import "CVirtualDisplay.h"

// The private CoreGraphics API, described as protocols so nothing here refers
// to the classes at link time. Signatures match the runtime type encodings on
// macOS 14 through 27 (width and height are 32-bit, refresh rate is a double).

@protocol MRCGVirtualDisplayDescriptor <NSObject>
@property (nonatomic, strong) NSString *name;
@property (nonatomic) unsigned int vendorID;
@property (nonatomic) unsigned int productID;
@property (nonatomic) unsigned int serialNum;
@property (nonatomic) unsigned int maxPixelsWide;
@property (nonatomic) unsigned int maxPixelsHigh;
@property (nonatomic) CGSize sizeInMillimeters;
@property (nonatomic) CGPoint redPrimary;
@property (nonatomic) CGPoint greenPrimary;
@property (nonatomic) CGPoint bluePrimary;
@property (nonatomic) CGPoint whitePoint;
@property (nonatomic, strong) dispatch_queue_t queue;
@property (nonatomic, copy) void (^terminationHandler)(id, id);
@end

@protocol MRCGVirtualDisplayMode <NSObject>
- (instancetype)initWithWidth:(unsigned int)width height:(unsigned int)height refreshRate:(double)refreshRate;
@end

@protocol MRCGVirtualDisplaySettings <NSObject>
@property (nonatomic, strong) NSArray *modes;
@property (nonatomic) unsigned int hiDPI;
@end

@protocol MRCGVirtualDisplay <NSObject>
- (instancetype)initWithDescriptor:(id)descriptor;
- (BOOL)applySettings:(id)settings;
@property (nonatomic, readonly) unsigned int displayID;
@end

static Class MRClass(NSString *name) { return NSClassFromString(name); }

@implementation MRVirtualDisplayMode
- (instancetype)initWithWidth:(uint32_t)width height:(uint32_t)height refreshRate:(double)refreshRate {
    if ((self = [super init])) {
        _width = width;
        _height = height;
        _refreshRate = refreshRate;
    }
    return self;
}
@end

@implementation MRVirtualDisplayDescriptor
- (instancetype)init {
    if ((self = [super init])) {
        _name = @"Virtual Display";
    }
    return self;
}
@end

@implementation MRVirtualDisplay {
    id<MRCGVirtualDisplay> _display;
}

+ (BOOL)isAvailable {
    Class descriptor = MRClass(@"CGVirtualDisplayDescriptor");
    Class display = MRClass(@"CGVirtualDisplay");
    Class settings = MRClass(@"CGVirtualDisplaySettings");
    Class mode = MRClass(@"CGVirtualDisplayMode");
    if (!descriptor || !display || !settings || !mode) return NO;
    SEL descriptorSelectors[] = {
        @selector(setName:), @selector(setVendorID:), @selector(setProductID:), @selector(setSerialNum:),
        @selector(setMaxPixelsWide:), @selector(setMaxPixelsHigh:), @selector(setSizeInMillimeters:),
        @selector(setRedPrimary:), @selector(setGreenPrimary:), @selector(setBluePrimary:),
        @selector(setWhitePoint:), @selector(setQueue:), @selector(setTerminationHandler:),
    };
    for (size_t i = 0; i < sizeof(descriptorSelectors) / sizeof(SEL); i++) {
        if (![descriptor instancesRespondToSelector:descriptorSelectors[i]]) return NO;
    }
    return [display instancesRespondToSelector:@selector(initWithDescriptor:)]
        && [display instancesRespondToSelector:@selector(applySettings:)]
        && [display instancesRespondToSelector:@selector(displayID)]
        && [settings instancesRespondToSelector:@selector(setModes:)]
        && [settings instancesRespondToSelector:@selector(setHiDPI:)]
        && [mode instancesRespondToSelector:@selector(initWithWidth:height:refreshRate:)];
}

- (nullable instancetype)initWithDescriptor:(MRVirtualDisplayDescriptor *)source onTerminate:(void (^)(void))onTerminate {
    if (!MRVirtualDisplay.isAvailable) return nil;
    if (!(self = [super init])) return nil;

    id<MRCGVirtualDisplayDescriptor> descriptor = [[MRClass(@"CGVirtualDisplayDescriptor") alloc] init];
    descriptor.name = source.name;
    descriptor.vendorID = source.vendorID;
    descriptor.productID = source.productID;
    descriptor.serialNum = source.serialNumber;
    descriptor.maxPixelsWide = source.maxPixelsWide;
    descriptor.maxPixelsHigh = source.maxPixelsHigh;
    descriptor.sizeInMillimeters = source.sizeInMillimeters;
    descriptor.redPrimary = source.redPrimary;
    descriptor.greenPrimary = source.greenPrimary;
    descriptor.bluePrimary = source.bluePrimary;
    descriptor.whitePoint = source.whitePoint;
    descriptor.queue = dispatch_get_main_queue();
    void (^handler)(void) = [onTerminate copy];
    descriptor.terminationHandler = ^(__unused id a, __unused id b) {
        if (handler) handler();
    };

    _display = [[MRClass(@"CGVirtualDisplay") alloc] initWithDescriptor:descriptor];
    if (!_display || _display.displayID == 0) return nil;
    return self;
}

- (CGDirectDisplayID)displayID {
    return _display ? _display.displayID : 0;
}

- (BOOL)applyModes:(NSArray<MRVirtualDisplayMode *> *)modes hiDPI:(BOOL)hiDPI {
    if (!_display || modes.count == 0) return NO;
    NSMutableArray *native = [NSMutableArray arrayWithCapacity:modes.count];
    Class modeClass = MRClass(@"CGVirtualDisplayMode");
    for (MRVirtualDisplayMode *mode in modes) {
        id<MRCGVirtualDisplayMode> m = [[modeClass alloc] initWithWidth:mode.width
                                                                 height:mode.height
                                                            refreshRate:mode.refreshRate];
        if (m) [native addObject:m];
    }
    id<MRCGVirtualDisplaySettings> settings = [[MRClass(@"CGVirtualDisplaySettings") alloc] init];
    settings.modes = native;
    settings.hiDPI = hiDPI ? 1 : 0;
    return [_display applySettings:settings];
}

- (void)invalidate {
    _display = nil;
}

@end
