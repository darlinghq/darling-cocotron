/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// An item of the menu bar at the top of the screen is chosen with real clicks while the application has a window:
// the application stays active while it tracks its own menu, and the action is sent. A click on another program's
// window while a menu is open ends the tracking and the application resigns active.
//
//   appkit-menu-top-bar-click SECONDS [other]
//
// The window "top-bar-click-host" has a full-size content view with a hidden title, so the menu bar is not drawn in
// it. With "other", the program is only another application: a window "top-bar-click-other" and no menu.
// It prints, for the host scripts appkit-menu-top-bar-click-x11.sh and -wayland.sh to read:
//   TITLE <x> <y>     left edge and middle of the menu title in the bar, in screen pixels from the top left
//   READY
//   ACTIVE / RESIGNED the application became or resigned active
//   TRACKING <0|1>    the menu bar's tracking began or ended
//   ACTION <title>    the item's action was sent
#import <AppKit/AppKit.h>
#import "test-argument-words.h"
#include <objc/message.h>
#include <stdio.h>
#include <stdlib.h>

static void say(const char *line) {
    puts(line);
    fflush(stdout);
}

@interface Target : NSObject
@end

@implementation Target
- (void) choose: (NSMenuItem *) sender {
    printf("ACTION %s\n", [[sender title] UTF8String]);
    fflush(stdout);
}
- (void) note: (NSNotification *) note {
    NSString *name = [note name];
    if ([name isEqualToString: NSApplicationDidBecomeActiveNotification])
        say("ACTIVE");
    else if ([name isEqualToString: NSApplicationDidResignActiveNotification])
        say("RESIGNED");
    else
        say([name isEqualToString: NSMenuDidBeginTrackingNotification] ? "TRACKING 1" : "TRACKING 0");
}
@end

static NSView *findView(NSView *view, NSString *className) {
    if ([NSStringFromClass([view class]) isEqualToString: className])
        return view;
    for (NSView *sub in [view subviews]) {
        NSView *found = findView(sub, className);
        if (found != nil)
            return found;
    }
    return nil;
}

// Prints where the title is once the bar has been laid out.
static BOOL reportTitle(void) {
    id barWindow = nil;
    @try {
        barWindow = [[[NSDisplay currentDisplay] valueForKey: @"_appMenu"] valueForKey: @"_bar"];
        if (barWindow != nil && ![barWindow isKindOfClass: [NSWindow class]])
            barWindow = [barWindow valueForKey: @"_bar"];
    } @catch (id e) {
    }
    NSView *view = barWindow != nil ? findView([barWindow contentView], @"NSMainMenuView") : nil;
    if (view == nil)
        return NO;
    SEL hit = NSSelectorFromString(@"itemIndexAtPoint:rect:");
    for (CGFloat x = 0; x < [view bounds].size.width; x += 1) {
        NSRect rect = NSZeroRect;
        NSUInteger index = ((NSUInteger(*)(id, SEL, NSPoint, NSRect *)) objc_msgSend)(view, hit, NSMakePoint(x, 4), &rect);
        if (index != 0)
            continue;
        NSRect inWindow = [view convertRect: rect toView: nil];
        NSPoint screen = [barWindow convertBaseToScreen: NSMakePoint(NSMinX(inWindow), NSMidY(inWindow))];
        printf("TITLE %d %d\n", (int) screen.x, (int) (NSHeight([[NSScreen mainScreen] frame]) - screen.y));
        return YES;
    }
    return NO;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        BOOL other = argc > 2 && strcmp(argv[2], "other") == 0;
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        Target *target = [Target new];

        if (!other) {
            NSMenu *main = [[NSMenu alloc] initWithTitle: @"Main"];
            NSMenu *menu = [[NSMenu alloc] initWithTitle: @"App"];
            [[menu addItemWithTitle: @"Item" action: @selector(choose:) keyEquivalent: @""] setTarget: target];
            NSMenu *submenu = [[NSMenu alloc] initWithTitle: @"Sub"];
            [[submenu addItemWithTitle: @"Deep" action: @selector(choose:) keyEquivalent: @""] setTarget: target];
            [[menu addItemWithTitle: @"Sub" action: NULL keyEquivalent: @""] setSubmenu: submenu];
            [[main addItemWithTitle: @"App" action: NULL keyEquivalent: @""] setSubmenu: menu];
            [NSApp setMainMenu: main];
            for (NSString *name in @[ NSApplicationDidBecomeActiveNotification,
                     NSApplicationDidResignActiveNotification, NSMenuDidBeginTrackingNotification,
                     NSMenuDidEndTrackingNotification ])
                [[NSNotificationCenter defaultCenter] addObserver: target
                                                         selector: @selector(note:)
                                                             name: name
                                                           object: nil];
        }

        NSWindowStyleMask style = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable;
        if (!other)
            style |= NSWindowStyleMaskFullSizeContentView;
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(300, 300, 400, 300)
                                                       styleMask: style
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        [window setTitle: other ? @"top-bar-click-other" : @"top-bar-click-host"];
        if (!other) {
            [window setTitlebarAppearsTransparent: YES];
            [window setTitleVisibility: NSWindowTitleHidden];
        }
        [window makeKeyAndOrderFront: nil];
        [NSApp activateIgnoringOtherApps: YES];

        __block BOOL reported = NO;
        [NSTimer scheduledTimerWithTimeInterval: 0.2 repeats: YES block: ^(NSTimer *t) {
            if (!reported && (other || reportTitle())) {
                reported = YES;
                say("READY");
            }
        }];
        [NSTimer scheduledTimerWithTimeInterval: argc > 1 ? atof(argv[1]) : 60 repeats: NO block: ^(NSTimer *t) {
            exit(0);
        }];
        TestIgnoreArgumentWords();
        [NSApp run];
    }
    return 0;
}
