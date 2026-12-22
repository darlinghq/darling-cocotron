// Copyright (C) 2026 Lubos Dolezel
//
// -[CALayer setContentsChanged] (SPI used by apps that modify a layer's contents object in
// place) is understood by every layer, keeps the contents and their IOSurface use count, and
// works on a layer without contents.
// Exit 1: a layer does not respond to it; 2: the contents or the use count changed; 3: it
// failed on a layer without contents; 0: correct.
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <IOSurface/IOSurface.h>
#include <stdio.h>

@interface CALayer (ContentsChangedSPI)
- (void)setContentsChanged;
@end

int main(void) {
    @autoreleasepool {
        NSDictionary *properties = @{
            (id) kIOSurfaceWidth: @16,
            (id) kIOSurfaceHeight: @16,
            (id) kIOSurfaceBytesPerElement: @4,
            (id) kIOSurfacePixelFormat: @((uint32_t) 'BGRA'),
        };
        IOSurfaceRef surface = IOSurfaceCreate((CFDictionaryRef) properties);
        if (surface == NULL) {
            fprintf(stderr, "cannot create a surface\n");
            return 100;
        }
        CALayer *layer = [CALayer layer];
        if (![layer respondsToSelector:@selector(setContentsChanged)]) {
            fprintf(stderr, "CALayer does not respond to setContentsChanged\n");
            return 1;
        }
        layer.contents = (id) surface;
        [layer setContentsChanged];
        if (layer.contents != (id) surface || IOSurfaceGetUseCount(surface) != 1) {
            fprintf(stderr, "contents or use count changed (count=%d)\n", IOSurfaceGetUseCount(surface));
            return 2;
        }
        CALayer *empty = [CALayer layer];
        [empty setContentsChanged];
        if (empty.contents != nil) {
            fprintf(stderr, "a layer without contents gained some\n");
            return 3;
        }
        layer.contents = nil;
        CFRelease(surface);
    }
    printf("PASS\n");
    return 0;
}
