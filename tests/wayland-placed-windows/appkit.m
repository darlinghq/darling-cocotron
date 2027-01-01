/*
 Copyright (C) 2026 Darling contributors

 Licensed under the MIT license, the same as the rest of this project.
*/
// The guest side of appkit.py: windows without a title bar, each filled with a color that names it, that do what the lines on
// the standard input say. Reports the mouse and key events of its windows and the state it is asked for.
//   new RRGGBB KIND LEVEL X Y W H [OPTION...]   KIND: window, panel (nonactivating) or titled; OPTION: through, key (it can
//                                               become the key window), spaces (joins all of them), hides (on deactivation),
//                                               drag (a click moves it), front (a click orders it to the front),
//                                               sayskey (it answers -isKeyWindow itself: YES while it is ordered in)
//   show|hide|key|below|above RRGGBB [RRGGBB]   orders it
//   frame RRGGBB X Y W H, level RRGGBB N, alpha RRGGBB N, behavior RRGGBB N (collection behavior), child RRGGBB PARENT, state,
//   stop MILLISECONDS (stops the process itself), crash
//   sayskey RRGGBB 0|1, cankey RRGGBB 0|1       what a panel answers to -isKeyWindow (1: as above) and -canBecomeKeyWindow
//   become RRGGBB                               sends it -becomeKeyWindow
//   onpress MILLISECONDS COMMAND[,COMMAND...]   what is done that long after each press on a panel
//   stall MILLISECONDS                          the main thread is busy
//   reorder COUNT RRGGBB RRGGBB                 orders the two by turns, every 10 ms, and says REORDERED at the end
// What semicolons separate is done in one pass of the run loop.
#import <AppKit/AppKit.h>
#include <pthread.h>
#include <signal.h>

static NSMutableDictionary *windows;
static NSString *onPress;
static double pressDelay;
static id commands; // runs them

@interface TestPanel : NSPanel {
    @public
    BOOL takesKey, comesToFront, saysKey;
}
@end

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
    if ([[self window] isKindOfClass: [TestPanel class]] && ((TestPanel *) [self window])->comesToFront)
        [[self window] orderFrontRegardless];
    if (onPress != nil && [[self window] isKindOfClass: [TestPanel class]]) {
        if (pressDelay > 0)
            [commands performSelector: @selector(runCommands:) withObject: onPress afterDelay: pressDelay];
        else
            [commands performSelector: @selector(runCommands:) withObject: onPress];
    }
    if ([[self window] isMovableByWindowBackground])
        [[self window] performWindowDragWithEvent: event];
}
- (void) keyDown: (NSEvent *) event {
    printf("KEY %s\n", [[[self window] title] UTF8String]);
    fflush(stdout);
}
@end

@implementation TestPanel
- (BOOL) canBecomeKeyWindow {
    return takesKey;
}
- (BOOL) isKeyWindow {
    return saysKey ? [self isVisible] : [super isKeyWindow];
}
@end

@interface Commands : NSObject
@end
@implementation Commands
- (void) runCommands: (NSString *) line {
    for (NSString *command in [line componentsSeparatedByString: @";"])
        [self runCommand: command];
}
- (void) run: (NSString *) line {
    [self runCommands: line];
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
        if (panel) {
            ((TestPanel *) window)->takesKey = [word containsObject: @"key"];
            ((TestPanel *) window)->comesToFront = [word containsObject: @"front"];
            ((TestPanel *) window)->saysKey = [word containsObject: @"sayskey"];
        }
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
    } else if ([command isEqual: @"onpress"]) {
        pressDelay = [name doubleValue] / 1000;
        [onPress release];
        onPress = [[[[word subarrayWithRange: NSMakeRange(2, [word count] - 2)] componentsJoinedByString: @" "]
                stringByReplacingOccurrencesOfString: @"," withString: @";"] retain];
    } else if ([command isEqual: @"sayskey"]) {
        ((TestPanel *) window)->saysKey = [[word objectAtIndex: 2] intValue];
    } else if ([command isEqual: @"cankey"]) {
        ((TestPanel *) window)->takesKey = [[word objectAtIndex: 2] intValue];
    } else if ([command isEqual: @"become"]) {
        [window becomeKeyWindow];
    } else if ([command isEqual: @"stall"]) {
        usleep([name intValue] * 1000);
    } else if ([command isEqual: @"reorder"]) {
        [self reorder: word];
    } else if ([command isEqual: @"stop"]) {
        [self performSelector: @selector(stop) withObject: nil afterDelay: [name doubleValue] / 1000];
    } else if ([command isEqual: @"crash"]) {
        kill(getpid(), SIGKILL);
    }
}

- (void) reorder: (NSArray *) word {
    int left = [[word objectAtIndex: 1] intValue];
    if (left == 0) {
        puts("REORDERED");
        fflush(stdout);
        return;
    }
    NSWindow *one = [windows objectForKey: [word objectAtIndex: 2]], *other = [windows objectForKey: [word objectAtIndex: 3]];
    switch (left % 4) {
    case 0: [one orderFrontRegardless]; break;
    case 1: [other orderFrontRegardless]; break;
    case 2: [one orderWindow: NSWindowAbove relativeTo: [other windowNumber]]; break;
    case 3: [other orderWindow: NSWindowAbove relativeTo: [one windowNumber]]; break;
    }
    NSArray *next = [NSArray arrayWithObjects: @"reorder", [NSString stringWithFormat: @"%d", left - 1], [word objectAtIndex: 2],
                                               [word objectAtIndex: 3], nil];
    [self performSelector: @selector(reorder:) withObject: next afterDelay: 0.01];
}

- (void) stop {
    kill(getpid(), SIGSTOP);
}

// The end of the launch makes the application active, so the test is to click on other windows only after it.
- (void) launched: (NSNotification *) notification {
    puts("READY");
    fflush(stdout);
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
    pthread_create(&thread, NULL, readCommands, commands = [Commands new]);
    [[NSNotificationCenter defaultCenter] addObserver: commands
                                             selector: @selector(launched:)
                                                 name: NSApplicationDidFinishLaunchingNotification
                                               object: NSApp];
    [NSApp run];
    [pool release];
    return 0;
}
