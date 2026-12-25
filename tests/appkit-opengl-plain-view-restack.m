// CFLAGS: -fno-objc-arc -framework Cocoa -framework OpenGL -lobjc
// Regression test for -[NSWindow _restackSubWindows] collecting OpenGL context
// subwindows attached to plain NSViews (via -[NSOpenGLContext setView:]) without
// lazily instantiating unused NSOpenGLView contexts.
//
// Needs a display backend exposing orderedSubWindows (e.g. X11). No ARC, no blocks.
#import <Cocoa/Cocoa.h>
#import <OpenGL/gl.h>
#import <objc/runtime.h>
#include <stdio.h>

static int g_failures;

static void expect_cond(int cond, const char *label, int line) {
    if (!cond) {
        fprintf(stderr, "FAIL line %d: %s\n", line, label);
        g_failures++;
    }
}

#define CHECK(cond, label) expect_cond((cond), (label), __LINE__)

static id getSubwindow(id obj, SEL sel) {
    if (obj != nil && [obj respondsToSelector: sel])
        return [obj performSelector: sel];
    return nil;
}

static char kRecordedSubWindowsKey;
static void (*gOrigOrderSubWindows)(id, SEL, NSArray *);
static BOOL gUseRecordedOrder;

static void recordingOrderSubWindows(id self, SEL _cmd, NSArray *subwindows) {
    objc_setAssociatedObject(self, &kRecordedSubWindowsKey, subwindows,
                             OBJC_ASSOCIATION_COPY_NONATOMIC);
    if (gOrigOrderSubWindows != NULL)
        gOrigOrderSubWindows(self, _cmd, subwindows);
}

static id platformWindowForWindow(NSWindow *window) {
    if ([window respondsToSelector: @selector(_platformWindow)])
        return [window performSelector: @selector(_platformWindow)];
    if ([window respondsToSelector: @selector(platformWindow)])
        return [window performSelector: @selector(platformWindow)];
    return nil;
}

static BOOL ensureOrderObservation(NSWindow *window) {
    id platform = platformWindowForWindow(window);
    if (platform == nil)
        return NO;
    if ([platform respondsToSelector: @selector(orderedSubWindows)])
        return YES;
    if (gUseRecordedOrder)
        return YES;
    Method m = class_getInstanceMethod([platform class], @selector(orderSubWindows:));
    if (m == NULL)
        return NO;
    gOrigOrderSubWindows = (void (*)(id, SEL, NSArray *)) method_getImplementation(m);
    method_setImplementation(m, (IMP) recordingOrderSubWindows);
    gUseRecordedOrder = YES;
    return YES;
}

static NSArray *orderedSubwindowsForWindow(NSWindow *window) {
    id platform = platformWindowForWindow(window);
    if (platform == nil)
        return nil;
    if (!gUseRecordedOrder && [platform respondsToSelector: @selector(orderedSubWindows)])
        return [platform performSelector: @selector(orderedSubWindows)];
    if (gUseRecordedOrder)
        return objc_getAssociatedObject(platform, &kRecordedSubWindowsKey);
    return nil;
}

static void restackWindow(NSWindow *window) {
    if ([window respondsToSelector: @selector(_restackSubWindows)])
        [window performSelector: @selector(_restackSubWindows)];
}

