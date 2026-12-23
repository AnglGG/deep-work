// A Retina screen for GitHub's Mac, which has none: 1728 × 1117 points at 2×, the main one while this process lives.
// CoreGraphics' own class is not public; it is used only here, never by the app.
#import <Cocoa/Cocoa.h>
@interface CGVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(unsigned)width height:(unsigned)height refreshRate:(double)rate;
@end
@interface CGVirtualDisplaySettings : NSObject
@property unsigned hiDPI; @property (retain) NSArray *modes;
@end
@interface CGVirtualDisplayDescriptor : NSObject
@property (retain) dispatch_queue_t queue; @property (retain) NSString *name;
@property unsigned maxPixelsWide, maxPixelsHigh, productID, vendorID, serialNum; @property CGSize sizeInMillimeters;
@end
@interface CGVirtualDisplay : NSObject
- (instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor *)descriptor;
- (BOOL)applySettings:(CGVirtualDisplaySettings *)settings;
@property (readonly) unsigned displayID;
@end
int main(void) {
    @autoreleasepool {
        CGVirtualDisplayDescriptor *descriptor = [NSClassFromString(@"CGVirtualDisplayDescriptor") new];
        descriptor.queue = dispatch_get_main_queue(); descriptor.name = @"Visor"; descriptor.maxPixelsWide = 3456; descriptor.maxPixelsHigh = 2234;
        descriptor.sizeInMillimeters = CGSizeMake(345, 223); descriptor.productID = 0x1234; descriptor.vendorID = 0x3456; descriptor.serialNum = 1;
        CGVirtualDisplay *display = [[NSClassFromString(@"CGVirtualDisplay") alloc] initWithDescriptor:descriptor];
        CGVirtualDisplaySettings *settings = [NSClassFromString(@"CGVirtualDisplaySettings") new];
        settings.hiDPI = 1; settings.modes = @[[[NSClassFromString(@"CGVirtualDisplayMode") alloc] initWithWidth:1728 height:1117 refreshRate:60]];
        BOOL applied = [display applySettings:settings];
        CGDirectDisplayID old = CGMainDisplayID(), made = display.displayID;
        CGDisplayConfigRef change; CGBeginDisplayConfiguration(&change);
        CGConfigureDisplayOrigin(change, made, 0, 0); CGConfigureDisplayOrigin(change, old, 1728, 0);
        CGError error = CGCompleteDisplayConfiguration(change, kCGConfigureForSession);
        printf("pantalla %u aplicada %d error %d principal %u ancho %zu\n", made, applied, error, CGMainDisplayID(), CGDisplayPixelsWide(made)); fflush(stdout);
        [[NSRunLoop mainRunLoop] run];
    }
}
