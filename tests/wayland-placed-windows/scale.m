/*
 Copyright (C) 2026 Darling contributors

 Licensed under the MIT license, the same as the rest of this project.
*/
// The guest part of scale.py: windows with a layer-backed view, moved and shown as the lines on the standard input say.
//   new NAME titled|panel X Y WIDTH HEIGHT | move NAME X Y | show NAME | hide NAME
// After each line: "WINDOW name scale pixels screen notifications draws layer" of every window (what -backingScaleFactor,
// -convertRectToBacking: for one point and the window's screen say, how many notifications and drawings there were, and
// the pixels per point of the last drawing), "BEFORE name scale" at once after the line, then DONE.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <string.h>

@interface ScaleView : NSView {
@public
    int _notes, _changes, _draws;
    CGFloat _drawn;
}
@end

@implementation ScaleView
- (void) drawRect: (NSRect) dirty {
    _draws++;
    _drawn = CGBitmapContextGetWidth([[NSGraphicsContext currentContext] graphicsPort]) / [self bounds].size.width;
    [[NSColor redColor] set];
    NSRectFill([self bounds]);
}
- (void) viewDidChangeBackingProperties {
    _changes++;
}
- (void) windowChanged: (NSNotification *) note {
    _notes++;
}
@end

static NSMutableDictionary *windows;

static void report(const char *tag) {
    for (NSString *name in [[windows allKeys] sortedArrayUsingSelector: @selector(compare:)]) {
        NSWindow *window = [windows objectForKey: name];
        ScaleView *view = [[[window contentView] subviews] objectAtIndex: 0];
        printf("%s %s scale %g pixels %g screen %g notes %d changes %d draws %d drawn %g\n", tag, [name UTF8String],
               [window backingScaleFactor], [view convertRectToBacking: NSMakeRect(0, 0, 1, 1)].size.width,
               [[window screen] backingScaleFactor], view->_notes, view->_changes, view->_draws, view->_drawn);
    }
}

static void run(NSArray *words) {
    NSString *command = [words objectAtIndex: 0], *name = [words objectAtIndex: 1];
    NSWindow *window = [windows objectForKey: name];
    if ([command isEqual: @"new"]) {
        BOOL panel = [[words objectAtIndex: 2] isEqual: @"panel"];
        NSRect frame = NSMakeRect([[words objectAtIndex: 3] doubleValue], [[words objectAtIndex: 4] doubleValue],
                                  [[words objectAtIndex: 5] doubleValue], [[words objectAtIndex: 6] doubleValue]);
        window = [[(panel ? [NSPanel class] : [NSWindow class]) alloc]
                initWithContentRect: frame
                          styleMask: panel ? NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel : NSWindowStyleMaskTitled
                            backing: NSBackingStoreBuffered
                              defer: YES];
        // A titled window made for another screen is put on the main one (see tests/appkit-window-init-frame.m).
        [window setFrameOrigin: frame.origin];
        if (panel)
            [window setLevel: NSStatusWindowLevel];
        [windows setObject: window forKey: name];
        ScaleView *view = [[ScaleView alloc] initWithFrame: [[window contentView] bounds]];
        [view setWantsLayer: YES];
        [[window contentView] addSubview: view];
        [[NSNotificationCenter defaultCenter] addObserver: view
                                                 selector: @selector(windowChanged:)
                                                     name: NSWindowDidChangeBackingPropertiesNotification
                                                   object: window];
    } else if ([command isEqual: @"move"]) {
        [window setFrameOrigin: NSMakePoint([[words objectAtIndex: 2] doubleValue], [[words objectAtIndex: 3] doubleValue])];
    } else if ([command isEqual: @"show"]) {
        [window orderFrontRegardless];
    } else if ([command isEqual: @"hide"]) {
        [window orderOut: nil];
    }
}

@interface ScaleReader : NSObject
@end

@implementation ScaleReader
- (void) line: (NSString *) line {
    run([line componentsSeparatedByString: @" "]);
    report("BEFORE");
    [self performSelector: @selector(settled) withObject: nil afterDelay: 1.5];
}
- (void) settled {
    report("WINDOW");
    printf("DONE\n");
}
- (void) read {
    char line[200];
    while (fgets(line, sizeof(line), stdin) != NULL) {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        line[strcspn(line, "\n")] = 0;
        [self performSelectorOnMainThread: @selector(line:) withObject: [NSString stringWithUTF8String: line] waitUntilDone: YES];
        [pool drain];
    }
}
@end

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    setvbuf(stdout, NULL, _IOLBF, 0);
    windows = [NSMutableDictionary new];
    [NSApplication sharedApplication];
    for (NSScreen *screen in [NSScreen screens])
        printf("SCREEN %g %g\n", [screen frame].origin.x, [screen backingScaleFactor]);
    [NSThread detachNewThreadSelector: @selector(read) toTarget: [ScaleReader new] withObject: nil];
    printf("READY\n");
    [NSApp run];
    [pool drain];
    return 0;
}
