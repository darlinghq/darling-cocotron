// Copyright (C) 2026 Darling contributors
//
// -[NSView setShadow:] gives the layer of a layer-backed view its shadow. The checks of the properties open
// no window and pass on macOS 26.7.3.
//
// With PIXEL_GRAB set, a window shows a white view with a red shadow on white and the screen is read. It is a
// command that takes the title of the window and "label x y" triples (window points, top-left origin) and prints
// "pixel <label> RRGGBB", such as
//   PIXEL_GRAB="/Volumes/SystemRoot/usr/bin/python3 -I <host path>/quartzcore-metal-layer-plane-grab.py"
// (with SWAYSOCK set for Wayland). Without it this part is skipped.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define TITLE "view-shadow"

static int failures;

@interface FlippedView : NSView
@end

@implementation FlippedView
- (BOOL) isFlipped {
    return YES;
}
@end

static void expect(BOOL ok, const char *name) {
    printf("%s %s\n", ok ? "ok  " : "FAIL", name);
    failures += !ok;
}

static NSShadow *redShadow(void) {
    NSShadow *shadow = [[[NSShadow alloc] init] autorelease];
    shadow.shadowOffset = NSMakeSize(3, -4);
    shadow.shadowBlurRadius = 8;
    shadow.shadowColor = [NSColor colorWithDeviceRed: 1 green: 0 blue: 0 alpha: 0.5];
    return shadow;
}

static BOOL hasRedShadow(CALayer *layer) {
    const CGFloat *color = layer.shadowColor != NULL ? CGColorGetComponents(layer.shadowColor) : NULL;
    return layer.shadowOpacity == 1 && layer.shadowRadius == 8 && layer.shadowOffset.width == 3 &&
           layer.shadowOffset.height == -4 && color != NULL && CGColorGetNumberOfComponents(layer.shadowColor) == 4 &&
           color[0] == 1 && color[1] == 0 && color[2] == 0 && color[3] == 0.5;
}

static NSView *newView(Class class) {
    return [[[class alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
}

static void testProperties(void) {
    NSView *view = newView([NSView class]);
    view.shadow = redShadow();
    expect(view.layer == nil, "a shadow does not make a view layer-backed");
    view.wantsLayer = YES;
    expect(hasRedShadow(view.layer), "a new layer gets the shadow of the view");
    view.shadow = nil;
    expect(view.shadow == nil && view.layer.shadowOpacity == 0, "no shadow");
    view.wantsLayer = NO;
    view.wantsLayer = YES;
    expect(view.layer.shadowOpacity == 0, "nor does the next layer have one");

    NSShadow *shadow = redShadow();
    view.shadow = shadow;
    expect(hasRedShadow(view.layer), "the layer of the view gets a new shadow");
    expect([view.layer animationKeys].count == 0, "at once");
    shadow.shadowBlurRadius = 20;
    expect(hasRedShadow(view.layer) && view.shadow.shadowBlurRadius == 8, "the shadow is copied");
    shadow.shadowColor = nil;
    view.shadow = shadow;
    expect(view.layer.shadowOpacity == 1 && view.layer.shadowColor == NULL, "a shadow without a colour");

    view = newView([FlippedView class]);
    view.wantsLayer = YES;
    view.shadow = redShadow();
    expect(hasRedShadow(view.layer), "a flipped view");

    view = newView([NSView class]);
    view.wantsLayer = YES;
    view.layer.shadowOpacity = 0.25;
    view.shadow = nil;
    expect(view.layer.shadowOpacity == 0.25, "a shadow of the layer stays when the view had none");

    view = newView([NSView class]);
    view.shadow = redShadow();
    CALayer *layer = [CALayer layer];
    layer.shadowOpacity = 0.75;
    view.layer = layer;
    view.wantsLayer = YES;
    expect(layer.shadowOpacity == 0.75 && layer.shadowRadius == 3, "a layer of the program keeps its own shadow");
    view.shadow = redShadow();
    expect(hasRedShadow(layer), "until the view is given one");
}

static void testPixels(const char *grab) {
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 200, 200)
                                                   styleMask: NSWindowStyleMaskBorderless
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    window.title = @TITLE;
    window.contentView.wantsLayer = YES;
    window.contentView.layer.backgroundColor = [[NSColor colorWithDeviceRed: 1 green: 1 blue: 1 alpha: 1] CGColor];
    NSView *view = [[[NSView alloc] initWithFrame: NSMakeRect(50, 80, 100, 60)] autorelease];
    NSShadow *shadow = redShadow();
    shadow.shadowColor = [NSColor colorWithDeviceRed: 1 green: 0 blue: 0 alpha: 1];
    shadow.shadowBlurRadius = 2;
    shadow.shadowOffset = NSMakeSize(0, -30);
    [window.contentView addSubview: view];
    view.layer.backgroundColor = window.contentView.layer.backgroundColor;
    view.shadow = shadow;
    [window makeKeyAndOrderFront: nil];
    [NSApp activateIgnoringOtherApps: YES];
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 3]];

    char command[1024], line[128];
    snprintf(command, sizeof(command), "%s " TITLE " view 100 90 shadow 100 135 beside 100 175 above 100 40", grab);
    FILE *pipe = popen(command, "r");
    int found = 0;
    while (pipe != NULL && fgets(line, sizeof(line), pipe) != NULL) {
        char label[32], color[32];
        if (sscanf(line, "pixel %31s %31s", label, color) != 2)
            continue;
        const char *expected = strcmp(label, "shadow") == 0 ? "FF0000" : "FFFFFF";
        printf("     %s", line);
        expect(strcasecmp(color, expected) == 0, label);
        found++;
    }
    if (pipe != NULL)
        pclose(pipe);
    expect(found == 4, "the screen was read");
}

int main(void) {
    @autoreleasepool {
        testProperties();
        const char *grab = getenv("PIXEL_GRAB");
        if (grab != NULL)
            testPixels(grab);
        else
            puts("SKIP the pixels: no PIXEL_GRAB");
        printf("%s\n", failures ? "FAILED" : "PASSED");
    }
    return failures != 0;
}
