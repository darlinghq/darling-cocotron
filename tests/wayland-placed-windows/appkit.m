/*
 Copyright (C) 2026 Darling contributors

 Licensed under the MIT license, the same as the rest of this project.
*/
// The guest side of appkit.py: windows without a title bar, each filled with a color that names it, that do what the lines on
// the standard input say. Reports the mouse and key events of its windows and the state it is asked for.
//   new RRGGBB KIND LEVEL X Y W H [OPTION...]   KIND: window, panel (nonactivating) or titled; OPTION: through, key (it can
//                                               become the key window), spaces (joins all of them), hides (on deactivation),
//                                               drag (a click moves it)
//   show|hide|key|below|above RRGGBB [RRGGBB]   orders it
//   frame RRGGBB X Y W H, level RRGGBB N, alpha RRGGBB N, behavior RRGGBB N (collection behavior), child RRGGBB PARENT, state,
//   stop MILLISECONDS (stops the process itself), crash
// What semicolons separate is done in one pass of the run loop.
#import <AppKit/AppKit.h>
#include <pthread.h>
#include <signal.h>

static NSMutableDictionary *windows;

@interface ColorView : NSView {
    NSColor *_color;
}
@end
@implementation ColorView
- (id) initWithColor: (unsigned) rgb {
    self = [super initWithFrame: NSZeroRect];
    _color = [[NSColor colorWithDeviceRed: (rgb >> 16) / 255.0 green: (rgb >> 8 & 255) / 255.0 blue: (rgb & 255) / 255.0
                                    alpha: 1] retain];
    return self;
}
- (void) drawRect: (NSRect) rect {
    [_color set];
    NSRectFill([self bounds]);
}
- (BOOL) acceptsFirstResponder {
    return YES;
}
- (BOOL) acceptsFirstMouse: (NSEvent *) event {
    return YES;
}
- (void) mouseDown: (NSEvent *) event {
    printf("MOUSE %s %.0f %.0f\n", [[[self window] title] UTF8String], [event locationInWindow].x, [event locationInWindow].y);
    fflush(stdout);
    if ([[self window] isMovableByWindowBackground])
        [[self window] performWindowDragWithEvent: event];
}
- (void) keyDown: (NSEvent *) event {
    printf("KEY %s\n", [[[self window] title] UTF8String]);
    fflush(stdout);
}
@end

@interface TestPanel : NSPanel {
    @public
    BOOL takesKey;
}
@end
@implementation TestPanel
- (BOOL) canBecomeKeyWindow {
    return takesKey;
}
@end

@interface Commands : NSObject
@end
@implementation Commands
- (void) run: (NSString *) line {
    for (NSString *command in [line componentsSeparatedByString: @";"])
        [self runCommand: command];
    puts("DONE");
    fflush(stdout);
}

- (void) runCommand: (NSString *) line {
    NSArray *word = [line componentsSeparatedByString: @" "];
    NSString *command = [word objectAtIndex: 0], *name = [word count] > 1 ? [word objectAtIndex: 1] : @"";
    NSWindow *window = [windows objectForKey: name];
    double n[8] = {0};
    for (NSUInteger i = 2; i < [word count] && i < 10; i++)
        n[i - 2] = [[word objectAtIndex: i] doubleValue];
    if ([command isEqual: @"new"]) {
        NSString *kind = [word objectAtIndex: 2];
        BOOL panel = [kind isEqual: @"panel"], titled = [kind isEqual: @"titled"];
        NSUInteger style = panel ? NSWindowStyleMaskNonactivatingPanel : titled ? NSWindowStyleMaskTitled : 0;
        window = [[panel ? [TestPanel class] : [NSWindow class] alloc] initWithContentRect: NSMakeRect(n[2], n[3], n[4], n[5])
                                                                                 styleMask: style
                                                                                   backing: NSBackingStoreBuffered
                                                                                     defer: NO];
        if (panel)
            ((TestPanel *) window)->takesKey = [word containsObject: @"key"];
        [window setLevel: n[1]];
        [window setTitle: name];
        [window setHidesOnDeactivate: [word containsObject: @"hides"]];
        [window setIgnoresMouseEvents: [word containsObject: @"through"]];
        [window setMovableByWindowBackground: [word containsObject: @"drag"]];
        if ([word containsObject: @"spaces"])
            [window setCollectionBehavior: NSWindowCollectionBehaviorCanJoinAllSpaces];
        ColorView *view = [[[ColorView alloc] initWithColor: strtoul([name UTF8String], NULL, 16)] autorelease];
        [window setContentView: view];
        [window makeFirstResponder: view];
        [windows setObject: window forKey: name];
    } else if ([command isEqual: @"show"]) {
        [window orderFrontRegardless];
    } else if ([command isEqual: @"hide"]) {
        [window orderOut: nil];
    } else if ([command isEqual: @"key"]) {
        [window makeKeyAndOrderFront: nil];
    } else if ([command isEqual: @"below"] || [command isEqual: @"above"]) {
        [window orderWindow: [command isEqual: @"below"] ? NSWindowBelow : NSWindowAbove
                 relativeTo: [[windows objectForKey: [word objectAtIndex: 2]] windowNumber]];
    } else if ([command isEqual: @"frame"]) {
        [window setFrame: NSMakeRect(n[0], n[1], n[2], n[3]) display: YES];
    } else if ([command isEqual: @"level"]) {
        [window setLevel: n[0]];
    } else if ([command isEqual: @"alpha"]) {
        [window setAlphaValue: n[0]];
    } else if ([command isEqual: @"behavior"]) {
        [window setCollectionBehavior: n[0]];
    } else if ([command isEqual: @"child"]) {
        [[windows objectForKey: [word objectAtIndex: 2]] addChildWindow: window ordered: NSWindowAbove];
    } else if ([command isEqual: @"state"]) {
        printf("STATE active %d key %s", [NSApp isActive], [NSApp keyWindow] ? [[[NSApp keyWindow] title] UTF8String] : "none");
        for (NSString *each in windows) {
            NSRect frame = [[windows objectForKey: each] frame];
            printf(" %s %g %g %g %g %g", [each UTF8String], frame.origin.x, frame.origin.y, frame.size.width,
                   frame.size.height, [[windows objectForKey: each] backingScaleFactor]);
        }
        puts("");
    } else if ([command isEqual: @"stop"]) {
        [self performSelector: @selector(stop) withObject: nil afterDelay: [name doubleValue] / 1000];
    } else if ([command isEqual: @"crash"]) {
        kill(getpid(), SIGKILL);
    }
}

- (void) stop {
    kill(getpid(), SIGSTOP);
}
@end

static void *readCommands(void *commands) {
    for (char line[300]; fgets(line, sizeof(line), stdin) != NULL;) {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        line[strcspn(line, "\n")] = 0;
        [(Commands *) commands performSelectorOnMainThread: @selector(run:)
                                                withObject: [NSString stringWithUTF8String: line]
                                             waitUntilDone: YES];
        [pool release];
    }
    return NULL;
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    windows = [NSMutableDictionary new];
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy: NSApplicationActivationPolicyAccessory];
    pthread_t thread;
    pthread_create(&thread, NULL, readCommands, [Commands new]);
    puts("READY");
    fflush(stdout);
    [NSApp run];
    [pool release];
    return 0;
}
