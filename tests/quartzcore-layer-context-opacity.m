// CFLAGS: -framework Foundation -framework AppKit -framework QuartzCore -framework OpenGL
/*
 Copyright (C) 2026 Darling contributors
 Copyright (C) 2026 Marco Rolappe

 Licensed under the MIT license, the same as the rest of this project.
*/
// What the layers of a view leave clear shows what is below: the surface of the context they are drawn with is not opaque
// (kCGLCPSurfaceOpacity 0; the default of a context is 1), unless the root layer says that it is and fills the surface with
// an opaque background colour. -opaque alone does not: macOS shows what is below an opaque layer that draws nothing
// (appkit-layer-backed-transparency.m checks the picture). Only some EGL drivers can
// enforce an opaque surface (EGL_EXT_present_opaque), so the parameter is checked, not the picture. Needs a compositor or an
// X server. The CALayerContext is Darling's own, so this does not run on macOS.
#import <AppKit/AppKit.h>
#import <OpenGL/OpenGL.h>
#import <QuartzCore/QuartzCore.h>
#import <QuartzCore/CALayerContext.h>
#include <stdio.h>

@interface CALayer (ContextOfTest)
- (CALayerContext *) _context;
@end

static int failures;

static void expectOpacity(CALayerContext *context, GLint expected, const char *what) {
    GLint opacity = -1;
    if (context != nil)
        CGLGetParameter([context glContext], kCGLCPSurfaceOpacity, &opacity);
    printf("%s %s: %d, expected %d\n", opacity == expected ? "PASS" : "FAIL", what, opacity, expected);
    failures += opacity != expected;
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    CALayerContext *unattached = [[CALayerContext alloc] initWithFrame: CGRectMake(0, 0, 10, 10)];
    expectOpacity(unattached, 0, "a new context");
    [unattached release];

    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 200, 100) styleMask: NSWindowStyleMaskBorderless
                                                     backing: NSBackingStoreBuffered defer: NO];
    NSView *view = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
    [view setWantsLayer: YES];
    [window setContentView: view];
    [window orderFrontRegardless];
    CALayer *root = [view layer], *mask = [CALayer layer];
    [mask setFrame: CGRectMake(0, 0, 100, 100)];
    CGColorRef solid = CGColorCreateGenericRGB(0, 0, 1, 1), half = CGColorCreateGenericRGB(0, 0, 1, 0.5);
    struct { BOOL opaque; CGColorRef background; BOOL hidden; float opacity; CGFloat radius; CALayer *mask; GLint expected; const char *what; } cases[] = {
        {NO, NULL, NO, 1, 0, nil, 0, "a root layer that is not opaque"},
        {YES, NULL, NO, 1, 0, nil, 0, "an opaque root layer that draws nothing"},
        {YES, solid, NO, 1, 0, nil, 1, "an opaque root layer with an opaque background"},
        {YES, half, NO, 1, 0, nil, 0, "an opaque one with a half transparent background"},
        {YES, solid, YES, 1, 0, nil, 0, "an opaque one, hidden"},
        {YES, solid, NO, 0.5, 0, nil, 0, "an opaque one, half transparent"},
        {YES, solid, NO, 1, 10, nil, 0, "an opaque one with round corners"},
        {YES, solid, NO, 1, 0, mask, 0, "an opaque one with a mask"},
        {YES, solid, NO, 1, 0, nil, 1, "an opaque root layer again"},
        {NO, solid, NO, 1, 0, nil, 0, "one that is not opaque again"},
    };
    for (size_t i = 0; i < sizeof(cases) / sizeof(cases[0]); i++) {
        [root setOpaque: cases[i].opaque];
        [root setBackgroundColor: cases[i].background];
        [root setHidden: cases[i].hidden];
        [root setOpacity: cases[i].opacity];
        [root setCornerRadius: cases[i].radius];
        [root setMask: cases[i].mask];
        [root setNeedsDisplay];
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 1]];
        expectOpacity([root _context], cases[i].expected, cases[i].what);
    }
    CGColorRelease(solid);
    CGColorRelease(half);
    [window release];
    [pool release];
    return failures != 0;
}
