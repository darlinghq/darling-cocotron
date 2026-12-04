// A copy of an NSImageRep is an independent object (NSCopying): the objects its -dealloc releases are retained or
// copied for it, so the original can go first. -[NSImageRep copyWithZone:] is NSCopyObject, which leaves the subclass's
// object ivars shared, so a subclass has to take its own reference. Covers NSEPSImageRep (its data) and
// NSCachedImageRep (its window). Run it also with MallocScribble=1. Build without ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

#define EXPECT(cond, msg) do { if (!(cond)) { printf("FAIL line %d: %s\n", __LINE__, msg); return 1; } } while (0)

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    // NSEPSImageRep
    NSMutableData *eps = [NSMutableData dataWithBytes: "%!PS-Adobe-3.0 EPSF-3.0" length: 23];
    NSEPSImageRep *epsRep = [[NSEPSImageRep alloc] initWithData: eps];
    NSEPSImageRep *epsCopy = [epsRep copy];
    EXPECT(epsCopy != nil && epsCopy != epsRep, "EPS: copy is a new rep");
    EXPECT([[epsCopy EPSRepresentation] isEqualToData: [epsRep EPSRepresentation]], "EPS: same data");
    [epsRep release];
    [eps setLength: 0];
    EXPECT([[epsCopy EPSRepresentation] length] == 23, "EPS: the copy still has its data after the original is gone");
    [epsCopy release];

    // NSCachedImageRep
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 8, 8)
                                                   styleMask: NSWindowStyleMaskBorderless
                                                     backing: NSBackingStoreBuffered
                                                       defer: YES];
    NSCachedImageRep *cached = [[NSCachedImageRep alloc] initWithWindow: window rect: NSMakeRect(0, 0, 8, 8)];
    EXPECT(cached != nil, "cached rep");
    NSUInteger windowCount = [window retainCount];
    NSCachedImageRep *cachedCopy = [cached copy];
    EXPECT(cachedCopy != nil && cachedCopy != cached, "cached: copy is a new rep");
    EXPECT([cachedCopy window] == window, "cached: the copy shows the same window");
    EXPECT([window retainCount] > windowCount, "cached: the copy holds its own reference to the window");
    [cached release];
    EXPECT([cachedCopy window] == window, "cached: the copy keeps the window after the original is gone");
    [window release];
    [cachedCopy release];

    [pool drain];
    printf("PASS: NSEPSImageRep and NSCachedImageRep copies own what they release\n");
    return 0;
}
