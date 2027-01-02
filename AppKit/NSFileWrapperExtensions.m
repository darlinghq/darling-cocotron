#import <AppKit/NSFileWrapperExtensions.h>
#import <AppKit/NSImage.h>
#import <objc/runtime.h>

@implementation NSFileWrapper (NSFileWrapperExtensions)

static char iconKey;

- (NSImage *) icon {
    return objc_getAssociatedObject(self, &iconKey);
}

- (void) setIcon: (NSImage *) icon {
    objc_setAssociatedObject(self, &iconKey, icon, OBJC_ASSOCIATION_RETAIN);
}

@end
