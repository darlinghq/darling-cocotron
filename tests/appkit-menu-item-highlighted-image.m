// Copyright (C) 2026 Lubos Dolezel
//
// Private SPI -[NSMenuItem _setHighlightedImage:] / -_highlightedImage: an image shown in place of the item's
// image while the item is highlighted (the analogue of NSButtonCell's alternateImage). The name was observed at
// run time by our own hook; the behaviour is inferred from the name (inference tier: name only), so the test
// pins our contract: nil by default, stored and returned, kept by a copy, replaceable with nil, and drawn by
// the menu view for the highlighted row only, the item's normal image otherwise.
// The drawing part renders Darling's NSSubmenuView and runs only where that class exists.
#import <AppKit/AppKit.h>
#import <objc/message.h>
#include <math.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static void testAPI(void) {
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle: @"x" action: NULL keyEquivalent: @""];
    SEL setter = NSSelectorFromString(@"_setHighlightedImage:");
    SEL getter = NSSelectorFromString(@"_highlightedImage");
    CHECK([item respondsToSelector: setter]);
    CHECK([item respondsToSelector: getter]);
    if (![item respondsToSelector: setter] || ![item respondsToSelector: getter])
        return;
    CHECK([item performSelector: getter] == nil);

    NSImage *image = [[NSImage alloc] initWithSize: NSMakeSize(4, 4)];
    [item performSelector: setter withObject: image];
    CHECK([item performSelector: getter] == image);
    CHECK([item image] == nil);

    NSMenuItem *copy = [item copy];
    CHECK([copy performSelector: getter] == image);

    [item performSelector: setter withObject: nil];
    CHECK([item performSelector: getter] == nil);
    CHECK([copy performSelector: getter] == image);
}

static NSImage *solid(NSColor *color) {
    NSImage *image = [[NSImage alloc] initWithSize: NSMakeSize(12, 12)];
    [image lockFocus];
    [color setFill];
    NSRectFill(NSMakeRect(0, 0, 12, 12));
    [image unlockFocus];
    return image;
}

static int pixelsOf(NSBitmapImageRep *rep, CGFloat r, CGFloat g, CGFloat b) {
    int count = 0;
    for (NSInteger y = 0; y < [rep pixelsHigh]; y++)
        for (NSInteger x = 0; x < [rep pixelsWide]; x++) {
            NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
            if (fabs([c redComponent] - r) < 0.2 && fabs([c greenComponent] - g) < 0.2 &&
                fabs([c blueComponent] - b) < 0.2)
                count++;
        }
    return count;
}

static NSBitmapImageRep *renderMenu(NSMenu *menu, NSUInteger selected) {
    NSView *view = [[NSClassFromString(@"NSSubmenuView") alloc] performSelector: @selector(initWithMenu:)
                                                                    withObject: menu];
    ((void (*)(id, SEL, NSUInteger))objc_msgSend)(view, @selector(setSelectedItemIndex:), selected);
    NSRect b = [view bounds];
    NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect: b];
    [view cacheDisplayInRect: b toBitmapImageRep: rep];
    return rep;
}

static NSBitmapImageRep *renderPopUp(NSMenu *menu, NSInteger selected) {
    NSView *view = [[NSClassFromString(@"NSPopUpView") alloc] initWithFrame: NSMakeRect(0, 0, 140, 40)];
    [view setMenu: menu];
    ((void (*)(id, SEL, NSInteger))objc_msgSend)(view, @selector(selectItemAtIndex:), selected);
    NSSize size = ((NSSize (*)(id, SEL))objc_msgSend)(view, @selector(sizeForContents));
    [view setFrameSize: size];
    NSRect b = [view bounds];
    NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect: b];
    [view cacheDisplayInRect: b toBitmapImageRep: rep];
    return rep;
}

static void testDrawing(void) {
    NSMenu *menu = [[NSMenu alloc] initWithTitle: @"m"];
    [menu setAutoenablesItems: NO];
    NSMenuItem *item = [menu addItemWithTitle: @"Item" action: @selector(self) keyEquivalent: @""];
    [item setTarget: menu];
    [item setImage: solid([NSColor redColor])];
    [item performSelector: NSSelectorFromString(@"_setHighlightedImage:") withObject: solid([NSColor greenColor])];

    NSBitmapImageRep *idle = renderMenu(menu, NSNotFound);
    CHECK(pixelsOf(idle, 1, 0, 0) >= 80);
    CHECK(pixelsOf(idle, 0, 1, 0) == 0);

    NSBitmapImageRep *highlighted = renderMenu(menu, 0);
    CHECK(pixelsOf(highlighted, 0, 1, 0) >= 80);
    CHECK(pixelsOf(highlighted, 1, 0, 0) == 0);

    // Without a highlighted image the normal image stays when the row is highlighted.
    [item performSelector: NSSelectorFromString(@"_setHighlightedImage:") withObject: nil];
    NSBitmapImageRep *plain = renderMenu(menu, 0);
    CHECK(pixelsOf(plain, 1, 0, 0) >= 80);
    CHECK(pixelsOf(plain, 0, 1, 0) == 0);

    // The menu of a pop-up button is drawn by NSPopUpView, which shows the highlighted image the same way.
    if (NSClassFromString(@"NSPopUpView") != Nil) {
        [item performSelector: NSSelectorFromString(@"_setHighlightedImage:") withObject: solid([NSColor greenColor])];
        NSBitmapImageRep *popHighlighted = renderPopUp(menu, 0);
        CHECK(pixelsOf(popHighlighted, 0, 1, 0) >= 80);
        CHECK(pixelsOf(popHighlighted, 1, 0, 0) == 0);
        NSBitmapImageRep *popIdle = renderPopUp(menu, -1);
        CHECK(pixelsOf(popIdle, 1, 0, 0) >= 80);
        CHECK(pixelsOf(popIdle, 0, 1, 0) == 0);
    }
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        testAPI();
        if (NSClassFromString(@"NSSubmenuView") != Nil)
            testDrawing();
        else
            puts("SKIP drawing: not Darling's AppKit");
    }
    puts(failures ? "FAIL" : "PASS");
    return failures != 0;
}
