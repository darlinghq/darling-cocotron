// Copyright (C) 2026 Lubos Dolezel
//
// -cacheDisplayInRect: of a layer-backed view shows the focus ring of a subview once, as for a view without a layer:
// the layer already holds the ring the view drew over its subview.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

// The window reports itself key, so that a session without a user at the console still draws the focused look.
@interface ActiveWindow : NSWindow
@end
@implementation ActiveWindow
- (BOOL)isKeyWindow { return YES; }
- (BOOL)isMainWindow { return YES; }
- (BOOL)canBecomeKeyWindow { return YES; }
@end

@interface MaskView : NSView
@end
@implementation MaskView
- (BOOL)acceptsFirstResponder { return YES; }
- (NSRect)focusRingMaskBounds { return [self bounds]; }
- (void)drawFocusRingMask { NSRectFill([self bounds]); }
- (void)drawRect:(NSRect)r { [[NSColor whiteColor] set]; NSRectFill([self bounds]); }
@end

static void spin(void) {
    for (int i = 0; i < 8; i++)
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
}

// The alpha, 0-255, of the ring one point left of the focused view.
static int ringAlpha(BOOL layerBacked) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSWindow *window = [[ActiveWindow alloc] initWithContentRect: NSMakeRect(100, 100, 200, 100)
            styleMask: NSTitledWindowMask backing: NSBackingStoreBuffered defer: NO];
    NSView *content = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
    NSView *ring = [[[MaskView alloc] initWithFrame: NSMakeRect(40, 30, 80, 30)] autorelease];

    if (layerBacked)
        [content setWantsLayer: YES];
    [content addSubview: ring];
    [window setContentView: content];
    [window makeKeyAndOrderFront: nil];
    [window makeFirstResponder: ring];
    spin();
    [window display];
    spin();

    NSBitmapImageRep *rep = [content bitmapImageRepForCachingDisplayInRect: [content bounds]];
    [content cacheDisplayInRect: [content bounds] toBitmapImageRep: rep];
    CGFloat scale = [rep pixelsWide] / NSWidth([content bounds]);
    int alpha = (int) ([[rep colorAtX: (NSInteger) (39 * scale) y: (NSInteger) (55 * scale)] alphaComponent] * 255);

    [window orderOut: nil];
    [pool drain];
    return alpha;
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];
    [NSApp finishLaunching];

    int plain = ringAlpha(NO);
    int layered = ringAlpha(YES);

    printf("ring alpha: without a layer %d, layer-backed %d\n", plain, layered);
    CHECK(plain > 0);
    CHECK(abs(layered - plain) <= 8);
    [pool drain];
    return failures != 0;
}
