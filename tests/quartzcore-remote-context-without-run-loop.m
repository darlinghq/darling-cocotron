// Copyright (C) 2027 Lubos Dolezel
// A process whose main thread runs no run loop hands the changes of its layers to the window server with the commit of an
// explicit transaction, or with +[CATransaction flush], as the documentation asks of a thread without a run loop. Another
// process shows the tree with a CALayerHost. The child process here only commits and sleeps, and has an environment that
// names no window server, like the helper processes that programs draw in. The pixels are read from the parent's window.
// On macOS 27.3 an explicit commit, the commit of the outermost of nested transactions and a flush of an implicit one each
// reach the screen at once in a process that runs no run loop (seen with a host layer in the same process, as a capture of
// the window leaves the layers of other processes out there).
// Animations are not covered: the window server runs them on macOS, and here they need the run loop.
//
// Needs a display. Skipped where a window drawn by the GPU cannot be captured (Wayland).
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/wait.h>
#include <unistd.h>

typedef uint32_t CAContextID;

enum { kWidth = 200, kHeight = 200 };

extern CAContextID CGSMainConnectionID(void);

@interface CAContext : NSObject
+ (instancetype) contextWithCGSConnection: (CAContextID) connection options: (NSDictionary *) options;
@property(readonly) CAContextID contextId;
@property(retain) CALayer *layer;
@end

@interface CALayerHost : CALayer
@property CAContextID contextId;
@end

static void setColor(CALayer *layer, CGFloat red, CGFloat green, CGFloat blue) {
    CGColorRef color = CGColorCreateGenericRGB(red, green, blue, 1);
    layer.backgroundColor = color;
    CGColorRelease(color);
}

// Draws one colour for each byte it reads: with an explicit transaction, then with an implicit one and a flush.
static int child(void) {
    CAContext *context;
    CALayer *root;
    @autoreleasepool {
        root = [[CALayer layer] retain];
        context = [[CAContext contextWithCGSConnection: CGSMainConnectionID() options: @{}] retain];
        [CATransaction begin];
        [CATransaction setDisableActions: YES];
        root.anchorPoint = CGPointZero;
        root.bounds = CGRectMake(0, 0, kWidth, kHeight);
        setColor(root, 1, 0, 0);
        context.layer = root;
        [CATransaction commit];
        [CATransaction flush];
    }
    CAContextID contextId = context.contextId;
    if (write(1, &contextId, sizeof(contextId)) != sizeof(contextId))
        return 1;
    char command;
    while (read(0, &command, 1) == 1) {
        @autoreleasepool {
            if (command == 'e') {
                [CATransaction begin];
                [CATransaction setDisableActions: YES];
                setColor(root, 0, 1, 0);
                [CATransaction commit];
            } else {
                [CATransaction setDisableActions: YES]; // begins an implicit transaction
                setColor(root, 0, 0, 1);
                [CATransaction flush];
            }
        }
    }
    return 0;
}

static BOOL shows(NSWindow *window, CGFloat red, CGFloat green, CGFloat blue) {
    BOOL captured = NO;
    for (int i = 0; i < 50; i++) {
        @autoreleasepool {
            [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]];
            CGImageRef image = CGWindowListCreateImage(CGRectNull, kCGWindowListOptionIncludingWindow,
                                                       (CGWindowID) window.windowNumber, kCGWindowImageBoundsIgnoreFraming);
            if (image == NULL)
                continue;
            captured = YES;
            NSBitmapImageRep *bitmap = [[[NSBitmapImageRep alloc] initWithCGImage: image] autorelease];
            CGImageRelease(image);
            NSColor *color = [[bitmap colorAtX: bitmap.pixelsWide / 2 y: bitmap.pixelsHigh / 2]
                    colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
            if (fabs(color.redComponent - red) < 0.35 && fabs(color.greenComponent - green) < 0.35 &&
                fabs(color.blueComponent - blue) < 0.35)
                return YES;
        }
    }
    if (!captured) {
        // The child ends with the pipe
        printf("SKIP: the window cannot be captured\n");
        exit(77);
    }
    return NO;
}

int main(int argc, char *argv[]) {
    if (argc > 1)
        return child();

    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];

        int toChild[2], fromChild[2];
        pipe(toChild);
        pipe(fromChild);
        posix_spawn_file_actions_t actions;
        posix_spawn_file_actions_init(&actions);
        posix_spawn_file_actions_adddup2(&actions, toChild[0], 0);
        posix_spawn_file_actions_adddup2(&actions, fromChild[1], 1);
        posix_spawn_file_actions_addclose(&actions, toChild[1]);
        char *arguments[] = {argv[0], "child", NULL}, *nothing[] = {NULL};
        pid_t pid;
        if (posix_spawn(&pid, argv[0], &actions, NULL, arguments, nothing) != 0)
            return 2;
        close(toChild[0]);
        close(fromChild[1]);
        CAContextID contextId = 0;
        if (read(fromChild[0], &contextId, sizeof(contextId)) != sizeof(contextId) || contextId == 0) {
            printf("FAIL: the child has no context\n");
            return 1;
        }

        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, kWidth, kHeight)
                                                       styleMask: NSWindowStyleMaskBorderless
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        window.backgroundColor = [NSColor whiteColor];
        NSView *view = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, kWidth, kHeight)] autorelease];
        view.wantsLayer = YES;
        window.contentView = view;
        CALayerHost *host = [CALayerHost layer];
        host.anchorPoint = CGPointZero;
        host.contextId = contextId;
        [view.layer addSublayer: host];
        [window orderFrontRegardless];

        int failures = 0;
        if (!shows(window, 1, 0, 0))
            failures++, printf("FAIL: the first commit does not show\n");
        write(toChild[1], "e", 1);
        if (!shows(window, 0, 1, 0))
            failures++, printf("FAIL: an explicit commit does not show\n");
        write(toChild[1], "f", 1);
        if (!shows(window, 0, 0, 1))
            failures++, printf("FAIL: a flush does not show\n");

        close(toChild[1]);
        int status = 0;
        waitpid(pid, &status, 0);
        if (status != 0)
            failures++, printf("FAIL: child status %#x\n", status);
        if (failures == 0)
            printf("PASS\n");
        return failures;
    }
}