static NSUInteger indexOfSub(NSArray *ordered, id sub) {
    if (ordered == nil || sub == nil)
        return NSNotFound;
    return [ordered indexOfObjectIdenticalTo: sub];
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(80, 80, 320, 240)
                                                   styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    NSView *content = [window contentView];
    NSRect bounds = [content bounds];

    [window makeKeyAndOrderFront: nil];
    if (!ensureOrderObservation(window)) {
        printf("SKIP backend has no orderedSubWindows or orderSubWindows:\n");
        [window orderOut: nil];
        [window release];
        [pool release];
        return 0;
    }

    NSView *plainView = [[NSView alloc] initWithFrame: bounds];
    [plainView setWantsLayer: YES];
    [content addSubview: plainView];

    NSOpenGLPixelFormatAttribute attrs[] = {
        NSOpenGLPFADoubleBuffer,
        NSOpenGLPFAColorSize, 24,
        NSOpenGLPFAAlphaSize, 8,
        0
    };
    NSOpenGLPixelFormat *format = [[NSOpenGLPixelFormat alloc] initWithAttributes: attrs];
    NSOpenGLContext *ctx = [[NSOpenGLContext alloc] initWithFormat: format shareContext: nil];
    if (ctx == nil) {
        printf("SKIP no OpenGL context\n");
        [format release];
        [plainView release];
        [window orderOut: nil];
        [window release];
        [pool release];
        return 0;
    }

    [ctx setView: plainView];
    [ctx makeCurrentContext];
    glClearColor(0.0f, 1.0f, 0.0f, 1.0f);
    glClear(GL_COLOR_BUFFER_BIT);
    [ctx flushBuffer];

    id plainLayerSub = getSubwindow(plainView, @selector(_layerContextSubWindow));
    id glSub = [getSubwindow(ctx, @selector(_presentationSubwindow)) retain];
    CHECK(plainLayerSub != nil, "plain layer-backed view has layer subwindow");
    CHECK(glSub != nil, "attached NSOpenGLContext has presentation subwindow");

    // Case 1: lower layer-backed sibling triggers XRestackWindows (count >= 2).
    NSView *belowView = [[NSView alloc] initWithFrame: bounds];
    [belowView setWantsLayer: YES];
    [content addSubview: belowView positioned: NSWindowBelow relativeTo: plainView];
    restackWindow(window);

    id belowSub = getSubwindow(belowView, @selector(_layerContextSubWindow));
    NSArray *ordered = orderedSubwindowsForWindow(window);
    NSUInteger iBelow = indexOfSub(ordered, belowSub);
    NSUInteger iPlain = indexOfSub(ordered, plainLayerSub);
    NSUInteger iGL = indexOfSub(ordered, glSub);
    CHECK(belowSub != nil, "lower sibling has layer subwindow");
    CHECK(iBelow != NSNotFound && iPlain != NSNotFound && iGL != NSNotFound,
          "Case 1: orderedSubWindows contains below, plain layer, and plain GL subwindows");
    CHECK(iBelow < iPlain && iPlain < iGL,
          "Case 1: below < plainLayer < plainGL");

    // Case 2: overlay layer-backed sibling added above plainView.
    NSView *overlayView = [[NSView alloc] initWithFrame: NSMakeRect(20, 20, 80, 60)];
    [overlayView setWantsLayer: YES];
    [content addSubview: overlayView positioned: NSWindowAbove relativeTo: plainView];
    restackWindow(window);

    id overlaySub = getSubwindow(overlayView, @selector(_layerContextSubWindow));
    ordered = orderedSubwindowsForWindow(window);
    iBelow = indexOfSub(ordered, belowSub);
    iPlain = indexOfSub(ordered, plainLayerSub);
    iGL = indexOfSub(ordered, glSub);
    NSUInteger iOverlay = indexOfSub(ordered, overlaySub);
    CHECK(overlaySub != nil, "overlay sibling has layer subwindow");
    CHECK(iOverlay != NSNotFound && iBelow < iPlain && iPlain < iGL && iGL < iOverlay,
          "Case 2: below < plainLayer < plainGL < overlay");

    // Case 3: fresh NSOpenGLView keeps lazy context creation until -openGLContext is called.
    NSUInteger countBefore = [ordered count];
    NSOpenGLView *glView = [[NSOpenGLView alloc] initWithFrame: NSMakeRect(120, 20, 80, 60)
                                                   pixelFormat: format];
    [content addSubview: glView positioned: NSWindowAbove relativeTo: overlayView];
    restackWindow(window);

    ordered = orderedSubwindowsForWindow(window);
    CHECK([ordered count] == countBefore,
          "Case 3: _restackSubWindows does not lazily instantiate unused NSOpenGLView context");

    NSOpenGLContext *viewCtx = [glView openGLContext];
    [viewCtx makeCurrentContext];
    [viewCtx flushBuffer];
    restackWindow(window);

    id viewGLSub = getSubwindow(viewCtx, @selector(_presentationSubwindow));
    ordered = orderedSubwindowsForWindow(window);
    iOverlay = indexOfSub(ordered, overlaySub);
    NSUInteger iViewGL = indexOfSub(ordered, viewGLSub);
    CHECK(viewGLSub != nil, "NSOpenGLView context has presentation subwindow");
    CHECK(iViewGL != NSNotFound && iOverlay != NSNotFound && iOverlay < iViewGL,
          "Case 3: overlay < NSOpenGLView GL subwindow");

    // Case 4: moving plainView to another window must not leak window1's GL subwindow.
    NSWindow *window2 = [[NSWindow alloc] initWithContentRect: NSMakeRect(120, 120, 240, 180)
                                                    styleMask: NSWindowStyleMaskTitled
                                                      backing: NSBackingStoreBuffered
                                                        defer: NO];
    [window2 makeKeyAndOrderFront: nil];
    [[window2 contentView] addSubview: plainView];
    restackWindow(window2);
    NSArray *ordered2 = orderedSubwindowsForWindow(window2);
    CHECK(indexOfSub(ordered2, glSub) == NSNotFound,
          "Case 4: foreign GL subwindow is not passed to window2 orderSubWindows:");

    // Case 5: detaching plain NSView context removes its subwindow from orderedSubWindows.
    [ctx setView: nil];
    restackWindow(window);
    restackWindow(window2);

    ordered = orderedSubwindowsForWindow(window);
    ordered2 = orderedSubwindowsForWindow(window2);
    CHECK(indexOfSub(ordered, glSub) == NSNotFound,
          "Case 5: detached GL subwindow removed from window orderedSubWindows");
    CHECK(indexOfSub(ordered2, glSub) == NSNotFound,
          "Case 5: detached GL subwindow absent from window2 orderedSubWindows");

    [NSOpenGLContext clearCurrentContext];
    [glSub release];
    [ctx release];
    [format release];
    [glView release];
    [overlayView release];
    [belowView release];
    [plainView release];
    [window2 orderOut: nil];
    [window2 release];
    [window orderOut: nil];
    [window release];
    [pool release];

    printf("%s\n", g_failures ? "FAIL" : "PASS");
    return g_failures ? 1 : 0;
}
